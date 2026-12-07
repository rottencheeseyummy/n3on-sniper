"""Smart Money Concept (SMC) model.

Sequence per direction (bearish shown, bullish is the exact mirror):
  1. Map multi-timeframe market structure: H1 external bias, M5 intermediate bias & Supply/Demand
     Order Blocks (POIs), and M1 execution swings.
  2. Detect M1 structural break with a candle close beyond a confirmed swing:
     - CHoCH (Change of Character): prior uptrend (HH/HL) broken downward -> reversal shift.
     - BOS (Break of Structure): prior downtrend (LH/LL) broken downward -> continuation.
  3. Validate impulsive momentum (displacement body or strong leg expansion).
  4. Identify the unmitigated institutional Order Block (OB) at the origin of the break leg
     (extreme OB, with body refinement or decisional OB fallback), and check Imbalance (FVG).
  5. Track Inducement (IDM) traps ahead of or swept into the OB, M5 OB POI overlap, liquidity
     sweeps at origin, Premium/Discount alignment, and Draw on Liquidity (DOL) targets.
  6. Entry at OB proximal (or 50% mean threshold), SL beyond OB/swing extreme + buffer, TP at
     the next intact opposite structural liquidity.
"""
from __future__ import annotations

import numpy as np

from . import ict
from .feed import Bars
from .strategy import STAGE_STYLE, Analysis, BaseStrategy, Setup, grade_rank


class SMCStrategy(BaseStrategy):
    method_key = "smc"
    config_key = "smc"

    def __init__(self, cfg: dict, clock):
        super().__init__(cfg, clock, "smc")

    # ------------------------------------------------------------------ public
    def analyze(self, sym, spec, m1: Bars, m5: Bars, h1: Bars, d1: Bars, tick, now: float, peers):
        an = Analysis(updated=now, bars=len(m1))
        if len(m1) < 60 or tick is None:
            return an, []
        atr1 = ict.atr(m1, 14)
        an.atr = atr1
        if atr1 <= 0:
            return an, []
        self._fill_context(an, m1, m5, h1, d1, tick)

        levels = self._levels(m1, m5, h1, d1, now)
        intact = [lv for lv in levels if lv.taken == 0.0]
        an.levels = intact
        an.fvgs = self._live_fvgs(m1, atr1)

        setups = []
        stages = []
        live_obs = []
        for direction in (-1, 1):
            su, stage, obs = self._scan(sym, spec, m1, m5, levels, intact, direction, atr1, tick, now, an, peers)
            setups.extend(su)
            live_obs.extend(obs)
            if stage:
                stages.append(stage)
        an.obs = live_obs[-8:]
        an.stage, an.stage_style = "SCANNING", STAGE_STYLE["SCANNING"]
        if stages:
            stages.sort(key=lambda x: (x[0], x[1]), reverse=True)
            _, _, txt, key = stages[0]
            an.stage, an.stage_style = txt, STAGE_STYLE.get(key, "white")
        if setups:
            best = max(setups, key=lambda x: x.score)
            an.best_score, an.best_grade = best.score, best.grade
        return an, setups

    # ------------------------------------------------------------------ M5 POIs
    def _m5_order_blocks(self, v5: Bars, v1: Bars) -> list[tuple[float, float]]:
        """Unmitigated bearish OBs on M5 in view space -> list of (ob_bot, ob_top)."""
        if len(v5) < 20:
            return []
        atr5 = ict.atr(v5, 14)
        if atr5 <= 0:
            return []
        piv_h, piv_l = ict.pivots(v5.h, v5.l, 2)
        if len(piv_l) == 0:
            return []
        n5 = len(v5)
        cut = max(0, n5 - int(self.s.get("m5_ob_lookback_bars", 120)))
        obs: list[tuple[float, float]] = []
        seen_ob: set[int] = set()
        for rl in piv_l[piv_l >= cut][::-1]:
            rl = int(rl)
            end = min(n5, rl + 30)
            brk = np.nonzero(v5.c[rl + 1:end] < v5.l[rl])[0]
            if len(brk) == 0:
                continue
            m = rl + 1 + int(brk[0])
            leg_hi = rl + int(np.argmax(v5.h[rl:m + 1]))
            bodies = v5.o[leg_hi:m + 1] - v5.c[leg_hi:m + 1]
            if float(bodies.max()) < 0.7 * atr5 and float(v5.h[leg_hi] - v5.l[m]) < 1.5 * atr5:
                continue
            ob_i = None
            for i in range(leg_hi, max(-1, leg_hi - 5), -1):
                if v5.c[i] > v5.o[i]:
                    ob_i = i
                    break
            if ob_i is None or ob_i in seen_ob:
                continue
            ob_bot, ob_top = float(v5.l[ob_i]), float(v5.h[ob_i])
            if ob_top - ob_bot <= 0 or ob_top - ob_bot > 2.5 * atr5:
                continue
            ob_mid = (ob_bot + ob_top) / 2.0
            if m + 1 < n5 and ((v5.c[m + 1:] > ob_top).any() or (v5.h[m + 1:] >= ob_mid).any()):
                continue
            # Also confirm execution TF has not already mitigated this mid-TF supply OB past midpoint
            if len(v1):
                i1 = int(np.searchsorted(v1.t, v5.t[m] + self.mid_sec, "left"))
                if i1 < len(v1) and ((v1.c[i1:] > ob_top).any() or (v1.h[i1:] >= ob_mid).any()):
                    continue
            seen_ob.add(ob_i)
            obs.append((ob_bot, ob_top))
            if len(obs) >= 3:
                break
        return obs

    # ------------------------------------------------------------------ scan
    def _scan(self, sym, spec, m1: Bars, m5: Bars, levels, intact, direction, atr1, tick, now, an, peers):
        s = self.s
        f = 1 if direction < 0 else -1  # view = f * price ; bearish SMC logic in view space
        v = m1 if f == 1 else m1.negated()
        v5 = m5 if f == 1 else m5.negated()
        n = len(v)
        k = int(s["swing_strength"])
        piv_h, piv_l = ict.pivots(v.h, v.l, k)
        if len(piv_l) == 0:
            return [], None, []

        m5_obs = self._m5_order_blocks(v5, v)
        live_obs = []
        for ob_bot, ob_top in m5_obs[:3]:
            top, bot = sorted((f * ob_top, f * ob_bot), reverse=True)
            live_obs.append((top, bot, direction, f"{self.mid_tf} OB"))

        lookback = int(s["bos_lookback_bars"])
        max_brk = int(s["max_break_bars"])
        min_rl = max(0, n - lookback - max_brk)
        by_break: dict[int, int] = {}
        for rl in piv_l[piv_l >= min_rl]:
            rl = int(rl)
            ref_low = v.l[rl]
            end = min(n, rl + max_brk + 1)
            brk = np.nonzero(v.c[rl + 1:end] < ref_low)[0]
            if len(brk) == 0:
                continue
            m = rl + 1 + int(brk[0])
            if m < n - lookback or m < 3:
                continue
            # Keep the freshest (nearest) swing low broken at bar m
            if m not in by_break or rl > by_break[m]:
                by_break[m] = rl

        if not by_break:
            return [], None, live_obs

        breaks = sorted(by_break.items(), key=lambda x: x[0], reverse=True)
        tgt_side = "SSL" if direction < 0 else "BSL"
        sweep_side = "BSL" if direction < 0 else "SSL"
        targets = sorted(((f * lv.price, lv.label) for lv in intact if lv.side == tgt_side), key=lambda x: -x[0])
        spread = max(tick.ask - tick.bid, 0.0)
        arrow = "▼" if direction < 0 else "▲"

        out = []
        stage = None
        for m, rl in breaks[:8]:
            core, st_key, kind = self._core(v, m, rl, piv_h, piv_l, atr1, spread)
            if st_key in ("CHOCH", "BOS"):
                prio = 3 if core is not None else 2
                txt = f"{kind} {arrow} OB" if core is not None else f"{kind} {arrow}"
                cand = (prio, m, txt, "OB_WAIT" if core is not None else st_key)
            else:
                cand = (1, m, f"{kind} {arrow}", st_key)
            if stage is None or cand[:2] > stage[:2]:
                stage = cand
            if core is None:
                continue
            top, bot = sorted((f * core["ob_top"], f * core["ob_bot"]), reverse=True)
            live_obs.append((top, bot, direction, f"{self.exec_tf} {kind} OB"))
            su = self._finish(
                sym, spec, v, f, direction, m, rl, kind, core, levels, sweep_side,
                targets, m5_obs, atr1, spread, tick, now, an, peers,
            )
            if su is not None:
                out.append(su)
                break  # freshest valid SMC setup per direction
        return out, stage, live_obs

    def _core(self, v: Bars, m: int, rl: int, piv_h, piv_l, atr1: float, spread: float):
        s = self.s
        n = len(v)
        leg_hi_idx = rl + int(np.argmax(v.h[rl:m + 1]))
        leg_hi = float(v.h[leg_hi_idx])

        # Classify CHoCH (reversal of prior HH/HL) vs BOS (continuation of LH/LL)
        prev_his = piv_h[piv_h < rl]
        prev_los = piv_l[piv_l < rl]
        made_hh = len(prev_his) > 0 and leg_hi > float(v.h[prev_his[-1]])
        was_hl = len(prev_los) > 0 and float(v.l[rl]) > float(v.l[prev_los[-1]])
        kind = "CHoCH" if (made_hh or was_hl) else "BOS"

        # Impulse validation
        bodies = v.o[leg_hi_idx:m + 1] - v.c[leg_hi_idx:m + 1]
        maxb = float(bodies.max()) if len(bodies) else 0.0
        leg_drop = leg_hi - float(v.l[m])
        if maxb < float(s["displacement_atr"]) * atr1 and leg_drop < float(s["min_impulse_atr"]) * atr1:
            return None, f"{kind.upper()}_WEAK", kind

        # Locate Order Block (extreme OB first, decisional OB fallback)
        ob_idx, ob_bot, ob_top = self._find_ob(v, leg_hi_idx, m, atr1)
        if ob_idx is None:
            return None, kind.upper(), kind

        # Imbalance (FVG) left behind by the OB impulse leg
        imbs = ict.fvgs(v, ob_idx + 1, min(m + 2, n - 1), -1, float(s["min_fvg_atr"]) * atr1)
        has_imb = len(imbs) > 0
        if s.get("require_imbalance", False) and not has_imb:
            return None, kind.upper(), kind

        # OB mitigation status: ensure decisional OB wasn't closed through before break,
        # and verify post-break mitigation state.
        if ob_idx + 1 < m and (v.c[ob_idx + 1:m] > ob_top).any():
            return None, kind.upper(), kind
        ob_state = "FRESH"
        a = m + 1
        if a < n:
            if (v.c[a:] > ob_top).any():
                return None, kind.upper(), kind
            if (v.h[a:] >= ob_top).any():
                return None, kind.upper(), kind
            if (v.h[a:] >= ob_bot).any():
                deep = (float(v.h[a:].max()) - ob_bot) / max(ob_top - ob_bot, 1e-12)
                if not s.get("allow_tapped_ob", True) or deep > 0.75:
                    return None, kind.upper(), kind
                ob_state = "TAPPED"

        # Inducement (IDM): untouched internal swing high resting below the OB
        idm_swept = False
        idm_ahead = False
        int_his = piv_h[(piv_h > ob_idx + 1) & (piv_h < n)]
        below_ob = []
        for idx in int_his:
            ii = int(idx)
            if float(v.h[ii]) >= ob_bot:
                continue
            if ii + 1 <= m and (v.h[ii + 1:m + 1] > v.h[ii]).any():
                continue  # already taken before structural break
            below_ob.append(ii)
        if below_ob:
            ih = max(below_ob, key=lambda idx: float(v.h[idx]))
            scan_from = max(ih + 1, m + 1)
            if scan_from < n and (v.h[scan_from:] > v.h[ih]).any():
                idm_swept = True
            else:
                idm_ahead = True

        # Entry & Stop Loss in view space
        entry = ob_bot if s.get("ob_entry", "proximal") == "proximal" else (ob_bot + ob_top) / 2.0
        buf = float(s["sl_buffer_atr"]) * atr1 + spread
        sl = max(ob_top, leg_hi) + buf
        tight = False
        if sl - entry > float(s["max_sl_atr"]) * atr1:
            sl = ob_top + buf
            tight = True
        if sl - entry <= 0 or sl - entry > float(s["max_sl_atr"]) * atr1 * 1.5:
            return None, kind.upper(), kind

        return dict(
            ob_idx=ob_idx, ob_bot=ob_bot, ob_top=ob_top, ob_state=ob_state,
            leg_hi_idx=leg_hi_idx, leg_hi=leg_hi, maxb=maxb,
            has_imb=has_imb, idm_swept=idm_swept, idm_ahead=idm_ahead,
            entry=entry, sl=sl, tight=tight,
        ), kind.upper(), kind

    def _find_ob(self, v: Bars, leg_hi_idx: int, m: int, atr1: float):
        s = self.s
        max_ob = float(s["max_ob_atr"]) * atr1
        ob_lb = int(s["ob_lookback_bars"])

        def pick_range(i: int):
            bot, top = float(v.l[i]), float(v.h[i])
            if top - bot <= 0:
                return None
            if top - bot <= max_ob:
                return bot, top
            # Refine oversized candle to body-proximal -> wick-distal
            bot2 = float(v.o[i])
            if 0 < top - bot2 <= max_ob:
                return bot2, top
            return None

        # 1. Extreme OB: last opposing (bullish in view space) candle at/before leg peak
        for i in range(leg_hi_idx, max(-1, leg_hi_idx - ob_lb), -1):
            if v.c[i] > v.o[i]:
                rng = pick_range(i)
                if rng is not None:
                    return i, rng[0], rng[1]
                break

        # 2. Decisional OB fallback: last opposing candle inside the impulse leg before break
        for i in range(m - 1, leg_hi_idx, -1):
            if v.c[i] > v.o[i]:
                rng = pick_range(i)
                if rng is not None:
                    return i, rng[0], rng[1]
        return None, 0.0, 0.0

    # ------------------------------------------------------------------ finish & score
    def _finish(
        self, sym, spec, v, f, direction, m, rl, kind, core, levels, sweep_side,
        targets, m5_obs, atr1, spread, tick, now, an, peers,
    ):
        s = self.s
        r = self.r
        entry, sl = core["entry"], core["sl"]
        msl = s["min_sl_pips"].get(sym, s["min_sl_pips"].get("default", 3.0)) * spec.pip
        if sl - entry < msl:
            sl = entry + msl
        risk = sl - entry
        min_rr, max_rr = float(r["min_rr"]), float(r["max_rr"])
        imp_low = float(v.l[m:].min())
        if (entry - imp_low) / risk > max_rr:
            return None  # move already overextended beyond max_rr without retracing

        tp = None
        tp_label = f"{min_rr:g}R"
        real_liq = False
        for price, label in targets:
            if price >= entry:
                continue
            tpp = price + spread + 0.02 * atr1
            if tpp >= imp_low:
                continue  # skip targets already reached during the impulse leg
            rr = (entry - tpp) / risk
            if rr >= min_rr:
                tp, tp_label, real_liq = tpp, label, True
                break
        if tp is None:
            weak_tp = imp_low + spread + 0.02 * atr1
            if (entry - weak_tp) / risk >= min_rr:
                tp = weak_tp
                tp_label = "Weak H" if direction > 0 else "Weak L"
            else:
                tp = entry - min_rr * risk
        rr = (entry - tp) / risk
        if rr > max_rr:
            tp = entry - max_rr * risk
            rr = max_rr
            tp_label = f"{max_rr:g}R cap"
            real_liq = False

        # Live validity check in view space
        px_entry = f * (tick.bid if direction < 0 else tick.ask)
        px_exit = f * (tick.ask if direction < 0 else tick.bid)
        if px_exit >= sl or px_entry <= tp:
            return None
        if core["ob_state"] == "TAPPED":
            # Reject if OB was already tapped and price subsequently hit TP
            tap_bars = np.nonzero(v.h[m + 1:] >= core["ob_bot"])[0]
            if len(tap_bars) and float(v.l[m + 1 + int(tap_bars[0]):].min()) <= tp:
                return None

        t_m = float(v.t[m])
        skind, win = self.clock.classify(t_m)
        if skind is None and not s.get("trade_outside_killzones", True):
            return None
        exp = t_m + self.exec_sec + int(s["setup_expiry_bars"]) * self.exec_sec
        if exp <= now:
            return None

        # Check whether the OB origin swept resting liquidity
        ob_idx = core["ob_idx"]
        leg_hi_idx = core["leg_hi_idx"]
        t_lo = float(v.t[max(0, ob_idx - 3)])
        t_hi = float(v.t[min(len(v) - 1, leg_hi_idx + 2)])
        swept_lv = None
        for lv in levels:
            if lv.side == sweep_side and lv.taken > 0.0 and t_lo <= lv.taken <= t_hi:
                if swept_lv is None or (lv.major and not swept_lv.major):
                    swept_lv = lv

        # Check M5 Order Block POI overlap (multi-timeframe refinement)
        ob_bot, ob_top = core["ob_bot"], core["ob_top"]
        mtf_poi = any(ob_top >= mb and ob_bot <= mt for mb, mt in m5_obs)

        # Confluence scoring (calibrated 0-12 scale matching A+:8 / A:6 / B:4)
        score = 0
        conf = []
        if kind == "CHoCH":
            score += 1
            conf.append("CHoCH")
        else:
            conf.append("BOS")
        if core["has_imb"]:
            score += 1
            conf.append("OB+IMB")
        else:
            conf.append("OB")
        if mtf_poi:
            score += 1
            conf.append(f"{self.mid_tf} POI")
        if an.bias == direction:
            score += 2
            conf.append(f"{self.htf_tf} bias")
        elif an.bias == -direction:
            score -= 1
            conf.append(f"counter-{self.htf_tf}")
        if an.bias_m5 == direction:
            score += 1
            conf.append(f"{self.mid_tf} bias")
        if self.style_key == "swing" and an.bias_d1 == direction:
            score += 1
            conf.append("D1 align")
        if core["idm_swept"]:
            score += 2
            conf.append("IDM swept")
        elif core["idm_ahead"]:
            score += 1
            conf.append("IDM ahead")
        if (direction > 0 and an.zone == "DISC") or (direction < 0 and an.zone == "PREM"):
            score += 1
            conf.append("discount" if direction > 0 else "premium")
        if swept_lv is not None:
            if swept_lv.major:
                score += 1
            conf.append(f"{swept_lv.label} sweep")
        if core["maxb"] >= float(s["strong_displacement_atr"]) * atr1:
            score += 1
            conf.append("strong impulse")
        if core["ob_state"] == "FRESH":
            conf.append("fresh OB")
        if skind is not None and win is not None:
            score += 1
            conf.append(win.name)
        smt = self._smt(sym, direction, float(v.t[leg_hi_idx]), peers)
        if smt:
            score += 1
            conf.append(f"SMT/{smt}")
        if real_liq:
            score += 1
            conf.append(f"DOL {tp_label}")
        if rr >= 3:
            score += 1
        if core["tight"]:
            conf.append("tight SL")

        th = s["grade_thresholds"]
        grade = "A+" if score >= th["A+"] else "A" if score >= th["A"] else "B" if score >= th["B"] else "C"
        max_out = s.get("outside_kz_max_grade", "A+")
        if skind is None and grade_rank(grade) > grade_rank(max_out):
            grade = max_out

        model = f"SMC {kind}"
        o_entry, o_sl, o_tp = f * entry, f * sl, f * tp
        top, bot = sorted((f * ob_top, f * ob_bot), reverse=True)
        swept_label = swept_lv.label if swept_lv is not None else f"{kind} OB"
        swept_price = swept_lv.price if swept_lv is not None else (f * core["leg_hi"])
        return Setup(
            id=f"SMC|{self.style_key}|{sym}|{direction}|{int(v.t[ob_idx])}",
            symbol=sym, direction=direction, model=model,
            window=win.name if win else "SMC", entry=o_entry, sl=o_sl, tp=o_tp, rr=round(rr, 2),
            grade=grade, score=score, confluences=conf, swept_label=swept_label, swept_price=swept_price,
            fvg_top=top, fvg_bottom=bot, tp_label=tp_label, created=now, expires=exp,
        )

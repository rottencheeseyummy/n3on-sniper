from __future__ import annotations

import argparse
import os
import sys
import time
import traceback

from .config import load_config
from .engine import Engine
from .executor import LiveExecutor, PaperExecutor
from .feed import MT5Feed, SimFeed
from .journal import Journal
from .selector import select_method, select_style
from .strategy import METHODS, normalize_method
from .styles import STYLE_ORDER, STYLES, normalize_style

try:
    import msvcrt  # Windows non-blocking keyboard
except ImportError:  # pragma: no cover
    msvcrt = None


_ARROWS = {"H": "UP", "P": "DOWN", "K": "LEFT", "M": "RIGHT"}


def _key():
    if msvcrt is None:
        return None
    k = None
    while msvcrt.kbhit():
        ch = msvcrt.getwch()
        if ch in ("\x00", "\xe0"):
            code = msvcrt.getwch()
            k = _ARROWS.get(code)
            continue
        k = ch
    return k


def build(args):
    cfg = load_config(args.config)
    mode = args.mode or cfg["mode"]
    if mode not in ("live", "paper", "sim"):
        raise SystemExit(f"unknown mode {mode}")
    journal = Journal(cfg["logs_dir"])
    notes = []
    feed = None
    if mode in ("live", "paper"):
        from .preflight import wait_for_mt5

        decision, _ = wait_for_mt5(cfg, mode, bool(getattr(args, "headless", False)), _key)
        if decision == "quit":
            raise SystemExit("MT5 not connected - exit by user.")
        if decision == "sim":
            notes.append(("MT5 not connected - user chose SIM mode (synthetic market)", "bold #ff9f43"))
            mode = "sim"
    if mode in ("live", "paper"):
        f = MT5Feed(cfg)
        ok, msg = f.connect()
        if ok:
            feed = f
            notes.append((msg, "bold #00ff9c"))
            conn_line = msg.removeprefix("MT5 connected: ")
        else:
            raise SystemExit(f"MT5 connect failed after preflight: {msg}")
    else:
        conn_line = ""
    if feed is None:
        feed = SimFeed(cfg)
        conn_line = f"{len(feed.symbols)} pairs | clock x{feed.speed:g} starting {cfg['sim']['start_ny']} NY"
        notes.append((f"SIM feed: {len(feed.symbols)} pairs, clock x{feed.speed:g} starting "
                      f"{cfg['sim']['start_ny']} NY", "bold #00f0ff"))
    if mode == "live":
        acc = feed.account() or {}
        if acc.get("trade_mode") == 2 and not cfg.get("allow_real_account"):
            notes.append(("REAL account detected and allow_real_account=false -> running PAPER. "
                          "Set allow_real_account=true in config.json to trade it.", "bold white on #8b0000"))
            mode = "paper"
        elif not feed.status().get("trade_allowed"):
            notes.append(("MT5 'Algo Trading' button is OFF - orders get rejected until you switch it on",
                          "bold white on #8b0000"))

    # Step 1/2: After MT5 connection is complete, pick the trading method
    cli_method = getattr(args, "method", None)
    if cli_method:
        try:
            method = normalize_method(cli_method)
        except ValueError as e:
            feed.shutdown()
            raise SystemExit(str(e))
    else:
        method = select_method(cfg, mode, conn_line, bool(getattr(args, "headless", False)), _key)
        if method is None:
            feed.shutdown()
            raise SystemExit("Method selection cancelled - exit by user.")

    # Step 2/2: After picking method, pick the trading style (Scalping / Intraday / Swing)
    cli_style = getattr(args, "style", None)
    if cli_style:
        try:
            style = normalize_style(cli_style)
        except ValueError as e:
            feed.shutdown()
            raise SystemExit(str(e))
    else:
        style, chosen_method = select_style(cfg, mode, method, conn_line, bool(getattr(args, "headless", False)), _key)
        if style is None or chosen_method is None:
            feed.shutdown()
            raise SystemExit("Style selection cancelled - exit by user.")
        if chosen_method != method:
            notes.append((f"Switched method to {METHODS[chosen_method]['name']} (recommended for Swing)", "bold #00ff9c"))
            method = chosen_method

    ex = LiveExecutor(feed, cfg, journal) if mode == "live" else PaperExecutor(feed, cfg, journal)
    eng = Engine(cfg, feed, ex, journal, mode, method=method, style=style)
    ex.logf = eng.log
    meta = METHODS[method]
    smeta = STYLES[style]
    sec = eng.strat_cfg
    eng.log(
        f"N3ON SNIPER online | method {meta['name']} | style {smeta['name']} "
        f"({eng.exec_tf}/{eng.mid_tf}/{eng.htf_tf}) | mode {mode.upper()} | "
        f"entry {sec['entry_mode']} | min grade {sec['min_grade']} | magic {cfg['magic']}",
        f"bold {meta['accent']}",
    )
    if eng.excluded_syms:
        eng.log(
            f"{smeta['short']} style filter: excluded {', '.join(eng.excluded_syms)} "
            f"(scanning {len(eng.syms)}/{len(eng.all_syms)} pairs)",
            "bold #ffd23f",
        )
    if style == "swing" and method == "ict_sb":
        eng.log(
            "TIP: Smart Money Concept (SMC) is recommended for SWING (press M twice to switch live)",
            "bold #ffd23f",
        )
    for m, s in notes:
        eng.log(m, s)
    return eng.cfg, eng


def handle_key(eng, k, state):
    if k is None:
        return True
    if k in ("q", "Q"):
        return False
    if k in ("p", "P"):
        eng.toggle_pause()
    elif k in ("n", "N"):
        eng.toggle_news()
    elif k in ("m", "M"):
        nxt = "smc" if eng.method == "ict_sb" else "ict_sb"
        if time.time() - state.get("m", 0) < 2.0:
            state["m"] = 0
            eng.switch_method(nxt)
        else:
            state["m"] = time.time()
            eng.log(f"press M again within 2s to switch method -> {METHODS[nxt]['name']}", "bold #ffd23f")
    elif k in ("t", "T"):
        nxt = STYLE_ORDER[(STYLE_ORDER.index(eng.style) + 1) % len(STYLE_ORDER)]
        if time.time() - state.get("t", 0) < 2.0:
            state["t"] = 0
            eng.switch_style(nxt)
        else:
            state["t"] = time.time()
            excl = " (XAUUSD excluded)" if nxt == "swing" else ""
            eng.log(f"press T again within 2s to switch style -> {STYLES[nxt]['name']}{excl}", "bold #ffd23f")
    elif k in ("x", "X"):
        if time.time() - state.get("x", 0) < 2.0:
            state["x"] = 0
            eng.flatten()
        else:
            state["x"] = time.time()
            eng.log("press X again within 2s to FLATTEN all N3ON positions", "bold #ffd23f")
    return True


def run_ui(cfg, eng, seconds: float):
    from rich.console import Console
    from rich.live import Live

    from .ui import Dashboard

    console = Console()
    dash = Dashboard(eng)
    poll = cfg["poll_interval_ms"] / 1000.0
    ui_dt = 1.0 / max(1, cfg["ui_fps"])
    t_end = time.time() + seconds if seconds else None
    state = {}
    last_ui = 0.0
    with Live(console=console, screen=True, auto_refresh=False, redirect_stdout=False) as live:
        while True:
            t0 = time.time()
            try:
                eng.step()
            except Exception as e:
                eng.log(f"step error: {e!r}", "bold #ff4d6d")
                eng.journal.log(traceback.format_exc())
            if not handle_key(eng, _key(), state):
                break
            if time.time() - last_ui >= ui_dt:
                sz = console.size
                live.update(dash.render(sz.height, sz.width), refresh=True)
                last_ui = time.time()
            if t_end and time.time() > t_end:
                break
            rest = poll - (time.time() - t0)
            if rest > 0:
                time.sleep(rest)


def run_headless(cfg, eng, seconds: float):
    eng.echo = True
    for ts, msg, _ in list(eng.logs):
        print(f"[NY {ts}] {msg}", flush=True)
    poll = cfg["poll_interval_ms"] / 1000.0
    t_end = time.time() + seconds if seconds else None
    last = time.time()
    state = {}
    while True:
        t0 = time.time()
        try:
            eng.step()
        except Exception as e:
            print("step error:", repr(e), flush=True)
            traceback.print_exc()
        if not handle_key(eng, _key(), state):
            break
        if time.time() - last >= 5:
            last = time.time()
            acc = eng.account or {}
            armed = len(eng.active_setups())
            print(f"  .. status | moves {eng.ticks_total} ({eng.tps:.1f}/s) | loop {eng.loop_ms:.1f}ms | "
                  f"scan {eng.analysis_ms:.0f}ms/pair | armed {armed} | open {len(eng.positions)} | "
                  f"eq {acc.get('equity', 0):,.2f}", flush=True)
        if t_end and time.time() > t_end:
            break
        rest = poll - (time.time() - t0)
        if rest > 0:
            time.sleep(rest)


def main(argv=None):
    ap = argparse.ArgumentParser(
        prog="n3on",
        description="N3ON SNIPER - Dual-Method (ICT Silver Bullet & Smart Money Concept) auto-trader for MT5",
    )
    ap.add_argument("--config", default="config.json")
    ap.add_argument("--mode", choices=["live", "paper", "sim"], help="override config mode")
    ap.add_argument("--method", help="skip interactive method selector (ict_sb | smc)")
    ap.add_argument("--style", help="skip interactive style selector (scalping | intraday | swing)")
    ap.add_argument("--headless", action="store_true", help="plain log output instead of the dashboard")
    ap.add_argument("--seconds", type=float, default=0.0, help="auto-stop after N seconds (0 = run forever)")
    ap.add_argument("--selftest", action="store_true", help="run offline strategy/risk/session tests")
    args = ap.parse_args(argv)
    if args.selftest:
        from .selftest import main as st_main
        return st_main()
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass
    os.system("")  # enable VT escape processing on older Windows consoles
    cfg, eng = build(args)
    try:
        if args.headless:
            run_headless(cfg, eng, args.seconds)
        else:
            run_ui(cfg, eng, args.seconds)
    except KeyboardInterrupt:
        pass
    finally:
        eng.shutdown()
        print("N3ON SNIPER stopped. Open positions keep their broker-side SL/TP.")
    return 0

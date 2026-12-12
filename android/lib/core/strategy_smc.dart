import 'dart:math' as math;
import '../models/config_models.dart';
import '../models/trading_models.dart';
import 'ict.dart';
import 'sessions.dart';
import 'strategy_base.dart';

/// Smart Money Concept (SMC) Strategy Engine.
/// Sequence: HTF Bias -> BOS / CHoCH -> Unmitigated Order Block POI + Imbalance (FVG)
/// + Inducement (IDM) -> DOL target -> Confluence Grading.
/// Mirrors n3on_sniper/smc.py.

class SmcStrategy extends BaseStrategy {
  SmcStrategy(Map<String, dynamic> cfg, SessionClock clock)
      : super(cfg, clock, 'smc');

  @override
  StrategyOutput analyze({
    required String sym,
    required Spec spec,
    required Bars execBars,
    required Bars midBars,
    required Bars htfBars,
    Bars? d1Bars,
    Bars? w1Bars,
    required double spread,
    required double nowUtc,
    Map<String, Bars>? peerExecBars,
  }) {
    final an = Analysis();
    an.updated = nowUtc;
    an.barsCount = execBars.length;
    if (execBars.length < 35 || htfBars.length < 12) {
      an.stage = 'WARMUP';
      return StrategyOutput(an, const []);
    }

    final atrVal = calcAtr(execBars, n: 14);
    an.atr = atrVal;
    if (atrVal <= 0) {
      an.stage = 'WARMUP';
      return StrategyOutput(an, const []);
    }

    an.bias = structureBias(htfBars, k: 2);
    an.biasM5 = structureBias(midBars, k: 2);
    if (d1Bars != null && d1Bars.length >= 12) {
      an.biasD1 = structureBias(d1Bars, k: 2);
    }
    if (w1Bars != null && w1Bars.length >= 12) {
      an.biasW1 = structureBias(w1Bars, k: 2);
    }

    final curPrice = execBars.c.last;
    populateDealingRange(an, htfBars, curPrice);

    final nyMid = clock.nyMidnightUtc(nowUtc);
    for (int i = 0; i < htfBars.length; i++) {
      if (htfBars.t[i] >= nyMid) {
        an.dayRef = htfBars.o[i];
        break;
      }
    }
    if (an.dayRef == 0.0 && htfBars.isNotEmpty) {
      an.dayRef = htfBars.o.first;
    }

    an.levels = buildLiquidityMap(
      execBars: execBars,
      midBars: midBars,
      htfBars: htfBars,
      d1Bars: d1Bars,
      w1Bars: w1Bars,
      atrVal: atrVal,
      nowUtc: nowUtc,
    );

    // Map Mid-TF unmitigated Order Blocks (POIs)
    an.obs = _findMidOrderBlocks(midBars);

    final minFvg = ((stratCfg['min_fvg_atr'] as num?)?.toDouble() ?? 0.1) * atrVal;
    an.fvgs = [
      ...findFvgs(execBars, execBars.length - 30, execBars.length - 1, 1, minFvg),
      ...findFvgs(execBars, execBars.length - 30, execBars.length - 1, -1, minFvg),
    ].where((g) {
      final st = getFvgState(execBars, g);
      return st == 'FRESH' || st == 'TAPPED';
    }).toList();

    final setups = <Setup>[];
    String bestStage = 'SCANNING';
    int bestScore = 0;
    String bestGrade = '';

    for (final dir in [1, -1]) {
      final res = _detectDirection(
        sym: sym,
        spec: spec,
        direction: dir,
        execBars: execBars,
        an: an,
        spread: spread,
        nowUtc: nowUtc,
        peers: peerExecBars,
      );
      if (res.$2 != 'SCANNING') {
        bestStage = res.$2;
      }
      if (res.$1 != null) {
        setups.add(res.$1!);
        if (res.$1!.score > bestScore) {
          bestScore = res.$1!.score;
          bestGrade = res.$1!.grade;
        }
      }
    }

    an.stage = bestStage;
    an.bestScore = bestScore;
    an.bestGrade = bestGrade;
    return StrategyOutput(an, setups);
  }

  List<OrderBlock> _findMidOrderBlocks(Bars midBars) {
    final out = <OrderBlock>[];
    if (midBars.length < 20) return out;
    final atrM = calcAtr(midBars, n: 14);
    if (atrM <= 0) return out;
    final start = math.max(2, midBars.length - 60);
    for (int i = midBars.length - 3; i >= start; i--) {
      final bodyNext = (midBars.c[i + 1] - midBars.o[i + 1]).abs();
      if (bodyNext < 1.3 * atrM) continue;
      final isBullImpulse = midBars.c[i + 1] > midBars.o[i + 1];
      if (isBullImpulse && midBars.c[i] < midBars.o[i]) {
        // Demand OB: check not mitigated
        bool invalid = false;
        for (int j = i + 2; j < midBars.length; j++) {
          if (midBars.c[j] < midBars.l[i]) {
            invalid = true;
            break;
          }
        }
        if (!invalid) {
          out.add(OrderBlock(
            top: midBars.h[i],
            bottom: midBars.l[i],
            direction: 1,
            label: 'MID OB+',
          ));
        }
      } else if (!isBullImpulse && midBars.c[i] > midBars.o[i]) {
        bool invalid = false;
        for (int j = i + 2; j < midBars.length; j++) {
          if (midBars.c[j] > midBars.h[i]) {
            invalid = true;
            break;
          }
        }
        if (!invalid) {
          out.add(OrderBlock(
            top: midBars.h[i],
            bottom: midBars.l[i],
            direction: -1,
            label: 'MID OB-',
          ));
        }
      }
      if (out.length >= 6) break;
    }
    return out;
  }

  (Setup?, String) _detectDirection({
    required String sym,
    required Spec spec,
    required int direction,
    required Bars execBars,
    required Analysis an,
    required double spread,
    required double nowUtc,
    required Map<String, Bars>? peers,
  }) {
    final s = stratCfg;
    final swingK = (s['swing_strength'] as num?)?.toInt() ?? 2;
    final bosLookback = (s['bos_lookback_bars'] as num?)?.toInt() ?? 50;
    final obLookback = (s['ob_lookback_bars'] as num?)?.toInt() ?? 8;
    final maxObAtr = (s['max_ob_atr'] as num?)?.toDouble() ?? 3.5;
    final dispAtr = (s['displacement_atr'] as num?)?.toDouble() ?? 0.9;
    final strongDispAtr = (s['strong_displacement_atr'] as num?)?.toDouble() ?? 1.8;
    final minFvgAtr = (s['min_fvg_atr'] as num?)?.toDouble() ?? 0.1;
    final requireImb = (s['require_imbalance'] as bool?) ?? false;
    final slBufAtr = (s['sl_buffer_atr'] as num?)?.toDouble() ?? 0.15;
    final maxSlAtr = (s['max_sl_atr'] as num?)?.toDouble() ?? 6.0;
    final expiryBars = (s['setup_expiry_bars'] as num?)?.toInt() ?? 45;
    final minGrade = (s['min_grade'] ?? 'C').toString();
    final obEntry = (s['ob_entry'] ?? 'proximal').toString();

    final n = execBars.length;
    final piv = findPivots(execBars.h, execBars.l, swingK);
    if (piv.highs.length < 2 || piv.lows.length < 2) {
      return (null, 'SCANNING');
    }

    // Step 1: Detect latest BOS or CHoCH via candle body close
    int breakIdx = -1;
    int originIdx = -1;
    bool isChoch = false;
    double brokenLevel = 0.0;

    final minScan = math.max(swingK + 2, n - bosLookback);
    if (direction > 0) {
      // Looking for bullish break above a confirmed swing high
      for (final shIdx in piv.highs.reversed) {
        if (shIdx < minScan || shIdx >= n - 2) continue;
        final shPrice = execBars.h[shIdx];
        for (int i = shIdx + 1; i < n; i++) {
          if (execBars.c[i] > shPrice) {
            final body = (execBars.c[i] - execBars.o[i]).abs();
            if (body >= dispAtr * an.atr) {
              breakIdx = i;
              brokenLevel = shPrice;
              // Determine if CHoCH (prior structure was bearish) or BOS (continuation)
              final prevHighs = piv.highs.where((p) => p < shIdx).toList();
              isChoch = prevHighs.isNotEmpty && execBars.h[prevHighs.last] > shPrice;
              // Find swing low origin between shIdx and breakIdx
              int lowOrigin = shIdx;
              double minL = execBars.l[shIdx];
              for (int j = shIdx; j < breakIdx; j++) {
                if (execBars.l[j] < minL) {
                  minL = execBars.l[j];
                  lowOrigin = j;
                }
              }
              originIdx = lowOrigin;
              break;
            }
          }
        }
        if (breakIdx >= 0) break;
      }
    } else {
      // Bearish break below a confirmed swing low
      for (final slIdx in piv.lows.reversed) {
        if (slIdx < minScan || slIdx >= n - 2) continue;
        final slPrice = execBars.l[slIdx];
        for (int i = slIdx + 1; i < n; i++) {
          if (execBars.c[i] < slPrice) {
            final body = (execBars.c[i] - execBars.o[i]).abs();
            if (body >= dispAtr * an.atr) {
              breakIdx = i;
              brokenLevel = slPrice;
              final prevLows = piv.lows.where((p) => p < slIdx).toList();
              isChoch = prevLows.isNotEmpty && execBars.l[prevLows.last] < slPrice;
              int highOrigin = slIdx;
              double maxH = execBars.h[slIdx];
              for (int j = slIdx; j < breakIdx; j++) {
                if (execBars.h[j] > maxH) {
                  maxH = execBars.h[j];
                  highOrigin = j;
                }
              }
              originIdx = highOrigin;
              break;
            }
          }
        }
        if (breakIdx >= 0) break;
      }
    }

    if (breakIdx < 0 || originIdx < 0) return (null, 'SCANNING');

    // Swing strict HTF guard
    if (style == 'swing' &&
        !isChoch &&
        s['allow_counter_htf_bos'] == false &&
        an.bias != 0 &&
        an.bias != direction) {
      return (null, 'BOS_WEAK');
    }

    // Step 2: Locate last opposing candle (Order Block) near originIdx
    int obIdx = -1;
    final obStart = math.max(0, originIdx - obLookback);
    for (int i = originIdx; i >= obStart; i--) {
      final isOpposing = direction > 0
          ? (execBars.c[i] < execBars.o[i])
          : (execBars.c[i] > execBars.o[i]);
      if (isOpposing) {
        obIdx = i;
        break;
      }
    }
    if (obIdx < 0) obIdx = originIdx;

    double obTop = execBars.h[obIdx];
    double obBot = execBars.l[obIdx];
    if (obTop - obBot > maxObAtr * an.atr) {
      // Refine to candle body
      obTop = math.max(execBars.o[obIdx], execBars.c[obIdx]);
      obBot = math.min(execBars.o[obIdx], execBars.c[obIdx]);
    }
    if (obTop <= obBot) return (null, isChoch ? 'CHOCH' : 'BOS');

    // Verify OB is not invalidated after breakIdx
    for (int i = breakIdx + 1; i < n; i++) {
      if (direction > 0 && execBars.c[i] < obBot) {
        return (null, 'SCANNING');
      }
      if (direction < 0 && execBars.c[i] > obTop) {
        return (null, 'SCANNING');
      }
    }

    // Step 3: Imbalance (FVG) & Inducement (IDM)
    final legFvgs = findFvgs(
      execBars,
      obIdx + 1,
      math.min(n - 1, breakIdx + 2),
      direction,
      minFvgAtr * an.atr,
    );
    final hasImb = legFvgs.isNotEmpty;
    if (requireImb && !hasImb) {
      return (null, 'OB_WAIT');
    }

    // Inducement: internal swing resting ahead of OB
    bool hasIdm = false;
    if (direction > 0) {
      hasIdm = piv.lows.any((p) => p > obIdx && p < breakIdx && execBars.l[p] > obTop);
    } else {
      hasIdm = piv.highs.any((p) => p > obIdx && p < breakIdx && execBars.h[p] < obBot);
    }

    // Mid-TF OB overlap
    final overlapsMidOb = an.obs.any((o) =>
        o.direction == direction &&
        obBot <= o.top &&
        obTop >= o.bottom);

    // Entry & SL
    final rawEntry = obEntry == 'mid'
        ? (obTop + obBot) / 2.0
        : (direction > 0 ? obTop : obBot);
    final entry = roundPrice(rawEntry, spec);

    final buf = slBufAtr * an.atr + spread;
    double rawSl = direction > 0 ? (obBot - buf) : (obTop + buf);
    if ((entry - rawSl).abs() > maxSlAtr * an.atr) {
      rawSl = entry - direction * maxSlAtr * an.atr;
    }
    final minSl = minSlDistance(sym, spec);
    if ((entry - rawSl).abs() < minSl) {
      rawSl = entry - direction * minSl;
    }
    final sl = roundPrice(rawSl, spec);
    final riskDist = (entry - sl).abs();
    if (riskDist <= 0) return (null, isChoch ? 'CHOCH' : 'BOS');

    final (tp, tpLabel, realDol) = pickTarget(
      direction: direction,
      entry: entry,
      sl: sl,
      levels: an.levels,
      spec: spec,
    );
    final rr = (tp - entry).abs() / riskDist;
    final minRr = (riskCfg['min_rr'] as num?)?.toDouble() ?? 2.0;
    if (rr < minRr - 0.05) {
      return (null, isChoch ? 'CHOCH_WEAK' : 'BOS_WEAK');
    }

    // Confluence scoring
    int score = 0;
    final confs = <String>[];
    if (isChoch) {
      score += 1;
      confs.add('CHoCH');
    } else {
      confs.add('BOS');
    }
    if (hasImb) {
      score += 1;
      confs.add('OB+IMB');
    }
    if (overlapsMidOb) {
      score += 1;
      confs.add('HTF POI');
    }
    if (an.bias == direction) {
      score += 2;
      confs.add('HTF ALIGN');
    } else if (an.bias == -direction) {
      score -= 1;
    }
    if (an.biasM5 == direction) {
      score += 1;
      confs.add('MID ALIGN');
    }
    if (hasIdm) {
      score += 1;
      confs.add('IDM');
    }
    if ((direction > 0 && an.zone == 'DISC') ||
        (direction < 0 && an.zone == 'PREM')) {
      score += 1;
      confs.add(an.zone);
    }
    final breakBody = (execBars.c[breakIdx] - execBars.o[breakIdx]).abs();
    if (breakBody >= strongDispAtr * an.atr) {
      score += 1;
      confs.add('IMPULSE');
    }

    final breakTime = execBars.t[breakIdx].toDouble();
    final sess = clock.classify(breakTime);
    if (sess.kind != null) {
      score += 1;
      confs.add(sess.window!.name);
    }
    if (hasSmtDivergence(
      sym: sym,
      direction: direction,
      execBars: execBars,
      peers: peers,
    )) {
      score += 1;
      confs.add('SMT');
    }
    if (realDol) {
      score += 1;
      confs.add('DOL $tpLabel');
    }
    if (rr >= 3.0) {
      score += 1;
      confs.add('RR ${rr.toStringAsFixed(1)}');
    }

    final grade = gradeFor(score);
    if (gradeRank(grade) < gradeRank(minGrade)) {
      return (null, isChoch ? 'CHOCH_WEAK' : 'BOS_WEAK');
    }

    final execSec = tfSeconds[stylesMap[style]!.execTf] ?? 60;
    final expires = breakTime + expiryBars * execSec;
    if (nowUtc > expires) return (null, 'SCANNING');

    final model = isChoch ? 'SMC CHoCH' : 'SMC BOS';
    final id = 'SMC-$sym-${direction > 0 ? "L" : "S"}-${execBars.t[breakIdx]}';
    final su = Setup(
      id: id,
      symbol: sym,
      direction: direction,
      model: model,
      window: sess.window?.name ?? 'SMC',
      entry: entry,
      sl: sl,
      tp: tp,
      rr: rr,
      grade: grade,
      score: math.max(0, score),
      confluences: confs,
      sweptLabel: isChoch ? 'CHoCH' : 'BOS',
      sweptPrice: brokenLevel,
      fvgTop: obTop,
      fvgBottom: obBot,
      tpLabel: tpLabel,
      created: breakTime,
      expires: expires,
      htfPoi: overlapsMidOb ? 'MID OB' : '',
    );
    return (su, isChoch ? 'CHOCH' : 'BOS');
  }
}

import 'dart:math' as math;
import '../models/config_models.dart';
import '../models/trading_models.dart';
import 'ict.dart';
import 'sessions.dart';
import 'strategy_base.dart';

/// ICT Silver Bullet / Sniper Entry Strategy Engine.
/// Sequence: Liquidity Raid -> Reclaim -> MSS + Displacement -> Unmitigated FVG -> Confluence Grade.
/// Mirrors n3on_sniper/strategy.py.

class IctSilverBulletStrategy extends BaseStrategy {
  IctSilverBulletStrategy(Map<String, dynamic> cfg, SessionClock clock)
      : super(cfg, clock, 'ict_sb');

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

    // Day reference open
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

    final minFvg = ((stratCfg['min_fvg_atr'] as num?)?.toDouble() ?? 0.1) * atrVal;
    final allFvgs = <Fvg>[
      ...findFvgs(execBars, execBars.length - 30, execBars.length - 1, 1, minFvg),
      ...findFvgs(execBars, execBars.length - 30, execBars.length - 1, -1, minFvg),
    ].where((g) {
      final st = getFvgState(execBars, g);
      return st == 'FRESH' || st == 'TAPPED';
    }).toList();
    an.fvgs = allFvgs;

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

  (Setup?, String) _detectDirection({
    required String sym,
    required Spec spec,
    required int direction, // +1 bullish (raids SSL), -1 bearish (raids BSL)
    required Bars execBars,
    required Analysis an,
    required double spread,
    required double nowUtc,
    required Map<String, Bars>? peers,
  }) {
    final s = stratCfg;
    final lookback = (s['sweep_lookback_bars'] as num?)?.toInt() ?? 45;
    final reclaimBars = (s['reclaim_bars'] as num?)?.toInt() ?? 4;
    final mssMaxBars = (s['mss_max_bars'] as num?)?.toInt() ?? 20;
    final dispAtr = (s['displacement_atr'] as num?)?.toDouble() ?? 1.0;
    final strongDispAtr = (s['strong_displacement_atr'] as num?)?.toDouble() ?? 2.0;
    final slBufAtr = (s['sl_buffer_atr'] as num?)?.toDouble() ?? 0.15;
    final maxSlAtr = (s['max_sl_atr'] as num?)?.toDouble() ?? 6.0;
    final minFvgAtr = (s['min_fvg_atr'] as num?)?.toDouble() ?? 0.1;
    final expiryBars = (s['setup_expiry_bars'] as num?)?.toInt() ?? 30;
    final minGrade = (s['min_grade'] ?? 'C').toString();
    final tradeOutsideKz = (s['trade_outside_kz'] as bool?) ?? true;
    final outsideKzMaxGrade = (s['outside_kz_max_grade'] ?? 'C').toString();
    final fvgEntry = (s['fvg_entry'] ?? 'proximal').toString();

    final n = execBars.length;
    final scanStart = math.max(5, n - lookback);
    final raidSide = direction > 0 ? 'SSL' : 'BSL';

    // Step 1 & 2: Find most recent raid + reclaim of a liquidity level
    Level? sweptLv;
    int raidIdx = -1;
    double raidExtreme = 0.0;

    for (final lv in an.levels) {
      if (lv.side != raidSide) continue;
      if (style == 'swing' && !lv.major && (s['allow_minor_raid'] == false)) {
        continue;
      }
      for (int i = n - 2; i >= scanStart; i--) {
        if (execBars.t[i] <= lv.formed) continue;
        final raided = direction > 0
            ? (execBars.l[i] < lv.price)
            : (execBars.h[i] > lv.price);
        if (!raided) continue;

        // Check reclaim within reclaimBars
        int reclaimEnd = math.min(n - 1, i + reclaimBars);
        bool reclaimed = false;
        double extreme = direction > 0 ? execBars.l[i] : execBars.h[i];
        for (int j = i; j <= reclaimEnd; j++) {
          if (direction > 0) {
            if (execBars.l[j] < extreme) extreme = execBars.l[j];
            if (execBars.c[j] > lv.price) {
              reclaimed = true;
              break;
            }
          } else {
            if (execBars.h[j] > extreme) extreme = execBars.h[j];
            if (execBars.c[j] < lv.price) {
              reclaimed = true;
              break;
            }
          }
        }
        if (reclaimed && i > raidIdx) {
          sweptLv = lv;
          raidIdx = i;
          raidExtreme = extreme;
        }
        break;
      }
    }

    if (sweptLv == null || raidIdx < 0) {
      return (null, 'SCANNING');
    }

    // Step 3: Market Structure Shift (MSS) with displacement after raidIdx
    final piv = findPivots(execBars.h, execBars.l, 2);
    double? mssRef;
    if (direction > 0) {
      for (final p in piv.highs.reversed) {
        if (p <= raidIdx && p >= math.max(0, raidIdx - 35)) {
          mssRef = execBars.h[p];
          break;
        }
      }
    } else {
      for (final p in piv.lows.reversed) {
        if (p <= raidIdx && p >= math.max(0, raidIdx - 35)) {
          mssRef = execBars.l[p];
          break;
        }
      }
    }
    if (mssRef == null) return (null, 'SWEPT');

    int mssIdx = -1;
    double maxDispBody = 0.0;
    final mssEnd = math.min(n - 1, raidIdx + mssMaxBars);
    for (int i = raidIdx + 1; i <= mssEnd; i++) {
      final broke =
          direction > 0 ? (execBars.c[i] > mssRef) : (execBars.c[i] < mssRef);
      if (!broke) continue;
      final body = (execBars.c[i] - execBars.o[i]).abs();
      if (body >= dispAtr * an.atr) {
        mssIdx = i;
        maxDispBody = body;
        break;
      }
    }
    if (mssIdx < 0) return (null, 'SWEPT');

    // Step 4: Find largest unmitigated FVG from displacement leg
    final legFvgs = findFvgs(
      execBars,
      math.max(raidIdx + 1, mssIdx - 3),
      math.min(n - 1, mssIdx + 3),
      direction,
      minFvgAtr * an.atr,
    ).where((g) {
      final st = getFvgState(execBars, g);
      return st == 'FRESH' || st == 'TAPPED';
    }).toList();

    if (legFvgs.isEmpty) return (null, 'MSS');
    legFvgs.sort((a, b) => b.size.compareTo(a.size));
    final bestFvg = legFvgs.first;

    // Entry price
    final rawEntry = fvgEntry == 'ce'
        ? bestFvg.mid
        : (direction > 0 ? bestFvg.top : bestFvg.bottom);
    final entry = roundPrice(rawEntry, spec);

    // Stop loss
    final buf = slBufAtr * an.atr + spread;
    double rawSl = direction > 0 ? (raidExtreme - buf) : (raidExtreme + buf);
    if ((entry - rawSl).abs() > maxSlAtr * an.atr) {
      rawSl = direction > 0 ? (bestFvg.bottom - buf) : (bestFvg.top + buf);
    }
    final minSl = minSlDistance(sym, spec);
    if ((entry - rawSl).abs() < minSl) {
      rawSl = entry - direction * minSl;
    }
    final sl = roundPrice(rawSl, spec);
    final riskDist = (entry - sl).abs();
    if (riskDist <= 0) return (null, 'MSS');

    // Step 5: TP / Draw on Liquidity
    final (tp, tpLabel, realDol) = pickTarget(
      direction: direction,
      entry: entry,
      sl: sl,
      levels: an.levels,
      spec: spec,
    );
    final rr = (tp - entry).abs() / riskDist;
    final minRr = (riskCfg['min_rr'] as num?)?.toDouble() ?? 2.0;
    if (rr < minRr - 0.05) return (null, 'MSS_WEAK');

    // Step 6: Session classification & Confluence scoring
    final mssTime = execBars.t[mssIdx].toDouble();
    final sess = clock.classify(mssTime);
    if (sess.kind == null && !tradeOutsideKz) {
      return (null, 'MSS_WEAK');
    }

    int score = 0;
    final confs = <String>[];
    String model;
    String windowName;

    if (sess.kind == 'SB') {
      score += 3;
      confs.add(sess.window!.name);
      model = style == 'swing' ? 'ICT SWING' : 'SILVER BULLET';
      windowName = sess.window!.name;
    } else if (sess.kind == 'KZ') {
      score += 1;
      confs.add(sess.window!.name);
      model = style == 'swing' ? 'ICT SWING' : 'ICT SNIPER';
      windowName = sess.window!.name;
    } else {
      model = style == 'swing' ? 'ICT SWING' : 'SNIPER OFF-KZ';
      windowName = 'OFF-KZ';
    }

    if (sweptLv.major) {
      score += 1;
      confs.add('RAID ${sweptLv.label}');
    }
    if (maxDispBody >= strongDispAtr * an.atr) {
      score += 1;
      confs.add('STRONG DISP');
    }
    if (an.bias == direction) {
      score += 2;
      confs.add('HTF ALIGN');
    } else if (an.bias == -direction) {
      score -= 1;
    }
    if ((direction > 0 && an.zone == 'DISC') ||
        (direction < 0 && an.zone == 'PREM')) {
      score += 1;
      confs.add(an.zone);
    }

    // OTE overlap check (62%-79% retracement of raid -> mss impulse)
    final legHigh = direction > 0 ? execBars.h[mssIdx] : raidExtreme;
    final legLow = direction > 0 ? raidExtreme : execBars.l[mssIdx];
    final legSpan = legHigh - legLow;
    if (legSpan > 0) {
      final ret = direction > 0
          ? (legHigh - entry) / legSpan
          : (entry - legLow) / legSpan;
      if (ret >= 0.60 && ret <= 0.82) {
        score += 1;
        confs.add('OTE');
      }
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

    var grade = gradeFor(score);
    if (sess.kind == null &&
        gradeRank(grade) > gradeRank(outsideKzMaxGrade)) {
      grade = outsideKzMaxGrade;
    }
    if (gradeRank(grade) < gradeRank(minGrade)) {
      return (null, 'MSS_WEAK');
    }

    final execSec = tfSeconds[stylesMap[style]!.execTf] ?? 60;
    final expires = mssTime + expiryBars * execSec;
    if (nowUtc > expires) {
      return (null, 'SCANNING');
    }

    final id = 'ICT-$sym-${direction > 0 ? "L" : "S"}-${execBars.t[mssIdx]}';
    final su = Setup(
      id: id,
      symbol: sym,
      direction: direction,
      model: model,
      window: windowName,
      entry: entry,
      sl: sl,
      tp: tp,
      rr: rr,
      grade: grade,
      score: math.max(0, score),
      confluences: confs,
      sweptLabel: sweptLv.label,
      sweptPrice: sweptLv.price,
      fvgTop: bestFvg.top,
      fvgBottom: bestFvg.bottom,
      tpLabel: tpLabel,
      created: mssTime,
      expires: expires,
    );
    return (su, 'MSS');
  }
}

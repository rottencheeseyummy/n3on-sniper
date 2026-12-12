import 'dart:math' as math;
import '../models/config_models.dart';
import '../models/trading_models.dart';
import 'ict.dart';
import 'sessions.dart';

/// Shared Liquidity Map, Dealing Range, DOL target selection, SMT divergence,
/// and grading utilities used by both ICT Silver Bullet & SMC strategies.

class StrategyOutput {
  final Analysis analysis;
  final List<Setup> setups;
  const StrategyOutput(this.analysis, this.setups);
}

abstract class BaseStrategy {
  final Map<String, dynamic> cfg;
  final SessionClock clock;
  final String methodKey;

  BaseStrategy(this.cfg, this.clock, this.methodKey);

  Map<String, dynamic> get stratCfg {
    final sec = methodsMap[methodKey]!.configSection;
    return cfg[sec] as Map<String, dynamic>? ?? {};
  }

  Map<String, dynamic> get riskCfg =>
      cfg['risk'] as Map<String, dynamic>? ?? {};

  String get style => (cfg['style'] ?? 'scalping').toString();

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
  });

  double minSlDistance(String sym, Spec spec) {
    final m = stratCfg['min_sl_pips'] as Map<String, dynamic>? ?? {};
    final pips = (m[sym] as num?)?.toDouble() ??
        (m['default'] as num?)?.toDouble() ??
        3.0;
    return pips * spec.pip;
  }

  String gradeFor(int score) {
    final gt = stratCfg['grade_thresholds'] as Map<String, dynamic>? ??
        {'A+': 8, 'A': 6, 'B': 4};
    if (score >= ((gt['A+'] as num?)?.toInt() ?? 8)) return 'A+';
    if (score >= ((gt['A'] as num?)?.toInt() ?? 6)) return 'A';
    if (score >= ((gt['B'] as num?)?.toInt() ?? 4)) return 'B';
    return 'C';
  }

  /// Build liquidity map across D1/W1/HTF/Mid/Exec + NY sessions + EQH/EQL.
  List<Level> buildLiquidityMap({
    required Bars execBars,
    required Bars midBars,
    required Bars htfBars,
    Bars? d1Bars,
    Bars? w1Bars,
    required double atrVal,
    required double nowUtc,
  }) {
    final levels = <Level>[];

    // 1. Session ranges (ASIA, LONDON, NY AM) on mid/exec bars
    final ranges = clock.sessionRanges(nowUtc);
    for (final entry in ranges.entries) {
      final name = entry.key;
      final tStart = entry.value.$1;
      final tEnd = entry.value.$2;
      if (nowUtc < tEnd) continue;
      double hi = double.negativeInfinity;
      double lo = double.infinity;
      bool found = false;
      for (int i = 0; i < midBars.length; i++) {
        final bt = midBars.t[i].toDouble();
        if (bt >= tStart && bt < tEnd) {
          if (midBars.h[i] > hi) hi = midBars.h[i];
          if (midBars.l[i] < lo) lo = midBars.l[i];
          found = true;
        }
      }
      if (found) {
        levels.add(Level(
          price: hi,
          side: 'BSL',
          label: '$name H',
          major: true,
          formed: tEnd,
          tier: 1,
        ));
        levels.add(Level(
          price: lo,
          side: 'SSL',
          label: '$name L',
          major: true,
          formed: tEnd,
          tier: 1,
        ));
      }
    }

    // 2. Previous Day High / Low (PDH / PDL) & Previous Week High / Low (PWH / PWL)
    if (d1Bars != null && d1Bars.length >= 2) {
      final idx = d1Bars.length - 2;
      levels.add(Level(
        price: d1Bars.h[idx],
        side: 'BSL',
        label: 'PDH',
        major: true,
        formed: d1Bars.t[idx].toDouble() + 86400,
        tier: 2,
      ));
      levels.add(Level(
        price: d1Bars.l[idx],
        side: 'SSL',
        label: 'PDL',
        major: true,
        formed: d1Bars.t[idx].toDouble() + 86400,
        tier: 2,
      ));
    }
    if (w1Bars != null && w1Bars.length >= 2) {
      final idx = w1Bars.length - 2;
      levels.add(Level(
        price: w1Bars.h[idx],
        side: 'BSL',
        label: 'PWH',
        major: true,
        formed: w1Bars.t[idx].toDouble() + 604800,
        tier: 3,
      ));
      levels.add(Level(
        price: w1Bars.l[idx],
        side: 'SSL',
        label: 'PWL',
        major: true,
        formed: w1Bars.t[idx].toDouble() + 604800,
        tier: 3,
      ));
    }

    // 3. HTF Swings
    final htfPiv = findPivots(htfBars.h, htfBars.l, 2);
    for (final idx in htfPiv.highs.reversed.take(4)) {
      levels.add(Level(
        price: htfBars.h[idx],
        side: 'BSL',
        label: style == 'swing' ? 'H4 SH' : 'H1 SH',
        major: true,
        formed: htfBars.t[idx].toDouble(),
        tier: style == 'swing' ? 2 : 1,
      ));
    }
    for (final idx in htfPiv.lows.reversed.take(4)) {
      levels.add(Level(
        price: htfBars.l[idx],
        side: 'SSL',
        label: style == 'swing' ? 'H4 SL' : 'H1 SL',
        major: true,
        formed: htfBars.t[idx].toDouble(),
        tier: style == 'swing' ? 2 : 1,
      ));
    }

    // 4. Mid TF Swings + EQH/EQL
    final midPiv = findPivots(midBars.h, midBars.l, 2);
    final midHighPrices = <double>[];
    for (final idx in midPiv.highs.reversed.take(6)) {
      final px = midBars.h[idx];
      final isEq = midHighPrices.any((p) => (p - px).abs() <= atrVal * 0.35);
      midHighPrices.add(px);
      levels.add(Level(
        price: px,
        side: 'BSL',
        label: isEq ? 'EQH' : 'MID SH',
        major: isEq,
        formed: midBars.t[idx].toDouble(),
        tier: isEq ? 1 : 0,
      ));
    }
    final midLowPrices = <double>[];
    for (final idx in midPiv.lows.reversed.take(6)) {
      final px = midBars.l[idx];
      final isEq = midLowPrices.any((p) => (p - px).abs() <= atrVal * 0.35);
      midLowPrices.add(px);
      levels.add(Level(
        price: px,
        side: 'SSL',
        label: isEq ? 'EQL' : 'MID SL',
        major: isEq,
        formed: midBars.t[idx].toDouble(),
        tier: isEq ? 1 : 0,
      ));
    }

    // 5. Recent Exec TF Swings
    final execPiv = findPivots(execBars.h, execBars.l, 2);
    for (final idx in execPiv.highs.reversed.take(4)) {
      levels.add(Level(
        price: execBars.h[idx],
        side: 'BSL',
        label: 'EX SH',
        major: false,
        formed: execBars.t[idx].toDouble(),
        tier: 0,
      ));
    }
    for (final idx in execPiv.lows.reversed.take(4)) {
      levels.add(Level(
        price: execBars.l[idx],
        side: 'SSL',
        label: 'EX SL',
        major: false,
        formed: execBars.t[idx].toDouble(),
        tier: 0,
      ));
    }

    // Mark levels already breached on execBars
    for (final lv in levels) {
      for (int i = 0; i < execBars.length; i++) {
        final bt = execBars.t[i].toDouble();
        if (bt <= lv.formed) continue;
        if (lv.side == 'BSL' && execBars.h[i] > lv.price) {
          lv.taken = bt;
          break;
        }
        if (lv.side == 'SSL' && execBars.l[i] < lv.price) {
          lv.taken = bt;
          break;
        }
      }
    }

    return levels;
  }

  /// Compute HTF dealing range & Premium/Discount zone.
  void populateDealingRange(Analysis an, Bars htfBars, double curPrice) {
    final drBars = (stratCfg['dealing_range_h1_bars'] as num?)?.toInt() ?? 48;
    final sub = htfBars.tail(drBars);
    if (sub.isEmpty) return;
    double hi = sub.h.first;
    double lo = sub.l.first;
    for (int i = 1; i < sub.length; i++) {
      if (sub.h[i] > hi) hi = sub.h[i];
      if (sub.l[i] < lo) lo = sub.l[i];
    }
    an.drHi = hi;
    an.drLo = lo;
    final span = hi - lo;
    if (span > 0) {
      an.zonePct = ((curPrice - lo) / span).clamp(0.0, 1.0);
      if (an.zonePct >= 0.55) {
        an.zone = 'PREM';
      } else if (an.zonePct <= 0.45) {
        an.zone = 'DISC';
      } else {
        an.zone = 'EQ';
      }
    }
  }

  /// Pick Draw on Liquidity (DOL) TP target from resting opposite liquidity.
  (double tp, String label, bool realDol) pickTarget({
    required int direction,
    required double entry,
    required double sl,
    required List<Level> levels,
    required Spec spec,
  }) {
    final risk = (entry - sl).abs();
    final minRr = (riskCfg['min_rr'] as num?)?.toDouble() ?? 2.0;
    final maxRr = (riskCfg['max_rr'] as num?)?.toDouble() ?? 8.0;
    final targetSide = direction > 0 ? 'BSL' : 'SSL';

    final candidates = <Level>[];
    for (final lv in levels) {
      if (lv.side != targetSide || lv.taken != 0.0) continue;
      final reward = direction > 0 ? (lv.price - entry) : (entry - lv.price);
      if (reward <= 0) continue;
      final rr = reward / risk;
      if (rr >= minRr && rr <= maxRr) {
        candidates.add(lv);
      }
    }

    if (candidates.isNotEmpty) {
      candidates.sort((a, b) {
        // Swing prefers higher-tier macro targets; scalp/intraday prefers nearest clean DOL
        if (style == 'swing' && a.tier != b.tier) {
          return b.tier.compareTo(a.tier);
        }
        final da = (a.price - entry).abs();
        final db = (b.price - entry).abs();
        return da.compareTo(db);
      });
      final best = candidates.first;
      return (roundPrice(best.price, spec), best.label, true);
    }

    final fallbackRr = style == 'swing' ? math.max(minRr, 3.5) : minRr;
    final tp = entry + direction * risk * fallbackRr;
    return (roundPrice(tp, spec), '${fallbackRr.toStringAsFixed(1)}R', false);
  }

  /// Check SMT divergence against configured correlated pairs.
  bool hasSmtDivergence({
    required String sym,
    required int direction,
    required Bars execBars,
    required Map<String, Bars>? peers,
  }) {
    if (peers == null || execBars.length < 20) return false;
    final smtPairs = cfg['smt_pairs'] as List<dynamic>? ?? [];
    for (final pair in smtPairs) {
      if (pair is! List || pair.length < 3) continue;
      final a = pair[0].toString();
      final b = pair[1].toString();
      final inv = pair[2] == true;
      String? other;
      if (a == sym) other = b;
      if (b == sym) other = a;
      if (other == null) continue;
      final ob = peers[other];
      if (ob == null || ob.length < 20) continue;

      final n = math.min(18, math.min(execBars.length, ob.length));
      final half = n ~/ 2;
      final a1 = execBars.tail(n);
      final b1 = ob.tail(n);

      if (direction > 0) {
        // Bullish SMT: sym made a lower low while correlated peer held a higher low (or inverted made lower high)
        final aPrevLo = a1.l.sublist(0, half).reduce(math.min);
        final aRecLo = a1.l.sublist(half).reduce(math.min);
        if (aRecLo < aPrevLo) {
          if (!inv) {
            final bPrevLo = b1.l.sublist(0, half).reduce(math.min);
            final bRecLo = b1.l.sublist(half).reduce(math.min);
            if (bRecLo > bPrevLo) return true;
          } else {
            final bPrevHi = b1.h.sublist(0, half).reduce(math.max);
            final bRecHi = b1.h.sublist(half).reduce(math.max);
            if (bRecHi < bPrevHi) return true;
          }
        }
      } else {
        // Bearish SMT: sym made a higher high while peer failed to make higher high
        final aPrevHi = a1.h.sublist(0, half).reduce(math.max);
        final aRecHi = a1.h.sublist(half).reduce(math.max);
        if (aRecHi > aPrevHi) {
          if (!inv) {
            final bPrevHi = b1.h.sublist(0, half).reduce(math.max);
            final bRecHi = b1.h.sublist(half).reduce(math.max);
            if (bRecHi < bPrevHi) return true;
          } else {
            final bPrevLo = b1.l.sublist(0, half).reduce(math.min);
            final bRecLo = b1.l.sublist(half).reduce(math.min);
            if (bRecLo > bPrevLo) return true;
          }
        }
      }
    }
    return false;
  }
}

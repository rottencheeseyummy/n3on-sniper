import 'dart:math' as math;
import '../models/trading_models.dart';

/// ICT & SMC primitives: ATR, fractal swing pivots, Fair Value Gaps,
/// HTF structure bias, and protected swing trailing stop loss.
/// Mirrors n3on_sniper/ict.py.

double calcAtr(Bars b, {int n = 14}) {
  final m = b.length;
  if (m == 0) return 0.0;
  if (m < 2) return b.h[m - 1] - b.l[m - 1];
  final k = math.min(n, m - 1);
  double sum = 0.0;
  for (int i = m - k; i < m; i++) {
    final hl = b.h[i] - b.l[i];
    final hpc = (b.h[i] - b.c[i - 1]).abs();
    final lpc = (b.l[i] - b.c[i - 1]).abs();
    sum += math.max(hl, math.max(hpc, lpc));
  }
  return sum / k;
}

class PivotResult {
  final List<int> highs;
  final List<int> lows;
  const PivotResult(this.highs, this.lows);
}

PivotResult findPivots(List<double> h, List<double> l, int k) {
  final kk = math.max(1, k);
  final n = h.length;
  if (n < 2 * kk + 1) {
    return const PivotResult([], []);
  }
  final highs = <int>[];
  final lows = <int>[];

  for (int i = kk; i < n - kk; i++) {
    final ch = h[i];
    bool isHi = true;
    for (int j = i - kk; j < i; j++) {
      if (ch <= h[j]) {
        isHi = false;
        break;
      }
    }
    if (isHi) {
      for (int j = i + 1; j <= i + kk; j++) {
        if (ch < h[j]) {
          isHi = false;
          break;
        }
      }
    }
    if (isHi) highs.add(i);

    final cl = l[i];
    bool isLo = true;
    for (int j = i - kk; j < i; j++) {
      if (cl >= l[j]) {
        isLo = false;
        break;
      }
    }
    if (isLo) {
      for (int j = i + 1; j <= i + kk; j++) {
        if (cl > l[j]) {
          isLo = false;
          break;
        }
      }
    }
    if (isLo) lows.add(i);
  }
  return PivotResult(highs, lows);
}

List<Fvg> findFvgs(Bars b, int start, int end, int direction, double minSize) {
  final out = <Fvg>[];
  final lo = math.max(start, 2);
  final hi = math.min(end, b.length - 1);
  for (int i = lo; i <= hi; i++) {
    if (direction > 0) {
      final gap = b.l[i] - b.h[i - 2];
      if (gap > 0 && gap >= minSize) {
        out.add(Fvg(direction: 1, idx: i, top: b.l[i], bottom: b.h[i - 2]));
      }
    } else {
      final gap = b.l[i - 2] - b.h[i];
      if (gap > 0 && gap >= minSize) {
        out.add(Fvg(direction: -1, idx: i, top: b.l[i - 2], bottom: b.h[i]));
      }
    }
  }
  return out;
}

String getFvgState(Bars b, Fvg g) {
  final a = g.idx + 1;
  if (a >= b.length) return 'FRESH';
  if (g.direction > 0) {
    double lo = double.infinity;
    for (int i = a; i < b.length; i++) {
      if (b.c[i] < g.bottom) return 'INVALID';
      if (b.l[i] < lo) lo = b.l[i];
    }
    if (lo <= g.bottom) return 'FILLED';
    return lo <= g.top ? 'TAPPED' : 'FRESH';
  } else {
    double hi = double.negativeInfinity;
    for (int i = a; i < b.length; i++) {
      if (b.c[i] > g.top) return 'INVALID';
      if (b.h[i] > hi) hi = b.h[i];
    }
    if (hi >= g.top) return 'FILLED';
    return hi >= g.bottom ? 'TAPPED' : 'FRESH';
  }
}

int structureBias(Bars b, {int k = 3}) {
  if (b.length < 2 * k + 5) return 0;
  final piv = findPivots(b.h, b.l, k);
  if (piv.highs.length < 2 || piv.lows.length < 2) return 0;
  final lh = b.h[piv.highs.last];
  final ph = b.h[piv.highs[piv.highs.length - 2]];
  final ll = b.l[piv.lows.last];
  final pl = b.l[piv.lows[piv.lows.length - 2]];
  final c = b.c.last;
  if (c > lh) return 1;
  if (c < ll) return -1;
  if (lh > ph && ll > pl) return 1;
  if (lh < ph && ll < pl) return -1;
  return 0;
}

double? protectedSwingSl(
  Bars? b, {
  required int direction,
  required double sinceT,
  int k = 2,
  double bufferAtr = 0.25,
  double spread = 0.0,
}) {
  if (b == null || b.length < 2 * k + 4) return null;
  final atrV = calcAtr(b, n: 14);
  if (atrV <= 0) return null;
  final f = direction < 0 ? 1 : -1;
  final v = f == 1 ? b : b.negated();
  final piv = findPivots(v.h, v.l, k);
  if (piv.highs.isEmpty) return null;
  final buf = bufferAtr * atrV + math.max(spread, 0.0);

  for (int pos = piv.highs.length - 1; pos >= 0; pos--) {
    final hiIdx = piv.highs[pos];
    if (v.t[hiIdx] < sinceT) break;
    if (hiIdx + 1 >= v.length) continue;
    final startRef = pos > 0 ? piv.highs[pos - 1] : math.max(0, hiIdx - 20);
    if (hiIdx <= startRef) continue;
    double refLow = double.infinity;
    for (int i = startRef; i < hiIdx; i++) {
      if (v.l[i] < refLow) refLow = v.l[i];
    }
    bool broke = false;
    for (int i = hiIdx + 1; i < v.length; i++) {
      if (v.c[i] < refLow) {
        broke = true;
        break;
      }
    }
    if (broke) {
      return f * (v.h[hiIdx] + buf);
    }
  }
  return null;
}

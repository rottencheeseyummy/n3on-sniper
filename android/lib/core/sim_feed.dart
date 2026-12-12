import 'dart:math' as math;
import '../models/config_models.dart';
import '../models/trading_models.dart';
import 'sessions.dart';

/// 30-pair synthetic market simulator mirroring n3on_sniper/feed.py SimFeed.
/// Generates realistic intraday/swing OHLCV bars and accelerated ticks so the
/// entire ICT Silver Bullet & SMC pipeline runs natively on Android without MT5.

const Map<String, double> simPrices = {
  'EURUSD': 1.1585,
  'GBPUSD': 1.3390,
  'USDJPY': 155.55,
  'USDCHF': 0.8240,
  'USDCAD': 1.3795,
  'AUDUSD': 0.6648,
  'NZDUSD': 0.6068,
  'EURGBP': 0.8652,
  'EURJPY': 180.20,
  'EURCHF': 0.9546,
  'EURCAD': 1.5422,
  'EURAUD': 1.6815,
  'EURNZD': 1.8421,
  'GBPJPY': 208.25,
  'GBPCHF': 1.1036,
  'GBPCAD': 1.8478,
  'GBPAUD': 1.9813,
  'GBPNZD': 2.1706,
  'AUDJPY': 103.41,
  'AUDCHF': 0.5309,
  'AUDCAD': 0.9174,
  'AUDNZD': 1.0956,
  'NZDJPY': 94.39,
  'NZDCHF': 0.4846,
  'NZDCAD': 0.8374,
  'CADJPY': 112.72,
  'CADCHF': 0.5787,
  'CHFJPY': 194.77,
  'XAUUSD': 3644.60,
  'XAGUSD': 44.20,
};

class _SimSymRuntime {
  double price;
  int barT;
  double o;
  double h;
  double l;
  double c;
  double last;
  double drift;
  double dleft;
  Tick? tick;

  _SimSymRuntime({
    required this.price,
    required this.barT,
    required this.last,
  })  : o = price,
        h = price,
        l = price,
        c = price,
        drift = 0.0,
        dleft = 0.0;
}

class _SimHist {
  final List<int> t;
  final List<double> o;
  final List<double> h;
  final List<double> l;
  final List<double> c;

  _SimHist(this.t, this.o, this.h, this.l, this.c);
}

class SimFeed {
  final String kind = 'SIM';
  final Map<String, dynamic> cfg;
  late double speed;
  late final math.Random _rng;
  late final List<String> symbols;
  late final List<String> missing;
  final double offset = 2.0;

  late final double t0Sim;
  late final double t0Real;

  final Map<String, Spec> specs = {};
  final Map<String, double> _sig = {};
  final Map<String, double> _spread = {};
  final Map<String, _SimHist> _hist = {};
  final Map<String, _SimSymRuntime> _st = {};

  bool _hasSpare = false;
  double _spare = 0.0;

  SimFeed(this.cfg, {int historyDays = 5}) {
    final sc = cfg['sim'] as Map<String, dynamic>? ?? {};
    speed = (sc['speed'] as num?)?.toDouble() ?? 12.0;
    final seed = (sc['seed'] as num?)?.toInt() ?? 7;
    _rng = math.Random(seed);

    final cfgSyms = (cfg['symbols'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    symbols = cfgSyms.where((s) => simPrices.containsKey(s)).toList();
    missing = cfgSyms.where((s) => !simPrices.containsKey(s)).toList();

    final startStr = (sc['start_ny'] ?? '09:50').toString();
    final parts = startStr.split(':');
    final hh = int.tryParse(parts[0]) ?? 9;
    final mm = int.tryParse(parts.length > 1 ? parts[1] : '50') ?? 50;

    final nowEpoch = DateTime.now().millisecondsSinceEpoch / 1000.0;
    var nyNow = utcToNy(nowEpoch);
    // Keep weekday Monday..Friday so market is open in SIM
    if (nyNow.weekday == DateTime.saturday) {
      nyNow = nyNow.subtract(const Duration(days: 1));
    } else if (nyNow.weekday == DateTime.sunday) {
      nyNow = nyNow.subtract(const Duration(days: 2));
    }

    t0Sim = nyLocalToUtcEpoch(nyNow.year, nyNow.month, nyNow.day, hh, mm);
    t0Real = nowEpoch;

    final endT = (t0Sim ~/ 60) * 60;
    final nBars = math.max(2400, historyDays * 1440);
    for (final s in symbols) {
      _initSymbol(s, endT, nBars);
    }
  }

  double _nextGaussian() {
    if (_hasSpare) {
      _hasSpare = false;
      return _spare;
    }
    double u, v, s;
    do {
      u = _rng.nextDouble() * 2.0 - 1.0;
      v = _rng.nextDouble() * 2.0 - 1.0;
      s = u * u + v * v;
    } while (s >= 1.0 || s == 0.0);
    final mul = math.sqrt(-2.0 * math.log(s) / s);
    _spare = v * mul;
    _hasSpare = true;
    return u * mul;
  }

  void _initSymbol(String s, int endT, int n) {
    final p0 = simPrices[s]!;
    final digits =
        s == 'XAUUSD' ? 2 : ((s.endsWith('JPY') || s == 'XAGUSD') ? 3 : 5);
    final point = math.pow(10, -digits).toDouble();
    final contract =
        s == 'XAUUSD' ? 100.0 : (s == 'XAGUSD' ? 5000.0 : 100000.0);
    specs[s] = Spec(
      name: s,
      broker: s,
      digits: digits,
      point: point,
      tickSize: point,
      tickValue: 1.0,
      contract: contract,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 500.0,
      base: s.substring(0, 3),
      quote: s.substring(3, 6),
      pip: pipOf(digits, point),
    );
    final sig = p0 *
        (s == 'XAUUSD'
            ? 0.00022
            : (s == 'XAGUSD' ? 0.00035 : 0.00011));
    _sig[s] = sig;
    _spread[s] = s == 'XAUUSD'
        ? 25.0
        : (s == 'XAGUSD' ? 30.0 : (s.contains('USD') ? 10.0 : 18.0));

    final t = List<int>.filled(n, 0, growable: true);
    final o = List<double>.filled(n, p0, growable: true);
    final h = List<double>.filled(n, p0, growable: true);
    final l = List<double>.filled(n, p0, growable: true);
    final c = List<double>.filled(n, p0, growable: true);

    double cur = p0;
    double drift = 0.0;
    int driftLeft = 0;
    double volRegime = 1.0;

    // Mean-reverting volatility-clustered path with institutional impulses
    for (int i = 0; i < n; i++) {
      t[i] = endT - (n - i) * 60;
      if (i % 15 == 0) {
        volRegime = math.exp(_nextGaussian() * 0.28).clamp(0.55, 2.1);
      }
      if (driftLeft > 0) {
        driftLeft--;
      } else if (_rng.nextDouble() < 0.016) {
        final dir = _rng.nextBool() ? 1.0 : -1.0;
        drift = dir * (1.4 + _rng.nextDouble() * 2.2) * sig;
        driftLeft = 2 + _rng.nextInt(4);
      } else {
        drift = 0.0;
      }

      final open = cur;
      double hi = open;
      double lo = open;
      // 4 sub-steps per M1 candle
      const sub = 4;
      final stepSig = sig * volRegime / 2.0;
      final stepDrift = drift / sub;
      for (int k = 0; k < sub; k++) {
        // gentle tether toward p0 so prices never drift absurdly far
        final meanRev = (p0 - cur) * 0.0004;
        cur += _nextGaussian() * stepSig + stepDrift + meanRev;
        if (cur > hi) hi = cur;
        if (cur < lo) lo = cur;
      }
      o[i] = open;
      h[i] = hi;
      l[i] = lo;
      c[i] = cur;
    }

    _hist[s] = _SimHist(t, o, h, l, c);
    final px = c.last;
    _st[s] = _SimSymRuntime(price: px, barT: endT, last: t0Sim);
  }

  double nowUtc() {
    final nowReal = DateTime.now().millisecondsSinceEpoch / 1000.0;
    return t0Sim + (nowReal - t0Real) * speed;
  }

  void _roll(String s, double now) {
    final st = _st[s]!;
    final m = (now ~/ 60) * 60;
    if (st.barT >= m) return;
    final hist = _hist[s]!;
    while (st.barT < m) {
      hist.t.add(st.barT);
      hist.o.add(st.o);
      hist.h.add(st.h);
      hist.l.add(st.l);
      hist.c.add(st.c);
      st.barT += 60;
      st.o = st.h = st.l = st.c = st.price;
    }
    // Trim excess bars to keep memory bounded on mobile
    const maxBars = 12000;
    if (hist.t.length > maxBars) {
      final cut = hist.t.length - maxBars;
      hist.t.removeRange(0, cut);
      hist.o.removeRange(0, cut);
      hist.h.removeRange(0, cut);
      hist.l.removeRange(0, cut);
      hist.c.removeRange(0, cut);
    }
  }

  Tick tick(String s) {
    final now = nowUtc();
    final st = _st[s]!;
    _roll(s, now);
    final dt = now - st.last;
    if (st.tick != null && (dt <= 0 || _rng.nextDouble() < 0.25)) {
      return st.tick!;
    }
    st.last = now;
    final sig = _sig[s]!;
    double mv = _nextGaussian() * sig * math.sqrt(math.max(dt, 0.01) / 60.0);
    if (st.dleft > 0) {
      mv += st.drift * dt / 60.0;
      st.dleft -= dt / 60.0;
    } else if (_rng.nextDouble() < 0.045 * dt / 60.0) {
      final dir = _rng.nextBool() ? 1.0 : -1.0;
      st.drift = dir * (1.6 + _rng.nextDouble() * 2.2) * sig;
      st.dleft = 2.0 + _rng.nextDouble() * 3.0;
    }
    final p = st.price + mv;
    st.price = p;
    if (p > st.h) st.h = p;
    if (p < st.l) st.l = p;
    st.c = p;

    final sp = specs[s]!;
    final half = _spread[s]! * sp.point / 2.0;
    final factor = math.pow(10, sp.digits).toDouble();
    final bid = ((p - half) * factor).round() / factor;
    final ask = ((p + half) * factor).round() / factor;
    final tk = Tick(bid: bid, ask: ask, t: now);
    st.tick = tk;
    return tk;
  }

  Bars bars(String s, String tf, int n) {
    final now = nowUtc();
    _roll(s, now);
    final hist = _hist[s]!;
    final total = hist.t.length;
    if (total == 0) return Bars.empty;

    if (tf == 'M1') {
      final start = math.max(0, total - n);
      return Bars(
        t: hist.t.sublist(start),
        o: hist.o.sublist(start),
        h: hist.h.sublist(start),
        l: hist.l.sublist(start),
        c: hist.c.sublist(start),
      );
    }

    final sec = tfSeconds[tf] ?? 300;
    final shift = tf == 'W1' ? (3 * 86400 + 7200) : (tf == 'D1' ? 7200 : 0);
    final curBucket = (now.toInt() + shift) ~/ sec;

    final outT = <int>[];
    final outO = <double>[];
    final outH = <double>[];
    final outL = <double>[];
    final outC = <double>[];

    int? activeKey;
    double curO = 0, curH = 0, curL = 0, curC = 0;

    for (int i = 0; i < total; i++) {
      final k = (hist.t[i] + shift) ~/ sec;
      if (k >= curBucket) break;
      if (k != activeKey) {
        if (activeKey != null) {
          outT.add(activeKey * sec - shift);
          outO.add(curO);
          outH.add(curH);
          outL.add(curL);
          outC.add(curC);
        }
        activeKey = k;
        curO = hist.o[i];
        curH = hist.h[i];
        curL = hist.l[i];
        curC = hist.c[i];
      } else {
        if (hist.h[i] > curH) curH = hist.h[i];
        if (hist.l[i] < curL) curL = hist.l[i];
        curC = hist.c[i];
      }
    }
    if (activeKey != null) {
      outT.add(activeKey * sec - shift);
      outO.add(curO);
      outH.add(curH);
      outL.add(curL);
      outC.add(curC);
    }

    if (outT.isEmpty) return Bars.empty;
    final start = math.max(0, outT.length - n);
    return Bars(
      t: outT.sublist(start),
      o: outO.sublist(start),
      h: outH.sublist(start),
      l: outL.sublist(start),
      c: outC.sublist(start),
    );
  }

  double quoteUsd(String q) {
    if (q == 'USD') return 1.0;
    final direct = '${q}USD';
    if (_st.containsKey(direct)) return _st[direct]!.price;
    final inv = 'USD$q';
    if (_st.containsKey(inv) && _st[inv]!.price != 0) {
      return 1.0 / _st[inv]!.price;
    }
    return 1.0;
  }

  double calcPnl(
    String s,
    int direction,
    double vol,
    double openP,
    double closeP,
  ) {
    final sp = specs[s]!;
    return (closeP - openP) * direction * sp.contract * vol * quoteUsd(sp.quote);
  }

  Map<String, dynamic> status() => {
        'connected': true,
        'ping_ms': 0.0,
        'trade_allowed': true,
        'company': 'N3ON ANDROID SIM',
      };
}

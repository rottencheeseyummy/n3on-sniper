import 'dart:math' as math;
import '../models/trading_models.dart';
import 'sim_feed.dart';

/// Paper/SIM trade executor mirroring n3on_sniper/executor.py PaperExecutor.

class OrderResult {
  final bool ok;
  final String message;
  final int ticket;
  final double price;

  const OrderResult({
    required this.ok,
    required this.message,
    this.ticket = 0,
    this.price = 0.0,
  });
}

class DayStats {
  final double pnl;
  final int wins;
  final int losses;
  final int trades;

  const DayStats({
    required this.pnl,
    required this.wins,
    required this.losses,
    required this.trades,
  });
}

class PaperExecutor {
  final SimFeed feed;
  final Map<String, dynamic> cfg;
  void Function(String msg, int colorHex) logf;

  late double balance;
  final Map<int, Position> _pos = {};
  final List<ClosedTrade> closed = [];
  int _nextTicket = 1000001;
  Map<String, Tick> _ticks = {};

  PaperExecutor(this.feed, this.cfg, this.logf) {
    final paper = cfg['paper'] as Map<String, dynamic>? ?? {};
    balance = (paper['starting_balance'] as num?)?.toDouble() ?? 10000.0;
  }

  void onTicks(Map<String, Tick> ticks) {
    _ticks = ticks;
    final list = _pos.values.toList();
    for (final p in list) {
      final tk = ticks[p.symbol];
      if (tk == null) continue;
      if (p.direction > 0) {
        p.price = tk.bid;
        if (p.sl > 0 && tk.bid <= p.sl) {
          _close(p, p.volume, tk.bid, 'SL');
          continue;
        }
        if (p.tp > 0 && tk.bid >= p.tp) {
          _close(p, p.volume, p.tp, 'TP');
          continue;
        }
      } else {
        p.price = tk.ask;
        if (p.sl > 0 && tk.ask >= p.sl) {
          _close(p, p.volume, tk.ask, 'SL');
          continue;
        }
        if (p.tp > 0 && tk.ask <= p.tp) {
          _close(p, p.volume, p.tp, 'TP');
          continue;
        }
      }
      p.pnl = feed.calcPnl(p.symbol, p.direction, p.volume, p.entry, p.price);
    }
  }

  OrderResult openMarket({
    required String sym,
    required int direction,
    required double lots,
    required double sl,
    required double tp,
    required Map<String, dynamic> meta,
  }) {
    final tk = _ticks[sym] ?? feed.tick(sym);
    final price = direction > 0 ? tk.ask : tk.bid;
    final t = _nextTicket++;
    final m = Map<String, dynamic>.from(meta);
    m['init_risk'] = (price - sl).abs();
    m['open_time'] = feed.nowUtc();
    _pos[t] = Position(
      ticket: t,
      symbol: sym,
      direction: direction,
      volume: lots,
      entry: price,
      sl: sl,
      tp: tp,
      price: price,
      pnl: 0.0,
      openTime: (m['open_time'] as double),
      meta: m,
    );
    return OrderResult(
      ok: true,
      message: 'paper #$t $lots @ $price',
      ticket: t,
      price: price,
    );
  }

  void _close(Position p, double vol, double price, String reason) {
    final v = math.min(vol, p.volume);
    final pnl = feed.calcPnl(p.symbol, p.direction, v, p.entry, price);
    balance += pnl;
    final full = v >= p.volume - 1e-9;
    closed.add(ClosedTrade(
      ticket: p.ticket,
      symbol: p.symbol,
      direction: p.direction,
      volume: v,
      entry: p.entry,
      closePrice: price,
      pnl: pnl,
      reason: reason,
      time: feed.nowUtc(),
      isFinal: full,
    ));
    if (full) {
      _pos.remove(p.ticket);
    } else {
      p.volume = ((p.volume - v) * 100).round() / 100.0;
    }
    final col = pnl >= 0 ? 0xFF00FF9C : 0xFFFF4D6D;
    final sign = pnl >= 0 ? '+' : '';
    logf(
      '${full ? "CLOSED" : "PARTIAL"} #${p.ticket} ${p.symbol} ${v.toStringAsFixed(2)} lot @ $price [$reason] P/L $sign${pnl.toStringAsFixed(2)}',
      col,
    );
  }

  bool close(Position p, {double? volume, String reason = 'MANUAL'}) {
    final tk = _ticks[p.symbol] ?? feed.tick(p.symbol);
    final px = p.direction > 0 ? tk.bid : tk.ask;
    _close(p, volume ?? p.volume, px, reason);
    return true;
  }

  bool modifySl(Position p, double sl) {
    final live = _pos[p.ticket];
    if (live == null) return false;
    live.sl = sl;
    return true;
  }

  List<Position> positions() => _pos.values.toList();

  Map<String, dynamic> account() {
    double fl = 0.0;
    for (final p in _pos.values) {
      fl += p.pnl;
    }
    return {
      'login': 'ANDROID',
      'server': feed.kind,
      'name': 'Paper',
      'currency': 'USD',
      'balance': balance,
      'equity': balance + fl,
      'margin_free': balance + fl,
      'profit': fl,
    };
  }

  DayStats dayStats(double since) {
    final recs = closed.where((c) => c.time >= since).toList();
    final per = <int, double>{};
    double total = 0.0;
    for (final c in recs) {
      total += c.pnl;
      per[c.ticket] = (per[c.ticket] ?? 0.0) + c.pnl;
    }
    int wins = 0;
    int losses = 0;
    for (final entry in per.entries) {
      if (!_pos.containsKey(entry.key)) {
        if (entry.value > 0) {
          wins++;
        } else {
          losses++;
        }
      }
    }
    return DayStats(
      pnl: total,
      wins: wins,
      losses: losses,
      trades: wins + losses,
    );
  }
}

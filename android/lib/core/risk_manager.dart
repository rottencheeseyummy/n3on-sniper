import 'dart:math' as math;
import '../models/trading_models.dart';

/// Grade-based position sizing and portfolio risk guards.
/// Mirrors n3on_sniper/risk.py.

class RiskCheck {
  final bool ok;
  final String reason;
  const RiskCheck(this.ok, this.reason);
}

class RiskSize {
  final double lots;
  final double riskMoney;
  final String label;
  const RiskSize(this.lots, this.riskMoney, this.label);
}

class RiskManager {
  final Map<String, dynamic> r;

  RiskManager(Map<String, dynamic> cfg)
      : r = (cfg['risk'] as Map<String, dynamic>? ?? {});

  double riskPct(String grade, String sym) {
    final gradeMap = r['grade_risk_pct'] as Map<String, dynamic>? ?? {};
    final base = (gradeMap[grade] as num?)?.toDouble() ?? 0.25;
    final symMult = r['symbol_risk_mult'] as Map<String, dynamic>? ?? {};
    final mult = (symMult[sym] as num?)?.toDouble() ?? 1.0;
    return base * mult;
  }

  RiskCheck canOpen(
    Setup su,
    List<Position> positions,
    bool halted, {
    int pending = 0,
  }) {
    if (halted) return const RiskCheck(false, 'daily loss limit hit');
    final maxOpen = (r['max_open_trades'] as num?)?.toInt() ?? 10;
    if (positions.length + pending >= maxOpen) {
      return const RiskCheck(false, 'max open trades');
    }
    final maxPerSym = (r['max_trades_per_symbol'] as num?)?.toInt() ?? 1;
    final symCount = positions.where((p) => p.symbol == su.symbol).length;
    if (symCount >= maxPerSym) {
      return const RiskCheck(false, 'symbol already in trade');
    }

    final exp = <String, List<int>>{};
    void addExp(String sym, int dir) {
      if (sym.length < 6) return;
      final b = sym.substring(0, 3);
      final q = sym.substring(3, 6);
      exp.putIfAbsent(b, () => [0, 0]);
      exp.putIfAbsent(q, () => [0, 0]);
      exp[b]![dir > 0 ? 0 : 1] += 1;
      exp[q]![dir > 0 ? 1 : 0] += 1;
    }

    for (final p in positions) {
      addExp(p.symbol, p.direction);
    }
    final lim = (r['max_per_currency'] as num?)?.toInt() ?? 4;
    if (su.symbol.length >= 6) {
      final b = su.symbol.substring(0, 3);
      final q = su.symbol.substring(3, 6);
      final bSide = (exp[b] ?? [0, 0])[su.direction > 0 ? 0 : 1] + 1;
      if (bSide > lim) return RiskCheck(false, '$b exposure cap');
      final qSide = (exp[q] ?? [0, 0])[su.direction > 0 ? 1 : 0] + 1;
      if (qSide > lim) return RiskCheck(false, '$q exposure cap');
    }
    return const RiskCheck(true, '');
  }

  bool spreadOk(double spread, double entry, double sl) {
    final dist = (entry - sl).abs();
    if (dist <= 0) return false;
    final maxRatio = (r['max_spread_to_sl'] as num?)?.toDouble() ?? 0.25;
    return spread <= maxRatio * dist;
  }

  RiskSize size(
    Setup su,
    Spec spec,
    double entry,
    double sl,
    double equity,
    double Function(String, int, double, double, double) calcPnl,
  ) {
    final pct = riskPct(su.grade, su.symbol);
    final money = equity * pct / 100.0;
    final loss1 = calcPnl(su.symbol, su.direction, 1.0, entry, sl).abs();
    if (loss1 <= 0) return const RiskSize(0.0, 0.0, 'pnl calc failed');
    final maxLot = (r['max_lot'] as num?)?.toDouble() ?? 50.0;
    var lots = money / loss1;
    lots = math.min(lots, math.min(spec.volMax, maxLot));
    lots = floorVolume(lots, spec);
    if (lots < spec.volMin) {
      if (spec.volMin * loss1 <= money * 1.5) {
        lots = spec.volMin;
      } else {
        return RiskSize(
          0.0,
          0.0,
          'min lot risk ${(spec.volMin * loss1).toStringAsFixed(2)} > budget ${money.toStringAsFixed(2)}',
        );
      }
    }
    return RiskSize(lots, lots * loss1, '${pct.toStringAsFixed(2)}%');
  }
}

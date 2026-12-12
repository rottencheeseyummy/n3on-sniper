import 'package:flutter/material.dart';
import '../../core/trading_engine.dart';
import '../theme.dart';

/// 3-Row Animated N3ON SNIPER Terminal Header (mirrors n3on_sniper/ui.py _header).

class HeaderPanel extends StatelessWidget {
  final TradingEngine engine;
  final int frame;

  const HeaderPanel({super.key, required this.engine, required this.frame});

  @override
  Widget build(BuildContext context) {
    final now = engine.now();
    final acc = engine.account;
    final st = engine.status;
    final ny = engine.clock.ny(now);
    final nyHms = engine.clock.formatNyHms(now);
    final mnow = ny.hour * 60 + ny.minute;
    final sb = engine.clock.sbAt(now);
    final kz = engine.clock.kzAt(now);
    final activeWin = sb ?? kz;
    final nextSb = engine.clock.nextSb(now);
    final nh = engine.news.enabled ? engine.news.nextHigh(now) : null;

    final borderCol = NeonColors.neonCycle[frame % NeonColors.neonCycle.length];
    final bal = (acc['balance'] as num?)?.toDouble() ?? 0.0;
    final eq = (acc['equity'] as num?)?.toDouble() ?? 0.0;
    final cur = (acc['currency'] ?? 'USD').toString();
    final fl = engine.positions.fold<double>(0.0, (s, p) => s + p.pnl);
    final dayPnl = engine.dayStartEquity > 0 ? eq - engine.dayStartEquity : 0.0;
    final dayPct = engine.dayStartEquity > 0
        ? (dayPnl / engine.dayStartEquity) * 100.0
        : 0.0;

    final modeBadge = switch (engine.mode) {
      'remote_mt5' => ('MT5 LIVE', const Color(0xFFD0006F), Colors.white),
      _ => ('SIM x${engine.feed?.speed.toStringAsFixed(0) ?? "12"}', NeonColors.cyan, Colors.black),
    };

    String statusLabel;
    Color statusBg;
    Color statusFg;
    if (engine.linkDown) {
      statusLabel = 'MT5 DISCONNECTED';
      statusBg = const Color(0xFFB8002E);
      statusFg = Colors.white;
    } else if (engine.algoOff) {
      statusLabel = 'ALGO OFF';
      statusBg = const Color(0xFFB8002E);
      statusFg = Colors.white;
    } else if (engine.halted) {
      statusLabel = 'HALTED -4%';
      statusBg = const Color(0xFF8B0000);
      statusFg = Colors.white;
    } else if (engine.paused) {
      statusLabel = 'PAUSED';
      statusBg = NeonColors.amber;
      statusFg = Colors.black;
    } else {
      statusLabel = 'AUTO ON';
      statusBg = NeonColors.up;
      statusFg = Colors.black;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: NeonColors.surface,
        border: Border.all(color: borderCol, width: 1.5),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Row 1: Brand + Method/Style/Mode badges + Connection
          Wrap(
            spacing: 5,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '◢◤ N3ON//SNIPER',
                style: mono(
                  size: 13.5,
                  color: borderCol,
                  weight: FontWeight.w900,
                  letterSpacing: 0.7,
                ),
              ),
              NeonBadge(
                text: engine.methodMeta.key == 'smc' ? 'SMC' : 'ICT SB',
                bg: Color(engine.methodMeta.accentHex),
                fg: Colors.black,
                fontSize: 9.5,
              ),
              NeonBadge(
                text: '${engine.styleMeta.tag} ${engine.styleMeta.execTf}',
                bg: Color(engine.styleMeta.accentHex),
                fg: Colors.black,
                fontSize: 9.5,
              ),
              NeonBadge(
                text: modeBadge.$1,
                bg: modeBadge.$2,
                fg: modeBadge.$3,
                fontSize: 9.5,
              ),
              NeonBadge(
                text: statusLabel,
                bg: statusBg,
                fg: statusFg,
                fontSize: 9.5,
              ),
              Text(
                (st['connected'] == true) ? '●' : '○',
                style: mono(
                  size: 12,
                  color: (st['connected'] == true)
                      ? NeonColors.up
                      : NeonColors.down,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),

          // Row 2: Session / Killzone progress + NY Clock + Next High News
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (activeWin != null) ...[
                      NeonBadge(
                        text: sb != null
                            ? '◉ ${activeWin.name}'
                            : '● ${activeWin.name}',
                        bg: sb != null ? NeonColors.magenta : NeonColors.cyan,
                        fg: Colors.black,
                        fontSize: 9.5,
                      ),
                      Text(
                        '${formatDuration(activeWin.minutesLeft(mnow).toDouble())} left',
                        style: mono(
                          size: 10.5,
                          color: sb != null ? NeonColors.magenta : NeonColors.cyan,
                        ),
                      ),
                    ] else ...[
                      const NeonBadge(
                        text: '○ OFF-KZ',
                        bg: Color(0xFF2B3240),
                        fg: Color(0xFFC9D1D9),
                        fontSize: 9.5,
                      ),
                      if (nextSb != null)
                        Text(
                          'NEXT ${nextSb.window.name} in ${formatDuration(nextSb.minutesUntil.toDouble())}',
                          style: mono(size: 10, color: NeonColors.purple),
                        ),
                    ],
                  ],
                ),
              ),
              Text('NY ', style: mono(size: 10, color: NeonColors.dim)),
              Text(
                nyHms,
                style: mono(
                  size: 11,
                  color: NeonColors.magenta,
                  weight: FontWeight.w800,
                ),
              ),
            ],
          ),

          if (nh != null) ...[
            const SizedBox(height: 3),
            Builder(builder: (_) {
              final mins = (nh.t - now) / 60.0;
              final hot = mins <= 15;
              return Text(
                '${hot ? "⚠" : "⚑"} HIGH NEWS: ${nh.ccy} ${nh.title} (${mins <= 0 ? "NOW" : "in ${formatDuration(mins)}"})',
                style: mono(
                  size: 10,
                  color: hot ? NeonColors.amber : const Color(0xFFE0C97F),
                  weight: hot ? FontWeight.w800 : FontWeight.w500,
                ),
                overflow: TextOverflow.ellipsis,
              );
            }),
          ],

          const SizedBox(height: 5),
          // Row 3: Balance / Equity / Day PnL / Open
          Wrap(
            spacing: 10,
            runSpacing: 2,
            children: [
              _kv('BAL', '${bal.toStringAsFixed(2)} $cur', NeonColors.text),
              _kv(
                'EQ',
                eq.toStringAsFixed(2),
                eq >= bal ? NeonColors.up : NeonColors.down,
              ),
              _kv(
                'DAY',
                '${dayPnl >= 0 ? "+" : ""}${dayPnl.toStringAsFixed(2)} (${dayPct >= 0 ? "+" : ""}${dayPct.toStringAsFixed(2)}%)',
                dayPnl >= 0 ? NeonColors.up : NeonColors.down,
              ),
              _kv(
                'OPEN',
                '${engine.positions.length} (${fl >= 0 ? "+" : ""}${fl.toStringAsFixed(2)})',
                fl >= 0 ? NeonColors.up : NeonColors.down,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kv(String label, String val, Color valColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label ', style: mono(size: 10, color: NeonColors.dim)),
        Text(val, style: mono(size: 10.5, color: valColor, weight: FontWeight.w800)),
      ],
    );
  }
}

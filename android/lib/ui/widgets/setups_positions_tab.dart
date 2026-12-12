import 'package:flutter/material.dart';
import '../../core/trading_engine.dart';
import '../theme.dart';

/// Armed Setups + Open Positions + Closed Trade Journal Tab.

class SetupsPositionsTab extends StatelessWidget {
  final TradingEngine engine;

  const SetupsPositionsTab({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    final now = engine.now();
    final setups = engine.recentSetups();
    final activeCount = engine.activeSetups().length;
    final openPos = engine.positions;
    final closed = engine.executor?.closed.reversed.take(20).toList() ?? [];

    return ListView(
      children: [
        // Open Positions Panel
        TerminalPanel(
          title:
              'OPEN POSITIONS (${openPos.length}) · DAY ${engine.dayStats.wins}W/${engine.dayStats.losses}L (${engine.dayStats.pnl >= 0 ? "+" : ""}${engine.dayStats.pnl.toStringAsFixed(2)})',
          borderColor: NeonColors.up,
          child: openPos.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'No open positions. Waiting for armed setup touch trigger...',
                    style: mono(size: 11, color: NeonColors.dim),
                    textAlign: TextAlign.center,
                  ),
                )
              : Column(
                  children: [
                    for (final p in openPos) ...[
                      Builder(builder: (_) {
                        final digits =
                            engine.syms[p.symbol]?.spec.digits ?? 5;
                        final isBuy = p.direction > 0;
                        final pnlCol =
                            p.pnl >= 0 ? NeonColors.up : NeonColors.down;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: NeonColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: pnlCol.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  NeonBadge(
                                    text: isBuy ? 'BUY ▲' : 'SELL ▼',
                                    bg: isBuy ? NeonColors.up : NeonColors.down,
                                    fg: isBuy ? Colors.black : Colors.white,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    p.symbol,
                                    style: mono(
                                      size: 13,
                                      color: NeonColors.symbolColor(p.symbol),
                                      weight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${p.volume.toStringAsFixed(2)} lot  #${p.ticket}',
                                    style: mono(size: 10.5, color: NeonColors.muted),
                                  ),
                                  const Spacer(),
                                  Text(
                                    '${p.pnl >= 0 ? "+" : ""}${p.pnl.toStringAsFixed(2)} (${p.r >= 0 ? "+" : ""}${p.r.toStringAsFixed(2)}R)',
                                    style: mono(
                                      size: 12,
                                      color: pnlCol,
                                      weight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'IN ${p.entry.toStringAsFixed(digits)} · NOW ${p.price.toStringAsFixed(digits)} · SL ${p.sl.toStringAsFixed(digits)} · TP ${p.tp.toStringAsFixed(digits)}',
                                      style: mono(size: 10, color: NeonColors.text),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  InkWell(
                                    onTap: () => engine.closePosition(p.ticket),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: NeonColors.down.withValues(alpha: 0.2),
                                        border: Border.all(color: NeonColors.down),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      child: Text(
                                        'CLOSE',
                                        style: mono(
                                          size: 9.5,
                                          color: NeonColors.down,
                                          weight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 8),

        // Setups Panel
        TerminalPanel(
          title: 'SNIPER SETUPS ($activeCount ARMED · ${engine.setupsToday} TODAY)',
          borderColor: NeonColors.cyan,
          child: setups.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Scanning ${engine.syms.length} pairs for ${engine.methodMeta.shortName} setups...',
                    style: mono(size: 11, color: NeonColors.dim),
                    textAlign: TextAlign.center,
                  ),
                )
              : Column(
                  children: [
                    for (final su in setups) ...[
                      Builder(builder: (_) {
                        final digits =
                            engine.syms[su.symbol]?.spec.digits ?? 5;
                        final gCol = NeonColors.gradeColor(su.grade);
                        final stCol = switch (su.status) {
                          'ARMED' => NeonColors.cyan,
                          'FILLED' => NeonColors.up,
                          'INVALID' || 'FAILED' => NeonColors.down,
                          'SKIPPED' => NeonColors.orange,
                          _ => NeonColors.dim,
                        };
                        final leftMin =
                            ((su.expires - now) / 60.0).clamp(0.0, 9999.0);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: NeonColors.surfaceAlt,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: su.status == 'ARMED'
                                  ? NeonColors.cyan
                                  : NeonColors.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  NeonBadge(
                                    text: su.grade,
                                    bg: su.grade == 'A+'
                                        ? NeonColors.up
                                        : gCol.withValues(alpha: 0.2),
                                    fg: su.grade == 'A+' ? Colors.black : gCol,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${su.symbol} ${su.direction > 0 ? "BUY ▲" : "SELL ▼"}',
                                    style: mono(
                                      size: 12,
                                      color: su.direction > 0
                                          ? NeonColors.up
                                          : NeonColors.down,
                                      weight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      su.model,
                                      style: mono(size: 10.5, color: NeonColors.magenta),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  NeonBadge(
                                    text: su.status,
                                    bg: stCol.withValues(alpha: 0.2),
                                    fg: stCol,
                                    fontSize: 9.5,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'ENTRY ${su.entry.toStringAsFixed(digits)} · SL ${su.sl.toStringAsFixed(digits)} · TP ${su.tp.toStringAsFixed(digits)} (${su.rr.toStringAsFixed(1)}R -> ${su.tpLabel})',
                                style: mono(size: 10.5, color: NeonColors.text),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      su.confluences.isNotEmpty
                                          ? 'CONFS: ${su.confluences.join(" · ")}'
                                          : su.note,
                                      style: mono(size: 9.5, color: NeonColors.muted),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (su.status == 'ARMED')
                                    Text(
                                      'EXP ${formatDuration(leftMin)}',
                                      style: mono(size: 9.5, color: NeonColors.amber),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
        ),

        if (closed.isNotEmpty) ...[
          const SizedBox(height: 8),
          TerminalPanel(
            title: 'RECENT CLOSED TRADES (${closed.length})',
            borderColor: NeonColors.border,
            child: Column(
              children: [
                for (final c in closed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Text(
                          '#${c.ticket} ',
                          style: mono(size: 10, color: NeonColors.dim),
                        ),
                        SizedBox(
                          width: 56,
                          child: Text(
                            c.symbol,
                            style: mono(
                              size: 10.5,
                              color: NeonColors.symbolColor(c.symbol),
                              weight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${c.volume.toStringAsFixed(2)}L [${c.reason}]',
                          style: mono(size: 10, color: NeonColors.muted),
                        ),
                        const Spacer(),
                        Text(
                          '${c.pnl >= 0 ? "+" : ""}${c.pnl.toStringAsFixed(2)}',
                          style: mono(
                            size: 11,
                            color: c.pnl >= 0 ? NeonColors.up : NeonColors.down,
                            weight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

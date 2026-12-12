import 'package:flutter/material.dart';
import '../../core/trading_engine.dart';
import '../theme.dart';

/// Market Watch (all active pairs with live tick flash, bias, P/D, stage, score)
/// + Live Colored Tick Stream (mirrors n3on_sniper/ui.py _market & _ticks).

class MarketWatchTab extends StatefulWidget {
  final TradingEngine engine;
  final int frame;

  const MarketWatchTab({super.key, required this.engine, required this.frame});

  @override
  State<MarketWatchTab> createState() => _MarketWatchTabState();
}

class _MarketWatchTabState extends State<MarketWatchTab> {
  String _filter = '';
  bool _onlyActive = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final now = e.now();
    final wall = DateTime.now().millisecondsSinceEpoch / 1000.0;

    final entries = e.syms.entries.where((kv) {
      if (_filter.isNotEmpty &&
          !kv.key.toLowerCase().contains(_filter.toLowerCase())) {
        return false;
      }
      if (_onlyActive) {
        final stg = e.stageOf(kv.key, now).$1;
        return stg != 'SCANNING' && stg != 'WARMUP';
      }
      return true;
    }).toList();

    return Column(
      children: [
        // Search & filter bar
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: TextField(
                    onChanged: (v) => setState(() => _filter = v.trim()),
                    style: mono(size: 11.5, color: NeonColors.text),
                    decoration: InputDecoration(
                      hintText: 'Filter pair (e.g. XAU, EUR, JPY)...',
                      hintStyle: mono(size: 11, color: NeonColors.dim),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      filled: true,
                      fillColor: NeonColors.surface,
                      enabledBorder: const OutlineInputBorder(
                        borderSide: BorderSide(color: NeonColors.border),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderSide: BorderSide(color: NeonColors.cyan),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: () => setState(() => _onlyActive = !_onlyActive),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _onlyActive ? NeonColors.cyan : NeonColors.surface,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: _onlyActive ? NeonColors.cyan : NeonColors.border,
                    ),
                  ),
                  child: Text(
                    _onlyActive ? 'ACTIVE ONLY' : 'ALL (${e.syms.length})',
                    style: mono(
                      size: 10,
                      color: _onlyActive ? Colors.black : NeonColors.muted,
                      weight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Market Watch Panel
        Expanded(
          flex: 3,
          child: TerminalPanel(
            title:
                'MARKET WATCH (${entries.length}/${e.syms.length} PAIRS · ${e.tps.toStringAsFixed(1)} ticks/s)',
            borderColor: NeonColors.purple,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                // Column header
                Container(
                  color: NeonColors.surfaceAlt,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 60,
                        child: Text('SYM', style: mono(size: 10, color: NeonColors.purple, weight: FontWeight.w800)),
                      ),
                      SizedBox(
                        width: 72,
                        child: Text('BID', textAlign: TextAlign.right, style: mono(size: 10, color: NeonColors.purple, weight: FontWeight.w800)),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text('SPR', textAlign: TextAlign.right, style: mono(size: 10, color: NeonColors.purple, weight: FontWeight.w800)),
                      ),
                      SizedBox(
                        width: 44,
                        child: Text('BIAS', textAlign: TextAlign.center, style: mono(size: 10, color: NeonColors.purple, weight: FontWeight.w800)),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text('P/D', textAlign: TextAlign.center, style: mono(size: 10, color: NeonColors.purple, weight: FontWeight.w800)),
                      ),
                      Expanded(
                        child: Text('STAGE', textAlign: TextAlign.right, style: mono(size: 10, color: NeonColors.purple, weight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: entries.length,
                    itemExtent: 27,
                    itemBuilder: (_, idx) {
                      final kv = entries[idx];
                      final s = kv.key;
                      final st = kv.value;
                      final tk = st.tick;
                      final an = st.an;
                      final flash = wall < st.flashUntil;
                      final stageInfo = e.stageOf(s, now);

                      Color bidBg = Colors.transparent;
                      Color bidFg = NeonColors.text;
                      if (flash && st.lastMove != 0) {
                        bidBg = st.lastMove > 0
                            ? NeonColors.up
                            : const Color(0xFFFF2E63);
                        bidFg = st.lastMove > 0 ? Colors.black : Colors.white;
                      }

                      final spr = tk != null
                          ? ((tk.ask - tk.bid) / st.spec.pip).toStringAsFixed(1)
                          : '--';

                      final (biasText, biasCol) = switch (an.bias) {
                        1 => ('▲BULL', NeonColors.up),
                        -1 => ('▼BEAR', NeonColors.down),
                        _ => ('◆RNG', NeonColors.amber),
                      };
                      final zoneCol = switch (an.zone) {
                        'PREM' => const Color(0xFFFF7A90),
                        'DISC' => const Color(0xFF5CFFB0),
                        _ => NeonColors.dim,
                      };

                      final pulsing = stageInfo.$3 && (widget.frame % 6 < 3);

                      return Container(
                        color: idx.isOdd ? const Color(0xFF0E131D) : Colors.transparent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 60,
                              child: Text(
                                s,
                                style: mono(
                                  size: 11,
                                  color: NeonColors.symbolColor(s),
                                  weight: FontWeight.w800,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 72,
                              child: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                                color: bidBg,
                                child: Text(
                                  tk != null
                                      ? tk.bid.toStringAsFixed(st.spec.digits)
                                      : '--',
                                  style: mono(
                                    size: 11,
                                    color: bidFg,
                                    weight: flash ? FontWeight.w800 : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 34,
                              child: Text(
                                spr,
                                textAlign: TextAlign.right,
                                style: mono(size: 10, color: NeonColors.muted),
                              ),
                            ),
                            SizedBox(
                              width: 44,
                              child: Text(
                                biasText,
                                textAlign: TextAlign.center,
                                style: mono(size: 9.5, color: biasCol, weight: FontWeight.w700),
                              ),
                            ),
                            SizedBox(
                              width: 34,
                              child: Text(
                                an.zone,
                                textAlign: TextAlign.center,
                                style: mono(size: 9.5, color: zoneCol),
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  color: pulsing
                                      ? Color(stageInfo.$2)
                                      : Colors.transparent,
                                  child: Text(
                                    stageInfo.$1,
                                    overflow: TextOverflow.ellipsis,
                                    style: mono(
                                      size: 10,
                                      color: pulsing
                                          ? Colors.black
                                          : Color(stageInfo.$2),
                                      weight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),

        // Live Tick Stream Panel
        Expanded(
          flex: 2,
          child: TerminalPanel(
            title: 'LIVE TICK STREAM (${e.ticksTotal} moves · loop ${e.loopMs.toStringAsFixed(1)}ms)',
            borderColor: NeonColors.cyan,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: e.stream.isEmpty
                ? Center(
                    child: Text(
                      'Waiting for live price ticks...',
                      style: mono(size: 11, color: NeonColors.dim),
                    ),
                  )
                : ListView.builder(
                    itemCount: e.stream.length.clamp(0, 60),
                    itemExtent: 20,
                    itemBuilder: (_, i) {
                      final it = e.stream[i];
                      final arrow = it.move > 0 ? '▲' : '▼';
                      final mcol = it.move > 0 ? NeonColors.up : NeonColors.down;
                      return Row(
                        children: [
                          Text(
                            '${it.nyTime} ',
                            style: mono(size: 10, color: NeonColors.dim),
                          ),
                          SizedBox(
                            width: 56,
                            child: Text(
                              it.symbol,
                              style: mono(
                                size: 10.5,
                                color: NeonColors.symbolColor(it.symbol),
                                weight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            '$arrow ',
                            style: mono(size: 10, color: mcol, weight: FontWeight.w800),
                          ),
                          SizedBox(
                            width: 62,
                            child: Text(
                              it.bid.toStringAsFixed(it.digits),
                              style: mono(size: 10.5, color: NeonColors.text),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              it.note,
                              overflow: TextOverflow.ellipsis,
                              style: mono(size: 10, color: Color(it.noteColorHex)),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

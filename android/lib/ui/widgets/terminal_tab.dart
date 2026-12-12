import 'package:flutter/material.dart';
import '../../core/selftest.dart';
import '../../core/trading_engine.dart';
import '../../models/config_models.dart';
import '../theme.dart';

/// N3ON CLI Console, Interactive Command Prompt & Built-in Self-Test Runner.

class TerminalTab extends StatefulWidget {
  final TradingEngine engine;
  final Map<String, dynamic> baseCfg;
  final VoidCallback onRelaunchWizard;

  const TerminalTab({
    super.key,
    required this.engine,
    required this.baseCfg,
    required this.onRelaunchWizard,
  });

  @override
  State<TerminalTab> createState() => _TerminalTabState();
}

class _TerminalTabState extends State<TerminalTab> {
  final TextEditingController _cmdCtrl = TextEditingController();

  @override
  void dispose() {
    _cmdCtrl.dispose();
    super.dispose();
  }

  void _runSelftest() {
    final e = widget.engine;
    e.log('Running N3ON SNIPER --selftest suite...', 0xFF00F0FF);
    final res = runSelfTests(widget.baseCfg);
    int passed = 0;
    for (final c in res) {
      if (c.passed) passed++;
      e.log(
        '${c.passed ? "[PASS]" : "[FAIL]"} ${c.name} :: ${c.detail}',
        c.passed ? 0xFF00FF9C : 0xFFFF4D6D,
      );
    }
    e.log(
      'SELFTEST SUMMARY: $passed/${res.length} PASSED',
      passed == res.length ? 0xFF00FF9C : 0xFFFF4D6D,
    );
    setState(() {});
  }

  void _executeCommand(String raw) {
    final cmd = raw.trim();
    if (cmd.isEmpty) return;
    _cmdCtrl.clear();
    final e = widget.engine;
    e.log('> $cmd', 0xFF00F0FF);

    final parts = cmd.toLowerCase().split(RegExp(r'\s+'));
    final op = parts.first;
    switch (op) {
      case 'help' || '?':
        e.log(
          'Commands: status | pause | method ict|smc | style scalping|intraday|swing | speed <1-60> | flatten | selftest | wizard',
          0xFF8A93A6,
        );
      case 'status':
        final eq = (e.account['equity'] as num?)?.toDouble() ?? 0.0;
        e.log(
          'STATUS | mode=${e.mode} | method=${e.method} | style=${e.style} (${e.styleMeta.execTf}/${e.styleMeta.midTf}/${e.styleMeta.htfTf}) | pairs=${e.syms.length} | armed=${e.activeSetups().length} | open=${e.positions.length} | eq=${eq.toStringAsFixed(2)}',
          0xFFE6EDF3,
        );
      case 'pause' || 'p':
        e.togglePause();
      case 'method' || 'm':
        final arg = parts.length > 1
            ? parts[1]
            : (e.method == 'ict_sb' ? 'smc' : 'ict_sb');
        e.switchMethod(arg);
      case 'style' || 't':
        final arg = parts.length > 1
            ? parts[1]
            : styleOrder[(styleOrder.indexOf(e.style) + 1) % styleOrder.length];
        e.switchStyle(arg);
      case 'speed':
        if (parts.length > 1) {
          final v = double.tryParse(parts[1]);
          if (v != null) {
            e.setSimSpeed(v);
          } else {
            e.log('Usage: speed <1..60>', 0xFFFFD23F);
          }
        } else {
          e.log('Current SIM speed: x${e.feed?.speed.toStringAsFixed(0) ?? "N/A"}', 0xFF00F0FF);
        }
      case 'flatten' || 'x':
        e.flattenAll();
      case 'selftest' || 'test':
        _runSelftest();
      case 'wizard':
        widget.onRelaunchWizard();
      case 'clear':
        e.logs.clear();
        setState(() {});
      default:
        e.log('Unknown command "$op". Type "help".', 0xFFFF9F43);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final logs = e.logs.reversed.toList();

    return Column(
      children: [
        // Quick Controls Strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _chipBtn('--selftest', NeonColors.up, _runSelftest),
              if (e.mode == 'sim') ...[
                const SizedBox(width: 6),
                _chipBtn('SIM x1', NeonColors.cyan, () => e.setSimSpeed(1)),
                const SizedBox(width: 4),
                _chipBtn('SIM x12', NeonColors.cyan, () => e.setSimSpeed(12)),
                const SizedBox(width: 4),
                _chipBtn('SIM x30', NeonColors.cyan, () => e.setSimSpeed(30)),
                const SizedBox(width: 4),
                _chipBtn('SIM x60', NeonColors.magenta, () => e.setSimSpeed(60)),
              ],
              const SizedBox(width: 6),
              _chipBtn('SETUP WIZARD', NeonColors.amber, widget.onRelaunchWizard),
            ],
          ),
        ),
        const SizedBox(height: 6),

        // Console output
        Expanded(
          child: TerminalPanel(
            title:
                'N3ON CLI ENGINE LOG (${e.logs.length} lines · ${e.styleMeta.execTf}/${e.styleMeta.midTf}/${e.styleMeta.htfTf})',
            borderColor: NeonColors.cyan,
            padding: const EdgeInsets.all(6),
            child: ListView.builder(
              reverse: true,
              itemCount: logs.length,
              itemBuilder: (_, i) {
                final entry = logs[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.5),
                  child: RichText(
                    text: TextSpan(
                      children: [
                        TextSpan(
                          text: '[NY ${entry.nyTime}] ',
                          style: mono(size: 10, color: NeonColors.dim),
                        ),
                        TextSpan(
                          text: entry.message,
                          style: mono(
                            size: 10.5,
                            color: Color(entry.colorHex),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),

        // Interactive CLI prompt
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 36,
                child: TextField(
                  controller: _cmdCtrl,
                  onSubmitted: _executeCommand,
                  style: mono(size: 12, color: NeonColors.up),
                  decoration: InputDecoration(
                    prefixText: 'n3on> ',
                    prefixStyle: mono(
                      size: 12,
                      color: NeonColors.cyan,
                      weight: FontWeight.w900,
                    ),
                    hintText: 'help | selftest | speed 30 | method smc',
                    hintStyle: mono(size: 10.5, color: NeonColors.dim),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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
            SizedBox(
              height: 36,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: NeonColors.cyan,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => _executeCommand(_cmdCtrl.text),
                child: Text(
                  'RUN',
                  style: mono(size: 11, color: Colors.black, weight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _chipBtn(String label, Color col, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: col.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: col.withValues(alpha: 0.7)),
        ),
        child: Text(
          label,
          style: mono(size: 10, color: col, weight: FontWeight.w800),
        ),
      ),
    );
  }
}

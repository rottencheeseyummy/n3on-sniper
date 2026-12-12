import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/trading_engine.dart';
import '../../models/config_models.dart';
import 'theme.dart';
import 'widgets/header_panel.dart';
import 'widgets/market_watch_tab.dart';
import 'widgets/news_tab.dart';
import 'widgets/setups_positions_tab.dart';
import 'widgets/terminal_tab.dart';
import 'wizard_screen.dart';

/// Main Live N3ON SNIPER Terminal Dashboard for Android.
/// Includes the 3-row animated header, touch-friendly CLI Hotkey bar ([P] [N] [M] [T] [X]),
/// and 4 specialized mobile terminal tabs.

class DashboardScreen extends StatefulWidget {
  final TradingEngine engine;
  final Map<String, dynamic> baseCfg;

  const DashboardScreen({
    super.key,
    required this.engine,
    required this.baseCfg,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _tab = 0;
  int _frame = 0;
  Timer? _animTimer;

  @override
  void initState() {
    super.initState();
    widget.engine.addListener(_onEngineUpdate);
    _animTimer = Timer.periodic(const Duration(milliseconds: 450), (_) {
      if (mounted) setState(() => _frame++);
    });
  }

  void _onEngineUpdate() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _animTimer?.cancel();
    widget.engine.removeListener(_onEngineUpdate);
    widget.engine.dispose();
    super.dispose();
  }

  void _confirmFlatten() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NeonColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: NeonColors.down, width: 1.5),
        ),
        title: Text(
          'FLATTEN ALL POSITIONS?',
          style: mono(size: 13, color: NeonColors.down, weight: FontWeight.w900),
        ),
        content: Text(
          'Close all ${widget.engine.positions.length} open N3ON position(s) and cancel all armed setups immediately?',
          style: mono(size: 11.5, color: NeonColors.text),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('CANCEL', style: mono(size: 11, color: NeonColors.muted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: NeonColors.down,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              widget.engine.flattenAll();
            },
            child: Text(
              'FLATTEN NOW',
              style: mono(size: 11, color: Colors.white, weight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  void _relaunchWizard() {
    widget.engine.stopEngine();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => WizardScreen(baseCfg: widget.baseCfg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final nextMethod = e.method == 'ict_sb' ? 'smc' : 'ict_sb';
    final nextStyle =
        styleOrder[(styleOrder.indexOf(e.style) + 1) % styleOrder.length];

    return Scaffold(
      backgroundColor: NeonColors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Column(
            children: [
              // Animated Header
              HeaderPanel(engine: e, frame: _frame),
              const SizedBox(height: 6),

              // Touch CLI Hotkey Action Strip (mirrors Q / P / N / M / T / X)
              SizedBox(
                height: 30,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _hotkey(
                      '[P]',
                      e.paused ? 'RESUME' : 'PAUSE',
                      e.paused ? NeonColors.up : NeonColors.amber,
                      e.togglePause,
                    ),
                    const SizedBox(width: 5),
                    _hotkey(
                      '[M]',
                      nextMethod == 'smc' ? '-> SMC' : '-> ICT SB',
                      Color(methodsMap[nextMethod]!.accentHex),
                      () => e.switchMethod(nextMethod),
                    ),
                    const SizedBox(width: 5),
                    _hotkey(
                      '[T]',
                      '-> ${stylesMap[nextStyle]!.tag}',
                      Color(stylesMap[nextStyle]!.accentHex),
                      () => e.switchStyle(nextStyle),
                    ),
                    const SizedBox(width: 5),
                    _hotkey(
                      '[X]',
                      'FLATTEN',
                      NeonColors.down,
                      _confirmFlatten,
                    ),
                    const SizedBox(width: 5),
                    _hotkey(
                      '[W]',
                      'MODE',
                      NeonColors.muted,
                      _relaunchWizard,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // Active Tab Content
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    MarketWatchTab(engine: e, frame: _frame),
                    SetupsPositionsTab(engine: e),
                    NewsTab(engine: e),
                    TerminalTab(
                      engine: e,
                      baseCfg: widget.baseCfg,
                      onRelaunchWizard: _relaunchWizard,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: NeonColors.surface,
          border: Border(top: BorderSide(color: NeonColors.border)),
        ),
        child: BottomNavigationBar(
          currentIndex: _tab,
          onTap: (i) => setState(() => _tab = i),
          type: BottomNavigationBarType.fixed,
          backgroundColor: NeonColors.surface,
          selectedItemColor: NeonColors.cyan,
          unselectedItemColor: NeonColors.dim,
          selectedLabelStyle: mono(size: 10, weight: FontWeight.w800),
          unselectedLabelStyle: mono(size: 10),
          items: [
            const BottomNavigationBarItem(
              icon: Icon(Icons.radar, size: 19),
              label: 'WATCH',
            ),
            BottomNavigationBarItem(
              icon: Badge(
                isLabelVisible:
                    e.activeSetups().isNotEmpty || e.positions.isNotEmpty,
                label: Text(
                  '${e.activeSetups().length + e.positions.length}',
                  style: mono(size: 9, color: Colors.black, weight: FontWeight.w900),
                ),
                backgroundColor: NeonColors.up,
                child: const Icon(Icons.bolt, size: 19),
              ),
              label: 'TRADES',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.newspaper, size: 19),
              label: 'NEWS',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.terminal, size: 19),
              label: 'CLI',
            ),
          ],
        ),
      ),
    );
  }

  Widget _hotkey(String key, String label, Color col, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: col.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: col.withValues(alpha: 0.65)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$key ',
              style: mono(size: 10, color: col, weight: FontWeight.w900),
            ),
            Text(
              label,
              style: mono(size: 10, color: NeonColors.text, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

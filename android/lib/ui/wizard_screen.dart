import 'package:flutter/material.dart';
import '../core/mt5_bridge_client.dart';
import '../core/trading_engine.dart';
import '../models/config_models.dart';
import 'dashboard_screen.dart';
import 'theme.dart';

/// 3-Step N3ON SNIPER Launch Wizard:
///   Step 0: Engine Mode (On-Device Standalone SIM vs Windows MT5 Remote Bridge)
///   Step 1/2: Trading Method (ICT Silver Bullet vs Smart Money Concept)
///   Step 2/2: Trading Style (Scalping / Intraday / Swing + SMC recommendation prompt)

class WizardScreen extends StatefulWidget {
  final Map<String, dynamic> baseCfg;

  const WizardScreen({super.key, required this.baseCfg});

  @override
  State<WizardScreen> createState() => _WizardScreenState();
}

class _WizardScreenState extends State<WizardScreen> {
  int _step = 0; // 0 = Mode, 1 = Method, 2 = Style
  String _mode = 'sim';
  String _method = 'ict_sb';
  String _style = 'scalping';

  final TextEditingController _bridgeUrlCtrl =
      TextEditingController(text: 'http://192.168.1.100:8765');
  final TextEditingController _bridgeTokenCtrl = TextEditingController();
  bool _testingBridge = false;
  String? _bridgeStatus;
  bool _bridgeOk = false;

  @override
  void initState() {
    super.initState();
    _method = normalizeMethod(widget.baseCfg['method']?.toString());
    _style = normalizeStyle(widget.baseCfg['style']?.toString());
  }

  @override
  void dispose() {
    _bridgeUrlCtrl.dispose();
    _bridgeTokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _testBridge() async {
    setState(() {
      _testingBridge = true;
      _bridgeStatus = 'Testing connection...';
      _bridgeOk = false;
    });
    final client = Mt5BridgeClient(
      baseUrl: _bridgeUrlCtrl.text.trim(),
      token: _bridgeTokenCtrl.text.trim(),
    );
    final res = await client.ping();
    if (!mounted) return;
    setState(() {
      _testingBridge = false;
      _bridgeOk = res.$1;
      _bridgeStatus = res.$2;
    });
  }

  void _launch({String? overrideMethod}) {
    final finalMethod = overrideMethod ?? _method;
    final bridge = _mode == 'remote_mt5'
        ? Mt5BridgeClient(
            baseUrl: _bridgeUrlCtrl.text.trim(),
            token: _bridgeTokenCtrl.text.trim(),
          )
        : null;

    final engine = TradingEngine(
      baseCfg: widget.baseCfg,
      mode: _mode,
      method: finalMethod,
      style: _style,
      bridge: bridge,
    );
    engine.start();

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => DashboardScreen(
          engine: engine,
          baseCfg: widget.baseCfg,
        ),
      ),
    );
  }

  void _handleFinishStyle() {
    if (_style == 'swing' && _method == 'ict_sb') {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: NeonColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: const BorderSide(color: NeonColors.up, width: 1.5),
          ),
          title: Text(
            'SWING RECOMMENDATION',
            style: mono(size: 14, color: NeonColors.up, weight: FontWeight.w800),
          ),
          content: Text(
            'Smart Money Concept (SMC) is strongly recommended for Swing Trading (H4/D1/W1 Macro ERL, OB POI refinement, XAUUSD auto-excluded).\n\nSwitch method to SMC now?',
            style: mono(size: 12, color: NeonColors.text),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _launch(overrideMethod: 'ict_sb');
              },
              child: Text(
                'KEEP ICT SB',
                style: mono(size: 11, color: NeonColors.muted),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: NeonColors.up,
                foregroundColor: Colors.black,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _launch(overrideMethod: 'smc');
              },
              child: Text(
                'SWITCH TO SMC',
                style: mono(size: 11, color: Colors.black, weight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
      return;
    }
    _launch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NeonColors.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Banner
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NeonColors.surface,
                  border: Border.all(color: NeonColors.cyan, width: 1.5),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '◢◤ N3ON//SNIPER ',
                          style: mono(
                            size: 18,
                            color: NeonColors.cyan,
                            weight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const NeonBadge(
                          text: 'ANDROID',
                          bg: NeonColors.magenta,
                          fg: Colors.black,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Dual-Method (ICT Silver Bullet & SMC) Terminal Auto-Trader',
                      style: mono(size: 11, color: NeonColors.muted),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _stepPill(0, 'MODE'),
                        const SizedBox(width: 6),
                        _stepPill(1, '1/2 METHOD'),
                        const SizedBox(width: 6),
                        _stepPill(2, '2/2 STYLE'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Body
              Expanded(
                child: SingleChildScrollView(
                  child: _step == 0
                      ? _buildModeStep()
                      : (_step == 1 ? _buildMethodStep() : _buildStyleStep()),
                ),
              ),

              const SizedBox(height: 10),
              // Navigation footer
              Row(
                children: [
                  if (_step > 0)
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: NeonColors.border),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () => setState(() => _step--),
                        child: Text(
                          '< BACK',
                          style: mono(size: 12, color: NeonColors.muted),
                        ),
                      ),
                    ),
                  if (_step > 0) const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _step == 2
                            ? NeonColors.up
                            : NeonColors.cyan,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () {
                        if (_step == 0) {
                          if (_mode == 'remote_mt5') {
                            _launch();
                          } else {
                            setState(() => _step = 1);
                          }
                        } else if (_step == 1) {
                          setState(() => _step = 2);
                        } else {
                          _handleFinishStyle();
                        }
                      },
                      child: Text(
                        _step == 0 && _mode == 'remote_mt5'
                            ? 'CONNECT TO MT5 BRIDGE >'
                            : (_step == 2
                                ? 'LAUNCH N3ON TERMINAL >'
                                : 'NEXT STEP >'),
                        style: mono(
                          size: 12,
                          color: Colors.black,
                          weight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepPill(int idx, String label) {
    final active = _step == idx;
    final done = _step > idx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: active
            ? NeonColors.cyan
            : (done ? NeonColors.up.withValues(alpha: 0.2) : NeonColors.surfaceAlt),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: active
              ? NeonColors.cyan
              : (done ? NeonColors.up : NeonColors.border),
        ),
      ),
      child: Text(
        label,
        style: mono(
          size: 10,
          color: active
              ? Colors.black
              : (done ? NeonColors.up : NeonColors.dim),
          weight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildModeStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _selectableCard(
          selected: _mode == 'sim',
          accent: NeonColors.cyan,
          badge: 'STANDALONE · NO PC NEEDED',
          title: '[1] ON-DEVICE SIM + LIVE NEWS ENGINE',
          subtitle:
              'Runs all 30 pairs (XAUUSD + 28 FX + XAGUSD), ICT Silver Bullet & SMC strategies, paper execution & live ForexFactory/RSS news directly on Android.',
          bullets: const [
            '100% native ARM64 engine — zero Python/PC required',
            'Accelerated NY clock (x12 default, adjustable x1..x60)',
            'Real ForexFactory weekly calendar & FXStreet/Investing RSS',
          ],
          onTap: () => setState(() => _mode = 'sim'),
        ),
        const SizedBox(height: 10),
        _selectableCard(
          selected: _mode == 'remote_mt5',
          accent: NeonColors.magenta,
          badge: 'LIVE / PAPER MT5',
          title: '[2] WINDOWS MT5 REMOTE BRIDGE (LAN / VPS)',
          subtitle:
              'Connects to your Windows PC running android/bridge/run_bridge.bat alongside MetaTrader 5 for real live MT5 monitoring & hotkey control.',
          bullets: const [
            'Streams live MT5 ticks, armed setups, open positions & logs',
            'Remote hotkeys: Pause, Switch Method/Style, Flatten All',
            'Zero changes required to your root run.bat or config.json',
          ],
          onTap: () => setState(() => _mode = 'remote_mt5'),
        ),
        if (_mode == 'remote_mt5') ...[
          const SizedBox(height: 10),
          TerminalPanel(
            title: 'MT5 BRIDGE CONNECTION',
            borderColor: NeonColors.magenta,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _bridgeUrlCtrl,
                  style: mono(size: 12, color: NeonColors.text),
                  decoration: InputDecoration(
                    labelText: 'PC Bridge URL (e.g. http://192.168.1.100:8765)',
                    labelStyle: mono(size: 11, color: NeonColors.muted),
                    enabledBorder: const OutlineInputBorder(
                      borderSide: BorderSide(color: NeonColors.border),
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderSide: BorderSide(color: NeonColors.magenta),
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _bridgeTokenCtrl,
                  style: mono(size: 12, color: NeonColors.text),
                  decoration: InputDecoration(
                    labelText: 'Optional Security Token (N3ON_BRIDGE_TOKEN)',
                    labelStyle: mono(size: 11, color: NeonColors.muted),
                    enabledBorder: const OutlineInputBorder(
                      borderSide: BorderSide(color: NeonColors.border),
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderSide: BorderSide(color: NeonColors.magenta),
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: NeonColors.surfaceAlt,
                        side: const BorderSide(color: NeonColors.cyan),
                      ),
                      onPressed: _testingBridge ? null : _testBridge,
                      child: Text(
                        _testingBridge ? 'TESTING...' : 'TEST BRIDGE',
                        style: mono(size: 11, color: NeonColors.cyan),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (_bridgeStatus != null)
                      Expanded(
                        child: Text(
                          _bridgeStatus!,
                          style: mono(
                            size: 11,
                            color: _bridgeOk ? NeonColors.up : NeonColors.amber,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMethodStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final key in ['ict_sb', 'smc']) ...[
          _selectableCard(
            selected: _method == key,
            accent: Color(methodsMap[key]!.accentHex),
            badge: methodsMap[key]!.styleRec,
            title: '[${methodsMap[key]!.code}] ${methodsMap[key]!.name}',
            subtitle: methodsMap[key]!.tagline,
            bullets: methodsMap[key]!.highlights,
            onTap: () => setState(() => _method = key),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildStyleStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final key in styleOrder) ...[
          _selectableCard(
            selected: _style == key,
            accent: Color(stylesMap[key]!.accentHex),
            badge:
                '${stylesMap[key]!.execTf}/${stylesMap[key]!.midTf}/${stylesMap[key]!.htfTf} · ${stylesMap[key]!.holdLabel}',
            title: '[${stylesMap[key]!.code}] ${stylesMap[key]!.name}',
            subtitle: stylesMap[key]!.tagline,
            bullets: stylesMap[key]!.highlights,
            onTap: () => setState(() => _style = key),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _selectableCard({
    required bool selected,
    required Color accent,
    required String badge,
    required String title,
    required String subtitle,
    required List<String> bullets,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.11)
              : NeonColors.surface,
          border: Border.all(
            color: selected ? accent : NeonColors.border,
            width: selected ? 1.8 : 1.0,
          ),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: selected ? accent : NeonColors.dim,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: mono(
                      size: 13,
                      color: selected ? accent : NeonColors.text,
                      weight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            NeonBadge(
              text: badge,
              bg: accent.withValues(alpha: 0.2),
              fg: accent,
              fontSize: 9.5,
            ),
            const SizedBox(height: 6),
            Text(subtitle, style: mono(size: 11, color: NeonColors.text)),
            const SizedBox(height: 6),
            for (final b in bullets)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '  ▸ $b',
                  style: mono(size: 10.5, color: NeonColors.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../models/config_models.dart';
import '../models/trading_models.dart';
import 'ict.dart';
import 'mt5_bridge_client.dart';
import 'news_service.dart';
import 'paper_executor.dart';
import 'risk_manager.dart';
import 'sessions.dart';
import 'sim_feed.dart';
import 'strategy_base.dart';
import 'strategy_ict.dart';
import 'strategy_smc.dart';

/// Main N3ON SNIPER Android Trading Engine.
/// Supports:
///   1) Standalone On-Device SIM Mode (30 pairs, ICT SB + SMC, Scalping/Intraday/Swing, real news)
///   2) Remote Windows MT5 Bridge Mode (live/paper MT5 sync + remote hotkey controls)

class TradingEngine extends ChangeNotifier {
  final Map<String, dynamic> baseCfg;
  String mode; // 'sim' | 'remote_mt5'
  String method; // 'ict_sb' | 'smc'
  String style; // 'scalping' | 'intraday' | 'swing'

  late Map<String, dynamic> cfg;
  late StyleProfile styleMeta;
  MethodMeta get methodMeta => methodsMap[method]!;
  Map<String, dynamic> get stratCfg =>
      cfg[methodMeta.configSection] as Map<String, dynamic>? ?? {};

  SimFeed? feed;
  PaperExecutor? executor;
  late SessionClock clock;
  late BaseStrategy strategy;
  late RiskManager risk;
  late NewsService news;
  Mt5BridgeClient? bridge;

  final Map<String, SymState> allSyms = {};
  final Map<String, SymState> syms = {};
  final List<String> excludedSyms = [];

  final Map<String, Setup> setups = {};
  final Set<String> _seenSetups = {};
  final Queue<String> _queue = Queue<String>();
  final Set<String> _queued = {};

  final List<LogEntry> logs = [];
  final List<TickStreamItem> stream = [];
  List<Position> positions = [];
  Map<String, dynamic> account = {};
  Map<String, dynamic> status = {};
  DayStats dayStats = const DayStats(pnl: 0, wins: 0, losses: 0, trades: 0);

  bool paused = false;
  bool halted = false;
  bool showNews = true;
  bool linkDown = false;
  bool algoOff = false;
  bool isRunning = false;

  String? _dayKey;
  double dayStartEquity = 10000.0;
  double dayStartUtc = 0.0;
  int? _curBarKey;
  String? _curWindow;

  int ticksTotal = 0;
  double tps = 0.0;
  int _tpsCount = 0;
  double _tpsWall = 0.0;
  double loopMs = 0.0;
  int setupsToday = 0;
  int tradesToday = 0;
  double _remoteNowUtc = 0.0;

  Timer? _loopTimer;
  bool _stepping = false;

  TradingEngine({
    required this.baseCfg,
    required this.mode,
    required String method,
    required String style,
    this.bridge,
  })  : method = normalizeMethod(method),
        style = normalizeStyle(style) {
    final applied = applyStyleConfig(baseCfg, this.style);
    cfg = applied.cfg;
    styleMeta = applied.profile;
    clock = SessionClock(cfg);
    risk = RiskManager(cfg);
    strategy = _createStrategy(this.method, cfg, clock);
    news = NewsService(cfg, log);

    if (mode == 'sim') {
      feed = SimFeed(cfg, historyDays: 4);
      executor = PaperExecutor(feed!, cfg, log);
      for (final s in feed!.symbols) {
        allSyms[s] = SymState(sym: s, spec: feed!.specs[s]!);
      }
      _applySymbolFilter();
      account = executor!.account();
      status = feed!.status();
      dayStartEquity = (account['equity'] as num?)?.toDouble() ?? 10000.0;
      dayStartUtc = clock.nyMidnightUtc(now());
      _dayKey = clock.dayKey(now());
      for (final s in syms.keys) {
        _enqueue(s);
      }
    } else {
      _remoteNowUtc = DateTime.now().millisecondsSinceEpoch / 1000.0;
      status = {'connected': false, 'ping_ms': 0.0, 'company': 'MT5 BRIDGE'};
      account = {
        'login': 'BRIDGE',
        'server': 'LAN',
        'currency': 'USD',
        'balance': 0.0,
        'equity': 0.0,
        'profit': 0.0,
      };
    }

    log(
      'N3ON SNIPER Android online | method ${methodMeta.name} | style ${styleMeta.name} (${styleMeta.execTf}/${styleMeta.midTf}/${styleMeta.htfTf}) | mode ${mode.toUpperCase()}',
      methodMeta.accentHex,
    );
    if (excludedSyms.isNotEmpty) {
      log(
        '${styleMeta.shortName} filter: excluded ${excludedSyms.join(", ")} (scanning ${syms.length}/${allSyms.length} pairs)',
        0xFFFFD23F,
      );
    }
    if (this.style == 'swing' && this.method == 'ict_sb') {
      log(
        'TIP: Smart Money Concept (SMC) is recommended for SWING (tap M to switch live)',
        0xFFFFD23F,
      );
    }
  }

  static BaseStrategy _createStrategy(
    String methodKey,
    Map<String, dynamic> cfg,
    SessionClock clock,
  ) {
    return methodKey == 'smc'
        ? SmcStrategy(cfg, clock)
        : IctSilverBulletStrategy(cfg, clock);
  }

  void _applySymbolFilter() {
    syms.clear();
    excludedSyms.clear();
    for (final entry in allSyms.entries) {
      if (isSymbolExcluded(entry.key, styleMeta.excludeSymbols)) {
        excludedSyms.add(entry.key);
      } else {
        syms[entry.key] = entry.value;
      }
    }
  }

  double now() {
    if (mode == 'sim' && feed != null) return feed!.nowUtc();
    return _remoteNowUtc > 0
        ? _remoteNowUtc
        : DateTime.now().millisecondsSinceEpoch / 1000.0;
  }

  void log(String msg, int colorHex) {
    final ts = clock.formatNyHms(now());
    logs.add(LogEntry(nyTime: ts, message: msg, colorHex: colorHex));
    if (logs.length > 400) {
      logs.removeRange(0, logs.length - 400);
    }
  }

  void _enqueue(String s) {
    if (_queued.add(s)) {
      _queue.addLast(s);
    }
  }

  List<Setup> activeSetups([String? sym]) {
    return setups.values
        .where((su) =>
            (su.status == 'ARMED' || su.status == 'PENDING') &&
            (sym == null || su.symbol == sym))
        .toList();
  }

  List<Setup> recentSetups() {
    final list = setups.values.toList()
      ..sort((a, b) => b.created.compareTo(a.created));
    return list.take(30).toList();
  }

  void start() {
    if (isRunning) return;
    isRunning = true;
    _tpsWall = DateTime.now().millisecondsSinceEpoch / 1000.0;
    news.start();

    final pollMs = mode == 'sim'
        ? math.max(250, (cfg['poll_interval_ms'] as num?)?.toInt() ?? 250)
        : 600;
    _loopTimer?.cancel();
    _loopTimer = Timer.periodic(Duration(milliseconds: pollMs), (_) {
      if (mode == 'sim') {
        _stepSim();
      } else {
        _stepRemote();
      }
    });
    notifyListeners();
  }

  void stopEngine() {
    isRunning = false;
    _loopTimer?.cancel();
    _loopTimer = null;
    news.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    stopEngine();
    super.dispose();
  }

  // ------------------------------------------------------------------ Hotkeys
  void togglePause() {
    if (mode == 'remote_mt5') {
      bridge?.sendCommand('toggle_pause');
      return;
    }
    paused = !paused;
    log(
      paused ? 'AUTO-TRADING PAUSED (signals still scanning)' : 'AUTO-TRADING RESUMED',
      paused ? 0xFFFFD23F : 0xFF00FF9C,
    );
    notifyListeners();
  }

  void toggleNews() {
    showNews = !showNews;
    if (mode == 'remote_mt5') {
      bridge?.sendCommand('toggle_news');
    }
    notifyListeners();
  }

  void switchMethod(String nextMethod) {
    final m = normalizeMethod(nextMethod);
    if (mode == 'remote_mt5') {
      bridge?.sendCommand('switch_method', payload: {'method': m});
      return;
    }
    if (m == method) return;
    method = m;
    strategy = _createStrategy(method, cfg, clock);
    for (final su in activeSetups()) {
      su.status = 'CANCELLED';
      su.note = 'method switched';
      su.ended = now();
    }
    for (final s in syms.keys) {
      _enqueue(s);
    }
    log('SWITCHED METHOD -> ${methodMeta.name}', methodMeta.accentHex);
    notifyListeners();
  }

  void switchStyle(String nextStyle) {
    final st = normalizeStyle(nextStyle);
    if (mode == 'remote_mt5') {
      bridge?.sendCommand('switch_style', payload: {'style': st});
      return;
    }
    if (st == style) return;
    style = st;
    final applied = applyStyleConfig(baseCfg, style);
    cfg = applied.cfg;
    styleMeta = applied.profile;
    risk = RiskManager(cfg);
    strategy = _createStrategy(method, cfg, clock);
    _applySymbolFilter();
    for (final su in activeSetups()) {
      su.status = 'CANCELLED';
      su.note = 'style switched';
      su.ended = now();
    }
    _queue.clear();
    _queued.clear();
    for (final s in syms.keys) {
      syms[s]!.midKey = -1;
      syms[s]!.htfKey = -1;
      _enqueue(s);
    }
    final excl = excludedSyms.isNotEmpty
        ? ' | excluded: ${excludedSyms.join(", ")}'
        : '';
    log(
      'SWITCHED STYLE -> ${styleMeta.name} (${styleMeta.execTf}/${styleMeta.midTf}/${styleMeta.htfTf})$excl',
      styleMeta.accentHex,
    );
    notifyListeners();
  }

  void setSimSpeed(double newSpeed) {
    if (feed == null) return;
    feed!.speed = newSpeed.clamp(1.0, 60.0);
    log('SIM clock speed set to x${feed!.speed.toStringAsFixed(0)}', 0xFF00F0FF);
    notifyListeners();
  }

  void flattenAll() {
    if (mode == 'remote_mt5') {
      bridge?.sendCommand('flatten');
      return;
    }
    if (executor == null) return;
    final open = executor!.positions();
    for (final p in open) {
      executor!.close(p, reason: 'FLATTEN');
    }
    for (final su in activeSetups()) {
      su.status = 'CANCELLED';
      su.note = 'flattened';
      su.ended = now();
    }
    positions = executor!.positions();
    account = executor!.account();
    log('FLATTENED ${open.length} open position(s)', 0xFFFF4D6D);
    notifyListeners();
  }

  void closePosition(int ticket) {
    if (mode == 'remote_mt5') {
      bridge?.sendCommand('close_position', payload: {'ticket': ticket});
      return;
    }
    if (executor == null) return;
    for (final p in executor!.positions()) {
      if (p.ticket == ticket) {
        executor!.close(p, reason: 'MANUAL');
        positions = executor!.positions();
        account = executor!.account();
        notifyListeners();
        return;
      }
    }
  }

  // ------------------------------------------------------------------ Stage Read
  (String label, int colorHex, bool pulsing) stageOf(String sym, double nowUtc) {
    for (final p in positions) {
      if (p.symbol == sym) {
        final arrow = p.direction > 0 ? '▲' : '▼';
        final rStr = '${p.r >= 0 ? "+" : ""}${p.r.toStringAsFixed(1)}R';
        return (
          'IN TRADE $arrow $rStr',
          p.pnl >= 0 ? 0xFF00FF9C : 0xFFFF4D6D,
          false,
        );
      }
    }
    final bo = news.blackout(sym, nowUtc);
    if (bo != null) {
      final mins = (bo.t - nowUtc) / 60.0;
      final when = mins > 0 ? 'in ${mins.round()}m' : '+${(-mins).round()}m';
      return ('NEWS LOCK ${bo.ccy} $when', 0xFFFFD23F, true);
    }
    final arm = activeSetups(sym);
    if (arm.isNotEmpty) {
      final su = arm.last;
      final tag = switch (su.model) {
        'SILVER BULLET' => 'SB',
        'ICT SNIPER' => 'SNP',
        'ICT SWING' => 'SWG',
        'SNIPER OFF-KZ' => 'OFF',
        'SMC CHoCH' => 'CHoCH',
        'SMC BOS' => 'BOS',
        _ => su.model.split(' ').first,
      };
      return (
        'ARMED ${su.direction > 0 ? "▲" : "▼"} ${su.grade} $tag',
        0xFF00F0FF,
        true,
      );
    }
    final st = syms[sym];
    if (st == null) return ('SCANNING', 0xFF5F6B7A, false);
    if (st.raidUntil > nowUtc && st.raidText.isNotEmpty) {
      return (st.raidText, 0xFFFFD23F, false);
    }
    final col = switch (st.an.stage) {
      'SWEPT' || 'OB_WAIT' => 0xFFFFD23F,
      'MSS' => 0xFFFF3DF2,
      'CHOCH' => 0xFF00F0FF,
      'BOS' => 0xFF7A5CFF,
      'MSS_WEAK' => 0xFFC77DFF,
      _ => 0xFF5F6B7A,
    };
    return (st.an.stage, col, false);
  }

  // ------------------------------------------------------------------ SIM Step
  void _stepSim() {
    if (_stepping || feed == null || executor == null) return;
    _stepping = true;
    final sw = Stopwatch()..start();
    try {
      final nowUtc = feed!.nowUtc();
      final wall = DateTime.now().millisecondsSinceEpoch / 1000.0;

      // Day rollover check
      final dk = clock.dayKey(nowUtc);
      if (dk != _dayKey) {
        _dayKey = dk;
        dayStartUtc = clock.nyMidnightUtc(nowUtc);
        dayStartEquity = (account['equity'] as num?)?.toDouble() ?? 10000.0;
        halted = false;
        setupsToday = 0;
        tradesToday = 0;
        log('NEW NY DAY $dk | start equity ${dayStartEquity.toStringAsFixed(2)}', 0xFF00F0FF);
      }

      // Session transition log
      final sess = clock.classify(nowUtc);
      final wName = sess.window?.name ?? 'OFF-KZ';
      if (wName != _curWindow) {
        _curWindow = wName;
        if (sess.kind == 'SB') {
          log('SILVER BULLET WINDOW OPEN: $wName (${sess.window!.label()} NY)', 0xFFFF3DF2);
        } else if (sess.kind == 'KZ') {
          log('KILLZONE ACTIVE: $wName (${sess.window!.label()} NY)', 0xFF00F0FF);
        }
      }

      // 1. Poll ticks for every active symbol
      final ticks = <String, Tick>{};
      final nyHms = clock.formatNyHms(nowUtc);
      for (final entry in syms.entries) {
        final s = entry.key;
        final st = entry.value;
        final prev = st.tick;
        final tk = feed!.tick(s);
        ticks[s] = tk;
        st.tick = tk;

        if (prev != null && tk.bid != prev.bid) {
          final delta = tk.bid - prev.bid;
          st.lastMove = delta > 0 ? 1 : -1;
          st.lastDelta = delta / st.spec.pip;
          st.flashUntil = wall + 0.65;
          st.moves++;
          ticksTotal++;
          _tpsCount++;

          final read = _tickNote(st, tk, nowUtc);
          stream.insert(
            0,
            TickStreamItem(
              nyTime: nyHms,
              symbol: s,
              bid: tk.bid,
              digits: st.spec.digits,
              move: st.lastMove,
              deltaPips: st.lastDelta,
              note: read.$1,
              noteColorHex: read.$2,
            ),
          );
          if (stream.length > 120) {
            stream.removeRange(120, stream.length);
          }
        }
      }

      // Update TPS
      if (wall - _tpsWall >= 1.0) {
        tps = _tpsCount / (wall - _tpsWall);
        _tpsCount = 0;
        _tpsWall = wall;
      }

      // 2. Feed ticks to paper executor & update positions/account
      executor!.onTicks(ticks);
      positions = executor!.positions();
      account = executor!.account();
      dayStats = executor!.dayStats(dayStartUtc);

      // Daily loss halt check
      final eq = (account['equity'] as num?)?.toDouble() ?? dayStartEquity;
      final lossLimitPct =
          (cfg['risk']?['daily_loss_limit_pct'] as num?)?.toDouble() ?? 4.0;
      if (!halted &&
          dayStartEquity > 0 &&
          ((eq - dayStartEquity) / dayStartEquity) * 100.0 <= -lossLimitPct) {
        halted = true;
        log('DAILY LOSS LIMIT HIT (-${lossLimitPct.toStringAsFixed(1)}%) — new entries halted', 0xFFFF4D6D);
      }

      // 3. Re-enqueue symbols whenever a new exec bar closes
      final execSec = tfSeconds[styleMeta.execTf] ?? 60;
      final barKey = nowUtc.toInt() ~/ execSec;
      if (barKey != _curBarKey) {
        _curBarKey = barKey;
        for (final s in syms.keys) {
          _enqueue(s);
        }
      }

      // 4. Process analysis queue (budgeted per step for smooth 60fps UI)
      final perStep = (cfg['analysis_per_step'] as num?)?.toInt() ?? 4;
      final peerBars = <String, Bars>{};
      for (final e in syms.entries) {
        if (e.value.execBars != null) peerBars[e.key] = e.value.execBars!;
      }

      for (int i = 0; i < perStep && _queue.isNotEmpty; i++) {
        final s = _queue.removeFirst();
        _queued.remove(s);
        final st = syms[s];
        if (st == null) continue;
        _analyzeSymbol(st, nowUtc, peerBars);
      }

      // 5. Check armed setups (expiry, invalidation, touch trigger)
      _processSetups(ticks, nowUtc);

      // 6. Manage open positions (BE, Partials, Trailing, Max Hold)
      _managePositions(nowUtc);
    } finally {
      sw.stop();
      loopMs = sw.elapsedMicroseconds / 1000.0;
      _stepping = false;
      notifyListeners();
    }
  }

  (String, int) _tickNote(SymState st, Tick tk, double nowUtc) {
    // Check if near armed setup
    final arm = activeSetups(st.sym);
    if (arm.isNotEmpty) {
      final su = arm.last;
      final distPips = (tk.mid - su.entry).abs() / st.spec.pip;
      return (
        'ARMED ${su.grade} ${distPips.toStringAsFixed(1)}p to entry',
        0xFF00F0FF,
      );
    }
    // Check liquidity raid
    for (final lv in st.an.levels) {
      if (lv.taken != 0.0) continue;
      if (lv.side == 'BSL' && tk.ask >= lv.price) {
        if (st.raided.add('BSL:${lv.label}')) {
          st.raidUntil = nowUtc + 120;
          st.raidText = 'RAID ${lv.label}';
        }
        return ('RAIDING ${lv.label}!', 0xFFFFD23F);
      }
      if (lv.side == 'SSL' && tk.bid <= lv.price) {
        if (st.raided.add('SSL:${lv.label}')) {
          st.raidUntil = nowUtc + 120;
          st.raidText = 'RAID ${lv.label}';
        }
        return ('RAIDING ${lv.label}!', 0xFFFFD23F);
      }
    }
    // Inside FVG or OB
    for (final g in st.an.fvgs) {
      if (tk.mid >= g.bottom && tk.mid <= g.top) {
        return ('IN ${g.direction > 0 ? "BULL" : "BEAR"} FVG', 0xFFFF3DF2);
      }
    }
    for (final ob in st.an.obs) {
      if (tk.mid >= ob.bottom && tk.mid <= ob.top) {
        return ('IN ${ob.label}', 0xFF00F0FF);
      }
    }
    // Nearest resting liquidity
    Level? nearest;
    double bestDist = double.infinity;
    for (final lv in st.an.levels) {
      if (lv.taken != 0.0) continue;
      final d = (lv.price - tk.mid).abs();
      if (d < bestDist) {
        bestDist = d;
        nearest = lv;
      }
    }
    if (nearest != null) {
      final pips = bestDist / st.spec.pip;
      return (
        '${pips.toStringAsFixed(1)}p -> ${nearest.label} (${nearest.side})',
        0xFF8A93A6,
      );
    }
    return ('${st.an.zone} scan', 0xFF5F6B7A);
  }

  void _analyzeSymbol(SymState st, double nowUtc, Map<String, Bars> peers) {
    final f = feed!;
    final execBars = f.bars(st.sym, styleMeta.execTf, 140);
    st.execBars = execBars;

    final midSec = tfSeconds[styleMeta.midTf] ?? 300;
    final midKey = nowUtc.toInt() ~/ midSec;
    if (st.midBars == null || st.midKey != midKey) {
      st.midBars = f.bars(st.sym, styleMeta.midTf, 100);
      st.midKey = midKey;
    }

    final htfSec = tfSeconds[styleMeta.htfTf] ?? 3600;
    final htfKey = nowUtc.toInt() ~/ htfSec;
    if (st.htfBars == null || st.htfKey != htfKey) {
      st.htfBars = f.bars(st.sym, styleMeta.htfTf, 80);
      st.d1Bars = f.bars(st.sym, 'D1', 20);
      st.htfKey = htfKey;
    }

    if (style == 'swing') {
      final w1Key = nowUtc.toInt() ~/ 604800;
      if (st.w1Bars == null || st.w1Key != w1Key) {
        st.w1Bars = f.bars(st.sym, 'W1', 12);
        st.w1Key = w1Key;
      }
    }

    final tk = st.tick;
    final spread = tk != null ? (tk.ask - tk.bid) : st.spec.pip;

    final res = strategy.analyze(
      sym: st.sym,
      spec: st.spec,
      execBars: execBars,
      midBars: st.midBars ?? Bars.empty,
      htfBars: st.htfBars ?? Bars.empty,
      d1Bars: st.d1Bars,
      w1Bars: st.w1Bars,
      spread: spread,
      nowUtc: nowUtc,
      peerExecBars: peers,
    );
    st.an = res.analysis;

    for (final su in res.setups) {
      if (_seenSetups.contains(su.id)) continue;
      _seenSetups.add(su.id);
      // Replace any older active setup for same symbol
      for (final old in activeSetups(su.symbol)) {
        old.status = 'REPLACED';
        old.ended = nowUtc;
      }
      setups[su.id] = su;
      setupsToday++;
      log(
        'ARMED ${su.symbol} ${su.direction > 0 ? "BUY" : "SELL"} [${su.grade}] ${su.model} @ ${su.entry.toStringAsFixed(st.spec.digits)} SL ${su.sl.toStringAsFixed(st.spec.digits)} TP ${su.tp.toStringAsFixed(st.spec.digits)} (${su.rr.toStringAsFixed(1)}R | ${su.confluences.join(", ")})',
        su.direction > 0 ? 0xFF00FF9C : 0xFFFF4D6D,
      );
    }
  }

  void _processSetups(Map<String, Tick> ticks, double nowUtc) {
    final ex = executor!;
    final eq = (account['equity'] as num?)?.toDouble() ?? 10000.0;

    for (final su in activeSetups()) {
      if (nowUtc > su.expires) {
        su.status = 'EXPIRED';
        su.ended = nowUtc;
        continue;
      }
      final tk = ticks[su.symbol];
      final st = syms[su.symbol];
      if (tk == null || st == null) continue;

      // Invalidation if price hits SL before entry
      if (su.direction > 0 && tk.bid <= su.sl) {
        su.status = 'INVALID';
        su.note = 'SL breached pre-entry';
        su.ended = nowUtc;
        continue;
      }
      if (su.direction < 0 && tk.ask >= su.sl) {
        su.status = 'INVALID';
        su.note = 'SL breached pre-entry';
        su.ended = nowUtc;
        continue;
      }

      // Missed if price already ran to 70% of TP without filling
      final tpDist = (su.tp - su.entry).abs();
      if (tpDist > 0) {
        final prog = su.direction > 0
            ? (tk.bid - su.entry) / tpDist
            : (su.entry - tk.ask) / tpDist;
        if (prog >= 0.7) {
          su.status = 'MISSED';
          su.note = 'ran to TP without retrace';
          su.ended = nowUtc;
          continue;
        }
      }

      // Touch trigger
      final touched =
          su.direction > 0 ? (tk.ask <= su.entry) : (tk.bid >= su.entry);
      if (!touched) continue;

      if (paused) {
        su.note = 'paused';
        continue;
      }
      final bo = news.blackout(su.symbol, nowUtc);
      if (bo != null) {
        su.status = 'SKIPPED';
        su.note = 'news blackout ${bo.ccy}';
        su.ended = nowUtc;
        continue;
      }
      final guard = risk.canOpen(su, positions, halted);
      if (!guard.ok) {
        su.status = 'SKIPPED';
        su.note = guard.reason;
        su.ended = nowUtc;
        continue;
      }
      final spread = tk.ask - tk.bid;
      if (!risk.spreadOk(spread, su.entry, su.sl)) {
        su.status = 'SKIPPED';
        su.note = 'spread too wide';
        su.ended = nowUtc;
        continue;
      }

      final sz = risk.size(su, st.spec, su.entry, su.sl, eq, feed!.calcPnl);
      if (sz.lots <= 0) {
        su.status = 'SKIPPED';
        su.note = sz.label;
        su.ended = nowUtc;
        continue;
      }

      final res = ex.openMarket(
        sym: su.symbol,
        direction: su.direction,
        lots: sz.lots,
        sl: su.sl,
        tp: su.tp,
        meta: {
          'grade': su.grade,
          'model': su.model,
          'style': style,
          'method': method,
          'be_done': false,
          'tp1_done': false,
          'tp2_done': false,
          'trail_r': 0,
        },
      );
      if (res.ok) {
        su.status = 'FILLED';
        su.lots = sz.lots;
        su.ended = nowUtc;
        tradesToday++;
        positions = ex.positions();
        account = ex.account();
        log(
          'OPENED #${res.ticket} ${su.symbol} ${su.direction > 0 ? "BUY" : "SELL"} ${sz.lots.toStringAsFixed(2)} lot @ ${res.price.toStringAsFixed(st.spec.digits)} [${su.grade} | risk ${sz.label}]',
          0xFF00FF9C,
        );
      } else {
        su.status = 'FAILED';
        su.note = res.message;
        su.ended = nowUtc;
      }
    }
  }

  void _managePositions(double nowUtc) {
    final ex = executor!;
    final mgmt = cfg['management'] as Map<String, dynamic>? ?? {};
    final beAtR = (mgmt['breakeven_at_r'] as num?)?.toDouble() ?? 1.0;
    final beLockR = (mgmt['be_lock_r'] as num?)?.toDouble() ?? 0.05;
    final partAtR = (mgmt['partial_at_r'] as num?)?.toDouble() ?? 1.0;
    final partPct = (mgmt['partial_pct'] as num?)?.toDouble() ?? 50.0;
    final part2AtR = (mgmt['partial2_at_r'] as num?)?.toDouble() ?? 0.0;
    final part2Pct = (mgmt['partial2_pct'] as num?)?.toDouble() ?? 0.0;
    final trailMode = (mgmt['trail_mode'] ?? 'r_step').toString();
    final trailAtR = (mgmt['trail_at_r'] as num?)?.toDouble() ?? 2.0;
    final maxHoldMin = (mgmt['max_trade_minutes'] as num?)?.toDouble() ?? 360.0;
    final protectWinners = (mgmt['protect_winners_from_time_exit'] as bool?) ?? false;

    for (final p in positions.toList()) {
      final st = syms[p.symbol] ?? allSyms[p.symbol];
      if (st == null) continue;
      final initR = p.initRisk;
      if (initR <= 0) continue;

      final curR = ((p.price - p.entry) * p.direction) / initR;
      p.r = curR;

      // 1. Breakeven
      if (p.meta['be_done'] != true && curR >= beAtR) {
        final newSl = roundPrice(p.entry + p.direction * initR * beLockR, st.spec);
        final improves = p.direction > 0 ? newSl > p.sl : newSl < p.sl;
        if (improves && ex.modifySl(p, newSl)) {
          p.meta['be_done'] = true;
          log('BE MOVED #${p.ticket} ${p.symbol} SL -> ${newSl.toStringAsFixed(st.spec.digits)} (+${beLockR}R)', 0xFF00F0FF);
        }
      }

      // 2. Partial TP1
      if (p.meta['tp1_done'] != true && partPct > 0 && curR >= partAtR) {
        final closeVol = floorVolume(p.volume * (partPct / 100.0), st.spec);
        if (closeVol >= st.spec.volMin && p.volume - closeVol >= st.spec.volMin) {
          p.meta['tp1_done'] = true;
          ex.close(p, volume: closeVol, reason: 'TP1 ${partAtR.toStringAsFixed(1)}R');
        }
      }

      // 3. Partial TP2 (Swing)
      if (p.meta['tp2_done'] != true && part2AtR > 0 && part2Pct > 0 && curR >= part2AtR) {
        final closeVol = floorVolume(p.volume * (part2Pct / 100.0), st.spec);
        if (closeVol >= st.spec.volMin && p.volume - closeVol >= st.spec.volMin) {
          p.meta['tp2_done'] = true;
          ex.close(p, volume: closeVol, reason: 'TP2 ${part2AtR.toStringAsFixed(1)}R');
        }
      }

      // 4. Trailing SL (r_step or structure)
      if (curR >= trailAtR) {
        double? candidateSl;
        if (trailMode == 'structure') {
          final spread = st.tick != null ? (st.tick!.ask - st.tick!.bid) : st.spec.pip;
          candidateSl = protectedSwingSl(
            st.midBars,
            direction: p.direction,
            sinceT: p.openTime,
            k: 2,
            bufferAtr: 0.25,
            spread: spread,
          );
        }
        candidateSl ??= p.entry + p.direction * initR * (curR.floor() - 1.0);
        final rounded = roundPrice(candidateSl, st.spec);
        final improves = p.direction > 0 ? rounded > p.sl : rounded < p.sl;
        if (improves && ex.modifySl(p, rounded)) {
          log('TRAIL SL #${p.ticket} ${p.symbol} -> ${rounded.toStringAsFixed(st.spec.digits)} (${curR.toStringAsFixed(1)}R)', 0xFF00FF9C);
        }
      }

      // 5. Max hold time exit
      final heldMin = (nowUtc - p.openTime) / 60.0;
      if (heldMin >= maxHoldMin) {
        if (!protectWinners || curR < 1.0) {
          ex.close(p, reason: 'TIME EXIT');
        }
      }
    }
    positions = ex.positions();
    account = ex.account();
  }

  // ------------------------------------------------------------------ Remote MT5 Bridge Step
  Future<void> _stepRemote() async {
    if (_stepping || bridge == null) return;
    _stepping = true;
    final sw = Stopwatch()..start();
    try {
      final data = await bridge!.fetchState();
      if (data == null) {
        linkDown = true;
        notifyListeners();
        return;
      }
      linkDown = (data['link_down'] as bool?) ?? false;
      algoOff = (data['algo_off'] as bool?) ?? false;
      paused = (data['paused'] as bool?) ?? false;
      halted = (data['halted'] as bool?) ?? false;
      method = normalizeMethod(data['method']?.toString() ?? method);
      style = normalizeStyle(data['style']?.toString() ?? style);
      styleMeta = stylesMap[style]!;
      _remoteNowUtc = (data['now_utc'] as num?)?.toDouble() ??
          DateTime.now().millisecondsSinceEpoch / 1000.0;
      dayStartEquity = (data['day_start_equity'] as num?)?.toDouble() ?? 0.0;
      ticksTotal = (data['ticks_total'] as num?)?.toInt() ?? ticksTotal;
      tps = (data['tps'] as num?)?.toDouble() ?? tps;

      if (data['account'] is Map) {
        account = Map<String, dynamic>.from(data['account'] as Map);
      }
      if (data['status'] is Map) {
        status = Map<String, dynamic>.from(data['status'] as Map);
      }
      if (data['day'] is Map) {
        final d = data['day'] as Map;
        dayStats = DayStats(
          pnl: (d['pnl'] as num?)?.toDouble() ?? 0.0,
          wins: (d['wins'] as num?)?.toInt() ?? 0,
          losses: (d['losses'] as num?)?.toInt() ?? 0,
          trades: (d['trades'] as num?)?.toInt() ?? 0,
        );
      }

      // Sync symbols
      if (data['symbols'] is List) {
        final seen = <String>{};
        for (final raw in (data['symbols'] as List)) {
          if (raw is! Map) continue;
          final s = raw['sym'].toString();
          seen.add(s);
          final digits = (raw['digits'] as num?)?.toInt() ?? 5;
          final point = math.pow(10, -digits).toDouble();
          final st = syms.putIfAbsent(
            s,
            () => SymState(
              sym: s,
              spec: Spec(
                name: s,
                broker: s,
                digits: digits,
                point: point,
                tickSize: point,
                tickValue: 1.0,
                contract: 100000.0,
                volMin: 0.01,
                volStep: 0.01,
                volMax: 500.0,
                base: s.length >= 3 ? s.substring(0, 3) : s,
                quote: s.length >= 6 ? s.substring(3, 6) : 'USD',
                pip: pipOf(digits, point),
              ),
            ),
          );
          final bid = (raw['bid'] as num?)?.toDouble();
          final ask = (raw['ask'] as num?)?.toDouble();
          if (bid != null && ask != null) {
            st.tick = Tick(bid: bid, ask: ask, t: _remoteNowUtc);
          }
          st.lastMove = (raw['last_move'] as num?)?.toInt() ?? 0;
          st.lastDelta = (raw['last_delta'] as num?)?.toDouble() ?? 0.0;
          st.an.bias = (raw['bias'] as num?)?.toInt() ?? 0;
          st.an.biasD1 = (raw['bias_d1'] as num?)?.toInt() ?? 0;
          st.an.zone = (raw['zone'] ?? '--').toString();
          st.an.atr = (raw['atr'] as num?)?.toDouble() ?? 0.0;
          st.an.dayRef = (raw['day_ref'] as num?)?.toDouble() ?? 0.0;
          st.an.stage = (raw['stage'] ?? 'SCANNING').toString();
          st.an.bestScore = (raw['best_score'] as num?)?.toInt() ?? 0;
          st.an.bestGrade = (raw['best_grade'] ?? '').toString();
        }
        syms.removeWhere((k, _) => !seen.contains(k));
      }

      // Sync positions
      if (data['positions'] is List) {
        positions = (data['positions'] as List).whereType<Map>().map((p) {
          return Position(
            ticket: (p['ticket'] as num?)?.toInt() ?? 0,
            symbol: (p['symbol'] ?? '').toString(),
            direction: (p['direction'] as num?)?.toInt() ?? 1,
            volume: (p['volume'] as num?)?.toDouble() ?? 0.0,
            entry: (p['entry'] as num?)?.toDouble() ?? 0.0,
            sl: (p['sl'] as num?)?.toDouble() ?? 0.0,
            tp: (p['tp'] as num?)?.toDouble() ?? 0.0,
            price: (p['price'] as num?)?.toDouble() ?? 0.0,
            pnl: (p['pnl'] as num?)?.toDouble() ?? 0.0,
            openTime: (p['open_time'] as num?)?.toDouble() ?? 0.0,
            meta: p['meta'] is Map
                ? Map<String, dynamic>.from(p['meta'] as Map)
                : {},
            r: (p['r'] as num?)?.toDouble() ?? 0.0,
          );
        }).toList();
      }

      // Sync setups
      if (data['setups'] is List) {
        setups.clear();
        for (final raw in (data['setups'] as List).whereType<Map>()) {
          final id = (raw['id'] ?? '').toString();
          setups[id] = Setup(
            id: id,
            symbol: (raw['symbol'] ?? '').toString(),
            direction: (raw['direction'] as num?)?.toInt() ?? 1,
            model: (raw['model'] ?? '').toString(),
            window: (raw['window'] ?? '').toString(),
            entry: (raw['entry'] as num?)?.toDouble() ?? 0.0,
            sl: (raw['sl'] as num?)?.toDouble() ?? 0.0,
            tp: (raw['tp'] as num?)?.toDouble() ?? 0.0,
            rr: (raw['rr'] as num?)?.toDouble() ?? 0.0,
            grade: (raw['grade'] ?? 'C').toString(),
            score: (raw['score'] as num?)?.toInt() ?? 0,
            confluences: ((raw['confluences'] as List?) ?? [])
                .map((e) => e.toString())
                .toList(),
            sweptLabel: (raw['swept_label'] ?? '').toString(),
            sweptPrice: (raw['swept_price'] as num?)?.toDouble() ?? 0.0,
            fvgTop: (raw['fvg_top'] as num?)?.toDouble() ?? 0.0,
            fvgBottom: (raw['fvg_bottom'] as num?)?.toDouble() ?? 0.0,
            tpLabel: (raw['tp_label'] ?? '').toString(),
            created: (raw['created'] as num?)?.toDouble() ?? 0.0,
            expires: (raw['expires'] as num?)?.toDouble() ?? 0.0,
            status: (raw['status'] ?? 'ARMED').toString(),
            note: (raw['note'] ?? '').toString(),
          );
        }
      }

      // Sync logs
      if (data['logs'] is List) {
        logs.clear();
        for (final raw in (data['logs'] as List).whereType<Map>()) {
          logs.add(LogEntry(
            nyTime: (raw['ts'] ?? '').toString(),
            message: (raw['msg'] ?? '').toString(),
            colorHex: _parseStyleColor((raw['style'] ?? '').toString()),
          ));
        }
      }
    } finally {
      sw.stop();
      loopMs = sw.elapsedMicroseconds / 1000.0;
      _stepping = false;
      notifyListeners();
    }
  }

  int _parseStyleColor(String style) {
    if (style.contains('#00ff9c')) return 0xFF00FF9C;
    if (style.contains('#ff4d6d')) return 0xFFFF4D6D;
    if (style.contains('#ffd23f')) return 0xFFFFD23F;
    if (style.contains('#00f0ff')) return 0xFF00F0FF;
    if (style.contains('#ff3df2')) return 0xFFFF3DF2;
    if (style.contains('#8a93a6')) return 0xFF8A93A6;
    return 0xFFE6EDF3;
  }
}

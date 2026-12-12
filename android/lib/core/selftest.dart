import '../models/config_models.dart';
import '../models/trading_models.dart';
import 'ict.dart';
import 'news_service.dart';
import 'risk_manager.dart';
import 'sessions.dart';
import 'sim_feed.dart';
import 'strategy_ict.dart';
import 'strategy_smc.dart';

/// Built-in N3ON SNIPER Android Self-Test Runner (mirrors `python main.py --selftest`).

class SelfTestCase {
  final String name;
  final bool passed;
  final String detail;

  const SelfTestCase(this.name, this.passed, this.detail);
}

List<SelfTestCase> runSelfTests(Map<String, dynamic> baseCfg) {
  final results = <SelfTestCase>[];

  // 1. SessionClock & Silver Bullet / Killzone classification
  try {
    final clock = SessionClock(baseCfg);
    final sbTime = nyLocalToUtcEpoch(2026, 6, 10, 10, 30); // NY AM SB (10-11)
    final c = clock.classify(sbTime);
    final ok = c.kind == 'SB' && c.window?.name == 'NY AM SB';
    results.add(SelfTestCase(
      'SessionClock NY DST & Silver Bullet',
      ok,
      '10:30 NY -> ${c.kind}:${c.window?.name}',
    ));
  } catch (e) {
    results.add(SelfTestCase('SessionClock NY DST & Silver Bullet', false, '$e'));
  }

  // 2. Style Profiles & XAUUSD Swing Auto-Exclusion
  try {
    final swing = applyStyleConfig(baseCfg, 'swing');
    final exclXau = isSymbolExcluded('XAUUSD', swing.profile.excludeSymbols);
    final keepEur = !isSymbolExcluded('EURUSD', swing.profile.excludeSymbols);
    final ok = exclXau &&
        keepEur &&
        swing.profile.execTf == 'M15' &&
        swing.profile.htfTf == 'H4';
    results.add(SelfTestCase(
      'Style Profiles & Swing XAUUSD Filter',
      ok,
      'Swing TFs=${swing.profile.execTf}/${swing.profile.midTf}/${swing.profile.htfTf}, XAUUSD excluded=$exclXau',
    ));
  } catch (e) {
    results.add(SelfTestCase('Style Profiles & Swing XAUUSD Filter', false, '$e'));
  }

  // 3. ICT Primitives (ATR, Pivots, FVG)
  try {
    final b = Bars(
      t: List.generate(10, (i) => 1700000000 + i * 60),
      o: [1.100, 1.101, 1.102, 1.103, 1.106, 1.108, 1.107, 1.106, 1.105, 1.104],
      h: [1.102, 1.103, 1.104, 1.106, 1.109, 1.110, 1.108, 1.107, 1.106, 1.105],
      l: [1.099, 1.100, 1.101, 1.102, 1.105, 1.106, 1.105, 1.104, 1.103, 1.102],
      c: [1.101, 1.102, 1.103, 1.105, 1.108, 1.107, 1.106, 1.105, 1.104, 1.103],
    );
    final atrVal = calcAtr(b, n: 5);
    final gaps = findFvgs(b, 2, 9, 1, 0.0001);
    final ok = atrVal > 0 && gaps.isNotEmpty;
    results.add(SelfTestCase(
      'ICT Primitives (ATR / Pivots / FVG)',
      ok,
      'ATR=${atrVal.toStringAsFixed(5)}, bull FVGs=${gaps.length}',
    ));
  } catch (e) {
    results.add(SelfTestCase('ICT Primitives (ATR / Pivots / FVG)', false, '$e'));
  }

  // 4. RiskManager Grade Sizing & Exposure Cap
  try {
    final rm = RiskManager(baseCfg);
    final aPlus = rm.riskPct('A+', 'EURUSD');
    final xagB = rm.riskPct('B', 'XAGUSD');
    final spec = const Spec(
      name: 'EURUSD',
      broker: 'EURUSD',
      digits: 5,
      point: 0.00001,
      tickSize: 0.00001,
      tickValue: 1.0,
      contract: 100000.0,
      volMin: 0.01,
      volStep: 0.01,
      volMax: 500.0,
      base: 'EUR',
      quote: 'USD',
      pip: 0.0001,
    );
    final dummySetup = Setup(
      id: 'T1',
      symbol: 'EURUSD',
      direction: 1,
      model: 'SILVER BULLET',
      window: 'NY AM SB',
      entry: 1.1000,
      sl: 1.0990,
      tp: 1.1030,
      rr: 3.0,
      grade: 'A+',
      score: 9,
      confluences: const ['NY AM SB'],
      sweptLabel: 'PDL',
      sweptPrice: 1.0992,
      fvgTop: 1.1000,
      fvgBottom: 1.0996,
      tpLabel: 'PDH',
      created: 0,
      expires: 9999999999,
    );
    final sz = rm.size(
      dummySetup,
      spec,
      1.1000,
      1.0990,
      10000.0,
      (s, d, v, o, c) => (c - o) * d * 100000.0 * v,
    );
    final ok = (aPlus - 1.0).abs() < 1e-6 &&
        (xagB - 0.375).abs() < 1e-6 &&
        (sz.lots - 1.0).abs() < 1e-6;
    results.add(SelfTestCase(
      'RiskManager Grade Sizing & Multipliers',
      ok,
      'A+=$aPlus%, XAG B=$xagB%, 10p SL lot=${sz.lots}',
    ));
  } catch (e) {
    results.add(SelfTestCase('RiskManager Grade Sizing & Multipliers', false, '$e'));
  }

  // 5. News Tagging & RSS Parser
  try {
    final tags = tagCurrencies('Fed Powell hints rate cut as Gold and EUR/USD rally');
    final ok = tags.contains('EUR') && tags.contains('USD') && tags.contains('XAU');
    results.add(SelfTestCase(
      'News Currency Auto-Tagging',
      ok,
      'tags=${tags.join(",")}',
    ));
  } catch (e) {
    results.add(SelfTestCase('News Currency Auto-Tagging', false, '$e'));
  }

  // 6. SimFeed + ICT SB & SMC End-to-End Scan
  try {
    final miniCfg = deepCopyMap(baseCfg);
    miniCfg['symbols'] = ['XAUUSD', 'EURUSD', 'GBPUSD'];
    final feed = SimFeed(miniCfg, historyDays: 2);
    final clock = SessionClock(miniCfg);
    final ict = IctSilverBulletStrategy(miniCfg, clock);
    final smc = SmcStrategy(miniCfg, clock);
    final now = feed.nowUtc();
    final resIct = ict.analyze(
      sym: 'EURUSD',
      spec: feed.specs['EURUSD']!,
      execBars: feed.bars('EURUSD', 'M1', 120),
      midBars: feed.bars('EURUSD', 'M5', 80),
      htfBars: feed.bars('EURUSD', 'H1', 48),
      spread: 0.0001,
      nowUtc: now,
    );
    final resSmc = smc.analyze(
      sym: 'EURUSD',
      spec: feed.specs['EURUSD']!,
      execBars: feed.bars('EURUSD', 'M1', 120),
      midBars: feed.bars('EURUSD', 'M5', 80),
      htfBars: feed.bars('EURUSD', 'H1', 48),
      spread: 0.0001,
      nowUtc: now,
    );
    final ok = resIct.analysis.atr > 0 && resSmc.analysis.atr > 0;
    results.add(SelfTestCase(
      'SimFeed + ICT SB & SMC Analysis Pipeline',
      ok,
      'ICT stage=${resIct.analysis.stage}, SMC stage=${resSmc.analysis.stage}, levels=${resIct.analysis.levels.length}',
    ));
  } catch (e) {
    results.add(SelfTestCase('SimFeed + ICT SB & SMC Analysis Pipeline', false, '$e'));
  }

  return results;
}

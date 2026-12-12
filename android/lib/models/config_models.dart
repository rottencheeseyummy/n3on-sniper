import 'dart:convert';

const Map<String, int> tfSeconds = {
  'M1': 60,
  'M5': 300,
  'M15': 900,
  'H1': 3600,
  'H4': 14400,
  'D1': 86400,
  'W1': 604800,
};

const List<String> styleOrder = ['scalping', 'intraday', 'swing'];
const List<String> gradeOrder = ['C', 'B', 'A', 'A+'];

int gradeRank(String g) => gradeOrder.indexOf(g);

class MethodMeta {
  final String key;
  final String code;
  final String name;
  final String shortName;
  final String header;
  final String configSection;
  final int accentHex;
  final String styleRec;
  final String tagline;
  final List<String> highlights;
  final String models;

  const MethodMeta({
    required this.key,
    required this.code,
    required this.name,
    required this.shortName,
    required this.header,
    required this.configSection,
    required this.accentHex,
    required this.styleRec,
    required this.tagline,
    required this.highlights,
    required this.models,
  });
}

const Map<String, MethodMeta> methodsMap = {
  'ict_sb': MethodMeta(
    key: 'ict_sb',
    code: '1',
    name: 'ICT Silver Bullet / Sniper Entry',
    shortName: 'ICT SILVER BULLET',
    header: 'ICT SILVER BULLET • SNIPER ENTRY ENGINE',
    configSection: 'strategy',
    accentHex: 0xFFFF3DF2,
    styleRec: 'Best for: Scalping & Intraday',
    tagline: 'Liquidity Raid -> Reclaim -> MSS + Displacement -> FVG Entry',
    highlights: [
      'Hunts PDH/PDL, Asia/London/NY highs & lows, EQH/EQL & multi-TF swings',
      'Requires stop-hunt reclaim + Market Structure Shift + Fair Value Gap',
      'Scored around Silver Bullet windows (03-04, 10-11, 14-15 NY) & Killzones',
      'Confluences: HTF bias, OTE (62-79%), OB+FVG overlap, SMT divergence, DOL',
    ],
    models: 'SILVER BULLET · ICT SNIPER · SNIPER OFF-KZ',
  ),
  'smc': MethodMeta(
    key: 'smc',
    code: '2',
    name: 'Smart Money Concept (SMC)',
    shortName: 'SMART MONEY CONCEPT',
    header: 'SMART MONEY CONCEPT • SMC STRUCTURE ENGINE',
    configSection: 'smc',
    accentHex: 0xFF00F0FF,
    styleRec: 'Recommended for Swing · Works on All Styles',
    tagline: 'HTF Structure -> BOS / CHoCH -> Unmitigated Order Block POI',
    highlights: [
      'Maps multi-TF swing structure for Break of Structure (BOS) & CHoCH',
      'Enters on fresh institutional Order Blocks (OB) backed by Imbalance (FVG)',
      'Tracks Inducement (IDM) traps, HTF OB POI refinement & Liquidity sweeps',
      'Structure-driven across all sessions — ideal for Swing, Intraday & Scalping',
    ],
    models: 'SMC CHoCH · SMC BOS',
  ),
};

class StyleProfile {
  final String key;
  final String code;
  final String name;
  final String shortName;
  final String tag;
  final int accentHex;
  final String execTf;
  final String midTf;
  final String htfTf;
  final List<String> recommendedMethods;
  final String preferredMethod;
  final List<String> excludeSymbols;
  final String tagline;
  final List<String> highlights;
  final String holdLabel;

  const StyleProfile({
    required this.key,
    required this.code,
    required this.name,
    required this.shortName,
    required this.tag,
    required this.accentHex,
    required this.execTf,
    required this.midTf,
    required this.htfTf,
    required this.recommendedMethods,
    required this.preferredMethod,
    required this.excludeSymbols,
    required this.tagline,
    required this.highlights,
    required this.holdLabel,
  });

  StyleProfile copyWith({
    String? execTf,
    String? midTf,
    String? htfTf,
    List<String>? excludeSymbols,
  }) {
    return StyleProfile(
      key: key,
      code: code,
      name: name,
      shortName: shortName,
      tag: tag,
      accentHex: accentHex,
      execTf: execTf ?? this.execTf,
      midTf: midTf ?? this.midTf,
      htfTf: htfTf ?? this.htfTf,
      recommendedMethods: recommendedMethods,
      preferredMethod: preferredMethod,
      excludeSymbols: excludeSymbols ?? this.excludeSymbols,
      tagline: tagline,
      highlights: highlights,
      holdLabel: holdLabel,
    );
  }
}

const Map<String, StyleProfile> stylesMap = {
  'scalping': StyleProfile(
    key: 'scalping',
    code: '1',
    name: 'Scalping',
    shortName: 'SCALPING',
    tag: 'SCP',
    accentHex: 0xFFFF3DF2,
    execTf: 'M1',
    midTf: 'M5',
    htfTf: 'H1',
    recommendedMethods: ['ict_sb', 'smc'],
    preferredMethod: 'ict_sb',
    excludeSymbols: [],
    tagline: 'Fast M1 sniper entries on M5/H1 liquidity & micro structure',
    highlights: [
      'Timeframes: M1 entry · M5 mid POI · H1 HTF bias',
      'Pairs: All configured pairs including XAUUSD & XAGUSD',
      'Tight SL (min 3p FX / 15p XAU), quick 30m setup expiry',
      'Management: 50% partial @ 1.0R, BE @ 1.0R, max hold 3h',
    ],
    holdLabel: 'Minutes - 3h',
  ),
  'intraday': StyleProfile(
    key: 'intraday',
    code: '2',
    name: 'Intraday Trader',
    shortName: 'INTRADAY',
    tag: 'DAY',
    accentHex: 0xFFFFD23F,
    execTf: 'M5',
    midTf: 'M15',
    htfTf: 'H1',
    recommendedMethods: ['ict_sb', 'smc'],
    preferredMethod: 'smc',
    excludeSymbols: [],
    tagline: 'Clean session swings on M5 execution with M15 POI & H1 bias',
    highlights: [
      'Timeframes: M5 entry · M15 mid POI · H1 HTF bias',
      'Pairs: All configured pairs including XAUUSD & XAGUSD',
      'Balanced SL (min 6p FX / 25p XAU), 2h setup expiry, RR 2.2-8R',
      'Management: 50% partial @ 1.2R, BE @ 1.0R, max hold 8h',
    ],
    holdLabel: '1h - 8h (same day)',
  ),
  'swing': StyleProfile(
    key: 'swing',
    code: '3',
    name: 'Swing Trader',
    shortName: 'SWING',
    tag: 'SWG',
    accentHex: 0xFF00FF9C,
    execTf: 'M15',
    midTf: 'H1',
    htfTf: 'H4',
    recommendedMethods: ['smc'],
    preferredMethod: 'smc',
    excludeSymbols: ['XAUUSD'],
    tagline: 'Long-term HTF/Macro ERL moves (H4/D1/W1 DOL, H1->H4 struct trail, no XAUUSD)',
    highlights: [
      'Timeframes: M15 sniper entry · H1/H4/D1 POIs · H4 + D1 + W1 macro bias',
      'Pairs: FX majors/crosses + XAGUSD (XAUUSD auto-excluded!)',
      'Macro DOL Targets: H4/D1/PWH/W1 ERL (3-25R), min grade B, strict HTF alignment',
      'Runner Mgmt: TP1 25%@2.5R · TP2 25%@5R · BE@2R · H1->H4 protected swing trail',
    ],
    holdLabel: 'Days - 3 weeks (winners run to DOL)',
  ),
};

String normalizeMethod(String? raw) {
  if (raw == null || raw.trim().isEmpty) return 'ict_sb';
  final k = raw.trim().toLowerCase();
  if (k == '2' || k == 'smc' || k == 'smart_money' || k == 'smart-money') {
    return 'smc';
  }
  return 'ict_sb';
}

String normalizeStyle(String? raw) {
  if (raw == null || raw.trim().isEmpty) return 'scalping';
  final k = raw.trim().toLowerCase();
  if (k == '2' || k == 'intraday' || k == 'day' || k == 'daytrade') {
    return 'intraday';
  }
  if (k == '3' || k == 'swing' || k == 'swg') {
    return 'swing';
  }
  return 'scalping';
}

bool isSymbolExcluded(String sym, List<String> excluded) {
  if (excluded.isEmpty) return false;
  final su = sym.toUpperCase();
  for (final ex in excluded) {
    final eu = ex.toUpperCase().trim();
    if (eu.isEmpty) continue;
    if (su == eu || su.startsWith(eu)) return true;
  }
  return false;
}

Map<String, dynamic> deepCopyMap(Map<String, dynamic> src) {
  return jsonDecode(jsonEncode(src)) as Map<String, dynamic>;
}

Map<String, dynamic> deepMergeMap(
  Map<String, dynamic> base,
  Map<String, dynamic> over,
) {
  final out = deepCopyMap(base);
  for (final entry in over.entries) {
    final v = entry.value;
    if (v is Map<String, dynamic> && out[entry.key] is Map<String, dynamic>) {
      out[entry.key] = deepMergeMap(
        out[entry.key] as Map<String, dynamic>,
        v,
      );
    } else {
      out[entry.key] = jsonDecode(jsonEncode(v));
    }
  }
  return out;
}

class EffectiveConfig {
  final Map<String, dynamic> cfg;
  final StyleProfile profile;

  const EffectiveConfig(this.cfg, this.profile);
}

EffectiveConfig applyStyleConfig(Map<String, dynamic> baseCfg, String style) {
  final key = normalizeStyle(style);
  var profile = stylesMap[key]!;
  final stylesJson = baseCfg['styles'] as Map<String, dynamic>?;
  final userOver = stylesJson?[key] as Map<String, dynamic>?;

  if (userOver != null) {
    profile = profile.copyWith(
      execTf: userOver['exec_tf'] as String?,
      midTf: userOver['mid_tf'] as String?,
      htfTf: userOver['htf_tf'] as String?,
      excludeSymbols: (userOver['exclude_symbols'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
    );
  }

  final eff = deepCopyMap(baseCfg);
  eff['style'] = key;
  if (userOver != null) {
    for (final sec in ['strategy', 'smc', 'risk', 'management']) {
      final overSec = userOver[sec];
      if (overSec is Map<String, dynamic> && eff[sec] is Map<String, dynamic>) {
        eff[sec] = deepMergeMap(eff[sec] as Map<String, dynamic>, overSec);
      }
    }
  }
  return EffectiveConfig(eff, profile);
}

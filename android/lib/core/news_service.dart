import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/trading_models.dart';

/// Live Forex Economic Calendar (ForexFactory JSON) + RSS Forex News Wire
/// with currency auto-tagging, hot-word highlighting & High-impact blackout.
/// Mirrors n3on_sniper/news.py.

const Map<String, String> _uaHeaders = {
  'User-Agent': 'Mozilla/5.0 (Linux; Android 14) N3ON-SNIPER/1.1',
  'Accept': 'application/json, application/rss+xml, application/xml, text/xml, */*',
};

final Map<String, RegExp> _ccyRx = {
  'USD': RegExp(r'\b(usd|dollar|greenback|fed|fomc|powell|nfp|nonfarm|non-farm|payrolls?|treasur(y|ies)|u\.s\.|us|dxy|wall street|white house|jobless|ism|pce)\b', caseSensitive: false),
  'EUR': RegExp(r'\b(eur|euro|ecb|lagarde|eurozone|euro area|german(y)?|french|france|italy|bund)\b', caseSensitive: false),
  'GBP': RegExp(r'\b(gbp|pound|sterling|cable|boe|bank of england|bailey|uk|britain|british|gilts?)\b', caseSensitive: false),
  'JPY': RegExp(r'\b(jpy|yen|boj|bank of japan|ueda|japan(ese)?|jgbs?|nikkei)\b', caseSensitive: false),
  'CHF': RegExp(r'\b(chf|franc|snb|swiss|switzerland)\b', caseSensitive: false),
  'CAD': RegExp(r'\b(cad|loonie|boc|bank of canada|canad(a|ian)|macklem)\b', caseSensitive: false),
  'AUD': RegExp(r'\b(aud|aussie|rba|australia(n)?|bullock)\b', caseSensitive: false),
  'NZD': RegExp(r'\b(nzd|kiwi|rbnz|new zealand)\b', caseSensitive: false),
  'XAU': RegExp(r'\b(gold|xau|bullion|precious metals?)\b', caseSensitive: false),
  'XAG': RegExp(r'\b(silver|xag)\b', caseSensitive: false),
  'OIL': RegExp(r'\b(oil|crude|wti|brent|opec\+?)\b', caseSensitive: false),
};

final RegExp _pairRx = RegExp(
  r'\b(EUR|GBP|USD|JPY|CHF|CAD|AUD|NZD|XAU|XAG)\s?/?\s?(EUR|GBP|USD|JPY|CHF|CAD|AUD|NZD)\b',
  caseSensitive: false,
);

final RegExp _hotRx = RegExp(
  r'\b(breaking|flash|surprise|unexpected|emergency|intervention|hike|cut|rate decision|nfp|cpi|payrolls?|fomc|war|sanction|tariffs?)\b',
  caseSensitive: false,
);

List<String> tagCurrencies(String title) {
  final tags = <String>[];
  for (final m in _pairRx.allMatches(title)) {
    for (final c in [m.group(1)!.toUpperCase(), m.group(2)!.toUpperCase()]) {
      if (!tags.contains(c)) tags.add(c);
    }
  }
  for (final e in _ccyRx.entries) {
    if (!tags.contains(e.key) && e.value.hasMatch(title)) {
      tags.add(e.key);
    }
  }
  return tags.take(4).toList();
}

Set<String> symbolCurrencies(String sym) {
  final s = sym.toUpperCase();
  final out = <String>{};
  if (s.length >= 6) {
    out.add(s.substring(0, 3));
    out.add(s.substring(3, 6));
  }
  if (s.startsWith('XAU') || s.startsWith('XAG')) {
    out.add('USD');
  }
  return out;
}

int _impactRank(String impact) {
  switch (impact) {
    case 'High':
      return 3;
    case 'Medium':
      return 2;
    case 'Low':
      return 1;
    default:
      return 0;
  }
}

List<CalEvent> parseCalendarJson(dynamic data) {
  final out = <CalEvent>[];
  if (data is! List) return out;
  for (final x in data) {
    if (x is! Map) continue;
    try {
      final rawDate = (x['date'] ?? '').toString();
      final dt = DateTime.parse(rawDate).toUtc();
      out.add(CalEvent(
        t: dt.millisecondsSinceEpoch / 1000.0,
        ccy: (x['country'] ?? '').toString().toUpperCase(),
        title: (x['title'] ?? '').toString().trim(),
        impact: (x['impact'] ?? '').toString(),
        forecast: (x['forecast'] ?? '').toString(),
        previous: (x['previous'] ?? '').toString(),
        actual: (x['actual'] ?? '').toString(),
      ));
    } catch (_) {
      continue;
    }
  }
  out.sort((a, b) => a.t.compareTo(b.t));
  return out;
}

String _stripXml(String s) {
  var out = s
      .replaceAll(RegExp(r'<!\[CDATA\[(.*?)\]\]>', dotAll: true), r'$1')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out;
}

double _parseRssDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return DateTime.now().millisecondsSinceEpoch / 1000.0;
  try {
    return DateTime.parse(s).toUtc().millisecondsSinceEpoch / 1000.0;
  } catch (_) {}
  // RFC-2822 e.g. "Fri, 12 Dec 2026 08:30:00 GMT"
  const months = {
    'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
    'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
  };
  final rx = RegExp(
    r'(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})',
    caseSensitive: false,
  );
  final m = rx.firstMatch(s);
  if (m != null) {
    final day = int.parse(m.group(1)!);
    final monKey =
        m.group(2)![0].toUpperCase() + m.group(2)!.substring(1).toLowerCase();
    final mon = months[monKey] ?? 1;
    final yr = int.parse(m.group(3)!);
    final hh = int.parse(m.group(4)!);
    final mm = int.parse(m.group(5)!);
    final ss = int.parse(m.group(6)!);
    return DateTime.utc(yr, mon, day, hh, mm, ss).millisecondsSinceEpoch /
        1000.0;
  }
  return DateTime.now().millisecondsSinceEpoch / 1000.0;
}

List<Headline> parseRssXml(String raw, String source) {
  final out = <Headline>[];
  final itemRx = RegExp(r'<item[\s>](.*?)</item>', dotAll: true, caseSensitive: false);
  final entryRx = RegExp(r'<entry[\s>](.*?)</entry>', dotAll: true, caseSensitive: false);
  final blocks = itemRx.allMatches(raw).toList();
  final useAtom = blocks.isEmpty;
  final matches = useAtom ? entryRx.allMatches(raw).toList() : blocks;

  String extract(String block, String tag) {
    final r = RegExp(
      '<$tag[^>]*>(.*?)</$tag>',
      dotAll: true,
      caseSensitive: false,
    );
    final m = r.firstMatch(block);
    return m == null ? '' : _stripXml(m.group(1) ?? '');
  }

  for (final m in matches) {
    final b = m.group(1) ?? '';
    final title = extract(b, 'title');
    if (title.isEmpty) continue;
    final link = extract(b, 'link');
    final dateStr = useAtom
        ? (extract(b, 'updated').isNotEmpty
            ? extract(b, 'updated')
            : extract(b, 'published'))
        : (extract(b, 'pubDate').isNotEmpty
            ? extract(b, 'pubDate')
            : extract(b, 'dc:date'));
    final t = _parseRssDate(dateStr);
    out.add(Headline(
      t: t,
      source: source,
      title: title,
      link: link,
      tags: tagCurrencies(title),
      hot: _hotRx.hasMatch(title),
    ));
  }
  return out;
}

class NewsService {
  final bool enabled;
  final String calUrl;
  final List<Map<String, String>> feeds;
  final double calEverySec;
  final double hlEverySec;
  final int maxHeadlines;
  final bool boEnabled;
  final int boRank;
  final double boBeforeSec;
  final double boAfterSec;
  final void Function(String msg, int colorHex) logf;

  List<CalEvent> events = [];
  List<Headline> headlines = [];
  String calStatus = 'waiting';
  String hlStatus = 'waiting';
  double calAt = 0.0;
  double hlAt = 0.0;

  Timer? _timer;
  bool _fetching = false;
  final Set<String> _seenTitles = {};

  NewsService(Map<String, dynamic> cfg, this.logf)
      : enabled = ((cfg['news'] as Map?)?['enabled'] as bool?) ?? true,
        calUrl = ((cfg['news'] as Map?)?['calendar_url'] ?? '').toString(),
        feeds = (((cfg['news'] as Map?)?['feeds'] as List?) ?? [])
            .whereType<Map>()
            .map((e) => {
                  'name': (e['name'] ?? 'Feed').toString(),
                  'url': (e['url'] ?? '').toString(),
                })
            .toList(),
        calEverySec =
            ((((cfg['news'] as Map?)?['calendar_refresh_min'] as num?) ?? 30)
                    .toDouble()) *
                60.0,
        hlEverySec =
            ((((cfg['news'] as Map?)?['headline_refresh_sec'] as num?) ?? 60)
                .toDouble()),
        maxHeadlines =
            (((cfg['news'] as Map?)?['max_headlines'] as num?) ?? 80).toInt(),
        boEnabled =
            ((((cfg['news'] as Map?)?['blackout'] as Map?)?['enabled'] as bool?) ??
                true),
        boRank = _impactRank(
            ((((cfg['news'] as Map?)?['blackout'] as Map?)?['min_impact']) ??
                    'High')
                .toString()),
        boBeforeSec =
            (((((cfg['news'] as Map?)?['blackout'] as Map?)?['before_min']
                        as num?) ??
                    15)
                .toDouble()) *
                60.0,
        boAfterSec =
            (((((cfg['news'] as Map?)?['blackout'] as Map?)?['after_min']
                        as num?) ??
                    15)
                .toDouble()) *
                60.0;

  void start() {
    if (!enabled) {
      calStatus = 'disabled';
      hlStatus = 'disabled';
      return;
    }
    refreshNow();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refreshNow() async {
    if (!enabled || _fetching) return;
    _fetching = true;
    try {
      await Future.wait([
        if (calUrl.isNotEmpty) _fetchCalendar(),
        if (feeds.isNotEmpty) _fetchHeadlines(),
      ]);
    } finally {
      _fetching = false;
    }
  }

  void _tick() {
    if (!enabled || _fetching) return;
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    if (calUrl.isNotEmpty && now - calAt >= calEverySec) {
      _fetchCalendar();
    }
    if (feeds.isNotEmpty && now - hlAt >= hlEverySec) {
      _fetchHeadlines();
    }
  }

  Future<void> _fetchCalendar() async {
    try {
      final resp = await http
          .get(Uri.parse(calUrl), headers: _uaHeaders)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        calStatus = 'HTTP ${resp.statusCode}';
        return;
      }
      final ev = parseCalendarJson(jsonDecode(resp.body));
      if (ev.isNotEmpty) {
        events = ev;
        calAt = DateTime.now().millisecondsSinceEpoch / 1000.0;
        calStatus = 'ok ${ev.length} events';
        final hi = ev.where((e) => e.rank >= 3).length;
        logf('NEWS calendar loaded: ${ev.length} events this week, $hi high-impact', 0xFF8A93A6);
      }
    } catch (_) {
      calStatus = 'offline';
    }
  }

  Future<void> _fetchHeadlines() async {
    final got = <Headline>[];
    int okFeeds = 0;
    for (final f in feeds) {
      final url = f['url'] ?? '';
      if (url.isEmpty) continue;
      try {
        final resp = await http
            .get(Uri.parse(url), headers: _uaHeaders)
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode == 200) {
          got.addAll(parseRssXml(resp.body, f['name'] ?? 'RSS'));
          okFeeds++;
        }
      } catch (_) {}
    }
    if (got.isEmpty) {
      hlStatus = 'offline';
      return;
    }
    final dedup = <String, Headline>{};
    for (final h in got) {
      final key = h.title.toLowerCase();
      dedup.putIfAbsent(key, () => h);
    }
    final merged = dedup.values.toList()..sort((a, b) => b.t.compareTo(a.t));
    headlines = merged.take(maxHeadlines).toList();
    hlAt = DateTime.now().millisecondsSinceEpoch / 1000.0;
    hlStatus = 'ok ${headlines.length} ($okFeeds feeds)';

    for (final h in headlines.take(5)) {
      if (h.hot && _seenTitles.add(h.title)) {
        logf('NEWS HOT [${h.source}] ${h.title}', 0xFFFFD23F);
      }
    }
  }

  CalEvent? nextHigh(double nowUtc) {
    CalEvent? best;
    for (final e in events) {
      if (e.rank < 3) continue;
      if (e.t < nowUtc - 60) continue;
      if (best == null || e.t < best.t) best = e;
    }
    return best;
  }

  CalEvent? blackout(String sym, double nowUtc) {
    if (!enabled || !boEnabled || events.isEmpty) return null;
    final ccys = symbolCurrencies(sym);
    for (final e in events) {
      if (e.rank < boRank) continue;
      if (!ccys.contains(e.ccy) && e.ccy != 'ALL') continue;
      if (nowUtc >= e.t - boBeforeSec && nowUtc <= e.t + boAfterSec) {
        return e;
      }
    }
    return null;
  }

  List<CalEvent> upcomingCalendar(double nowUtc, {int minRank = 2}) {
    return events
        .where((e) => e.rank >= minRank && e.t >= nowUtc - 3600 * 3)
        .take(40)
        .toList();
  }
}

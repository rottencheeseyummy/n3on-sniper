import 'dart:math' as math;

class Bars {
  final List<int> t; // UTC epoch seconds
  final List<double> o;
  final List<double> h;
  final List<double> l;
  final List<double> c;

  const Bars({
    required this.t,
    required this.o,
    required this.h,
    required this.l,
    required this.c,
  });

  int get length => t.length;
  bool get isEmpty => t.isEmpty;
  bool get isNotEmpty => t.isNotEmpty;

  static const Bars empty = Bars(t: [], o: [], h: [], l: [], c: []);

  Bars tail(int n) {
    if (length <= n) return this;
    final start = length - n;
    return Bars(
      t: t.sublist(start),
      o: o.sublist(start),
      h: h.sublist(start),
      l: l.sublist(start),
      c: c.sublist(start),
    );
  }

  Bars negated() {
    return Bars(
      t: t,
      o: o.map((v) => -v).toList(growable: false),
      h: l.map((v) => -v).toList(growable: false),
      l: h.map((v) => -v).toList(growable: false),
      c: c.map((v) => -v).toList(growable: false),
    );
  }
}

class Tick {
  final double bid;
  final double ask;
  final double t; // UTC epoch seconds

  const Tick({required this.bid, required this.ask, required this.t});

  double get mid => (bid + ask) / 2.0;
}

class Spec {
  final String name;
  final String broker;
  final int digits;
  final double point;
  final double tickSize;
  final double tickValue;
  final double contract;
  final double volMin;
  final double volStep;
  final double volMax;
  final String base;
  final String quote;
  final double pip;

  const Spec({
    required this.name,
    required this.broker,
    required this.digits,
    required this.point,
    required this.tickSize,
    required this.tickValue,
    required this.contract,
    required this.volMin,
    required this.volStep,
    required this.volMax,
    required this.base,
    required this.quote,
    required this.pip,
  });
}

double pipOf(int digits, double point) {
  return (digits == 2 || digits == 3 || digits == 5) ? point * 10.0 : point;
}

double roundPrice(double p, Spec spec) {
  final ts = spec.tickSize > 0 ? spec.tickSize : spec.point;
  final stepped = (p / ts).round() * ts;
  final factor = math.pow(10, spec.digits).toDouble();
  return (stepped * factor).round() / factor;
}

double floorVolume(double v, Spec spec) {
  final step = spec.volStep > 0 ? spec.volStep : 0.01;
  final floored = ((v / step) + 1e-9).floor() * step;
  final dec = step < 1 ? math.max(0, -(math.log(step) / math.ln10).floor()) : 0;
  final factor = math.pow(10, dec).toDouble();
  return (floored * factor).round() / factor;
}

class Level {
  final double price;
  final String side; // "BSL" | "SSL"
  final String label;
  final bool major;
  final double formed;
  double taken; // 0 = still resting
  final int tier; // 3=Macro, 2=HTF, 1=Mid, 0=Minor

  Level({
    required this.price,
    required this.side,
    required this.label,
    required this.major,
    required this.formed,
    this.taken = 0.0,
    this.tier = 0,
  });
}

class Fvg {
  final int direction; // +1 bull, -1 bear
  final int idx;
  final double top;
  final double bottom;

  const Fvg({
    required this.direction,
    required this.idx,
    required this.top,
    required this.bottom,
  });

  double get mid => (top + bottom) / 2.0;
  double get size => top - bottom;
}

class OrderBlock {
  final double top;
  final double bottom;
  final int direction; // +1 bull demand, -1 bear supply
  final String label;

  const OrderBlock({
    required this.top,
    required this.bottom,
    required this.direction,
    required this.label,
  });

  double get mid => (top + bottom) / 2.0;
}

class Setup {
  final String id;
  final String symbol;
  final int direction; // +1 BUY, -1 SELL
  final String model;
  final String window;
  final double entry;
  final double sl;
  final double tp;
  final double rr;
  final String grade;
  final int score;
  final List<String> confluences;
  final String sweptLabel;
  final double sweptPrice;
  final double fvgTop;
  final double fvgBottom;
  final String tpLabel;
  final double created;
  final double expires;
  String status;
  String note;
  double lots;
  double ended;
  final double tp1;
  final String tp1Label;
  final double tp2;
  final String tp2Label;
  final String htfPoi;

  Setup({
    required this.id,
    required this.symbol,
    required this.direction,
    required this.model,
    required this.window,
    required this.entry,
    required this.sl,
    required this.tp,
    required this.rr,
    required this.grade,
    required this.score,
    required this.confluences,
    required this.sweptLabel,
    required this.sweptPrice,
    required this.fvgTop,
    required this.fvgBottom,
    required this.tpLabel,
    required this.created,
    required this.expires,
    this.status = 'ARMED',
    this.note = '',
    this.lots = 0.0,
    this.ended = 0.0,
    this.tp1 = 0.0,
    this.tp1Label = '',
    this.tp2 = 0.0,
    this.tp2Label = '',
    this.htfPoi = '',
  });
}

class Analysis {
  double atr = 0.0;
  int bias = 0;
  int biasM5 = 0;
  int biasD1 = 0;
  int biasW1 = 0;
  String zone = '--';
  double zonePct = 0.5;
  double drHi = 0.0;
  double drLo = 0.0;
  double dayRef = 0.0;
  List<Level> levels = [];
  List<Fvg> fvgs = [];
  List<OrderBlock> obs = [];
  String stage = 'WARMUP';
  String stageStyle = '#5f6b7a';
  int bestScore = 0;
  String bestGrade = '';
  double updated = 0.0;
  int barsCount = 0;
}

class Position {
  final int ticket;
  final String symbol;
  final int direction; // +1 BUY, -1 SELL
  double volume;
  final double entry;
  double sl;
  double tp;
  double price;
  double pnl;
  final double openTime;
  final Map<String, dynamic> meta;
  double r;

  Position({
    required this.ticket,
    required this.symbol,
    required this.direction,
    required this.volume,
    required this.entry,
    required this.sl,
    required this.tp,
    required this.price,
    required this.pnl,
    required this.openTime,
    required this.meta,
    this.r = 0.0,
  });

  double get initRisk => (meta['init_risk'] as num?)?.toDouble() ?? 0.0;
}

class ClosedTrade {
  final int ticket;
  final String symbol;
  final int direction;
  final double volume;
  final double entry;
  final double closePrice;
  final double pnl;
  final String reason;
  final double time;
  final bool isFinal;

  const ClosedTrade({
    required this.ticket,
    required this.symbol,
    required this.direction,
    required this.volume,
    required this.entry,
    required this.closePrice,
    required this.pnl,
    required this.reason,
    required this.time,
    required this.isFinal,
  });
}

class TickStreamItem {
  final String nyTime;
  final String symbol;
  final double bid;
  final int digits;
  final int move;
  final double deltaPips;
  final String note;
  final int noteColorHex;

  const TickStreamItem({
    required this.nyTime,
    required this.symbol,
    required this.bid,
    required this.digits,
    required this.move,
    required this.deltaPips,
    required this.note,
    required this.noteColorHex,
  });
}

class LogEntry {
  final String nyTime;
  final String message;
  final int colorHex;

  const LogEntry({
    required this.nyTime,
    required this.message,
    required this.colorHex,
  });
}

class CalEvent {
  final double t; // UTC epoch seconds
  final String ccy;
  final String title;
  final String impact;
  final String forecast;
  final String previous;
  final String actual;

  const CalEvent({
    required this.t,
    required this.ccy,
    required this.title,
    required this.impact,
    this.forecast = '',
    this.previous = '',
    this.actual = '',
  });

  int get rank {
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
}

class Headline {
  final double t;
  final String source;
  final String title;
  final String link;
  final List<String> tags;
  final bool hot;

  const Headline({
    required this.t,
    required this.source,
    required this.title,
    required this.link,
    required this.tags,
    required this.hot,
  });
}

class SymState {
  final String sym;
  final Spec spec;
  Tick? tick;
  int lastMove = 0;
  double lastDelta = 0.0;
  double flashUntil = 0.0;
  Analysis an = Analysis();
  Bars? execBars;
  Bars? midBars;
  Bars? htfBars;
  Bars? d1Bars;
  Bars? w1Bars;
  int midKey = -1;
  int htfKey = -1;
  int w1Key = -1;
  final Set<String> raided = {};
  double raidUntil = 0.0;
  String raidText = '';
  int moves = 0;

  SymState({required this.sym, required this.spec});
}

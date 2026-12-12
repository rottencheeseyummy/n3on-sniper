// DST-aware America/New_York session clock (ICT Silver Bullet & Killzones).
// Mirrors n3on_sniper/sessions.py accurately without external tz database files.

class SessionWindow {
  final String name;
  final int start; // minute of NY day (0..1439)
  final int end;
  final String kind; // "SB" | "KZ"

  const SessionWindow({
    required this.name,
    required this.start,
    required this.end,
    required this.kind,
  });

  bool contains(int m) {
    if (start < end) return m >= start && m < end;
    return m >= start || m < end;
  }

  int minutesLeft(int m) => (end - m + 1440) % 1440;

  int minutesUntil(int m) => (start - m + 1440) % 1440;

  int get length {
    final len = (end - start + 1440) % 1440;
    return len == 0 ? 1440 : len;
  }

  String label() {
    final sh = (start ~/ 60).toString().padLeft(2, '0');
    final sm = (start % 60).toString().padLeft(2, '0');
    final eh = (end ~/ 60).toString().padLeft(2, '0');
    final em = (end % 60).toString().padLeft(2, '0');
    return '$sh:$sm-$eh:$em';
  }
}

int parseHm(String s) {
  final parts = s.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// Returns true if the given UTC DateTime falls inside US Eastern Daylight Time (EDT, UTC-4).
/// US DST rules since 2007: 2nd Sunday of March 07:00 UTC -> 1st Sunday of November 06:00 UTC.
bool isUsEasternDst(DateTime utc) {
  final y = utc.year;
  // 2nd Sunday of March
  final mar1 = DateTime.utc(y, 3, 1);
  final firstSunMar = 1 + ((7 - mar1.weekday) % 7);
  final secondSunMar = firstSunMar + 7;
  final dstStart = DateTime.utc(y, 3, secondSunMar, 7, 0); // 02:00 EST = 07:00 UTC

  // 1st Sunday of November
  final nov1 = DateTime.utc(y, 11, 1);
  final firstSunNov = 1 + ((7 - nov1.weekday) % 7);
  final dstEnd = DateTime.utc(y, 11, firstSunNov, 6, 0); // 02:00 EDT = 06:00 UTC

  return !utc.isBefore(dstStart) && utc.isBefore(dstEnd);
}

DateTime utcToNy(double epochSec) {
  final utc = DateTime.fromMillisecondsSinceEpoch(
    (epochSec * 1000).round(),
    isUtc: true,
  );
  final offsetHours = isUsEasternDst(utc) ? -4 : -5;
  return utc.add(Duration(hours: offsetHours));
}

double nyLocalToUtcEpoch(int year, int month, int day, int hour, int minute) {
  // Approximate UTC assuming EST (-5), then refine for EDT (-4)
  final approxUtc = DateTime.utc(year, month, day, hour + 5, minute);
  final offsetHours = isUsEasternDst(approxUtc) ? -4 : -5;
  final exactUtc = DateTime.utc(year, month, day, hour - offsetHours, minute);
  return exactUtc.millisecondsSinceEpoch / 1000.0;
}

class NextWindowInfo {
  final SessionWindow window;
  final int minutesUntil;

  const NextWindowInfo(this.window, this.minutesUntil);
}

class SessionClassification {
  final String? kind; // "SB" | "KZ" | null
  final SessionWindow? window;

  const SessionClassification(this.kind, this.window);
}

class SessionClock {
  late final List<SessionWindow> sb;
  late final List<SessionWindow> kz;

  SessionClock(Map<String, dynamic> cfg) {
    final s = cfg['sessions'] as Map<String, dynamic>? ?? {};
    final sbRaw = s['silver_bullets'] as List<dynamic>? ??
        [
          ['03:00', '04:00', 'LONDON SB'],
          ['10:00', '11:00', 'NY AM SB'],
          ['14:00', '15:00', 'NY PM SB'],
        ];
    final kzRaw = s['killzones'] as List<dynamic>? ??
        [
          ['20:00', '00:00', 'ASIA KZ'],
          ['02:00', '05:00', 'LONDON KZ'],
          ['07:00', '10:00', 'NY AM KZ'],
          ['13:30', '16:00', 'NY PM KZ'],
        ];
    sb = sbRaw
        .map((e) => SessionWindow(
              name: e[2].toString(),
              start: parseHm(e[0].toString()),
              end: parseHm(e[1].toString()),
              kind: 'SB',
            ))
        .toList();
    kz = kzRaw
        .map((e) => SessionWindow(
              name: e[2].toString(),
              start: parseHm(e[0].toString()),
              end: parseHm(e[1].toString()),
              kind: 'KZ',
            ))
        .toList();
  }

  DateTime ny(double ts) => utcToNy(ts);

  int minute(double ts) {
    final d = ny(ts);
    return d.hour * 60 + d.minute;
  }

  SessionWindow? sbAt(double ts) {
    final m = minute(ts);
    for (final w in sb) {
      if (w.contains(m)) return w;
    }
    return null;
  }

  SessionWindow? kzAt(double ts) {
    final m = minute(ts);
    for (final w in kz) {
      if (w.contains(m)) return w;
    }
    return null;
  }

  SessionClassification classify(double ts) {
    final s = sbAt(ts);
    if (s != null) return SessionClassification('SB', s);
    final k = kzAt(ts);
    if (k != null) return SessionClassification('KZ', k);
    return const SessionClassification(null, null);
  }

  NextWindowInfo? nextSb(double ts) {
    final m = minute(ts);
    NextWindowInfo? best;
    for (final w in sb) {
      var mins = w.minutesUntil(m);
      if (mins == 0) mins = 1440;
      if (best == null || mins < best.minutesUntil) {
        best = NextWindowInfo(w, mins);
      }
    }
    return best;
  }

  double windowEndUtc(SessionWindow w, double ts) {
    return ((ts ~/ 60) * 60) + w.minutesLeft(minute(ts)) * 60.0;
  }

  bool marketOpen(double ts) {
    final d = ny(ts);
    final wd = d.weekday; // 1=Mon..7=Sun
    if (wd == DateTime.saturday) return false;
    if (wd == DateTime.friday && d.hour >= 17) return false;
    if (wd == DateTime.sunday && d.hour < 17) return false;
    return true;
  }

  double _at(DateTime d, int dayOff, String hhmm) {
    final dd = DateTime.utc(d.year, d.month, d.day).add(Duration(days: dayOff));
    final parts = hhmm.split(':');
    return nyLocalToUtcEpoch(
      dd.year,
      dd.month,
      dd.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

  double nyMidnightUtc(double ts) => _at(ny(ts), 0, '00:00');

  String dayKey(double ts) {
    final d = ny(ts);
    final mm = d.month.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    return '${d.year}-$mm-$dd';
  }

  String formatNyHms(double ts) {
    final d = ny(ts);
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    final ss = d.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  Map<String, (double, double)> sessionRanges(double ts) {
    final d = ny(ts);
    return {
      'ASIA': (_at(d, -1, '20:00'), _at(d, 0, '00:00')),
      'LONDON': (_at(d, 0, '02:00'), _at(d, 0, '05:00')),
      'NY AM': (_at(d, 0, '07:00'), _at(d, 0, '11:00')),
    };
  }
}

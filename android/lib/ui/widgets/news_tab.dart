import 'package:flutter/material.dart';
import '../../core/trading_engine.dart';
import '../theme.dart';

/// Live Economic Calendar (ForexFactory) + Forex News Wire (FXStreet/InvLive/Investing).

class NewsTab extends StatelessWidget {
  final TradingEngine engine;

  const NewsTab({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    final news = engine.news;
    final nowReal = DateTime.now().millisecondsSinceEpoch / 1000.0;
    final upcoming = news.upcomingCalendar(nowReal, minRank: 2);
    final headlines = news.headlines;

    return Column(
      children: [
        // Economic Calendar
        Expanded(
          flex: 5,
          child: TerminalPanel(
            title: 'ECONOMIC CALENDAR (${news.calStatus})',
            borderColor: NeonColors.amber,
            trailing: InkWell(
              onTap: () => news.refreshNow(),
              child: Text(
                '↻ REFRESH',
                style: mono(size: 10, color: NeonColors.cyan, weight: FontWeight.w800),
              ),
            ),
            child: upcoming.isEmpty
                ? Center(
                    child: Text(
                      'No Medium/High events loaded yet (${news.calStatus}).\nTap REFRESH when online.',
                      style: mono(size: 11, color: NeonColors.dim),
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    itemCount: upcoming.length,
                    separatorBuilder: (_, _) =>
                        const Divider(color: NeonColors.border, height: 8),
                    itemBuilder: (_, i) {
                      final ev = upcoming[i];
                      final mins = (ev.t - nowReal) / 60.0;
                      final isHigh = ev.rank >= 3;
                      final isNear = mins.abs() <= 15 && isHigh;
                      final timeStr = mins > 0
                          ? 'in ${formatDuration(mins)}'
                          : '${formatDuration(-mins)} ago';
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isHigh ? '●●●' : '●●○',
                            style: mono(
                              size: 10,
                              color: isHigh ? NeonColors.down : NeonColors.amber,
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 34,
                            child: Text(
                              ev.ccy,
                              style: mono(
                                size: 11,
                                color: NeonColors.ccyColor(ev.ccy),
                                weight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ev.title,
                                  style: mono(
                                    size: 11,
                                    color: isNear
                                        ? NeonColors.amber
                                        : NeonColors.text,
                                    weight: isHigh
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                  ),
                                ),
                                if (ev.forecast.isNotEmpty ||
                                    ev.previous.isNotEmpty)
                                  Text(
                                    'F: ${ev.forecast.isEmpty ? "-" : ev.forecast}  |  P: ${ev.previous.isEmpty ? "-" : ev.previous}',
                                    style: mono(size: 9.5, color: NeonColors.muted),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            timeStr,
                            style: mono(
                              size: 10,
                              color: isNear ? NeonColors.amber : NeonColors.muted,
                              weight: isNear ? FontWeight.w800 : FontWeight.w500,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ),
        const SizedBox(height: 6),

        // RSS News Wire
        Expanded(
          flex: 6,
          child: TerminalPanel(
            title: 'FOREX NEWS WIRE (${news.hlStatus})',
            borderColor: NeonColors.magenta,
            child: headlines.isEmpty
                ? Center(
                    child: Text(
                      'Fetching RSS headlines (FXStreet, InvLive, Investing)...',
                      style: mono(size: 11, color: NeonColors.dim),
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    itemCount: headlines.length,
                    separatorBuilder: (_, _) =>
                        const Divider(color: NeonColors.border, height: 8),
                    itemBuilder: (_, i) {
                      final h = headlines[i];
                      final ageMin = ((nowReal - h.t) / 60.0).clamp(0.0, 9999.0);
                      final srcCol = switch (h.source) {
                        'FXStreet' => NeonColors.orange,
                        'InvLive' => NeonColors.cyan,
                        _ => NeonColors.purple,
                      };
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                h.source,
                                style: mono(
                                  size: 9.5,
                                  color: srcCol,
                                  weight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(width: 6),
                              for (final tag in h.tags) ...[
                                Text(
                                  tag,
                                  style: mono(
                                    size: 9.5,
                                    color: NeonColors.ccyColor(tag),
                                    weight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
                              if (h.hot)
                                const NeonBadge(
                                  text: 'HOT',
                                  bg: NeonColors.amber,
                                  fg: Colors.black,
                                  fontSize: 8.5,
                                ),
                              const Spacer(),
                              Text(
                                '${formatDuration(ageMin)} ago',
                                style: mono(size: 9.5, color: NeonColors.dim),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            h.title,
                            style: mono(
                              size: 11,
                              color: h.hot ? NeonColors.amber : NeonColors.text,
                              weight: h.hot ? FontWeight.w700 : FontWeight.w400,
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

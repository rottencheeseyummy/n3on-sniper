import 'package:flutter/material.dart';

/// Exact N3ON SNIPER cyberpunk terminal color palette & typography (mirrors n3on_sniper/ui.py).

class NeonColors {
  static const bg = Color(0xFF06090F);
  static const surface = Color(0xFF0B0F17);
  static const surfaceAlt = Color(0xFF101622);
  static const border = Color(0xFF1F2A3C);

  static const cyan = Color(0xFF00F0FF);
  static const magenta = Color(0xFFFF3DF2);
  static const purple = Color(0xFFB04CFF);
  static const violet = Color(0xFF7A5CFF);
  static const up = Color(0xFF00FF9C);
  static const down = Color(0xFFFF4D6D);
  static const amber = Color(0xFFFFD23F);
  static const orange = Color(0xFFFF9F43);
  static const gold = Color(0xFFFFD700);
  static const silver = Color(0xFFD0D6DE);
  static const sky = Color(0xFF7FDBFF);
  static const text = Color(0xFFE6EDF3);
  static const muted = Color(0xFF8A93A6);
  static const dim = Color(0xFF5F6B7A);

  static const List<Color> neonCycle = [
    Color(0xFF00F0FF),
    Color(0xFF00C8FF),
    Color(0xFF3D8BFF),
    Color(0xFF7A5CFF),
    Color(0xFFB04CFF),
    Color(0xFFFF3DF2),
    Color(0xFFFF3D9A),
    Color(0xFFFF5F7A),
  ];

  static Color symbolColor(String s) {
    if (s.startsWith('XAU')) return gold;
    if (s.startsWith('XAG')) return silver;
    return sky;
  }

  static Color gradeColor(String grade) {
    switch (grade) {
      case 'A+':
        return up;
      case 'A':
        return const Color(0xFF5CFFB0);
      case 'B':
        return amber;
      case 'C':
        return orange;
      default:
        return dim;
    }
  }

  static Color ccyColor(String ccy) {
    switch (ccy.toUpperCase()) {
      case 'USD':
        return sky;
      case 'EUR':
        return const Color(0xFF5C9DFF);
      case 'GBP':
        return const Color(0xFFC77DFF);
      case 'JPY':
        return const Color(0xFFFF5F7A);
      case 'CHF':
        return const Color(0xFFFF8F8F);
      case 'CAD':
        return orange;
      case 'AUD':
        return const Color(0xFF5CFFB0);
      case 'NZD':
        return const Color(0xFF3DD6A3);
      case 'XAU':
        return gold;
      case 'XAG':
        return silver;
      default:
        return text;
    }
  }
}

TextStyle mono({
  double size = 12,
  Color color = NeonColors.text,
  FontWeight weight = FontWeight.w500,
  double? letterSpacing,
}) {
  return TextStyle(
    fontFamily: 'monospace',
    fontSize: size,
    color: color,
    fontWeight: weight,
    letterSpacing: letterSpacing,
    height: 1.25,
  );
}

String formatDuration(double mins) {
  final total = mins.clamp(0, 999999).floor();
  final h = total ~/ 60;
  final m = total % 60;
  if (h >= 24) {
    return '${h ~/ 24}d${(h % 24).toString().padLeft(2, "0")}h';
  }
  return h > 0 ? '${h}h${m.toString().padLeft(2, "0")}m' : '${m}m';
}

class NeonBadge extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;
  final double fontSize;

  const NeonBadge({
    super.key,
    required this.text,
    required this.bg,
    required this.fg,
    this.fontSize = 10,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: mono(size: fontSize, color: fg, weight: FontWeight.w800),
      ),
    );
  }
}

class TerminalPanel extends StatelessWidget {
  final String title;
  final Color borderColor;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  const TerminalPanel({
    super.key,
    required this.title,
    this.borderColor = NeonColors.border,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(8),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: NeonColors.surface,
        border: Border.all(color: borderColor, width: 1.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: NeonColors.surfaceAlt,
              border: Border(
                bottom: BorderSide(color: borderColor.withValues(alpha: 0.6)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: mono(
                      size: 11,
                      color: borderColor == NeonColors.border
                          ? NeonColors.purple
                          : borderColor,
                      weight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

ThemeData buildNeonTheme() {
  return ThemeData.dark().copyWith(
    scaffoldBackgroundColor: NeonColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: NeonColors.cyan,
      secondary: NeonColors.magenta,
      surface: NeonColors.surface,
      error: NeonColors.down,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: NeonColors.bg,
      elevation: 0,
    ),
  );
}

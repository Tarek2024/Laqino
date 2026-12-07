import 'package:flutter/material.dart';

const Color kNavy = Color(0xFF0F2A5C);
const Color kNavyDeep = Color(0xFF0A1D40);
const Color kBg = Color(0xFFF4F6FA);

ThemeData adminTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: kNavy,
    primary: kNavy,
    brightness: Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kBg,
    appBarTheme: const AppBarTheme(
      backgroundColor: kNavy,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: Colors.white,
        fontSize: 19,
        fontWeight: FontWeight.w800,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: kNavy.withValues(alpha: 0.12),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFD6DEEB)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFD6DEEB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: kNavy, width: 1.6),
      ),
    ),
    // شيب الفلاتر: نص غامق على أبيض، والمختار خلفية كحلي فاتحة + علامة صح.
    chipTheme: ChipThemeData(
      labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: kNavyDeep),
      secondaryLabelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: kNavyDeep),
      backgroundColor: Colors.white,
      selectedColor: kNavy.withValues(alpha: 0.14),
      disabledColor: const Color(0xFFEDF1F7),
      side: const BorderSide(color: Color(0xFFB9C6DB), width: 1.1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      showCheckmark: true,
      checkmarkColor: kNavyDeep,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
    ),
  );
}

/// لون الحالة في الشارات: أخضر مكتمل، أحمر ملغي، برتقالي محتاج تدخل، أزرق شغّال.
Color statusColor(String status) {
  switch (status) {
    case 'completed':
      return const Color(0xFF1B7F3B);
    case 'cancelled':
    case 'rejected':
      return const Color(0xFFB3261E);
    case 'disputed':
      return const Color(0xFFB26A00);
    case 'awaiting_confirmation':
    case 'pending':
      return const Color(0xFFB26A00);
    case 'searching':
      return const Color(0xFF1565C0);
    default:
      return kNavy;
  }
}

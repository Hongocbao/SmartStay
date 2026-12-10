import 'package:flutter/material.dart';
import '../services/local_storage_service.dart';

/// Hệ thống Design Tokens phẳng chuẩn hóa cho SmartStay (Editorial-Utility · Indigo / Slate).
/// 5 màu cốt lõi Light Mode: #FFFFFF · #F7F8FA · #E2E8F0 · #0F172A · #4338CA
/// 5 màu cốt lõi Dark Mode:  #111827 · #0B1120 · #1E293B · #F8FAFC · #818CF8
class SmartStayColors {
  SmartStayColors._();

  // ===== 5 Core Flat Hex Tokens (Light) =====
  static const Color surface = Color(0xFFFFFFFF);
  static const Color canvas = Color(0xFFF7F8FA);
  static const Color border = Color(0xFFE2E8F0);
  static const Color ink = Color(0xFF0F172A);
  static const Color accent = Color(0xFF4338CA);

  // ===== Derived Neutrals & Accent Hover/Soft =====
  static const Color inkSecondary = Color(0xFF475569);
  static const Color inkMuted = Color(0xFF64748B);
  static const Color borderStrong = Color(0xFFCBD5E1);
  static const Color accentHover = Color(0xFF3730A3);
  static const Color accentSoft = Color(0xFFEEF2FF);
  static const Color accentDark = Color(0xFF818CF8);

  // ===== Backwards-compatible Semantic Aliases =====
  static const Color primary = accent;
  static const Color primaryDark = accentHover;
  static const Color primaryLight = accentSoft;

  // ===== 3 Functional Status Colors (chỉ dùng cho status pill & cảnh báo nghiệp vụ) =====
  static const Color success = Color(0xFF047857);
  static const Color successSoft = Color(0xFFECFDF5);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFFFBEB);
  static const Color danger = Color(0xFFBE123C);
  static const Color dangerSoft = Color(0xFFFFF1F2);
  static const Color info = accent;
  static const Color infoSoft = accentSoft;

  // ===== Light & Dark Surfaces =====
  static const Color bgLight = canvas;
  static const Color surfaceLight = surface;
  static const Color borderLight = border;
  static const Color textPrimaryLight = ink;
  static const Color textSecondaryLight = inkSecondary;

  static const Color bgDark = Color(0xFF0B1120);
  static const Color surfaceDark = Color(0xFF111827);
  static const Color borderDark = Color(0xFF1E293B);
  static const Color textPrimaryDark = Color(0xFFF8FAFC);
  static const Color textSecondaryDark = Color(0xFF94A3B8);

  static Color surfaceOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? surfaceDark : surface;

  static Color canvasOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? bgDark : canvas;

  static Color borderOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? borderDark : border;

  static Color inkOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? textPrimaryDark : ink;

  static Color secondaryInkOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? textSecondaryDark
          : inkSecondary;

  static Color mutedInkOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? textSecondaryDark
          : inkMuted;

  static Color accentOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? accentDark : accent;
}

class SmartStaySpacing {
  SmartStaySpacing._();

  // Grid 4px / 8px
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;

  // Radius hierarchy (6 / 8 / 12 / full)
  static const double radiusXs = 6;
  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 12;
  static const double radiusXl = 12;
}

/// Thang chữ chuẩn hóa sử dụng Be Vietnam Pro + tabular-nums cho số tiền, mã phòng, công tơ.
class SmartStayTypography {
  SmartStayTypography._();

  static const String fontFamily = 'BeVietnamPro';
  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  static TextStyle kpi(BuildContext context, {Color? color, bool compact = false}) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: compact ? 22 : 28,
        fontWeight: FontWeight.w600,
        height: 1.15,
        letterSpacing: -0.5,
        fontFeatures: tabularFeatures,
        color: color ?? SmartStayColors.inkOf(context),
      );

  static TextStyle pageTitle(BuildContext context, {bool compact = false}) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: compact ? 18 : 20,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.3,
        color: SmartStayColors.inkOf(context),
      );

  static TextStyle sectionTitle(BuildContext context) => TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        letterSpacing: -0.15,
        color: SmartStayColors.inkOf(context),
      );

  static TextStyle cardTitle(BuildContext context, {Color? color}) => TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: color ?? SmartStayColors.inkOf(context),
      );

  static TextStyle body(BuildContext context, {Color? color}) => TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: color ?? SmartStayColors.inkOf(context),
      );

  static TextStyle label(BuildContext context, {Color? color}) => TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: color ?? SmartStayColors.secondaryInkOf(context),
      );

  static TextStyle meta(BuildContext context, {Color? color, bool tabular = false}) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.35,
        fontFeatures: tabular ? tabularFeatures : null,
        color: color ?? SmartStayColors.mutedInkOf(context),
      );

  static TextStyle numeric(
    BuildContext context, {
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w600,
    Color? color,
  }) =>
      TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
        fontWeight: fontWeight,
        height: 1.25,
        fontFeatures: tabularFeatures,
        color: color ?? SmartStayColors.inkOf(context),
      );
}

class SmartStayTheme {
  SmartStayTheme._();

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: SmartStayColors.accent,
      onPrimary: Colors.white,
      primaryContainer: SmartStayColors.accentSoft,
      onPrimaryContainer: SmartStayColors.accentHover,
      secondary: SmartStayColors.inkSecondary,
      onSecondary: Colors.white,
      surface: SmartStayColors.surface,
      onSurface: SmartStayColors.ink,
      surfaceContainerHighest: SmartStayColors.canvas,
      outline: SmartStayColors.border,
      outlineVariant: SmartStayColors.border,
      error: SmartStayColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: SmartStayColors.canvas,
      fontFamily: SmartStayTypography.fontFamily,
      appBarTheme: const AppBarTheme(
        surfaceTintColor: Colors.transparent,
        backgroundColor: SmartStayColors.surface,
        foregroundColor: SmartStayColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontFamily: SmartStayTypography.fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: SmartStayColors.ink,
          letterSpacing: -0.25,
        ),
      ),
      cardTheme: CardThemeData(
        color: SmartStayColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
          side: const BorderSide(color: SmartStayColors.border, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: SmartStayColors.border,
        thickness: 1,
        space: 1,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SmartStayColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SmartStayColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: SmartStayColors.surface,
          foregroundColor: SmartStayColors.ink,
          side: const BorderSide(color: SmartStayColors.borderStrong, width: 1),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: SmartStayColors.inkSecondary,
          minimumSize: const Size(40, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: SmartStayColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.accent, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
        ),
      ),
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: SmartStayColors.accentDark,
      onPrimary: SmartStayColors.bgDark,
      primaryContainer: Color(0xFF1E1B4B),
      onPrimaryContainer: Color(0xFFE0E7FF),
      secondary: SmartStayColors.textSecondaryDark,
      onSecondary: SmartStayColors.bgDark,
      surface: SmartStayColors.surfaceDark,
      onSurface: SmartStayColors.textPrimaryDark,
      surfaceContainerHighest: SmartStayColors.bgDark,
      outline: SmartStayColors.borderDark,
      outlineVariant: SmartStayColors.borderDark,
      error: Color(0xFFFB7185),
      onError: SmartStayColors.bgDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: SmartStayColors.bgDark,
      fontFamily: SmartStayTypography.fontFamily,
      appBarTheme: const AppBarTheme(
        surfaceTintColor: Colors.transparent,
        backgroundColor: SmartStayColors.surfaceDark,
        foregroundColor: SmartStayColors.textPrimaryDark,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontFamily: SmartStayTypography.fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: SmartStayColors.textPrimaryDark,
          letterSpacing: -0.25,
        ),
      ),
      cardTheme: CardThemeData(
        color: SmartStayColors.surfaceDark,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
          side: const BorderSide(color: SmartStayColors.borderDark, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: SmartStayColors.borderDark,
        thickness: 1,
        space: 1,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SmartStayColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SmartStayColors.accent,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: SmartStayColors.surfaceDark,
          foregroundColor: SmartStayColors.textPrimaryDark,
          side: const BorderSide(color: Color(0xFF334155), width: 1),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: SmartStayColors.textSecondaryDark,
          minimumSize: const Size(40, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          ),
          textStyle: const TextStyle(
            fontFamily: SmartStayTypography.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
        ),
      ),
    );
  }
}

/// Bộ quản lý chế độ Sáng/Tối toàn ứng dụng (lưu bền vững bằng SharedPreferences / localStorage).
class ThemeController extends ChangeNotifier {
  static const String _storageKey = 'smartstay_theme_mode';

  ThemeMode _mode = ThemeMode.light;
  ThemeMode get mode => _mode;
  bool get isDark => _mode == ThemeMode.dark;

  ThemeController() {
    _hydrateSavedMode();
  }

  void _hydrateSavedMode() {
    final saved = LocalStorageService.getString(_storageKey);
    if (saved == 'dark') {
      _mode = ThemeMode.dark;
    } else if (saved == 'light') {
      _mode = ThemeMode.light;
    }
  }

  void toggle() {
    _mode = isDark ? ThemeMode.light : ThemeMode.dark;
    LocalStorageService.writeSync(_storageKey, isDark ? 'dark' : 'light');
    notifyListeners();
  }

  void setMode(ThemeMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    LocalStorageService.writeSync(
      _storageKey,
      mode == ThemeMode.dark ? 'dark' : 'light',
    );
    notifyListeners();
  }
}

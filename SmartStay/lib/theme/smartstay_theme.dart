import 'package:flutter/material.dart';
import '../services/local_storage_service.dart';

/// Hệ thống Design Tokens phẳng chuẩn hóa cho SmartStay (Editorial-Utility · Indigo / Slate).
///
/// Light Mode (dịu mắt, tách khối rõ):
/// - Canvas / Scaffold: #EEF2F6
/// - Sidebar:           #F8FAFC
/// - Card / Surface:    #FFFFFF (viền #CBD5E1)
/// - Input Fill:        #F8FAFC (viền #CBD5E1)
/// - Primary Ink:       #0F172A · Secondary: #475569 · Muted: #64748B
/// - Accent:            #4338CA
///
/// Dark Mode (đồng bộ toàn màn hình, tương phản WCAG >= 4.5:1):
/// - Canvas / Scaffold: #0B1120
/// - Sidebar / Topbar:  #0F172A
/// - Card / Surface:    #1E293B (viền #334155)
/// - Input Fill:        #0F172A (viền #334155, chữ #F8FAFC, label #94A3B8)
/// - Primary Ink:       #F8FAFC · Secondary: #CBD5E1 · Muted: #94A3B8
/// - Accent Text:       #A5B4FC (8.2:1 trên #1E293B) · Accent Fill: #4F46E5
class SmartStayColors {
  SmartStayColors._();

  // ===== Light Mode Core Tokens (Canvas #E2E8F0 · Floor #F8FAFC · Card #FFFFFF · Sidebar #0F172A) =====
  static const Color surface = Color(0xFFFFFFFF);
  static const Color canvas = Color(0xFFE2E8F0);
  static const Color floorGroupLight = Color(0xFFF8FAFC);
  static const Color sidebarLight = Color(0xFF0F172A);
  static const Color inputFillLight = Color(0xFFF8FAFC);
  static const Color border = Color(0xFFCBD5E1);
  static const Color dividerLight = Color(0xFFE2E8F0);
  static const Color borderStrong = Color(0xFF94A3B8);
  static const Color ink = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF334155);
  static const Color inkMuted = Color(0xFF64748B);
  static const Color accent = Color(0xFF4338CA);
  static const Color accentHover = Color(0xFF3730A3);
  static const Color accentSoft = Color(0xFFEEF2FF);
  static const Color priceLight = Color(0xFF1D4ED8);
  static const Color priceDark = Color(0xFF93C5FD);
  static const Color purple = Color(0xFF7E22CE);
  static const Color purpleSoft = Color(0xFFF3E8FF);
  static const Color purpleDark = Color(0xFFE9D5FF);
  static const Color purpleSoftDark = Color(0xFF3B0764);

  // ===== Dark Mode Core Tokens =====
  static const Color bgDark = Color(0xFF0B1120);
  static const Color sidebarDark = Color(0xFF0F172A);
  static const Color topbarDark = Color(0xFF0F172A);
  static const Color inputFillDark = Color(0xFF0F172A);
  static const Color surfaceDark = Color(0xFF1E293B);
  static const Color surfaceSubtleDark = Color(0xFF0F172A);
  static const Color borderDark = Color(0xFF334155);
  static const Color borderStrongDark = Color(0xFF475569);
  static const Color textPrimaryDark = Color(0xFFF8FAFC);
  static const Color textSecondaryDark = Color(0xFFCBD5E1);
  static const Color textMutedDark = Color(0xFF94A3B8);
  static const Color accentDark = Color(0xFF818CF8);
  static const Color accentTextDark = Color(0xFFA5B4FC);
  static const Color accentFillDark = Color(0xFF4F46E5);
  static const Color accentSoftDark = Color(0xFF1E1B4B);

  // ===== Backwards-compatible Semantic Aliases =====
  static const Color primary = accent;
  static const Color primaryDark = accentHover;
  static const Color primaryLight = accentSoft;
  static const Color bgLight = canvas;
  static const Color surfaceLight = surface;
  static const Color borderLight = border;
  static const Color textPrimaryLight = ink;
  static const Color textSecondaryLight = inkSecondary;

  // ===== Functional Status Colors (Light — đậm nét, dễ quét bằng mắt) =====
  static const Color success = Color(0xFF15803D);
  static const Color successSoft = Color(0xFFDCFCE7);
  static const Color warning = Color(0xFFB45309);
  static const Color warningSoft = Color(0xFFFEF3C7);
  static const Color danger = Color(0xFFBE123C);
  static const Color dangerSoft = Color(0xFFFFE4E6);
  static const Color info = Color(0xFF1D4ED8);
  static const Color infoSoft = Color(0xFFDBEAFE);

  // ===== 3 Functional Status Colors (Dark — WCAG >= 7:1 trên #1E293B) =====
  static const Color successDark = Color(0xFF6EE7B7);
  static const Color successSoftDark = Color(0xFF064E3B);
  static const Color warningDark = Color(0xFFFCD34D);
  static const Color warningSoftDark = Color(0xFF451A03);
  static const Color dangerDark = Color(0xFFFDA4AF);
  static const Color dangerSoftDark = Color(0xFF4C0519);
  static const Color infoDark = Color(0xFFA5B4FC);
  static const Color infoSoftDark = Color(0xFF1E1B4B);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color surfaceOf(BuildContext context) =>
      isDark(context) ? surfaceDark : surface;

  static Color surfaceSubtleOf(BuildContext context) =>
      isDark(context) ? surfaceSubtleDark : floorGroupLight;

  static Color floorGroupOf(BuildContext context) =>
      isDark(context) ? sidebarDark : floorGroupLight;

  static Color priceOf(BuildContext context) =>
      isDark(context) ? priceDark : priceLight;

  static Color purpleOf(BuildContext context) =>
      isDark(context) ? purpleDark : purple;

  static Color purpleSoftOf(BuildContext context) =>
      isDark(context) ? purpleSoftDark : purpleSoft;

  static Color canvasOf(BuildContext context) =>
      isDark(context) ? bgDark : canvas;

  static Color sidebarOf(BuildContext context) =>
      isDark(context) ? sidebarDark : sidebarLight;

  static Color topbarOf(BuildContext context) =>
      isDark(context) ? topbarDark : surface;

  static Color inputFillOf(BuildContext context) =>
      isDark(context) ? inputFillDark : inputFillLight;

  static Color borderOf(BuildContext context) =>
      isDark(context) ? borderDark : border;

  static Color dividerOf(BuildContext context) =>
      isDark(context) ? borderDark : dividerLight;

  static Color borderStrongOf(BuildContext context) =>
      isDark(context) ? borderStrongDark : borderStrong;

  static Color inkOf(BuildContext context) =>
      isDark(context) ? textPrimaryDark : ink;

  static Color secondaryInkOf(BuildContext context) =>
      isDark(context) ? textSecondaryDark : inkSecondary;

  static Color mutedInkOf(BuildContext context) =>
      isDark(context) ? textMutedDark : inkMuted;

  /// Màu nhấn dùng cho chữ/icon trên nền surface (đảm bảo contrast >= 8:1 ở cả 2 chế độ).
  static Color accentOf(BuildContext context) =>
      isDark(context) ? accentTextDark : accent;

  /// Màu nhấn đậm dùng làm nền nút/thumb chứa chữ hoặc icon trắng (contrast >= 6:1 cả 2 chế độ).
  static Color accentFillOf(BuildContext context) =>
      isDark(context) ? accentFillDark : accent;

  static Color accentSoftOf(BuildContext context) =>
      isDark(context) ? accentSoftDark : accentSoft;

  static Color successOf(BuildContext context) =>
      isDark(context) ? successDark : success;

  static Color successSoftOf(BuildContext context) =>
      isDark(context) ? successSoftDark : successSoft;

  static Color warningOf(BuildContext context) =>
      isDark(context) ? warningDark : warning;

  static Color warningSoftOf(BuildContext context) =>
      isDark(context) ? warningSoftDark : warningSoft;

  static Color dangerOf(BuildContext context) =>
      isDark(context) ? dangerDark : danger;

  static Color dangerSoftOf(BuildContext context) =>
      isDark(context) ? dangerSoftDark : dangerSoft;

  static Color infoOf(BuildContext context) =>
      isDark(context) ? infoDark : info;

  static Color infoSoftOf(BuildContext context) =>
      isDark(context) ? infoSoftDark : infoSoft;
}

/// Extension gọn giúp màn hình truy cập nhanh các token màu theo Light/Dark hiện tại.
extension SmartStayThemeContext on BuildContext {
  bool get isDarkMode => SmartStayColors.isDark(this);
  ColorScheme get ssColors => Theme.of(this).colorScheme;
  Color get ssCanvas => SmartStayColors.canvasOf(this);
  Color get ssSurface => SmartStayColors.surfaceOf(this);
  Color get ssSurfaceSubtle => SmartStayColors.surfaceSubtleOf(this);
  Color get ssInputFill => SmartStayColors.inputFillOf(this);
  Color get ssBorder => SmartStayColors.borderOf(this);
  Color get ssDivider => SmartStayColors.dividerOf(this);
  Color get ssInk => SmartStayColors.inkOf(this);
  Color get ssInkSecondary => SmartStayColors.secondaryInkOf(this);
  Color get ssInkMuted => SmartStayColors.mutedInkOf(this);
  Color get ssAccent => SmartStayColors.accentOf(this);
  Color get ssAccentSoft => SmartStayColors.accentSoftOf(this);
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

  static TextStyle kpi(
    BuildContext context, {
    Color? color,
    bool compact = false,
  }) =>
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

  static TextStyle meta(
    BuildContext context, {
    Color? color,
    bool tabular = false,
  }) =>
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
      onSurfaceVariant: SmartStayColors.inkMuted,
      surfaceContainerLowest: SmartStayColors.surface,
      surfaceContainerLow: SmartStayColors.sidebarLight,
      surfaceContainer: SmartStayColors.canvas,
      surfaceContainerHigh: Color(0xFFE2E8F0),
      surfaceContainerHighest: SmartStayColors.canvas,
      outline: SmartStayColors.border,
      outlineVariant: SmartStayColors.dividerLight,
      error: SmartStayColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: SmartStayColors.canvas,
      canvasColor: SmartStayColors.surface,
      cardColor: SmartStayColors.surface,
      fontFamily: SmartStayTypography.fontFamily,
      appBarTheme: const AppBarTheme(
        surfaceTintColor: Colors.transparent,
        backgroundColor: SmartStayColors.surface,
        foregroundColor: SmartStayColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: SmartStayColors.ink),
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
      dialogTheme: DialogThemeData(
        backgroundColor: SmartStayColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
          side: const BorderSide(color: SmartStayColors.border, width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: SmartStayColors.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: SmartStayColors.surface,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: SmartStayColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          side: const BorderSide(color: SmartStayColors.border),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: SmartStayColors.dividerLight,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: SmartStayColors.accent,
        unselectedLabelColor: SmartStayColors.inkMuted,
        indicatorColor: SmartStayColors.accent,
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
          backgroundColor: Colors.transparent,
          foregroundColor: SmartStayColors.ink,
          side: const BorderSide(color: SmartStayColors.border, width: 1),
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
          foregroundColor: SmartStayColors.accent,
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
        fillColor: SmartStayColors.inputFillLight,
        labelStyle: const TextStyle(
          color: SmartStayColors.inkMuted,
          fontSize: 13,
        ),
        floatingLabelStyle: const TextStyle(
          color: SmartStayColors.accent,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: const TextStyle(
          color: SmartStayColors.inkMuted,
          fontSize: 13,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.border),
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
      primary: SmartStayColors.accentTextDark,
      onPrimary: SmartStayColors.bgDark,
      primaryContainer: SmartStayColors.accentSoftDark,
      onPrimaryContainer: Color(0xFFE0E7FF),
      secondary: SmartStayColors.textSecondaryDark,
      onSecondary: SmartStayColors.bgDark,
      surface: SmartStayColors.surfaceDark,
      onSurface: SmartStayColors.textPrimaryDark,
      onSurfaceVariant: SmartStayColors.textMutedDark,
      surfaceContainerLowest: SmartStayColors.bgDark,
      surfaceContainerLow: SmartStayColors.sidebarDark,
      surfaceContainer: SmartStayColors.surfaceDark,
      surfaceContainerHigh: Color(0xFF283548),
      surfaceContainerHighest: SmartStayColors.borderDark,
      outline: SmartStayColors.borderDark,
      outlineVariant: SmartStayColors.borderDark,
      error: SmartStayColors.dangerDark,
      onError: SmartStayColors.bgDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: SmartStayColors.bgDark,
      canvasColor: SmartStayColors.surfaceDark,
      cardColor: SmartStayColors.surfaceDark,
      fontFamily: SmartStayTypography.fontFamily,
      appBarTheme: const AppBarTheme(
        surfaceTintColor: Colors.transparent,
        backgroundColor: SmartStayColors.topbarDark,
        foregroundColor: SmartStayColors.textPrimaryDark,
        elevation: 0,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: SmartStayColors.textPrimaryDark),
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
      dialogTheme: DialogThemeData(
        backgroundColor: SmartStayColors.surfaceDark,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusMd),
          side: const BorderSide(color: SmartStayColors.borderDark, width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: SmartStayColors.surfaceDark,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: SmartStayColors.surfaceDark,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: SmartStayColors.surfaceDark,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          side: const BorderSide(color: SmartStayColors.borderDark),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: SmartStayColors.borderDark,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: SmartStayColors.accentTextDark,
        unselectedLabelColor: SmartStayColors.textMutedDark,
        indicatorColor: SmartStayColors.accentTextDark,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SmartStayColors.accentFillDark,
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
          backgroundColor: SmartStayColors.accentFillDark,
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
          backgroundColor: Colors.transparent,
          foregroundColor: SmartStayColors.textPrimaryDark,
          side: const BorderSide(
            color: SmartStayColors.borderStrongDark,
            width: 1,
          ),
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
          foregroundColor: SmartStayColors.accentTextDark,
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
        fillColor: SmartStayColors.inputFillDark,
        labelStyle: const TextStyle(
          color: SmartStayColors.textMutedDark,
          fontSize: 13,
        ),
        floatingLabelStyle: const TextStyle(
          color: SmartStayColors.accentTextDark,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: const TextStyle(
          color: Color(0xFF64748B),
          fontSize: 13,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.borderDark),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(color: SmartStayColors.borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SmartStaySpacing.radiusSm),
          borderSide: const BorderSide(
            color: SmartStayColors.accentDark,
            width: 1.5,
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

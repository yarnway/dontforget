import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/settings.dart';

/// Reuse immutable themes across settings and reminder rebuilds.
abstract final class AppTheme {
  static final light = _build(Brightness.light);
  static final dark = _build(Brightness.dark);

  static const workspaceMaxWidth = 1040.0;
  static const tabularFigures = <FontFeature>[FontFeature.tabularFigures()];

  static ThemeMode mode(AppAppearance appearance) => switch (appearance) {
    AppAppearance.system => ThemeMode.system,
    AppAppearance.light => ThemeMode.light,
    AppAppearance.dark => ThemeMode.dark,
  };

  /// AA-verified semantic accent for Q1..Q4 across cards, boards, dashboard and
  /// detail views (>= 4.5:1 against both active and recessed card surfaces,
  /// including 12%-tinted Light Q2 badge backgrounds).
  static Color quadrantColor(Brightness brightness, int level) {
    final dark = brightness == Brightness.dark;
    return switch (level) {
      1 => dark ? const Color(0xFFF28B82) : const Color(0xFFC62828),
      2 => dark ? const Color(0xFFF6BF60) : const Color(0xFF9E4706),
      3 => dark ? const Color(0xFF8AB4F8) : const Color(0xFF1D56B8),
      _ => dark ? const Color(0xFF7CD4A8) : const Color(0xFF1F6E58),
    };
  }

  static IconData quadrantIcon(int level) => switch (level) {
    1 => Icons.notifications_active_outlined,
    2 => Icons.star_outline_rounded,
    3 => Icons.checklist_rounded,
    _ => Icons.notes_rounded,
  };

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    // Porcelain-Mist & Ocean-Jade (Light) / Velvet Obsidian-Jade (Dark):
    // relies on calm tonal surface separation and soft hairlines rather than harsh wireframes.
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFF28696B),
      brightness: brightness,
      primary: dark ? const Color(0xFF7ED6CC) : const Color(0xFF1E6668),
      surface: dark ? const Color(0xFF0F1517) : const Color(0xFFF3F6F8),
      surfaceContainerLowest: dark
          ? const Color(0xFF0B1012)
          : const Color(0xFFF8FAFC),
      surfaceContainerLow: dark ? const Color(0xFF172023) : Colors.white,
      surfaceContainer: dark
          ? const Color(0xFF1E2A2E)
          : const Color(0xFFECF2F5),
      surfaceContainerHigh: dark
          ? const Color(0xFF253338)
          : const Color(0xFFE3ECEF),
      surfaceContainerHighest: dark
          ? const Color(0xFF2E3E44)
          : const Color(0xFFD8E4E8),
    );
    final subtleBorder = colors.outlineVariant.withValues(
      alpha: dark ? 0.36 : 0.46,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        // A transparent app bar otherwise infers a dark background and leaves
        // white iOS status icons against the app's independent light theme.
        systemOverlayStyle: dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: CardThemeData(
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        color: colors.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: subtleBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        elevation: 0,
        backgroundColor: colors.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: dark ? 0.45 : 0.55),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: dark ? 0.45 : 0.12),
        color: colors.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: dark ? 0.45 : 0.55),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        side: BorderSide(
          color: colors.outlineVariant.withValues(alpha: dark ? 0.34 : 0.44),
        ),
        selectedColor: colors.secondaryContainer,
        backgroundColor: colors.surfaceContainerLow,
        labelStyle: TextStyle(
          color: colors.onSurface,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        secondaryLabelStyle: TextStyle(
          color: colors.onSecondaryContainer,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          color: colors.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(color: colors.onInverseSurface, fontSize: 12),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant.withValues(alpha: dark ? 0.38 : 0.48),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainerLow,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: colors.outlineVariant.withValues(alpha: dark ? 0.42 : 0.55),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colors.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: dark ? 0.48 : 0.62),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        strokeCap: StrokeCap.round,
        linearTrackColor: colors.surfaceContainerHighest,
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(999),
        thickness: const WidgetStatePropertyAll<double>(6),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          final active =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged);
          return colors.onSurfaceVariant.withValues(
            alpha: active ? (dark ? 0.48 : 0.42) : (dark ? 0.24 : 0.2),
          );
        }),
      ),
    );
  }
}

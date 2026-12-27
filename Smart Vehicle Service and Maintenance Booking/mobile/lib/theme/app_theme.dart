import 'package:flutter/material.dart';

import '../widgets/glass.dart';

/// Palette: Deep Forest, Golden Hour, Terracotta Clay and Warm Sand.
class AppColors {
  AppColors._();

  /// Deep Forest: main actions, icons and header cards.
  static const primary = Color(0xFF0F3D3A);
  static const primaryDark = Color(0xFF0A2B29);
  static const muted = Color(0xFF46524E);

  /// Golden Hour: stars and highlights. Too light for text on glass; use
  /// [pending] there.
  static const accent = Color(0xFFF4B13B);

  /// Deep gold for "waiting" and "needs attention" labels.
  static const pending = Color(0xFF8A5600);

  /// Terracotta Clay: the user's own place on the map.
  static const clay = Color(0xFFE0745E);

  /// Deeper terracotta that white text is readable on (sale badges).
  static const sale = Color(0xFFBF4F38);
  static const error = Color(0xFFB3261E);

  // See-through, so the glass background shows behind icons and info boxes.
  static const sand = Color(0x99F2E6D6);
  static const sage = Color(0xB3CBDCD2);
  static const border = Color(0xFFD9D0C0);

  /// Behind the selected tab or chip.
  static const selected = Color(0x330F3D3A);

  /// Tinted glass for the dark header cards.
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xE8235F58), Color(0xF50F3D3A)],
  );
  static const heroBorder = Color(0x66FFFFFF);

  /// Fill for controls and small tiles that sit on the background.
  static const glassFill = Color(0x99FFFFFF);
  static const glassEdge = Color(0xD9FFFFFF);
}

class AppTheme {
  AppTheme._();

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      secondary: AppColors.accent,
      onSecondary: AppColors.primaryDark,
      secondaryContainer: const Color(0xFFD5E2DA),
      onSecondaryContainer: AppColors.primaryDark,
      tertiary: AppColors.clay,
      error: AppColors.error,
      surface: Colors.white,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: AppColors.border),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      // Every page gets its background from the page transition instead.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent, // or chips get a solid white sheet; dropdowns set their own
      pageTransitionsTheme: GlassPageTransitionsBuilder.theme(),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.primaryDark,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryDark),
        titleMedium: TextStyle(fontWeight: FontWeight.w600, color: AppColors.primaryDark),
        bodyMedium: TextStyle(color: AppColors.primaryDark),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.glassFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.error),
        ),
        focusedErrorBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.error, width: 1.6),
        ),
        labelStyle: const TextStyle(color: AppColors.muted),
        prefixIconColor: AppColors.muted,
        errorMaxLines: 2,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.glassFill,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.glassEdge),
        ),
      ),
      chipTheme: ChipThemeData(
        color: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? AppColors.selected : AppColors.glassFill,
        ),
        side: const BorderSide(color: AppColors.glassEdge),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xD9FFFFFF),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: Colors.white),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: const Color(0xF2FFFFFF),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.white),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      tabBarTheme: const TabBarThemeData(dividerColor: AppColors.glassEdge),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xF00A2B29),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}

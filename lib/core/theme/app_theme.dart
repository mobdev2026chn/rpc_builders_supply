import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Typography helpers matching the web app:
///  * Website  → headings in "Baloo 2" (font-display), body in "Inter",
///               numbers / codes in "IBM Plex Mono".
///  * Panel    → everything in "Outfit".
class AppFonts {
  AppFonts._();

  static TextStyle display({
    double? size,
    FontWeight weight = FontWeight.w700,
    Color? color,
    double? height,
    double? letterSpacing,
  }) =>
      GoogleFonts.baloo2(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
      );

  static TextStyle body({
    double? size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) =>
      GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
      );

  static TextStyle mono({
    double? size,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double? letterSpacing,
  }) =>
      GoogleFonts.ibmPlexMono(
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: letterSpacing,
      );

  static TextStyle panel({
    double? size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) =>
      GoogleFonts.outfit(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
      );
}

class AppTheme {
  AppTheme._();

  // ───────────────────────────────────────────────────────────────────────────
  // Customer (website) theme
  // ───────────────────────────────────────────────────────────────────────────
  static ThemeData customer() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: WebColors.brand700,
        primary: WebColors.brand700,
        onPrimary: Colors.white,
        secondary: WebColors.safety500,
        onSecondary: Colors.white,
        surface: WebColors.bgSurface,
        onSurface: WebColors.textBody,
        error: WebColors.danger,
      ),
      scaffoldBackgroundColor: WebColors.bgMain,
    );

    final bodyTheme = GoogleFonts.interTextTheme(base.textTheme).apply(
      bodyColor: WebColors.textBody,
      displayColor: WebColors.textPrimary,
    );
    // Headings use the display face (Baloo 2), like h1–h4 on the website.
    final textTheme = bodyTheme.copyWith(
      displayLarge: AppFonts.display(size: 40, weight: FontWeight.w800, color: WebColors.textPrimary),
      displayMedium: AppFonts.display(size: 34, weight: FontWeight.w800, color: WebColors.textPrimary),
      displaySmall: AppFonts.display(size: 28, weight: FontWeight.w700, color: WebColors.textPrimary),
      headlineLarge: AppFonts.display(size: 26, weight: FontWeight.w700, color: WebColors.textPrimary),
      headlineMedium: AppFonts.display(size: 22, weight: FontWeight.w700, color: WebColors.textPrimary),
      headlineSmall: AppFonts.display(size: 20, weight: FontWeight.w700, color: WebColors.textPrimary),
      titleLarge: AppFonts.display(size: 19, weight: FontWeight.w700, color: WebColors.textPrimary),
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: WebColors.slate200),
    );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: WebColors.bgHeader,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: AppFonts.display(size: 19, weight: FontWeight.w700, color: Colors.white),
      ),
      cardTheme: CardThemeData(
        color: WebColors.bgSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: WebColors.border),
        ),
      ),
      dividerTheme: const DividerThemeData(color: WebColors.border, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        hintStyle: AppFonts.body(size: 14, color: WebColors.slate400),
        labelStyle: AppFonts.body(size: 13, weight: FontWeight.w600, color: WebColors.slate700),
        prefixIconColor: WebColors.slate400,
        suffixIconColor: WebColors.slate400,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: WebColors.safety500, width: 1.6),
        ),
        errorBorder: inputBorder.copyWith(
          borderSide: const BorderSide(color: WebColors.danger),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: WebColors.safety500,
          foregroundColor: Colors.white,
          disabledBackgroundColor: WebColors.safety300,
          elevation: 0,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          textStyle: AppFonts.body(size: 14, weight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: WebColors.textPrimary,
          minimumSize: const Size(0, 46),
          side: const BorderSide(color: WebColors.concrete300, width: 1.4),
          textStyle: AppFonts.body(size: 14, weight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: WebColors.safety600,
          textStyle: AppFonts.body(size: 14, weight: FontWeight.w600),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        labelStyle: AppFonts.body(size: 12, weight: FontWeight.w600, color: WebColors.textSecondary),
        side: const BorderSide(color: WebColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        backgroundColor: Colors.white,
        selectedColor: WebColors.safety50,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: WebColors.safety100,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => AppFonts.body(
            size: 11,
            weight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? WebColors.safety600 : WebColors.textMuted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected) ? WebColors.safety600 : WebColors.textMuted,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: WebColors.slate900,
        contentTextStyle: AppFonts.body(size: 13, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: WebColors.safety500),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Staff (admin panel) theme — Outfit, royal blue structure, orange action
  // ───────────────────────────────────────────────────────────────────────────
  static ThemeData panel({required bool dark}) {
    final c = dark ? PanelColors.dark : PanelColors.light;
    final brightness = dark ? Brightness.dark : Brightness.light;

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(
        seedColor: c.primary,
        brightness: brightness,
        primary: c.primary,
        onPrimary: Colors.white,
        secondary: c.action,
        onSecondary: Colors.white,
        surface: c.bgCard,
        onSurface: c.textPrimary,
        error: c.danger,
      ),
      scaffoldBackgroundColor: c.bgLayout,
    );

    final textTheme = GoogleFonts.outfitTextTheme(base.textTheme).apply(
      bodyColor: c.textSecondary,
      displayColor: c.textPrimary,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: c.borderInput),
    );

    return base.copyWith(
      extensions: [c],
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgCard,
        foregroundColor: c.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
        iconTheme: IconThemeData(color: c.textSecondary),
      ),
      cardTheme: CardThemeData(
        color: c.bgCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.borderCard),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.borderSubtle, thickness: 1),
      drawerTheme: DrawerThemeData(backgroundColor: c.bgSider, surfaceTintColor: Colors.transparent),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bgInput,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        hintStyle: AppFonts.panel(size: 14, color: c.textSubtle),
        labelStyle: AppFonts.panel(size: 14, weight: FontWeight.w500, color: c.textMuted),
        prefixIconColor: c.textMuted,
        suffixIconColor: c.textMuted,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: c.action, width: 1.6),
        ),
        errorBorder: inputBorder.copyWith(borderSide: BorderSide(color: c.danger)),
      ),
      // Page actions (Add Vendor, Create Assignment Rule, …) are orange.
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.action,
        foregroundColor: Colors.white,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.action,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          textStyle: AppFonts.panel(size: 14, weight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 44),
          textStyle: AppFonts.panel(size: 14, weight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          minimumSize: const Size(0, 44),
          side: BorderSide(color: c.border),
          textStyle: AppFonts.panel(size: 14, weight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.action,
          textStyle: AppFonts.panel(size: 14, weight: FontWeight.w600),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        labelStyle: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textSecondary),
        side: BorderSide(color: c.border),
        backgroundColor: c.bgCard,
        selectedColor: c.actionLight,
        checkmarkColor: c.action,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.textMuted,
        textColor: c.textPrimary,
        titleTextStyle: AppFonts.panel(size: 14.5, weight: FontWeight.w500, color: c.textPrimary),
        subtitleTextStyle: AppFonts.panel(size: 12.5, color: c.textMuted),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.action,
        unselectedLabelColor: c.textMuted,
        indicatorColor: c.action,
        labelStyle: AppFonts.panel(size: 14, weight: FontWeight.w600),
        unselectedLabelStyle: AppFonts.panel(size: 14, weight: FontWeight.w500),
        dividerColor: c.borderSubtle,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.bgCard,
        indicatorColor: c.actionLight,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => AppFonts.panel(
            size: 11.5,
            weight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? c.action : c.textMuted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected) ? c.action : c.textMuted,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? c.bgElevated : const Color(0xFF0B1E3F),
        contentTextStyle: AppFonts.panel(size: 14, color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.action),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bgCard,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.bgCard,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.bgElevated,
        surfaceTintColor: Colors.transparent,
        textStyle: AppFonts.panel(size: 14, color: c.textPrimary),
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// Website (customer) palette — mirrors the CSS custom properties in
/// Frontend/src/web.css: Structural Blue (brand), Site Orange (safety) and
/// Concrete neutrals.
class WebColors {
  WebColors._();

  // Brand — Structural Blue
  static const brand50 = Color(0xFFEFF6FF);
  static const brand100 = Color(0xFFDBEAFE);
  static const brand200 = Color(0xFFBFDBFE);
  static const brand300 = Color(0xFF93C5FD);
  static const brand400 = Color(0xFF60A5FA);
  static const brand500 = Color(0xFF3B82F6);
  static const brand600 = Color(0xFF2563EB);
  static const brand700 = Color(0xFF1D4ED8);
  static const brand800 = Color(0xFF1E40AF);
  static const brand900 = Color(0xFF102855);

  // Safety — Site Orange (accent / CTA)
  static const safety50 = Color(0xFFFFF7ED);
  static const safety100 = Color(0xFFFFEDD5);
  static const safety200 = Color(0xFFFED7AA);
  static const safety300 = Color(0xFFFDBA74);
  static const safety400 = Color(0xFFFB923C);
  static const safety500 = Color(0xFFF97316);
  static const safety600 = Color(0xFFEA580C);
  static const safety700 = Color(0xFFC2410C);

  // Concrete — neutral grays
  static const concrete50 = Color(0xFFFAFAF9);
  static const concrete100 = Color(0xFFF5F5F4);
  static const concrete200 = Color(0xFFE7E5E4);
  static const concrete300 = Color(0xFFD6D3D1);
  static const concrete400 = Color(0xFFA8A29E);
  static const concrete500 = Color(0xFF78716C);
  static const concrete600 = Color(0xFF57534E);
  static const concrete700 = Color(0xFF44403C);
  static const concrete800 = Color(0xFF292524);
  static const concrete900 = Color(0xFF1C1917);

  // Semantic
  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFEAB308);
  static const danger = Color(0xFFEF4444);

  // Semantic aliases (same names as the CSS variables)
  static const bgMain = concrete50; // --bg-main
  static const bgSurface = Colors.white; // --bg-surface
  static const bgSurfaceMuted = concrete100; // --bg-surface-muted
  static const bgHeader = brand900; // --bg-header (navbar, footer, dark panels)
  static const bgHeaderSecondary = concrete800;
  static const bgAccent = safety500; // orange CTAs
  static const bgAccentHover = safety600;
  static const bgBrandSoft = brand50;
  static const bgAccentSoft = safety50;

  static const textPrimary = concrete900;
  static const textBody = concrete800;
  static const textSecondary = concrete700;
  static const textMuted = concrete500;
  static const textSubtle = concrete400;
  static const textBrand = brand700;
  static const textAccent = safety500;
  static const textAccentLight = safety300;

  static const border = concrete200;
  static const borderDark = concrete700;

  // Slate tones used by the customer auth modal / cards
  static const slate50 = Color(0xFFF8FAFC);
  static const slate100 = Color(0xFFF1F5F9);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate400 = Color(0xFF94A3B8);
  static const slate500 = Color(0xFF64748B);
  static const slate700 = Color(0xFF334155);
  static const slate800 = Color(0xFF1E293B);
  static const slate900 = Color(0xFF0F172A);
  static const slate950 = Color(0xFF020617);
  static const orange950 = Color(0xFF431407);
}

/// Admin-panel (staff) palette — mirrors Frontend/src/panel.css
/// ("Blue & Orange", logo-derived) for both light and dark modes.
@immutable
class PanelColors extends ThemeExtension<PanelColors> {
  const PanelColors({
    required this.bgLayout,
    required this.bgCard,
    required this.bgCardHover,
    required this.bgSider,
    required this.bgElevated,
    required this.bgMuted,
    required this.bgSubtle,
    required this.bgInput,
    required this.border,
    required this.borderCard,
    required this.borderSubtle,
    required this.borderInput,
    required this.borderFocus,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.textSubtle,
    required this.textInverse,
    required this.primary,
    required this.primaryHover,
    required this.primaryActive,
    required this.primaryLight,
    required this.primarySoft,
    required this.action,
    required this.actionHover,
    required this.actionActive,
    required this.actionLight,
    required this.actionSoft,
    required this.actionBorder,
    required this.actionText,
    required this.success,
    required this.successLight,
    required this.warning,
    required this.warningLight,
    required this.danger,
    required this.dangerLight,
    required this.info,
    required this.infoLight,
    required this.isDark,
  });

  final Color bgLayout;
  final Color bgCard;
  final Color bgCardHover;
  final Color bgSider;
  final Color bgElevated;
  final Color bgMuted;
  final Color bgSubtle;
  final Color bgInput;
  final Color border;
  final Color borderCard;
  final Color borderSubtle;
  final Color borderInput;
  final Color borderFocus;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color textSubtle;
  final Color textInverse;
  final Color primary;
  final Color primaryHover;
  final Color primaryActive;
  final Color primaryLight;
  final Color primarySoft;
  final Color action;
  final Color actionHover;
  final Color actionActive;
  final Color actionLight;
  final Color actionSoft;
  final Color actionBorder;
  final Color actionText;
  final Color success;
  final Color successLight;
  final Color warning;
  final Color warningLight;
  final Color danger;
  final Color dangerLight;
  final Color info;
  final Color infoLight;
  final bool isDark;

  static const light = PanelColors(
    bgLayout: Color(0xFFF4F7FC),
    bgCard: Color(0xFFFFFFFF),
    bgCardHover: Color(0xFFF8FAFD),
    bgSider: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFFFFFFF),
    bgMuted: Color(0xFFEFF3FA),
    bgSubtle: Color(0xFFF4F7FC),
    bgInput: Color(0xFFFFFFFF),
    border: Color(0xFFDDE5F2),
    borderCard: Color(0xFFE4ECF7),
    borderSubtle: Color(0xFFEDF1F9),
    borderInput: Color(0xFFCFD9EA),
    borderFocus: Color(0xFF1D4ED8),
    textPrimary: Color(0xFF0B1E3F),
    textSecondary: Color(0xFF334155),
    textMuted: Color(0xFF64748B),
    textSubtle: Color(0xFF94A3B8),
    textInverse: Color(0xFFFFFFFF),
    primary: Color(0xFF1D4ED8),
    primaryHover: Color(0xFF2563EB),
    primaryActive: Color(0xFF1E3A8A),
    primaryLight: Color(0xFFDBEAFE),
    primarySoft: Color(0xFFBFDBFE),
    action: Color(0xFFEA580C),
    actionHover: Color(0xFFF97316),
    actionActive: Color(0xFFC2410C),
    actionLight: Color(0xFFFFF7ED),
    actionSoft: Color(0xFFFFEDD5),
    actionBorder: Color(0xFFFED7AA),
    actionText: Color(0xFFC2410C),
    success: Color(0xFF16A34A),
    successLight: Color(0xFFF0FDF4),
    warning: Color(0xFFEA580C),
    warningLight: Color(0xFFFFF7ED),
    danger: Color(0xFFDC2626),
    dangerLight: Color(0xFFFEF2F2),
    info: Color(0xFF1D4ED8),
    infoLight: Color(0xFFEFF6FF),
    isDark: false,
  );

  static const dark = PanelColors(
    bgLayout: Color(0xFF0A1628),
    bgCard: Color(0xFF0F1E38),
    bgCardHover: Color(0xFF142A4D),
    bgSider: Color(0xFF08121F),
    bgElevated: Color(0xFF142A4D),
    bgMuted: Color(0xFF102240),
    bgSubtle: Color(0xFF0C1930),
    bgInput: Color(0xFF0C1930),
    border: Color(0xFF1A2E4D),
    borderCard: Color(0xFF1C3155),
    borderSubtle: Color(0xFF142643),
    borderInput: Color(0xFF22385C),
    borderFocus: Color(0xFF60A5FA),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF8899B3),
    textSubtle: Color(0xFF5F728F),
    textInverse: Color(0xFF0A1628),
    primary: Color(0xFF3B82F6),
    primaryHover: Color(0xFF60A5FA),
    primaryActive: Color(0xFF2563EB),
    primaryLight: Color(0x243B82F6),
    primarySoft: Color(0x383B82F6),
    action: Color(0xFFF97316),
    actionHover: Color(0xFFFB923C),
    actionActive: Color(0xFFEA580C),
    actionLight: Color(0x24F97316),
    actionSoft: Color(0x3DF97316),
    actionBorder: Color(0x66F97316),
    actionText: Color(0xFFFB923C),
    success: Color(0xFF22C55E),
    successLight: Color(0x2422C55E),
    warning: Color(0xFFF97316),
    warningLight: Color(0x24F97316),
    danger: Color(0xFFF87171),
    dangerLight: Color(0x24EF4444),
    info: Color(0xFF60A5FA),
    infoLight: Color(0x243B82F6),
    isDark: true,
  );

  @override
  PanelColors copyWith() => this;

  @override
  PanelColors lerp(ThemeExtension<PanelColors>? other, double t) {
    if (other is! PanelColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PanelColors(
      bgLayout: l(bgLayout, other.bgLayout),
      bgCard: l(bgCard, other.bgCard),
      bgCardHover: l(bgCardHover, other.bgCardHover),
      bgSider: l(bgSider, other.bgSider),
      bgElevated: l(bgElevated, other.bgElevated),
      bgMuted: l(bgMuted, other.bgMuted),
      bgSubtle: l(bgSubtle, other.bgSubtle),
      bgInput: l(bgInput, other.bgInput),
      border: l(border, other.border),
      borderCard: l(borderCard, other.borderCard),
      borderSubtle: l(borderSubtle, other.borderSubtle),
      borderInput: l(borderInput, other.borderInput),
      borderFocus: l(borderFocus, other.borderFocus),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textMuted: l(textMuted, other.textMuted),
      textSubtle: l(textSubtle, other.textSubtle),
      textInverse: l(textInverse, other.textInverse),
      primary: l(primary, other.primary),
      primaryHover: l(primaryHover, other.primaryHover),
      primaryActive: l(primaryActive, other.primaryActive),
      primaryLight: l(primaryLight, other.primaryLight),
      primarySoft: l(primarySoft, other.primarySoft),
      action: l(action, other.action),
      actionHover: l(actionHover, other.actionHover),
      actionActive: l(actionActive, other.actionActive),
      actionLight: l(actionLight, other.actionLight),
      actionSoft: l(actionSoft, other.actionSoft),
      actionBorder: l(actionBorder, other.actionBorder),
      actionText: l(actionText, other.actionText),
      success: l(success, other.success),
      successLight: l(successLight, other.successLight),
      warning: l(warning, other.warning),
      warningLight: l(warningLight, other.warningLight),
      danger: l(danger, other.danger),
      dangerLight: l(dangerLight, other.dangerLight),
      info: l(info, other.info),
      infoLight: l(infoLight, other.infoLight),
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension PanelColorsX on BuildContext {
  PanelColors get panel =>
      Theme.of(this).extension<PanelColors>() ?? PanelColors.light;
}

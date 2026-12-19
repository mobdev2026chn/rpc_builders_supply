import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/brand_logos.dart';
import '../widgets/staff_widgets.dart';
import 'integration_catalog.dart';

/// Info / warning callout (the web's antd `Alert`).
class SettingsBanner extends StatelessWidget {
  const SettingsBanner(this.message, {super.key, this.title, this.icon = Icons.info_outline_rounded, this.color});

  final String message;
  final String? title;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tint = color ?? c.info;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: c.isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      title!,
                      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                Text(message, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A figure with its label above and an optional footer (a link or a note) —
/// the small centred cards of the web's integration panels.
class SettingsStat extends StatelessWidget {
  const SettingsStat({super.key, required this.label, required this.value, this.color, this.footer, this.onTap});

  final String label;
  final String value;
  final Color? color;
  final String? footer;

  /// Makes [footer] a link.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Column(
        children: [
          Text(label, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppFonts.panel(size: 22, weight: FontWeight.w700, color: color ?? c.textPrimary),
          ),
          if (footer != null)
            Text(
              footer!,
              style: AppFonts.panel(
                size: onTap == null ? 11 : 12.5,
                weight: onTap == null ? FontWeight.w400 : FontWeight.w600,
                color: onTap == null ? c.textMuted : c.primary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Small grey heading inside a card.
class SettingsSubheading extends StatelessWidget {
  const SettingsSubheading(this.text, {super.key, this.icon, this.color});

  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 17, color: color ?? c.action),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(text, style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary)),
        ),
      ],
    );
  }
}

/// Logo, name, "● Connected" / "○ Not Configured" and the description — the
/// top of every integration page on the web.
class IntegrationHeader extends StatelessWidget {
  const IntegrationHeader({super.key, required this.entry, required this.connected, required this.description});

  final IntegrationEntry entry;
  final bool connected;
  final String description;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BrandLogo(entry.id, size: 48),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(entry.name, style: AppFonts.panel(size: 19, weight: FontWeight.w800, color: c.textPrimary)),
                  Pill(connected ? '● Connected' : '○ Not Configured', color: connected ? c.success : c.textMuted),
                ],
              ),
              const SizedBox(height: 4),
              Text(description, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted)),
            ],
          ),
        ),
      ],
    );
  }
}

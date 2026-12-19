import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/motion.dart';
import 'staff_nav.dart';
import 'widgets/staff_widgets.dart';

/// TEMPORARY — shown in place of a module that is outside the demo scope
/// (see `DemoScope` in demo_scope.dart). The module's own screens are untouched.
class ComingSoonScreen extends StatelessWidget {
  const ComingSoonScreen({super.key, required this.moduleKey});

  final String moduleKey;

  static const Map<String, String> _about = {
    ModuleKeys.userRoles: 'Roles, permissions and staff user accounts, with a full activity log.',
    ModuleKeys.hr: 'Staff records, attendance, payroll and incentives in one place.',
    ModuleKeys.accounts: 'Ledgers, payment approvals and financial summaries.',
    ModuleKeys.inventory: 'Stock items, stock movements and low-stock alerts.',
    ModuleKeys.documents: 'Company documents and staff reports, stored and shared securely.',
    ModuleKeys.planning: 'Architect & planning leads, work orders and the job-worker portal.',
    ModuleKeys.lab: 'Material tests, schedules and quality results.',
    ModuleKeys.vehicles: 'Fleet records, running expenses and service reminders.',
    ModuleKeys.reports: 'Business analytics and downloadable reports across every module.',
    ModuleKeys.settings: 'Integrations, system configuration and invoice settings.',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final module = findNavModule(moduleKey);
    final title = module?.label ?? 'Coming soon';
    final icon = module?.icon ?? Icons.hourglass_top_rounded;
    final features = [
      for (final child in module?.children ?? const <NavNode>[])
        if (child.label != 'Dashboard') child,
    ];

    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 40),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          c.action.withValues(alpha: c.isDark ? 0.28 : 0.16),
                          c.action.withValues(alpha: c.isDark ? 0.12 : 0.06),
                        ],
                      ),
                      border: Border.all(color: c.action.withValues(alpha: 0.3)),
                    ),
                    child: Icon(icon, size: 42, color: c.action),
                  ),
                  const SizedBox(height: 20),
                  Pill('COMING SOON', color: c.action),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 23, weight: FontWeight.w800, color: c.textPrimary, height: 1.2),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _about[moduleKey] ?? 'This module is in its final stage of development.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 15, color: c.textSecondary, height: 1.45),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'It will be available in an upcoming update.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 13.5, color: c.textMuted, height: 1.45),
                  ),
                  if (features.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (final f in features) _FeatureChip(icon: f.icon, label: f.label)],
                    ),
                  ],
                  const SizedBox(height: 30),
                  FilledButton.icon(
                    onPressed: () {
                      staffNavSelection.value = 'dashboard';
                      context.go('/staff');
                    },
                    icon: const Icon(Icons.space_dashboard_outlined, size: 18),
                    label: const Text('Back to dashboard'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.borderCard),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: c.textMuted),
          const SizedBox(width: 6),
          Text(label, style: AppFonts.panel(size: 12.5, weight: FontWeight.w500, color: c.textSecondary)),
        ],
      ),
    );
  }
}

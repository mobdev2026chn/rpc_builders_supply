import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';

/// /staff/lab — the live web route `erp/lab` renders only the "module under
/// development" page (`s6e` with `title: 'Lab Module'`), so mobile shows the
/// same page and nothing more.
class LabOverviewScreen extends StatelessWidget {
  const LabOverviewScreen({super.key});

  static const title = 'Lab Module';
  static const description =
      'The $title is currently under active development and will be available in an upcoming release.';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    const orange = Color(0xFFEA580C);
    return RequireAccess(
      module: ModuleKeys.lab,
      title: title,
      child: Scaffold(
        appBar: AppBar(title: const LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
          children: [
            Text('Dashboard  /  Special Modules  /  $title', style: AppFonts.panel(size: 12, color: c.textMuted)),
            const SizedBox(height: 12),
            PanelCard(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: Column(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(color: orange.withValues(alpha: 0.1), shape: BoxShape.circle),
                    child: const Icon(Icons.rocket_launch_outlined, color: orange, size: 32),
                  ),
                  const SizedBox(height: 18),
                  const Pill('UNDER DEVELOPMENT', color: orange, dense: true),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: c.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 14, color: c.textMuted, height: 1.5),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: orange),
                    onPressed: () => context.go('/staff'),
                    icon: const Icon(Icons.home_outlined, size: 18),
                    label: const Text('Return to Dashboard'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

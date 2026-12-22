import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../widgets/common.dart';
import 'employee_models.dart';

// Small pieces shared by the employees screens.

/// The web's antd Avatar: the profile photo, else the name's first letter
/// on a soft orange circle.
class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar({super.key, required this.name, this.photo = '', this.size = 38});
  final String name;
  final String photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? 'E' : name.trim()[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: empOrange.withValues(alpha: context.panel.isDark ? 0.2 : 0.12),
        border: Border.all(color: empOrange.withValues(alpha: 0.25)),
      ),
      child: photo.isNotEmpty
          ? AppNetworkImage(photo, fit: BoxFit.cover, placeholderIcon: Icons.person_outline_rounded)
          : Center(
              child: Text(
                letter,
                style: AppFonts.panel(size: size * 0.4, weight: FontWeight.w700, color: empOrange),
              ),
            ),
    );
  }
}

/// A coloured antd Tag.
class EmpTag extends StatelessWidget {
  const EmpTag(this.label, {super.key, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: color),
      ),
    );
  }
}

/// The employment status tag (`STATUS_COLOR`).
class EmployeeStatusTag extends StatelessWidget {
  const EmployeeStatusTag(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) => EmpTag(status, color: employeeStatusColor(status));
}

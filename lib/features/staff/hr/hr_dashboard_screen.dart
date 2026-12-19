import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/async_builder.dart';
import '../../../widgets/motion.dart';
import '../staff_nav.dart';
import '../widgets/staff_widgets.dart';
import 'charts.dart';
import 'hr_models.dart';
import 'hr_repository.dart';
import 'hr_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HR Management dashboard: the live web's `I6` (route erp/hr).
// GET /hr/dashboard/stats. Same sections, KPIs and texts; charts and the staff
// preview table are laid out for a phone.
// ═══════════════════════════════════════════════════════════════════════════

/// `F6`, the web's department / salary chart palette.
const hrChartPalette = [
  Color(0xFF163B8A),
  Color(0xFFEA580C),
  Color(0xFFF59E0B),
  Color(0xFF2563EB),
  Color(0xFF0284C7),
  Color(0xFF10B981),
  Color(0xFF8B5CF6),
];

Color _hex(String v, Color fallback) {
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(v.trim());
  return m == null ? fallback : Color(int.parse('FF${m[1]}', radix: 16));
}

/// `n.attendanceStatusData || [{Present, o, #10b981}, {Absent / Leave, s, #ea580c}]`
/// (an empty array from the server is kept, like JS `||`).
List<ChartDatum> hrAttendanceStatus(HrStats stats) {
  final v = stats.raw['attendanceStatusData'];
  if (v is! List) {
    return [
      ChartDatum('Present', stats.presentCount.toDouble(), const Color(0xFF10B981)),
      ChartDatum('Absent / Leave', stats.absentCount.toDouble(), const Color(0xFFEA580C)),
    ];
  }
  return [
    for (final d in stats.attendanceStatusData)
      ChartDatum(
        str(d, const ['name']),
        numOr(d, const ['value']).toDouble(),
        _hex(str(d, const ['color']), const Color(0xFF94A3B8)),
      ),
  ];
}

class HrDashboardScreen extends StatelessWidget {
  const HrDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return RequireAccess(
      module: ModuleKeys.hr,
      submodule: HrKeys.dashboard,
      title: 'HR Management',
      child: Scaffold(
        appBar: EmbeddedDashboard.of(context) ? null : AppBar(
          title: const LiveTitle(Text('HR Management Dashboard')),
          flexibleSpace: const AppBarSkyline(),
          actions: const [NotificationBell()],
        ),
        body: AsyncBuilder<HrStats>(
          load: () => HrRepository.of(context).stats(),
          builder: (context, stats, reload) => RefreshIndicator(
            onRefresh: reload,
            child: _HrDashboardBody(stats: stats),
          ),
        ),
      ),
    );
  }
}

class _HrDashboardBody extends StatelessWidget {
  const _HrDashboardBody({required this.stats});
  final HrStats stats;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    void open(String route) => context.push(route);

    final depts = stats.departmentData;
    final salary = stats.deptSalaryData;
    final weekly = stats.weeklyAttendanceData;
    final status = hrAttendanceStatus(stats);
    final preview = stats.activeStaffPreview.take(5).toList();
    final rate = stats.attendanceRate;
    const presentColor = Color(0xFF10B981);
    const absentColor = Color(0xFFEA580C);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Text(
          'Employee staff directory, daily attendance tracking, payroll processing and staff incentives.',
          style: AppFonts.panel(size: 13, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _LinkChip(icon: Icons.groups_2_outlined, label: 'Staff Directory', onTap: () => open('/staff/hr/staff')),
            _LinkChip(
              icon: Icons.calendar_month_outlined,
              label: 'Attendance',
              onTap: () => open('/staff/hr/attendance'),
            ),
            _LinkChip(icon: Icons.payments_outlined, label: 'Payroll', onTap: () => open('/staff/hr/payroll')),
          ],
        ),
        const SizedBox(height: 14),
        StatGrid(
          items: [
            StatItem(
              'Total Employees',
              '${stats.totalEmployees}',
              Icons.groups_2_outlined,
              c.action,
              caption: '${stats.verifiedCount} verified accounts',
              onTap: () => open('/staff/hr/staff'),
            ),
            StatItem(
              'Present Today',
              '${stats.presentCount}',
              Icons.calendar_month_outlined,
              c.success,
              caption: '$rate%  ·  $rate% workforce present',
              onTap: () => open('/staff/hr/attendance'),
            ),
            StatItem(
              'Absent / On Leave',
              '${stats.absentCount}',
              Icons.event_busy_outlined,
              c.danger,
              caption: 'Logged absences today',
              onTap: () => open('/staff/hr/attendance'),
            ),
            StatItem(
              'Monthly Payroll',
              Fmt.inr(stats.totalPayrollCost),
              Icons.payments_outlined,
              const Color(0xFF7C3AED),
              caption: 'Total net salaries disbursed',
              onTap: () => open('/staff/hr/payroll'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Department Distribution',
          subtitle: 'Staff allocation by department',
          trailing: Pill('${depts.length} Depts', color: c.action, dense: true),
          child: DonutChart(
            data: [
              for (var i = 0; i < depts.length; i++)
                ChartDatum(
                  str(depts[i], const ['name']),
                  numOr(depts[i], const ['value']).toDouble(),
                  hrChartPalette[i % hrChartPalette.length],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Attendance Status',
          subtitle: "Today's attendance breakdown",
          trailing: Pill('$rate%', color: c.success, dense: true),
          child: HBarChart(data: status, format: (v) => Fmt.number(v), showShare: true),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Weekly Attendance Trend',
          subtitle: 'Present vs Absent by day',
          trailing: Icon(Icons.calendar_today_outlined, size: 18, color: c.action),
          child: GroupedBarChart(
            labels: [for (final d in weekly) str(d, const ['day'])],
            series: [
              ChartSeries('Present', presentColor, [
                for (final d in weekly) numOr(d, const ['present']).toDouble(),
              ]),
              ChartSeries('Absent', absentColor, [
                for (final d in weekly) numOr(d, const ['absent']).toDouble(),
              ]),
            ],
            // Head counts: whole-number ticks, values in full.
            format: (v) => Fmt.number(v),
            height: 190,
          ),
        ),
        const SizedBox(height: 12),
        ChartCard(
          title: 'Department Salary Overview',
          subtitle: 'Avg salary by department',
          trailing: Icon(Icons.payments_outlined, size: 18, color: c.action),
          child: HBarChart(
            data: [
              for (var i = 0; i < salary.length; i++)
                ChartDatum(
                  str(salary[i], const ['name']),
                  numOr(salary[i], const ['avgSalary']).toDouble(),
                  hrChartPalette[i % hrChartPalette.length],
                ),
            ],
            format: (v) => Fmt.inr(v),
            seriesName: 'Avg Salary',
          ),
        ),
        PanelSectionTitle(
          'Active Staff Directory',
          trailing: TextButton(onPressed: () => open('/staff/hr/staff'), child: const Text('All Staff')),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'List of registered personnel, designations and department assignments',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
        ),
        if (preview.isEmpty)
          PanelCard(
            child: Text('No data', style: AppFonts.panel(size: 13, color: c.textMuted)),
          )
        else
          PanelCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < preview.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.borderSubtle),
                  _StaffPreviewRow(employee: preview[i]),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),
        _ComplianceCard(stats: stats),
        const SizedBox(height: 12),
        for (final (icon, color, title, subtitle, route) in [
          (Icons.groups_2_outlined, c.action, 'Staff Management', 'Employee records & salaries', '/staff/hr/staff'),
          (
            Icons.calendar_month_outlined,
            const Color(0xFFD97706),
            'Daily Attendance',
            'Punches & leave tracking',
            '/staff/hr/attendance',
          ),
          (
            Icons.payments_outlined,
            const Color(0xFF7C3AED),
            'Payroll & Incentives',
            'Monthly wage processing',
            '/staff/hr/payroll',
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PanelCard(
              onTap: () => open(route),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.textSubtle),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return ActionChip(
      avatar: Icon(icon, size: 16, color: c.action),
      label: Text(label),
      labelStyle: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
      side: BorderSide(color: c.actionBorder),
      backgroundColor: c.actionSoft,
      onPressed: onTap,
    );
  }
}

/// One row of the preview table: Emp ID, Name, Designation, Department, Base Salary.
class _StaffPreviewRow extends StatelessWidget {
  const _StaffPreviewRow({required this.employee});
  final Employee employee;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final e = employee;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.employeeId, style: AppFonts.mono(size: 11.5, color: c.textMuted)),
                Text(
                  str(e.raw, const ['name']),
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  str(e.raw, const ['designation']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Fmt.inr(numOr(e.raw, const ['salary'])),
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(height: 2),
              Pill(e.department.isEmpty ? 'Operations' : e.department, color: c.action, dense: true),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComplianceCard extends StatelessWidget {
  const _ComplianceCard({required this.stats});
  final HrStats stats;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      child: Row(
        children: [
          Icon(Icons.verified_user_outlined, color: c.success),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Compliance Status',
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                Text(
                  '${stats.verifiedCount} of ${stats.totalEmployees} employee profiles have verified bank and KYC documents.',
                  style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Pill('${stats.compliancePercent}%', color: c.success),
        ],
      ),
    );
  }
}

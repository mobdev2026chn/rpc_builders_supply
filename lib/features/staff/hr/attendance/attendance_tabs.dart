import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import '../../widgets/staff_widgets.dart';
import '../hr_widgets.dart';
import 'attendance_calc.dart';
import 'attendance_cards.dart';
import 'attendance_data.dart';
import 'attendance_models.dart';
import 'attendance_widgets.dart';

// Tab bodies that are more than one table: the HR overview header, the
// employee's calendar, leave balances and My Assets, and the deduction
// summary's month header.

// ─── Attendance Overview ──────────────────────────────────────────────────────

/// The 8 KPI cards and the "HR Policy Active" alert.
class OverviewHeader extends StatelessWidget {
  const OverviewHeader({super.key, required this.kpis, required this.config});
  final AttendanceKpis kpis;
  final Json config;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final k = kpis;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          items: [
            StatItem('Total Employees', '${k.totalEmployees}', Icons.groups_2_outlined, c.primary),
            StatItem('Present Today', '${k.presentToday}', Icons.check_circle_outline_rounded, c.success),
            StatItem('Absent Today', '${k.absentToday}', Icons.cancel_outlined, c.danger),
            StatItem('Late Arrivals', '${k.lateArrivals}', Icons.error_outline_rounded, c.action),
            StatItem('Half Days', '${k.halfDay}', Icons.schedule_rounded, c.info),
            StatItem('On Leave', '${k.onLeaveToday}', Icons.event_outlined, const Color(0xFF7C3AED)),
            StatItem('Weekly Off', '${k.weekOffToday}', Icons.block_rounded, c.primary),
            StatItem('Holidays', '${k.holidaysToday}', Icons.event_outlined, c.info),
          ],
        ),
        const SizedBox(height: 12),
        AttAlert(
          message:
              'HR Policy Active: ${js(config['calculationMethod'])} · '
              'Full-Day ${js(config['fullDayWorkingHours'])}h · '
              'Half-Day ${js(config['halfDayWorkingHours'])}h · '
              'Grace ${js(config['gracePeriodMinutes'])}m · '
              'Missing Punch: ${js(config['missingPunchRule'])}',
        ),
      ],
    );
  }
}

// ─── Leave balances (employee Leave Requests tab) ─────────────────────────────

class LeaveBalanceCards extends StatelessWidget {
  const LeaveBalanceCards({super.key, required this.balances});
  final List<({Object? leaveType, num quota, num remaining})> balances;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final shown = balances.take(4).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, cons) {
        final w = (cons.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final b in shown)
              SizedBox(
                width: w,
                child: PanelCard(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sOr(b.leaveType),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${jsNum(b.remaining)} / ${jsNum(b.quota)} days',
                        style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ─── Month stepper (antd month picker / Calendar header) ──────────────────────

class MonthStepper extends StatelessWidget {
  const MonthStepper({super.key, required this.month, required this.onChanged});
  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous month',
          visualDensity: VisualDensity.compact,
          onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(
          monthTitle(month),
          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
        ),
        IconButton(
          tooltip: 'Next month',
          visualDensity: VisualDensity.compact,
          onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

// ─── Deduction Summary header ─────────────────────────────────────────────────

class DeductionHeader extends StatelessWidget {
  const DeductionHeader({super.key, required this.month, required this.onMonth});
  final DateTime month;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AttAlert(
          warning: true,
          message:
              'Estimated Deductions Preview: Calculated from HR Settings and active employee salary '
              'structures. Actual payroll deductions are handled separately.',
        ),
        const SizedBox(height: 10),
        Text(
          'Monthly Estimated Salary Deduction Breakdown (${monthTitle(month)})',
          style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: MonthStepper(month: month, onChanged: onMonth),
        ),
      ],
    );
  }
}

// ─── Attendance Calendar (employee) ───────────────────────────────────────────

class CalendarTab extends StatelessWidget {
  const CalendarTab({
    super.key,
    required this.data,
    required this.month,
    required this.selected,
    required this.onMonth,
    required this.onSelect,
    required this.onRefresh,
  });

  final AttendanceData data;
  final DateTime month;
  final DateTime selected;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onSelect;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final index = data.calendar();
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
        children: [
          PanelCard(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AntTag('Present', 'green', dense: true),
                    AntTag('Late', 'orange', dense: true),
                    AntTag('Absent', 'red', dense: true),
                    AntTag('Half Day', 'cyan', dense: true),
                    AntTag('Leave', 'purple', dense: true),
                    AntTag('Holiday', 'geekblue', dense: true),
                  ],
                ),
                const SizedBox(height: 6),
                Center(
                  child: MonthStepper(month: month, onChanged: onMonth),
                ),
                _MonthGrid(index: index, month: month, selected: selected, onSelect: onSelect),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _DayDetails(data: data, info: index.dayInfo(selected), date: selected),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.index, required this.month, required this.selected, required this.onSelect});
  final CalendarIndex index;
  final DateTime month;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final first = DateTime(month.year, month.month);
    // antd's Calendar (dayjs `en`): weeks start on Sunday, six rows.
    final start = first.subtract(Duration(days: first.weekday % 7));
    const heads = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];
    return Column(
      children: [
        Row(
          children: [
            for (final h in heads)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    h,
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted),
                  ),
                ),
              ),
          ],
        ),
        for (var w = 0; w < 6; w++)
          Row(
            children: [
              for (var d = 0; d < 7; d++)
                Expanded(
                  child: () {
                    final day = DateTime(start.year, start.month, start.day + w * 7 + d);
                    final info = index.dayInfo(day);
                    final isSelected = DateUtils.isSameDay(day, selected);
                    final inMonth = day.month == month.month;
                    return Opacity(
                      opacity: inMonth ? 1 : 0.4,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onSelect(day),
                        child: Container(
                          height: 50,
                          margin: const EdgeInsets.all(1),
                          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: isSelected ? c.primarySoft : null,
                            border: Border.all(
                              color: isSelected ? const Color(0xFFEA580C) : Colors.transparent,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${day.day}',
                                style: AppFonts.panel(
                                  size: 12.5,
                                  weight: isSelected ? FontWeight.w700 : FontWeight.w400,
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              if (info.statusLabel != null)
                                AntBadge(info.statusLabel!, info.badgeStatus, size: 8.5)
                              else
                                Text('—', style: AppFonts.panel(size: 10, color: c.textSubtle)),
                            ],
                          ),
                        ),
                      ),
                    );
                  }(),
                ),
            ],
          ),
      ],
    );
  }
}

class _DayDetails extends StatelessWidget {
  const _DayDetails({required this.data, required this.info, required this.date});
  final AttendanceData data;
  final CalendarDayInfo info;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final label = dayLabel(date);
    final rec = info.record;
    final shift = info.shift;

    Widget secondary(String text) => Text(text, style: AppFonts.panel(size: 11.5, color: c.textMuted));
    Widget strong(String text, [Color? color]) => Text(
      text,
      style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: color ?? c.textPrimary),
    );

    Widget punch(String timeKey, String addressKey, String distanceKey) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        strong(formatTime12h(rec?[timeKey])),
        if (truthy(rec?[addressKey]))
          secondary(
            '${js(rec![addressKey])}'
            '${rec[distanceKey] != null ? ' (${js(rec[distanceKey])}m from branch)' : ''}',
          ),
      ],
    );

    final hours = jsNumberOf(rec?['totalWorkingHours']);
    final ot = jsNumberOf(rec?['overtimeHours']);
    final fine = nOr(rec?['fineAmount']);
    final breaks = rec?['breaks'] is List ? asJsonList(rec!['breaks']) : const <Json>[];
    final rows = <(String, Widget)>[
      ('Date', Text(label)),
      (
        'Attendance Status',
        Align(alignment: Alignment.centerLeft, child: AntTag(info.statusLabel ?? '', info.tagColor)),
      ),
      ('Assigned Shift', Text(sOr(jsOr(shift?['shiftName'], data.currentEmployee['workShift']), '—'))),
      (
        'Expected Shift Timing',
        Text(
          truthy(shift?['startTime']) && truthy(shift?['endTime'])
              ? '${formatTime12h(shift!['startTime'])} – ${formatTime12h(shift['endTime'])}'
              : '—',
        ),
      ),
      ('Actual Punch In', punch('checkInTime', 'punchInLocationAddress', 'punchInDistanceMeters')),
      ('Actual Punch Out', punch('checkOutTime', 'punchOutLocationAddress', 'punchOutDistanceMeters')),
      (
        'Break Duration',
        rec == null
            ? const Text('—')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  strong(
                    '${sOr(rec['breakDuration'], '0')} / '
                    '${sOr(jsOr(jsOr(rec['shiftBreakAllowanceMinutes'], shift?['breakDurationMinutes']), 45))} mins',
                  ),
                  if (breaks.isNotEmpty)
                    secondary(
                      breaks
                          .map(
                            (b) =>
                                '${formatTime12h(b['startTime'])}–${formatTime12h(b['endTime'])} '
                                '(${js(b['durationMinutes'])}m)',
                          )
                          .join(', '),
                    ),
                ],
              ),
      ),
      (
        'Working & Overtime',
        Text(
          hours > 0
              ? '${js(rec!['totalWorkingHours'])} hrs${ot > 0 ? ' (+${js(rec['overtimeHours'])} hrs OT)' : ''}'
              : '—',
        ),
      ),
      if (fine > 0)
        (
          'Late / Fine',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              strong(formatCurrencyWeb(rec!['fineAmount']), const Color(0xFFDC2626)),
              if (jsNumberOf(rec['lateMinutes']) > 0)
                secondary('(${js(rec['lateMinutes'])} mins late · ${sOr(rec['fineRuleName'], 'Fine')})'),
            ],
          ),
        ),
      (
        'Branch Name',
        Text(
          sOr(jsOr(jsOr(rec?['branchName'], data.currentBranch?['branchName']), data.currentEmployee['branch']), '—'),
        ),
      ),
      (
        'Location Validation',
        Text(
          truthy(rec?['locationValidationStatus'])
              ? js(rec!['locationValidationStatus'])
              : info.holiday != null
              ? 'Holiday: ${js(info.holiday!['holidayName'])}'
              : info.leave != null
              ? 'Approved Leave (${js(info.leave!['leaveType'])})'
              : 'Not recorded',
        ),
      ),
    ];

    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.calendar_month_outlined, size: 18, color: Color(0xFFEA580C)),
              const SizedBox(width: 8),
              Text(
                label,
                style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!info.hasDetails)
            TableEmpty(icon: Icons.inbox_outlined, title: 'No attendance record found for $label')
          else
            DefaultTextStyle(
              style: AppFonts.panel(size: 13, color: c.textPrimary),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: c.borderCard),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < rows.length; i++)
                      Container(
                        decoration: BoxDecoration(
                          border: i == 0 ? null : Border(top: BorderSide(color: c.borderCard)),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 118,
                              child: Text(rows[i].$1, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                            ),
                            Expanded(child: rows[i].$2),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── My Assets (employee) ─────────────────────────────────────────────────────

class MyAssetsTab extends StatelessWidget {
  const MyAssetsTab({
    super.key,
    required this.data,
    required this.onRequestAsset,
    required this.onReturn,
    required this.onRefresh,
  });

  final AttendanceData data;
  final VoidCallback onRequestAsset;
  final ValueChanged<Json> onReturn;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 96),
        children: [
          AttAlert(
            message: 'Assets issued to you by HR',
            description:
                'This list shows assets currently assigned to you, including items with a return request in progress.',
            action: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: c.action,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: onRequestAsset,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Request Asset'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          InlinePager<Json>(
            items: data.currentEmployeeAssets,
            pageSize: 8,
            empty: const TableEmpty(icon: Icons.laptop_outlined, title: 'No assets have been assigned to you by HR'),
            itemBuilder: (_, a) => AllocationCard(allocation: a, onReturn: () => onReturn(a)),
          ),
          if (data.assetRequests.isNotEmpty) ...[
            const Divider(height: 28),
            const SectionTitle('My Asset Requests'),
            const SizedBox(height: 8),
            InlinePager<Json>(
              items: data.assetRequests,
              pageSize: 5,
              itemBuilder: (_, r) => AssetRequestCard(request: r),
            ),
          ],
          if (data.damagesFines.isNotEmpty) ...[
            const Divider(height: 28),
            const SectionTitle('My Asset Damage & Fines'),
            const SizedBox(height: 8),
            InlinePager<Json>(
              items: data.damagesFines,
              pageSize: 5,
              itemBuilder: (_, f) => DamageFineCard(fine: f),
            ),
          ],
        ],
      ),
    );
  }
}

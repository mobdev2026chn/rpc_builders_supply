import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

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

/// The calendar's statuses, keyed by the antd tag colour [CalendarDayInfo]
/// gives a day. Their month totals double as the colour key.
const _calendarStatuses = [
  ('green', 'Present'),
  ('orange', 'Late'),
  ('red', 'Absent'),
  ('cyan', 'Half Day'),
  ('purple', 'Leave'),
  ('geekblue', 'Holiday'),
];

/// A soft fill of a status colour, for light and dark.
Color _tint(Color color, PanelColors c) => color.withValues(alpha: c.isDark ? 0.22 : 0.11);

/// The signed-in employee's month: totals per status, a day grid tinted by
/// each day's status, and the chosen day's attendance below it.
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
    final today = DateUtils.dateOnly(DateTime.now());
    final counts = <String, int>{};
    for (var d = 1; d <= DateUtils.getDaysInMonth(month.year, month.month); d++) {
      final info = index.dayInfo(DateTime(month.year, month.month, d));
      if (info.statusLabel != null) counts.update(info.tagColor, (n) => n + 1, ifAbsent: () => 1);
    }
    final onToday = DateUtils.isSameDay(selected, today) && DateUtils.isSameMonth(month, today);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
        children: [
          PanelCard(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MonthHeader(month: month, onMonth: onMonth, onToday: onToday ? null : () => onSelect(today)),
                const SizedBox(height: 10),
                _MonthTotals(counts: counts),
                const SizedBox(height: 14),
                _MonthGrid(index: index, month: month, selected: selected, today: today, onSelect: onSelect),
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

/// "December 2026" with Today and the month arrows.
class _MonthHeader extends StatelessWidget {
  const _MonthHeader({required this.month, required this.onMonth, required this.onToday});
  final DateTime month;
  final ValueChanged<DateTime> onMonth;

  /// Jumps back to today; null when today is already shown and chosen.
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget arrow(IconData icon, String tooltip, int step) => IconButton(
      tooltip: tooltip,
      onPressed: () => onMonth(DateTime(month.year, month.month + step)),
      style: IconButton.styleFrom(
        fixedSize: const Size(36, 36),
        minimumSize: const Size(36, 36),
        padding: EdgeInsets.zero,
        side: BorderSide(color: c.borderCard),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: Icon(icon, size: 20, color: c.textSecondary),
    );
    return Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: DateFormat('MMMM').format(month),
                  style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary),
                ),
                TextSpan(
                  text: '  ${month.year}',
                  style: AppFonts.panel(size: 15, weight: FontWeight.w500, color: c.textMuted),
                ),
              ],
            ),
          ),
        ),
        if (onToday != null) ...[
          TextButton(
            onPressed: onToday,
            style: TextButton.styleFrom(
              foregroundColor: c.action,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text('Today', style: AppFonts.panel(size: 13, weight: FontWeight.w700)),
          ),
          const SizedBox(width: 4),
        ],
        arrow(Icons.chevron_left_rounded, 'Previous month', -1),
        const SizedBox(width: 6),
        arrow(Icons.chevron_right_rounded, 'Next month', 1),
      ],
    );
  }
}

/// How many days of the month have each status, three to a row.
class _MonthTotals extends StatelessWidget {
  const _MonthTotals({required this.counts});

  /// Days per antd tag colour.
  final Map<String, int> counts;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget tile((String, String) status) {
      final color = antColor(status.$1, c);
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(color: _tint(color, c), borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                status.$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textSecondary),
              ),
            ),
            Text(
              '${counts[status.$1] ?? 0}',
              style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: color),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        for (var row = 0; row < _calendarStatuses.length; row += 3) ...[
          if (row > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var i = row; i < row + 3; i++) ...[
                if (i > row) const SizedBox(width: 8),
                Expanded(child: tile(_calendarStatuses[i])),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// The month's days, Sunday first as antd's Calendar: each tinted by its
/// status, today ringed, the chosen day filled.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.index,
    required this.month,
    required this.selected,
    required this.today,
    required this.onSelect,
  });
  final CalendarIndex index;
  final DateTime month;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;

  static const _cellHeight = 46.0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final lead = DateTime(month.year, month.month).weekday % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final weeks = ((lead + days) / 7).ceil();
    const heads = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

    Widget cell(int n) {
      final day = DateTime(month.year, month.month, n);
      final info = index.dayInfo(day);
      final status = info.statusLabel == null ? null : antColor(info.tagColor, c);
      final isSelected = DateUtils.isSameDay(day, selected);
      final isToday = DateUtils.isSameDay(day, today);
      final Color number = isSelected
          ? Colors.white
          : status ?? (day.isAfter(today) ? c.textSubtle : c.textPrimary);
      return Semantics(
        button: true,
        selected: isSelected,
        label: '${dayLabel(day)}${info.statusLabel == null ? '' : ', ${info.statusLabel}'}',
        excludeSemantics: true,
        child: Material(
          color: isSelected ? (status ?? c.primary) : (status == null ? Colors.transparent : _tint(status, c)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: isToday && !isSelected ? BorderSide(color: c.action, width: 1.5) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onSelect(day),
            child: SizedBox(
              height: _cellHeight,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '$n',
                    style: AppFonts.panel(
                      size: 14,
                      weight: status != null || isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                      color: number,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: status == null ? Colors.transparent : (isSelected ? Colors.white : status),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            for (final h in heads)
              Expanded(
                child: Text(
                  h,
                  textAlign: TextAlign.center,
                  style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.textMuted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < weeks; w++)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: () {
                        final n = w * 7 + d - lead + 1;
                        return n < 1 || n > days ? const SizedBox(height: _cellHeight) : cell(n);
                      }(),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The chosen day as the web's day details show it: status, punches with
/// their places, breaks, working hours, any late fine, shift and branch.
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
    final status = info.statusLabel;
    final tone = status == null ? c.textMuted : antColor(info.tagColor, c);

    final header = Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: _tint(tone, c), borderRadius: BorderRadius.circular(12)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${date.day}',
                style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: tone, height: 1.1),
              ),
              Text(
                DateFormat('MMM').format(date).toUpperCase(),
                style: AppFonts.panel(size: 10, weight: FontWeight.w700, color: tone, letterSpacing: 0.6),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DateFormat('EEEE').format(date),
                style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
              ),
              Text(label, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
            ],
          ),
        ),
        if (status != null) AntTag(status, info.tagColor),
      ],
    );

    if (!info.hasDetails) {
      return PanelCard(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 6),
            TableEmpty(icon: Icons.event_busy_outlined, title: 'No attendance record found for $label'),
          ],
        ),
      );
    }

    final small = AppFonts.panel(size: 11.5, color: c.textMuted);
    final validation = truthy(rec?['locationValidationStatus'])
        ? js(rec!['locationValidationStatus'])
        : info.holiday != null
        ? 'Holiday: ${js(info.holiday!['holidayName'])}'
        : info.leave != null
        ? 'Approved Leave (${js(info.leave!['leaveType'])})'
        : 'Not recorded';

    // Punch In / Punch Out side by side, each with where it was taken.
    Widget punch(String title, IconData icon, Color color, String timeKey, String addressKey, String distanceKey) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: color),
                const SizedBox(width: 5),
                Text(title, style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              formatTime12h(rec?[timeKey]),
              style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary),
            ),
            if (truthy(rec?[addressKey])) ...[
              const SizedBox(height: 2),
              Text(
                '${js(rec![addressKey])}'
                '${rec[distanceKey] != null ? ' (${js(rec[distanceKey])}m from branch)' : ''}',
                style: small,
              ),
            ],
          ],
        );

    // A figure with its label, e.g. Break 15 / 45 mins.
    Widget figure(IconData icon, Color color, String title, String value, [String? note]) => Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        border: Border.all(color: c.borderCard),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(title, style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted)),
            ],
          ),
          const SizedBox(height: 4),
          Text(value, style: AppFonts.panel(size: 14, weight: FontWeight.w800, color: c.textPrimary)),
          if (note != null) Text(note, style: small),
        ],
      ),
    );

    // A coloured note: a late fine, or the holiday / leave of a day off.
    Widget note(IconData icon, Color color, String title, [String? detail]) => Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _tint(color, c),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: color)),
                if (detail != null) Text(detail, style: AppFonts.panel(size: 11.5, color: c.textSecondary)),
              ],
            ),
          ),
        ],
      ),
    );

    Widget infoRow(String title, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(title, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
            ),
          ),
        ],
      ),
    );

    final hours = jsNumberOf(rec?['totalWorkingHours']);
    final ot = jsNumberOf(rec?['overtimeHours']);
    final fine = nOr(rec?['fineAmount']);
    final breaks = rec?['breaks'] is List ? asJsonList(rec!['breaks']) : const <Json>[];
    final rows = [
      ('Assigned Shift', sOr(jsOr(shift?['shiftName'], data.currentEmployee['workShift']), '—')),
      (
        'Expected Shift Timing',
        truthy(shift?['startTime']) && truthy(shift?['endTime'])
            ? '${formatTime12h(shift!['startTime'])} – ${formatTime12h(shift['endTime'])}'
            : '—',
      ),
      (
        'Branch Name',
        sOr(jsOr(jsOr(rec?['branchName'], data.currentBranch?['branchName']), data.currentEmployee['branch']), '—'),
      ),
      if (rec != null) ('Location Validation', validation),
    ];

    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 14),
          if (rec == null)
            note(
              info.holiday != null ? Icons.celebration_outlined : Icons.event_available_outlined,
              tone,
              validation,
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: c.borderCard),
                borderRadius: BorderRadius.circular(12),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: punch(
                        'Punch In',
                        Icons.login_rounded,
                        const Color(0xFF16A34A),
                        'checkInTime',
                        'punchInLocationAddress',
                        'punchInDistanceMeters',
                      ),
                    ),
                    VerticalDivider(width: 24, thickness: 1, color: c.borderCard),
                    Expanded(
                      child: punch(
                        'Punch Out',
                        Icons.logout_rounded,
                        const Color(0xFFEA580C),
                        'checkOutTime',
                        'punchOutLocationAddress',
                        'punchOutDistanceMeters',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: figure(
                      Icons.coffee_outlined,
                      const Color(0xFFD97706),
                      'Break',
                      '${sOr(rec['breakDuration'], '0')} / '
                          '${sOr(jsOr(jsOr(rec['shiftBreakAllowanceMinutes'], shift?['breakDurationMinutes']), 45))} mins',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: figure(
                      Icons.timer_outlined,
                      c.info,
                      'Working',
                      hours > 0 ? '${js(rec['totalWorkingHours'])} hrs' : '—',
                      hours > 0 && ot > 0 ? '+${js(rec['overtimeHours'])} hrs OT' : null,
                    ),
                  ),
                ],
              ),
            ),
            if (breaks.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final b in breaks)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(color: Color(0xFFD97706), shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${formatTime12h(b['startTime'])} – ${formatTime12h(b['endTime'])}',
                          style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textPrimary),
                        ),
                      ),
                      Text('${js(b['durationMinutes'])} mins', style: small),
                    ],
                  ),
                ),
            ],
            if (fine > 0) ...[
              const SizedBox(height: 10),
              note(
                Icons.warning_amber_rounded,
                const Color(0xFFDC2626),
                'Late fine ${formatCurrencyWeb(rec['fineAmount'])}',
                jsNumberOf(rec['lateMinutes']) > 0
                    ? '${js(rec['lateMinutes'])} mins late · ${sOr(rec['fineRuleName'], 'Fine')}'
                    : null,
              ),
            ],
          ],
          const SizedBox(height: 6),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.borderSubtle),
            infoRow(rows[i].$1, rows[i].$2),
          ],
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

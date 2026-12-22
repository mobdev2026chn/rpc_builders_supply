import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/json.dart';
import 'attendance_calc.dart';
import 'attendance_data.dart';
import 'attendance_models.dart';
import 'attendance_widgets.dart';

// One card per row of the web tables (dailyColumns, leaveColumns,
// permissionColumns, irregularityColumns, deductionColumns and the My Assets
// tables) with the same cells, texts and tag colours.

const _amber = Color(0xFFD97706);
const _red = Color(0xFFDC2626);
const _orange = Color(0xFFEA580C);
const _green = Color(0xFF16A34A);

/// The orange monospace record id (Request ID / Permission ID columns).
class RecordIdText extends StatelessWidget {
  const RecordIdText(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Text(
      id,
      style: AppFonts.mono(size: 12, weight: FontWeight.w700, color: _orange),
    ),
  );
}

Widget _lines(BuildContext context, String first, String? second, {Color? secondColor, bool secondBold = false}) {
  final c = context.panel;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        first,
        style: AppFonts.panel(size: 13, weight: FontWeight.w500, color: c.textPrimary),
      ),
      if (second != null)
        Text(
          second,
          style: AppFonts.panel(
            size: 11.5,
            weight: secondBold ? FontWeight.w700 : FontWeight.w400,
            color: secondColor ?? c.textMuted,
          ),
        ),
    ],
  );
}

/// A daily attendance row (`dailyColumns`). Without [showEmployee] it is the
/// history drawer's row (no Employee / Actions columns).
class DailyCard extends StatelessWidget {
  const DailyCard({
    super.key,
    required this.record,
    required this.data,
    this.showEmployee = true,
    this.onEmployeeTap,
    this.onMenu,
    this.menuPlaceholder,
  });

  final Json record;
  final AttendanceData data;
  final bool showEmployee;
  final VoidCallback? onEmployeeTap;
  final VoidCallback? onMenu;
  final String? menuPlaceholder;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = record;
    final emp = data.empMap[r['employeeId']] ?? const <String, dynamic>{};
    final shift = resolveEmployeeShift(emp, data.shiftSettings);
    final m = computeRecordMetrics(r, shift, data.attendanceConfig);
    final ot = nOr(r['overtimeHours']);
    final showOt = data.attendanceConfig['showOvertime'] != false && ot > 0;
    final fine = nOr(r['fineAmount']);
    final status = sOr(r['attendanceStatus']);
    return RowCard(
      title: showEmployee ? sOr(r['employeeName']) : formatDateWeb(r['attendanceDate']),
      subtitle: showEmployee ? '${sOr(r['employeeId'])} · ${sOr(emp['department'], 'Operations')}' : null,
      onTitleTap: onEmployeeTap,
      onMenu: onMenu,
      menuPlaceholder: menuPlaceholder,
      children: [
        CellField(
          'Designation & Shift',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                sOr(jsOr(r['designation'], emp['designation']), '—'),
                style: AppFonts.panel(size: 12.5, color: c.textPrimary),
              ),
              const SizedBox(height: 2),
              AntTag(sOr(jsOr(r['shiftName'], shift['shiftName']), 'Day Shift'), 'blue', dense: true),
            ],
          ),
        ),
        if (showEmployee) CellField('Date', value: formatDateWeb(r['attendanceDate'])),
        CellField(
          'Punch In / Out',
          child: _lines(
            context,
            '${formatTime12h(r['checkInTime'])} → ${formatTime12h(r['checkOutTime'])}',
            'Break: ${sOr(r['breakDuration'], '0')} / ${sOr(r['shiftBreakAllowanceMinutes'], '45')} mins',
          ),
        ),
        CellField(
          'Working Hrs',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${js(r['totalWorkingHours'] ?? 0)} hrs',
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
              ),
              if (showOt) Text('+${js(r['overtimeHours'])} OT', style: AppFonts.panel(size: 11, color: _orange)),
            ],
          ),
        ),
        CellField(
          'Late / Early',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Late: ${m.lateMinutes > 0 ? '${jsNum(m.lateMinutes)}m' : '0m'}',
                style: AppFonts.panel(size: 11.5, color: m.lateMinutes > 0 ? _amber : c.textSecondary),
              ),
              Text(
                'Early: ${m.earlyLogoutMinutes > 0 ? '${jsNum(m.earlyLogoutMinutes)}m' : '0m'}',
                style: AppFonts.panel(size: 11.5, color: m.earlyLogoutMinutes > 0 ? _red : c.textSecondary),
              ),
            ],
          ),
        ),
        CellField(
          'Status',
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              AntTag(status, attendanceStatusTag[status] ?? 'default', dense: true),
              if (truthy(r['isLate'])) const AntTag('Late', 'orange', dense: true),
            ],
          ),
        ),
        CellField(
          'Deduction Impact',
          value: fine > 0 ? formatCurrencyWeb(r['fineAmount']) : '₹0',
          color: fine > 0 ? _red : c.textMuted,
          bold: fine > 0,
        ),
      ],
    );
  }
}

/// A leave request row (`leaveColumns`).
class LeaveCard extends StatelessWidget {
  const LeaveCard({super.key, required this.record, this.onMenu});
  final Json record;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final status = sOr(r['approvalStatus']);
    return RowCard(
      leading: RecordIdText(sOr(r['leaveRequestId'])),
      title: sOr(r['employeeName']),
      subtitle: '${sOr(r['employeeId'])} · ${sOr(r['role'])}',
      onMenu: onMenu,
      menuPlaceholder: '—',
      children: [
        CellField(
          'Leave Type',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AntTag(sOr(r['leaveType']), 'blue', dense: true),
              const SizedBox(height: 2),
              Text(sOr(r['leaveDuration']), style: AppFonts.panel(size: 11, color: context.panel.textMuted)),
            ],
          ),
        ),
        CellField(
          'Dates & Days',
          child: _lines(
            context,
            '${formatDateWeb(r['fromDate'])} → ${formatDateWeb(r['toDate'])}',
            '${js(r['totalLeaveDays'])} Day(s)',
            secondColor: _orange,
            secondBold: true,
          ),
        ),
        CellField('Approval Status', child: AntTag(status, approvalStatusTag[status] ?? 'default', dense: true)),
        CellField('Approved By', value: sOr(r['approvedByName'], '—')),
        CellField('Reason', value: sOr(r['reason']), wide: true),
      ],
    );
  }
}

/// A permission request row (`permissionColumns`).
class PermissionCard extends StatelessWidget {
  const PermissionCard({super.key, required this.record, this.onMenu});
  final Json record;
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final status = sOr(r['approvalStatus']);
    return RowCard(
      leading: RecordIdText(sOr(r['permissionId'])),
      title: sOr(r['employeeName']),
      subtitle: '${sOr(r['employeeId'])} · ${sOr(r['role'])}',
      onMenu: onMenu,
      menuPlaceholder: '—',
      children: [
        CellField('Date', value: formatDateWeb(r['permissionDate'])),
        CellField('Time Window', value: '${formatTime12h(r['fromTime'])} → ${formatTime12h(r['toTime'])}'),
        CellField('Hours', child: AntTag('${js(r['permissionHours'])} hrs', 'blue', dense: true)),
        CellField('Approval Status', child: AntTag(status, approvalStatusTag[status] ?? 'default', dense: true)),
        CellField('Approved By', value: sOr(r['approvedByName'], '—')),
        CellField('Reason', value: sOr(r['reason']), wide: true),
      ],
    );
  }
}

/// An Attendance Irregularities row.
class IrregularityCard extends StatelessWidget {
  const IrregularityCard({super.key, required this.item});
  final Irregularity item;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final severe = i.issueType.contains('Unauthorised') || i.issueType.contains('Missing');
    return RowCard(
      title: i.employeeName,
      subtitle: '${sOr(i.employeeId)} · ${i.department} · ${i.designation}',
      children: [
        CellField('Date', value: formatDateWeb(i.date)),
        CellField('Issue Type', child: AntTag(i.issueType, severe ? 'error' : 'warning', dense: true)),
        CellField('Duration / Detail', value: i.durationLabel),
        CellField(
          'Deduction Impact',
          value: formatCurrencyWeb(i.deductionImpact),
          bold: true,
          color: i.deductionImpact > 0 ? _red : context.panel.textSecondary,
        ),
      ],
    );
  }
}

/// A Deduction Summary row.
class DeductionCard extends StatelessWidget {
  const DeductionCard({super.key, required this.row, required this.onDetails});
  final DeductionRow row;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final r = row;
    return RowCard(
      title: r.employeeName,
      subtitle: '${sOr(r.employeeId)} · ${r.department}',
      children: [
        CellField('Monthly Salary', value: formatCurrencyWeb(r.monthlySalary)),
        CellField('Working Days', value: '${r.totalWorkingDays}'),
        CellField(
          'Daily / Hourly',
          value: '${formatCurrencyWeb(r.dailySalary)} / ${formatCurrencyWeb(r.hourlySalary)}',
        ),
        CellField('Appr / Rej Leave', value: '${jsNum(r.approvedLeaveDays)}d / ${jsNum(r.rejectedLeaveDays)}d'),
        CellField(
          'Unappr Absence',
          child: AntTag('${r.unapprovedAbsenceDays}d', r.unapprovedAbsenceDays > 0 ? 'error' : 'default', dense: true),
        ),
        CellField('Perm (Appr/Unappr)', value: '${jsNum(r.approvedPermHours)}h / ${jsNum(r.unapprovedPermHours)}h'),
        CellField('Late / Early', value: '${jsNum(r.lateMinutesTotal)}m / ${jsNum(r.earlyLogoutMinutesTotal)}m'),
        CellField('Est. Deduction', value: formatCurrencyWeb(r.totalEstimatedDeduction), color: _red, bold: true),
        CellField('Est. Net Salary', value: formatCurrencyWeb(r.estimatedNetSalary), color: _green, bold: true),
        CellField(
          'Breakdown',
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: onDetails,
            icon: const Icon(Icons.visibility_outlined, size: 16),
            label: const Text('Details'),
          ),
        ),
      ],
    );
  }
}

/// A My Assets allocation row.
class AllocationCard extends StatelessWidget {
  const AllocationCard({super.key, required this.allocation, required this.onReturn});
  final Json allocation;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final a = allocation;
    final status = a['status'];
    final serial = truthy(a['serialNumber']) ? ' · ${js(a['serialNumber'])}' : '';
    return RowCard(
      title: sOr(a['assetName'], '—'),
      subtitle: '${sOr(a['assetId'], '—')}$serial',
      children: [
        CellField('Category', value: sOr(a['assetCategory'], '—')),
        CellField('Issued On', value: formatDateWeb(a['allocationDate'])),
        CellField('Condition', value: sOr(a['conditionAtAllocation'], '—')),
        CellField('Accessories', value: sOr(a['accessoriesProvided'], '—')),
        CellField('Issued By', value: sOr(a['issuedBy'], '—')),
        CellField(
          'Status',
          child: AntTag(
            status == 'Return Pending' ? 'Return Pending' : sOr(status, 'Active'),
            status == 'Active' ? 'success' : 'warning',
            dense: true,
          ),
        ),
        CellField(
          'Actions',
          child: status == 'Active'
              ? FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.action,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onReturn,
                  child: const Text('Return Asset'),
                )
              : Text(
                  status == 'Return Pending' ? 'Awaiting HR Verify' : '—',
                  style: AppFonts.panel(size: 12, color: c.textMuted),
                ),
        ),
      ],
    );
  }
}

/// A "My Asset Requests" row.
class AssetRequestCard extends StatelessWidget {
  const AssetRequestCard({super.key, required this.request});
  final Json request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final status = r['status'];
    final tone = status == 'Approved' || status == 'Issued'
        ? 'success'
        : status == 'Rejected'
        ? 'error'
        : 'processing';
    return RowCard(
      leading: RecordIdText(sOr(r['assetRequestId'])),
      title: sOr(r['assetName']),
      children: [
        CellField('Category', value: sOr(r['assetCategory'])),
        CellField('Priority', value: sOr(r['priority'])),
        CellField('Status', child: AntTag(sOr(status), tone, dense: true)),
        CellField('Reason', value: sOr(r['reason']), wide: true),
      ],
    );
  }
}

/// A "My Asset Damage & Fines" row.
class DamageFineCard extends StatelessWidget {
  const DamageFineCard({super.key, required this.fine});
  final Json fine;

  @override
  Widget build(BuildContext context) {
    final r = fine;
    final approval = r['approvalStatus'];
    final recovery = r['recoveryStatus'];
    return RowCard(
      leading: RecordIdText(sOr(jsOr(r['fineId'], r['damageId']), '—')),
      title: '${sOr(r['assetName'], '—')} (${sOr(r['assetId'], '—')})',
      children: [
        CellField('Damage Type', child: AntTag(sOr(r['damageType'], '—'), 'red', dense: true)),
        CellField('Damage Date', value: truthy(r['damageDate']) ? formatDateWeb(r['damageDate']) : '—'),
        CellField('Method', value: sOr(r['recoveryMethod'], '—')),
        CellField('Fine Amount', value: formatCurrencyWeb(jsOr(r['approvedRecoveryAmount'], 0))),
        CellField('Recovered', value: formatCurrencyWeb(jsOr(r['amountRecovered'], 0))),
        CellField('Remaining', value: formatCurrencyWeb(jsOr(r['remainingBalance'], 0))),
        CellField(
          'Approval',
          child: AntTag(
            sOr(approval, 'Pending'),
            approval == 'Approved'
                ? 'success'
                : approval == 'Rejected'
                ? 'error'
                : 'warning',
            dense: true,
          ),
        ),
        CellField(
          'Recovery Status',
          child: AntTag(
            sOr(recovery, 'Pending'),
            recovery == 'Fully Recovered'
                ? 'success'
                : recovery == 'Partially Recovered'
                ? 'processing'
                : 'default',
            dense: true,
          ),
        ),
      ],
    );
  }
}

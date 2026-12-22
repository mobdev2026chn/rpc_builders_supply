import 'package:flutter/material.dart';

import '../../../../core/utils/json.dart';
import 'attendance_models.dart';

// The request bodies the web page sends (handleSaveDaily, handleSaveLeave,
// handleSavePerm, the asset request / return forms) and the permission
// limits handleSavePerm checks before sending.

/// PUT /attendance/:id body of the Edit Attendance form. The web form only
/// submits mounted fields: without a check-out on the record the Check-out
/// and Break inputs are hidden, so it sends `checkOutTime: ''` and
/// `breakDuration: 0`.
Json dailyAttendancePayload({
  required Object? attendanceId,
  required String? employeeId,
  required DateTime? attendanceDate,
  required TimeOfDay? checkIn,
  required TimeOfDay? checkOut,
  required bool checkOutShown,
  required String breakDuration,
  required String? attendanceStatus,
  required String? shiftId,
  required String remarks,
  DateTime? now,
}) => {
  'attendanceId': attendanceId,
  'employeeId': employeeId,
  'attendanceDate': ymd(attendanceDate ?? now ?? DateTime.now()),
  'checkInTime': checkIn == null ? '' : hhmm(checkIn),
  'checkOutTime': checkOutShown && checkOut != null ? hhmm(checkOut) : '',
  'breakDuration': checkOutShown ? nOr(breakDuration.trim()) : 0,
  'attendanceStatus': attendanceStatus,
  'shiftId': shiftId ?? '',
  'remarks': remarks,
};

/// POST / PUT /attendance/leaves body. HR editing a request also sends the
/// approval fields.
Json leavePayload({
  required String? employeeId,
  required Object? currentEmployeeId,
  required String? leaveType,
  required DateTime? fromDate,
  required DateTime? toDate,
  required String? leaveDuration,
  required String reason,
  required bool hrEdit,
  String? approvalStatus,
  String? approvedBy,
  String approvalRemarks = '',
  DateTime? now,
}) {
  final today = now ?? DateTime.now();
  return {
    'employeeId': (employeeId ?? '').isNotEmpty ? employeeId : currentEmployeeId,
    'leaveType': leaveType,
    'fromDate': ymd(fromDate ?? today),
    'toDate': ymd(toDate ?? today),
    'leaveDuration': leaveDuration,
    'reason': reason,
    'attachmentUrl': '',
    if (hrEdit) ...{
      'approvalStatus': approvalStatus,
      'approvedBy': approvedBy ?? '',
      'approvalRemarks': approvalRemarks,
    },
  };
}

/// handleSavePerm's HR Settings checks: the per-request and the monthly
/// hour limits of the active permission policy. Returns the warning toast,
/// or null when the request may be sent. [employeeId] is the form's employee
/// (null for an employee, whose form has no Employee field).
String? permissionLimitWarning({
  required Json? policy,
  required num hours,
  required String? employeeId,
  required Object? editingId,
  required List<Json> permissionRequests,
  required DateTime? permissionDate,
}) {
  if (policy == null) return null;
  if (hours > nOr(policy['maxHoursPerPermission'])) {
    return 'Requested ${jsNum(hours)} hrs exceeds HR Settings limit '
        '(${js(policy['maxHoursPerPermission'])} hrs per permission).';
  }
  final month = monthKey(permissionDate ?? DateTime.now());
  final used = permissionRequests
      .where(
        (p) =>
            p['employeeId'] == employeeId &&
            p['id'] != editingId &&
            p['approvalStatus'] != 'Rejected' &&
            startsWithStr(p['permissionDate'], month),
      )
      .fold<num>(0, (s, p) => s + nOr(p['permissionHours']));
  if (used + hours > nOr(policy['maxHoursPerMonth'])) {
    return 'Monthly permission limit exceeded (${jsNum(used + hours)} hrs > '
        '${js(policy['maxHoursPerMonth'])} hrs/month allowed by HR Settings).';
  }
  return null;
}

/// POST / PUT /attendance/permissions body. HR editing a request also sends
/// the status and the approver's name.
Json permissionPayload({
  required String? employeeId,
  required Object? currentEmployeeId,
  required DateTime? permissionDate,
  required TimeOfDay? fromTime,
  required TimeOfDay? toTime,
  required String reason,
  required bool hrEdit,
  required List<Json> employees,
  String? approvalStatus,
  String? approvedBy,
  DateTime? now,
}) {
  Json? approver;
  for (final e in employees) {
    if (approvedBy != null && e['employeeId'] == approvedBy) approver = e;
  }
  return {
    'employeeId': (employeeId ?? '').isNotEmpty ? employeeId : currentEmployeeId,
    'permissionDate': ymd(permissionDate ?? now ?? DateTime.now()),
    'fromTime': fromTime == null ? '' : hhmm(fromTime),
    'toTime': toTime == null ? '' : hhmm(toTime),
    'reason': reason,
    if (hrEdit) ...{
      'approvalStatus': approvalStatus,
      'approvedBy': approver != null
          ? '${sOr(approver['firstName'])} ${sOr(approver['lastName'])}'.trim()
          : (approvedBy ?? ''),
    },
  };
}

/// POST /attendance/asset-requests body (the employee's Request Asset form).
Json assetRequestPayload({
  required Object? employeeId,
  required String assetName,
  required String? assetCategory,
  required String? priority,
  required String reason,
}) => {
  'employeeId': employeeId,
  'assetName': assetName,
  'assetCategory': assetCategory,
  'priority': priority,
  'reason': reason,
};

/// POST /hr/assets/returns body (Return Asset).
Json assetReturnPayload({
  required Json allocation,
  required String? returnReason,
  required String? returnCondition,
  required String accessoriesReturned,
  DateTime? now,
}) => {
  'allocationId': jsOr(allocation['allocationId'], allocation['_id']),
  'returnDate': ymd(now ?? DateTime.now()),
  'returnReason': returnReason,
  'returnCondition': returnCondition,
  'accessoriesReturned': accessoriesReturned,
};

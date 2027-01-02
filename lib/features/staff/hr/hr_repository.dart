import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'hr_models.dart';

/// HR Management API — the same endpoints the web panel calls
/// (Frontend/src/store/api/employeeApi, interviewApi, attendanceApi,
/// assetApi, hrsettingsapi):
///
/// * `/hr/dashboard`
/// * `/employees`, `/interviews`
/// * `/attendance` (daily logs, punch, leaves, permissions, asset requests)
/// * `/hr/assets` (master, requests, allocations, returns, damages & fines)
/// * `/hr/settings` (branches, holidays, shift templates, custom options)
///
/// GETs return the unwrapped payload (`data`, `employees`, `interviews`).
/// Mutations return the whole decoded body (`{success, message, data}`) so a
/// screen can show the server's `message` (see [message]) and use `data`.
class HrRepository {
  HrRepository(this.api);

  /// Exposed so a screen file can add a call through an extension.
  final ApiClient api;

  /// A provided repository (tests) or one over the app's [ApiClient].
  static HrRepository of(BuildContext context) {
    try {
      return context.read<HrRepository>();
    } on ProviderNotFoundException {
      return HrRepository(context.read<ApiClient>());
    }
  }

  /// The backend's `message` of a mutation response, or null.
  static String? message(Json res) {
    final m = str(res, const ['message']);
    return m.isEmpty ? null : m;
  }

  /// Drops nulls: the zod validators reject `null` for optional strings.
  static Json clean(Json body) => {
    for (final e in body.entries)
      if (e.value != null) e.key: e.value,
  };

  Future<List<Json>> _list(String path, [Map<String, dynamic>? query, List<String> keys = const []]) async =>
      listFrom(await api.get(path, query: query), keys);

  Future<Json> _object(String path, [List<String> keys = const []]) async =>
      objectFrom(await api.get(path), keys);

  Future<Json> _post(String path, [Object? body]) async => asJson(await api.post(path, body: body));
  Future<Json> _put(String path, [Object? body]) async => asJson(await api.put(path, body: body));
  Future<Json> _patch(String path, [Object? body]) async => asJson(await api.patch(path, body: body));
  Future<Json> _delete(String path, [Object? body]) async => asJson(await api.delete(path, body: body));

  /// POST multipart `file` → `{uid, name, url, key, mimeType, size}`
  /// (controllers/hrUpload.controller.js).
  Future<Json> _upload(String path, PickedUpload file) async {
    final form = await buildFormData(const {}, files: {
      'file': [file],
    });
    return objectFrom(await api.post(path, body: form), const ['file']);
  }

  // ─── Dashboard ──────────────────────────────────────────────────────────────

  /// GET /hr/dashboard/stats.
  Future<Json> dashboardStats() => _object('/hr/dashboard/stats');

  // ─── Employees (employeeApi) ────────────────────────────────────────────────

  Future<List<Employee>> employees() async =>
      (await _list('/employees', null, const ['employees'])).map(Employee.new).toList();

  Future<Employee> employee(String id) async => Employee(await _object('/employees/$id', const ['employee']));

  /// GET /employees/next-id → `employeeId`.
  Future<String> nextEmployeeId() async => str(asJson(await api.get('/employees/next-id')), const ['employeeId']);

  /// GET /employees/:id/dependencies — what a delete would orphan.
  Future<Json> employeeDependencies(String id) async => asJson(await api.get('/employees/$id/dependencies'));

  Future<Json> uploadEmployeeFile(PickedUpload file) => _upload('/employees/upload', file);

  Future<Json> createEmployee(Json body) => _post('/employees', body);

  Future<Json> updateEmployee(String id, Json body) => _put('/employees/$id', body);

  /// DELETE /employees/:id with `{targetEmployeeId}` (who inherits the
  /// deleted employee's records). Left out when null: the validator rejects
  /// `null`.
  Future<Json> deleteEmployee(String id, {String? targetEmployeeId}) =>
      _delete('/employees/$id', clean({'targetEmployeeId': targetEmployeeId}));

  // ─── Interviews (interviewApi) ──────────────────────────────────────────────

  Future<List<Json>> interviews() => _list('/interviews', null, const ['interviews']);

  Future<Json> interview(String id) => _object('/interviews/$id', const ['interview']);

  /// GET /interviews/next-id → `candidateId`.
  Future<String> nextCandidateId() async => str(asJson(await api.get('/interviews/next-id')), const ['candidateId']);

  Future<Json> uploadInterviewFile(PickedUpload file) => _upload('/interviews/upload', file);

  Future<Json> createInterview(Json body) => _post('/interviews', body);

  Future<Json> updateInterview(String id, Json body) => _put('/interviews/$id', body);

  Future<Json> deleteInterview(String id) => _delete('/interviews/$id');

  // ─── Attendance (attendanceApi) ─────────────────────────────────────────────

  /// GET /attendance/me-context — the signed-in staff member's employee
  /// record, today's attendance and shift.
  Future<Json> myAttendanceContext() => _object('/attendance/me-context');

  /// GET /attendance with the web's params (date, month, employeeId…).
  Future<List<Json>> attendanceList([Map<String, dynamic>? params]) => _list('/attendance', params);

  /// GET /attendance/history/:employeeId.
  Future<Json> employeeAttendanceHistory(String employeeId) => _object('/attendance/history/$employeeId');

  Future<Json> punchIn(Json body) => _post('/attendance/punch-in', body);
  Future<Json> punchOut(Json body) => _post('/attendance/punch-out', body);

  /// POST /attendance/selfie-upload — uploads captured JPEG selfie bytes via
  /// the shared multipart helper and returns the stored image URL.
  Future<String> uploadAttendanceSelfie(Uint8List jpeg) async {
    final name = 'selfie-${DateTime.now().millisecondsSinceEpoch}.jpg';
    final file = PickedUpload(
      XFile.fromData(jpeg, name: name, mimeType: 'image/jpeg'),
      name: name,
    );
    final uploaded = await _upload('/attendance/selfie-upload', file);
    final url = str(uploaded, const ['url']);
    if (url.isEmpty) {
      throw ApiException('Selfie upload failed. Please try again.');
    }
    return url;
  }

  Future<Json> startBreak(Json body) => _post('/attendance/break-start', body);
  Future<Json> endBreak(Json body) => _post('/attendance/break-end', body);

  /// POST /attendance — create or replace the day's record.
  Future<Json> upsertDailyAttendance(Json body) => _post('/attendance', body);
  Future<Json> updateAttendance(String id, Json body) => _put('/attendance/$id', body);
  Future<Json> deleteAttendance(String id) => _delete('/attendance/$id');

  // Leave requests
  Future<List<Json>> leaveRequests([Map<String, dynamic>? params]) => _list('/attendance/leaves', params);
  Future<Json> createLeaveRequest(Json body) => _post('/attendance/leaves', body);
  Future<Json> updateLeaveRequest(String id, Json body) => _put('/attendance/leaves/$id', body);
  Future<Json> approveLeaveRequest(String id) => _patch('/attendance/leaves/$id/approve');
  Future<Json> rejectLeaveRequest(String id, Json body) => _patch('/attendance/leaves/$id/reject', body);
  Future<Json> deleteLeaveRequest(String id) => _delete('/attendance/leaves/$id');

  // Permission (hourly) requests
  Future<List<Json>> permissionRequests([Map<String, dynamic>? params]) => _list('/attendance/permissions', params);
  Future<Json> createPermissionRequest(Json body) => _post('/attendance/permissions', body);
  Future<Json> updatePermissionRequest(String id, Json body) => _put('/attendance/permissions/$id', body);
  Future<Json> approvePermissionRequest(String id) => _patch('/attendance/permissions/$id/approve');
  Future<Json> rejectPermissionRequest(String id, Json body) => _patch('/attendance/permissions/$id/reject', body);
  Future<Json> deletePermissionRequest(String id) => _delete('/attendance/permissions/$id');

  // Asset requests raised from the Request page
  Future<List<Json>> assetRequests([Map<String, dynamic>? params]) => _list('/attendance/asset-requests', params);
  Future<Json> createAssetRequest(Json body) => _post('/attendance/asset-requests', body);
  Future<Json> updateAssetRequest(String id, Json body) => _put('/attendance/asset-requests/$id', body);

  // ─── Assets (assetApi) ──────────────────────────────────────────────────────

  Future<List<Json>> hrAssets([Map<String, dynamic>? params]) => _list('/hr/assets', params);
  Future<Json> createHrAsset(Json body) => _post('/hr/assets', body);
  Future<Json> updateHrAsset(String id, Json body) => _put('/hr/assets/$id', body);
  Future<Json> deleteHrAsset(String id) => _delete('/hr/assets/$id');

  Future<List<Json>> hrAssetRequests([Map<String, dynamic>? params]) => _list('/hr/assets/requests', params);
  Future<Json> approveAndAllocateAssetRequest(String id, Json body) =>
      _patch('/hr/assets/requests/$id/approve-allocate', body);
  Future<Json> rejectHrAssetRequest(String id, Json body) => _patch('/hr/assets/requests/$id/reject', body);

  Future<List<Json>> assetAllocations([Map<String, dynamic>? params]) => _list('/hr/assets/allocations', params);
  Future<Json> allocateHrAsset(Json body) => _post('/hr/assets/allocations', body);

  Future<List<Json>> assetReturns([Map<String, dynamic>? params]) => _list('/hr/assets/returns', params);
  Future<Json> submitAssetReturn(Json body) => _post('/hr/assets/returns', body);
  Future<Json> verifyAssetReturn(String id, Json body) => _patch('/hr/assets/returns/$id/verify', body);

  Future<List<Json>> assetDamagesFines([Map<String, dynamic>? params]) => _list('/hr/assets/damages-fines', params);
  Future<Json> createAssetDamage(Json body) => _post('/hr/assets/damages-fines', body);
  Future<Json> assessAssetDamageFine(String id, Json body) => _patch('/hr/assets/damages-fines/$id/assess', body);
  Future<Json> approveAssetDamageFine(String id, Json body) => _patch('/hr/assets/damages-fines/$id/approve', body);
  Future<Json> recordAssetSalaryDeduction(String id, Json body) =>
      _patch('/hr/assets/damages-fines/$id/recover', body);

  Future<List<Json>> employeeIdCards([Map<String, dynamic>? params]) =>
      _list('/hr/assets/id-cards', params, const ['idCards', 'data']);
  Future<Json> employeeIdCardById(String id) => _object('/hr/assets/id-cards/$id');
  Future<Json> allocateEmployeeIdCard(Json body) => _post('/hr/assets/id-cards/allocate', body);
  Future<Json> updateEmployeeIdCard(String id, Json body) => _patch('/hr/assets/id-cards/$id', body);
  Future<Json> returnEmployeeIdCard(String id, Json body) => _patch('/hr/assets/id-cards/$id/return', body);
  Future<Json> reissueEmployeeIdCard(String id, Json body) => _patch('/hr/assets/id-cards/$id/reissue', body);

  // ─── HR settings (hrsettingsapi) ────────────────────────────────────────────

  /// GET /hr/settings — branches, holidays, shift templates and the active
  /// template, as one object.
  Future<Json> hrSettings() => _object('/hr/settings');

  /// GET /hr/settings/custom-options.
  Future<Json> hrCustomOptions() => _object('/hr/settings/custom-options');

  /// POST /hr/settings/custom-options (SuperAdmin / HR only).
  Future<Json> addHrCustomOption(Json body) => _post('/hr/settings/custom-options', body);

  Future<String> nextShiftTemplateId() async =>
      str(asJson(await api.get('/hr/settings/templates/next-id')), const ['templateId']);
  Future<Json> createShiftTemplate(Json body) => _post('/hr/settings/templates', body);
  Future<Json> updateShiftTemplate(String id, Json body) => _put('/hr/settings/templates/$id', body);
  Future<Json> deleteShiftTemplate(String id) => _delete('/hr/settings/templates/$id');
  Future<Json> applyShiftTemplate(String id) => _post('/hr/settings/templates/$id/apply');

  Future<String> nextBranchId() async =>
      str(asJson(await api.get('/hr/settings/branches/next-id')), const ['branchId']);
  Future<Json> createBranch(Json body) => _post('/hr/settings/branches', body);
  Future<Json> updateBranch(String id, Json body) => _put('/hr/settings/branches/$id', body);
  Future<Json> deleteBranch(String id) => _delete('/hr/settings/branches/$id');

  Future<String> nextHolidayId() async =>
      str(asJson(await api.get('/hr/settings/holidays/next-id')), const ['holidayId']);
  Future<Json> createHoliday(Json body) => _post('/hr/settings/holidays', body);
  Future<Json> updateHoliday(String id, Json body) => _put('/hr/settings/holidays/$id', body);
  Future<Json> deleteHoliday(String id) => _delete('/hr/settings/holidays/$id');

  Future<Json> updatePayslipTemplate(Json body) => _put('/hr/settings/payslip-template', body);
  Future<Json> uploadPayslipAsset(PickedUpload file) => _upload('/hr/settings/payslip-template/upload', file);

  // ─── HR Calendar Events (hrCalendarApi) ───────────────────────────────────

  Future<List<Json>> hrEvents([Map<String, dynamic>? params]) => _list('/hr/calendar/events', params);
  Future<Json> createHrEvent(Json body) => _post('/hr/calendar/events', body);
  Future<Json> updateHrEvent(String id, Json body) => _put('/hr/calendar/events/$id', body);
  Future<Json> deleteHrEvent(String id) => _delete('/hr/calendar/events/$id');

  // ─── Incentives & Incentive Settings (salaryApi) ──────────────────────────

  Future<List<Json>> salaryStructures([Map<String, dynamic>? params]) => _list('/hr/salary/structures', params);
  Future<List<Json>> incentives([Map<String, dynamic>? params]) => _list('/hr/salary/incentives', params);
  Future<Json> incentiveById(String id) => _object('/hr/salary/incentives/$id');
  Future<Json> createIncentive(Json body) => _post('/hr/salary/incentives', body);
  Future<Json> updateIncentive(String id, Json body) => _put('/hr/salary/incentives/$id', body);
  Future<Json> calculateIncentiveAchievements(String id, [Json? body]) =>
      _post('/hr/salary/incentives/$id/calculate', body);
  Future<Json> deleteIncentive(String id) => _delete('/hr/salary/incentives/$id');

  Future<Json> incentiveSettings() => _object('/hr/salary/incentive-settings');
  Future<Json> updateIncentiveSettings(Json body) => _put('/hr/salary/incentive-settings', body);

  // ─── Bonus / Advance, Deductions, Monthly Payroll & Payslips ─────────────

  Future<List<Json>> bonusAdvances([Map<String, dynamic>? params]) => _list('/hr/salary/bonus-advance', params);
  Future<Json> createBonusAdvance(Json body) => _post('/hr/salary/bonus-advance', body);
  Future<Json> updateBonusAdvance(String id, Json body) => _put('/hr/salary/bonus-advance/$id', body);
  Future<void> deleteBonusAdvance(String id) => _delete('/hr/salary/bonus-advance/$id');

  Future<List<Json>> salaryDeductions([Map<String, dynamic>? params]) => _list('/hr/salary/deductions', params);
  Future<Json> createSalaryDeduction(Json body) => _post('/hr/salary/deductions', body);
  Future<Json> updateSalaryDeduction(String id, Json body) => _put('/hr/salary/deductions/$id', body);
  Future<void> deleteSalaryDeduction(String id) => _delete('/hr/salary/deductions/$id');

  Future<List<Json>> payrolls([Map<String, dynamic>? params]) => _list('/hr/salary/payrolls', params);
  Future<Json> computePayrollInputs({required String employeeId, required String payrollMonth}) async =>
      objectFrom(
        await api.get(
          '/hr/salary/payrolls/compute',
          query: {'employeeId': employeeId, 'payrollMonth': payrollMonth},
        ),
        const ['data'],
      );
  Future<Json> createPayroll(Json body) => _post('/hr/salary/payrolls', body);
  Future<Json> bulkGeneratePayrolls(String payrollMonth) =>
      _post('/hr/salary/payrolls/bulk-generate', {'payrollMonth': payrollMonth});
  Future<Json> updatePayroll(String id, Json body) => _put('/hr/salary/payrolls/$id', body);
  Future<Json> markPayrollPaid(String id, Json body) => _patch('/hr/salary/payrolls/$id/mark-paid', body);
  Future<void> deletePayroll(String id) => _delete('/hr/salary/payrolls/$id');

  Future<List<Json>> payslips([Map<String, dynamic>? params]) => _list('/hr/salary/payslips', params);

  /// Auxiliary lookups for Add / Edit Incentive Template.
  Future<Json> leadEnums() => _object('/leads/enums');
  Future<List<Json>> websiteCategories() => _list('/categories');
  Future<List<Json>> activeAgents() => _list('/agents', {'limit': 1000}, const ['agents']);
}

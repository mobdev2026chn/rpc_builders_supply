import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'hr_models.dart';

/// HR Management API (Frontend/src/store/api/hrApi.js):
/// /hr/dashboard, /employees, /hr/attendance, /hr/payroll, /hr/incentives.
///
/// Mutations return the backend's `message` (or null) so screens can show
/// the server's own wording, as the web toasts do.
class HrRepository {
  HrRepository(this._api);
  final ApiClient _api;

  /// A provided repository (tests) or one over the app's [ApiClient].
  static HrRepository of(BuildContext context) {
    try {
      return context.read<HrRepository>();
    } on ProviderNotFoundException {
      return HrRepository(context.read<ApiClient>());
    }
  }

  static String? _message(dynamic res) {
    final m = str(asJson(res), const ['message']);
    return m.isEmpty ? null : m;
  }

  /// Drops nulls: the zod validators reject `null` for optional strings.
  static Json _clean(Json body) => {
    for (final e in body.entries)
      if (e.value != null) e.key: e.value,
  };

  // ─── Dashboard ──────────────────────────────────────────────────────────────

  Future<HrStats> stats() async => HrStats(objectFrom(await _api.get('/hr/dashboard/stats')));

  // ─── Employees / staff ──────────────────────────────────────────────────────

  Future<List<Employee>> employees({String? department}) async => listFrom(
    await _api.get('/employees', query: {'department': department}),
    const ['employees'],
  ).map(Employee.new).toList();

  Future<Employee> employee(String id) async =>
      Employee(objectFrom(await _api.get('/employees/$id'), const ['employee']));

  /// POST /employees or PUT /employees/:id: multipart (field `employeephoto`)
  /// when a photo is attached, JSON otherwise, as saveEmployee on the web.
  /// JSON keeps `target: null` (clears the target); multipart skips nulls.
  Future<String?> saveEmployee(Json body, {String? id, PickedUpload? photo}) async {
    final Object payload = photo == null
        ? {
            for (final e in body.entries)
              if (e.value != null || e.key == 'target') e.key: e.value,
          }
        : await buildFormData(
            _clean(body),
            files: {
              'employeephoto': [photo],
            },
          );
    final res = id == null || id.isEmpty
        ? await _api.post('/employees', body: payload)
        : await _api.put('/employees/$id', body: payload);
    return _message(res);
  }

  Future<String?> toggleBankStatus(String id) async =>
      _message(await _api.patch('/employees/$id/bank-status'));

  Future<String?> deleteEmployee(String id) async => _message(await _api.delete('/employees/$id'));

  // ─── Attendance ─────────────────────────────────────────────────────────────

  Future<List<AttendanceEntry>> attendance({String? date, String? month, String? employeeId}) async =>
      listFrom(
        await _api.get('/hr/attendance', query: {'date': date, 'month': month, 'employeeId': employeeId}),
        const ['attendance', 'records'],
      ).map(AttendanceEntry.new).toList();

  /// GET /hr/attendance/summary-today?date= — totals for the chosen day.
  Future<Json> attendanceSummary(String date) async =>
      objectFrom(await _api.get('/hr/attendance/summary-today', query: {'date': date}), const ['summary']);

  Future<String?> createAttendance(Json body) async =>
      _message(await _api.post('/hr/attendance', body: _clean(body)));

  Future<String?> updateAttendance(String id, Json body) async =>
      _message(await _api.put('/hr/attendance/$id', body: _clean(body)));

  Future<String?> bulkMarkAttendance(
    String date, {
    String status = 'Present',
    String punchIn = defaultPunchIn,
    String punchOut = defaultPunchOut,
  }) async => _message(
    await _api.post(
      '/hr/attendance/bulk-mark',
      body: {'date': date, 'status': status, 'punchIn': punchIn, 'punchOut': punchOut},
    ),
  );

  Future<String?> deleteAttendance(String id) async => _message(await _api.delete('/hr/attendance/$id'));

  // ─── Payroll ────────────────────────────────────────────────────────────────

  Future<List<PayrollEntry>> payroll({String? month, String? search}) async => listFrom(
    await _api.get('/hr/payroll', query: {'month': month, 'search': search}),
    const ['payroll', 'records'],
  ).map(PayrollEntry.new).toList();

  Future<String?> createPayroll(Json body) async =>
      _message(await _api.post('/hr/payroll', body: _clean(body)));

  Future<String?> updatePayroll(String id, Json body) async =>
      _message(await _api.put('/hr/payroll/$id', body: _clean(body)));

  /// "Run Monthly Payroll": basic + allowances + approved incentives − PF/TDS
  /// for every non-terminated employee (services/payroll.service.js).
  Future<String?> generateMonthlyPayroll(String month) async =>
      _message(await _api.post('/hr/payroll/generate-month', body: {'month': month}));

  Future<String?> updatePayrollStatus(String id, String status, {Json? paymentDetails}) async => _message(
    await _api.patch(
      '/hr/payroll/$id/status',
      body: {'status': status, 'paymentDetails': _clean(paymentDetails ?? const {})},
    ),
  );

  Future<String?> deletePayroll(String id) async => _message(await _api.delete('/hr/payroll/$id'));

  // ─── Incentive schemes ──────────────────────────────────────────────────────

  Future<List<IncentiveRule>> incentiveRules() async =>
      listFrom(await _api.get('/hr/incentives/rules'), const ['rules']).map(IncentiveRule.new).toList();

  Future<String?> saveIncentiveRule(Json body, {String? id}) async {
    final res = id == null || id.isEmpty
        ? await _api.post('/hr/incentives/rules', body: _clean(body))
        : await _api.put('/hr/incentives/rules/$id', body: _clean(body));
    return _message(res);
  }

  Future<String?> deleteIncentiveRule(String id) async =>
      _message(await _api.delete('/hr/incentives/rules/$id'));

  // ─── Incentive claims ───────────────────────────────────────────────────────

  Future<List<IncentiveClaim>> incentives({String? month, String? employeeId}) async => listFrom(
    await _api.get('/hr/incentives', query: {'month': month, 'employeeId': employeeId}),
    const ['incentives', 'records'],
  ).map(IncentiveClaim.new).toList();

  Future<String?> createIncentive(Json body) async =>
      _message(await _api.post('/hr/incentives', body: _clean(body)));

  Future<String?> updateIncentive(String id, Json body) async =>
      _message(await _api.put('/hr/incentives/$id', body: _clean(body)));

  Future<String?> updateIncentiveStatus(String id, String status, {String? notes}) async => _message(
    await _api.patch('/hr/incentives/$id/status', body: _clean({'status': status, 'notes': notes})),
  );

  Future<String?> deleteIncentive(String id) async => _message(await _api.delete('/hr/incentives/$id'));
}

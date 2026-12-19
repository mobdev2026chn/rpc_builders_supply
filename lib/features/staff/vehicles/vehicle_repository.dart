import 'package:flutter/widgets.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../reports/ops_kit.dart';
import 'vehicle_models.dart';

/// /api/vehicles — the same calls as vehicleApi.js.
class VehiclesRepository {
  VehiclesRepository(this._api);
  final ApiClient _api;

  static VehiclesRepository of(BuildContext context) => opsRepo(context, VehiclesRepository.new);

  // ─── Vehicles ──────────────────────────────────────────────────────────────

  Future<List<Vehicle>> vehicles({
    String? search,
    String? vehicleType,
    String? status,
    String? expiryStatus,
  }) async {
    final res = await _api.get(
      '/vehicles',
      query: {'search': search, 'vehicleType': vehicleType, 'status': status, 'expiryStatus': expiryStatus},
    );
    return listFrom(res, const ['vehicles', 'data']).map(Vehicle.new).toList();
  }

  Future<FleetStats> stats() async =>
      FleetStats(objectFrom(await _api.get('/vehicles/stats'), const ['stats']));

  Future<VehicleDetail> vehicle(String id) async {
    final res = asJson(await _api.get('/vehicles/$id'));
    return VehicleDetail(Vehicle(objectFrom(res, const ['vehicle'])), asJson(res['stats']));
  }

  /// POST / PUT /vehicles (multipart: image, rcDocument, insuranceDocument, fcDocument).
  Future<void> saveVehicle({
    String? id,
    required Json fields,
    Map<String, List<PickedUpload>> files = const {},
  }) async {
    final form = await buildFormData(fields, files: files);
    if (id == null) {
      await _api.post('/vehicles', body: form);
    } else {
      await _api.put('/vehicles/$id', body: form);
    }
  }

  Future<void> deleteVehicle(String id) => _api.delete('/vehicles/$id');

  /// GET /vehicles/:id/timeline — the drawer always sends `actionType: all`.
  Future<List<VehicleTimelineEntry>> timeline(String vehicleId, {String actionType = 'all'}) async {
    final res = await _api.get('/vehicles/$vehicleId/timeline', query: {'actionType': actionType});
    return listFrom(res, const ['data', 'items']).map(VehicleTimelineEntry.new).toList();
  }

  /// POST /vehicles/:id/timeline — `{vehicleNo, title, description, actionType: GENERAL_LOG}`.
  Future<void> addTimelineNote(
    String vehicleId, {
    required String title,
    String description = '',
    String vehicleNo = '',
  }) => _api.post(
    '/vehicles/$vehicleId/timeline',
    body: {'vehicleNo': vehicleNo, 'title': title, 'description': description, 'actionType': 'GENERAL_LOG'},
  );

  /// GET /vehicles/timeline/recent — the dashboard asks for the latest 100.
  Future<List<VehicleTimelineEntry>> recentTimeline({int limit = 100}) async {
    final res = await _api.get('/vehicles/timeline/recent', query: {'limit': limit});
    return listFrom(res, const ['data', 'items']).map(VehicleTimelineEntry.new).toList();
  }

  // ─── Expenses ──────────────────────────────────────────────────────────────

  /// GET /vehicles/expenses — [startDate] / [endDate] are the Expense
  /// Tracker's date-range filter (ISO strings, like the web).
  Future<List<VehicleExpense>> expenses({
    String? vehicleId,
    String? expenseType,
    String? search,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final res = await _api.get(
      '/vehicles/expenses',
      query: {
        'search': search,
        'vehicleId': vehicleId,
        'expenseType': expenseType,
        'startDate': startDate?.toUtc().toIso8601String(),
        'endDate': endDate?.toUtc().toIso8601String(),
      },
    );
    return listFrom(res, const ['expenses', 'data']).map(VehicleExpense.new).toList();
  }

  Future<ExpenseAnalytics> expenseAnalytics({String? vehicleId}) async {
    final res = await _api.get('/vehicles/expenses/analytics', query: {'vehicleId': vehicleId});
    return ExpenseAnalytics(objectFrom(res, const ['analytics']));
  }

  /// POST / PUT /vehicles/expenses (multipart, receipt under `receiptDocument`).
  Future<void> saveExpense({String? id, required Json fields, PickedUpload? receipt}) async {
    final form = await buildFormData(
      fields,
      files: {
        if (receipt != null) 'receiptDocument': [receipt],
      },
    );
    if (id == null) {
      await _api.post('/vehicles/expenses', body: form);
    } else {
      await _api.put('/vehicles/expenses/$id', body: form);
    }
  }

  Future<void> deleteExpense(String id) => _api.delete('/vehicles/expenses/$id');

  // ─── Reminders ─────────────────────────────────────────────────────────────

  Future<List<VehicleReminder>> reminders({String? vehicleId}) async {
    final res = await _api.get('/vehicles/reminders', query: {'vehicleId': vehicleId});
    return listFrom(res, const ['reminders', 'data']).map(VehicleReminder.new).toList();
  }

  /// POST /vehicles/reminders/sync → number of reminders now on file.
  Future<int> syncReminders() async {
    final res = asJson(await _api.post('/vehicles/reminders/sync'));
    return numOr(res, const ['count']).toInt();
  }

  Future<void> updateReminder(String id, {required String status, String resolutionNotes = ''}) => _api.patch(
    '/vehicles/reminders/$id/status',
    body: {'status': status, 'resolutionNotes': resolutionNotes},
  );
}

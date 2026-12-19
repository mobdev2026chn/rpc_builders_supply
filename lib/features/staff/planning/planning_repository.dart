import 'package:flutter/widgets.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../reports/ops_kit.dart';
import 'planning_models.dart';

/// /api/planning — the same calls as planningApi.js.
class PlanningRepository {
  PlanningRepository(this._api);
  final ApiClient _api;

  static PlanningRepository of(BuildContext context) => opsRepo(context, PlanningRepository.new);

  Future<PlanningStats> stats() async => PlanningStats(objectFrom(await _api.get('/planning/stats')));

  Future<List<PlanningWorker>> workers() async => listFrom(
    await _api.get('/planning/workers'),
  ).map(PlanningWorker.new).where((w) => w.id.isNotEmpty).toList();

  /// POST /planning/upload (multipart `file` + `folder`).
  Future<PlanningFile> upload(PickedUpload file, {required String folder}) async {
    final form = await buildFormData(
      {'folder': folder},
      files: {
        'file': [file],
      },
    );
    final res = asJson(await _api.post('/planning/upload', body: form));
    final url = str(res, const ['fileUrl', 'data.fileUrl']);
    if (url.isEmpty) throw ApiException('Upload of ${file.name} failed. Please try again.');
    return PlanningFile(
      name: str(res, const ['name', 'fileName'], file.name),
      fileUrl: url,
      fileType: str(res, const ['fileType'], mimeTypeFor(file.extension)),
      size: numOr(res, const ['size', 'fileSize']),
    );
  }

  // ─── Leads ─────────────────────────────────────────────────────────────────

  Future<PlanningPage<PlanningLead>> leads({
    String? search,
    String? status,
    String? priority,
    String? buildingType,
    int page = 1,
    int limit = 30,
  }) async {
    final res = asJson(
      await _api.get(
        '/planning/leads',
        query: {
          'search': search,
          'status': status,
          'priority': priority,
          'buildingType': buildingType,
          'page': page,
          'limit': limit,
        },
      ),
    );
    final items = listFrom(res, const ['leads', 'data']).map(PlanningLead.new).toList();
    return PlanningPage(
      items,
      numOr(res, const ['total'], items.length).toInt(),
      numOr(res, const ['totalPages'], 1).toInt(),
    );
  }

  Future<PlanningLead> lead(String id) async =>
      PlanningLead(objectFrom(await _api.get('/planning/leads/$id')));
  Future<void> createLead(Json body) => _api.post('/planning/leads', body: body);
  Future<void> updateLead(String id, Json body) => _api.put('/planning/leads/$id', body: body);
  Future<void> deleteLead(String id) => _api.delete('/planning/leads/$id');
  Future<void> addFollowUp(String id, Json body) => _api.post('/planning/leads/$id/follow-up', body: body);
  Future<void> convertLead(String id, Json body) => _api.post('/planning/leads/$id/convert', body: body);

  // ─── Work orders ───────────────────────────────────────────────────────────

  Future<PlanningPage<WorkOrder>> workOrders({
    String? search,
    String? status,
    String? priority,
    String? jobType,
    String? workerId,
    int page = 1,
    int limit = 30,
    bool mine = false,
  }) async {
    final res = asJson(
      await _api.get(
        mine ? '/planning/my-tasks' : '/planning/work-orders',
        query: {
          'search': search,
          'status': status,
          'priority': priority,
          'jobType': jobType,
          'workerId': workerId,
          'page': page,
          'limit': limit,
        },
      ),
    );
    final items = listFrom(res, const ['workOrders', 'tasks', 'data']).map(WorkOrder.new).toList();
    return PlanningPage(
      items,
      numOr(res, const ['total'], items.length).toInt(),
      numOr(res, const ['totalPages'], 1).toInt(),
    );
  }

  Future<WorkOrder> workOrder(String id) async =>
      WorkOrder(objectFrom(await _api.get('/planning/work-orders/$id')));
  Future<void> createWorkOrder(Json body) => _api.post('/planning/work-orders', body: body);
  Future<void> updateWorkOrder(String id, Json body) => _api.put('/planning/work-orders/$id', body: body);
  Future<void> deleteWorkOrder(String id) => _api.delete('/planning/work-orders/$id');
  Future<void> setStatus(String id, String status) =>
      _api.patch('/planning/work-orders/$id/status', body: {'status': status});

  Future<void> submitDeliverable(String id, {required String notes, required List<PlanningFile> files}) =>
      _api.post(
        '/planning/work-orders/$id/submit',
        body: {
          'workerNotes': notes,
          'files': [for (final f in files) f.toJson()],
        },
      );

  /// Review modal (j9): `adminFeedback` is left out when the box is empty.
  Future<void> review(String id, {required int versionNumber, required bool approve, String feedback = ''}) =>
      _api.post(
        '/planning/work-orders/$id/review',
        body: {
          'versionNumber': versionNumber,
          'reviewStatus': approve ? 'Approved' : 'Revision Requested',
          if (feedback.isNotEmpty) 'adminFeedback': feedback,
          'addToFinalDeliverables': approve,
        },
      );
}

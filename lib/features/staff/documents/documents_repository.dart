import 'package:flutter/widgets.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../reports/ops_kit.dart';
import 'documents_models.dart';

/// /api/documents and /api/staff-reports — same calls as documentApi.js.
class DocumentsRepository {
  DocumentsRepository(this._api);
  final ApiClient _api;

  static DocumentsRepository of(BuildContext context) => opsRepo(context, DocumentsRepository.new);

  // ─── Documents ─────────────────────────────────────────────────────────────

  Future<DocStats> stats() async {
    final res = asJson(await _api.get('/documents/stats'));
    return DocStats(objectFrom(res, const ['stats']));
  }

  /// GET /documents. The web's category tabs send no page / limit, so the
  /// server default applies (first 50, newest first); the hub sends limit 15.
  Future<DocPage> documents({
    String? category,
    String? subType,
    String? entityId,
    String? status,
    String? search,
    int? expiringWithinDays,
    int? page,
    int? limit,
  }) async {
    final res = asJson(
      await _api.get(
        '/documents',
        query: {
          'category': category,
          'subType': subType,
          'entityId': entityId,
          'status': status,
          'search': search,
          'expiringWithinDays': expiringWithinDays,
          'page': page,
          'limit': limit,
        },
      ),
    );
    final items = listFrom(res, const ['data', 'items']).map(DocItem.new).toList();
    final total = numOr(res, const ['total']).toInt();
    return DocPage(items, total != 0 ? total : items.length, numOr(res, const ['totalPages'], 1).toInt());
  }

  Future<DocItem> document(String id) async => DocItem(objectFrom(await _api.get('/documents/$id')));

  Future<List<EntityOption>> entities(String category) async {
    if (category == 'GENERAL') return const [];
    final res = await _api.get('/documents/entities-lookup', query: {'category': category});
    return listFrom(res).map(EntityOption.new).where((e) => e.id.isNotEmpty).toList();
  }

  /// POST /documents/upload (multipart `file` + `category`) → S3 file info.
  Future<DocFile> uploadFile(PickedUpload file, {required String category}) async {
    final form = await buildFormData(
      {'category': category},
      files: {
        'file': [file],
      },
    );
    final res = asJson(await _api.post('/documents/upload', body: form));
    final f = DocFile.fromJson(res);
    if (f.fileUrl.isEmpty) throw ApiException('Upload of ${file.name} failed. Please try again.');
    return DocFile(
      fileUrl: f.fileUrl,
      fileKey: f.fileKey,
      fileName: f.fileName == 'File' ? file.name : f.fileName,
      fileType: f.fileType.isEmpty ? mimeTypeFor(file.extension) : f.fileType,
      fileSize: f.fileSize,
    );
  }

  Future<void> createDocument(Json body) => _api.post('/documents', body: body);
  Future<void> updateDocument(String id, Json body) => _api.put('/documents/$id', body: body);
  Future<void> deleteDocument(String id) => _api.delete('/documents/$id');

  // ─── Staff reports ─────────────────────────────────────────────────────────

  Future<StaffReportStats> staffReportStats() async {
    final res = asJson(await _api.get('/staff-reports/stats'));
    return StaffReportStats(objectFrom(res, const ['stats']));
  }

  Future<(List<StaffReport>, int)> staffReports({
    String? employeeId,
    String? reportType,
    String? status,
    String? search,
    DateTime? startDate,
    DateTime? endDate,
    int? page,
    int? limit,
  }) async {
    final res = asJson(
      await _api.get(
        '/staff-reports',
        query: {
          'employeeId': employeeId,
          'reportType': reportType,
          'status': status,
          'search': search,
          'startDate': startDate?.toUtc().toIso8601String(),
          'endDate': endDate?.toUtc().toIso8601String(),
          'page': page,
          'limit': limit,
        },
      ),
    );
    final items = listFrom(res, const ['data', 'items']).map(StaffReport.new).toList();
    final total = numOr(res, const ['total']).toInt();
    return (items, total != 0 ? total : items.length);
  }

  Future<void> createStaffReport(Json body) => _api.post('/staff-reports', body: body);
  Future<void> updateStaffReport(String id, Json body) => _api.put('/staff-reports/$id', body: body);
  Future<void> deleteStaffReport(String id) => _api.delete('/staff-reports/$id');
}

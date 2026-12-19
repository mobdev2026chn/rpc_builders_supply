import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'vendor_models.dart';

/// Vendor Management API (Frontend/src/store/api/vendorApi.js →
/// Backend routes/vendor.route.js). Paths are relative to /api.
class VendorRepository {
  VendorRepository(this.api);
  final ApiClient api;

  /// The provided repository (tests inject a fake), else one over the app's
  /// [ApiClient].
  static VendorRepository of(BuildContext context) =>
      context.read<VendorRepository?>() ?? VendorRepository(context.read<ApiClient>());

  // ── Vendors ────────────────────────────────────────────────────────────────

  /// GET /vendors — the server already scopes the list to the user's vendors.
  /// With a 6-digit [pincode] and [radiusKm] it runs the KM radius search.
  Future<List<VendorRecord>> vendors({String? pincode, num? radiusKm}) async {
    final radius = pincode != null && RegExp(r'^\d{6}$').hasMatch(pincode) && (radiusKm ?? 0) > 0;
    final res = await api.get(
      '/vendors',
      query: {
        if (radius) 'pincode': pincode,
        if (radius) 'radiusKm': radiusKm,
        if (radius) 'radiusRule': 'distance',
      },
    );
    return listFrom(res, const ['vendors']).map(VendorRecord.new).toList();
  }

  Future<VendorRecord> vendor(String id) async =>
      VendorRecord(objectFrom(await api.get('/vendors/$id'), const ['vendor']));

  Future<Json> stats() async => objectFrom(await api.get('/vendors/stats'), const ['stats']);

  Future<String> nextVendorCode() async =>
      str(asJson(await api.get('/vendors/next-code')), const ['vendorCode']);

  /// POST /vendors or PUT /vendors/:id as multipart form data, exactly like
  /// the web `saveVendor` mutation (objects / lists sent as JSON strings).
  Future<VendorRecord> saveVendor(Json fields, {String? id}) async {
    final form = await buildFormData(fields);
    final res = id == null || id.isEmpty
        ? await api.post('/vendors', body: form)
        : await api.put('/vendors/$id', body: form);
    return VendorRecord(objectFrom(res, const ['vendor']));
  }

  Future<void> updateStatus(String id, String status) =>
      api.patch('/vendors/$id/status', body: {'status': status});

  Future<void> block(String id, {required String reason, String remarks = ''}) =>
      api.post('/vendors/$id/block', body: {'reason': reason, 'remarks': remarks});

  Future<void> unblock(
    String id, {
    required String correctiveAction,
    required String reviewRemarks,
    int newRating = 4,
    bool managementApproval = true,
    String? unblockReason,
  }) => api.post(
    '/vendors/$id/unblock',
    body: {
      'correctiveAction': correctiveAction,
      'reviewRemarks': reviewRemarks,
      'newRating': newRating,
      'managementApproval': managementApproval,
      // The web mutation's default when no approval remark is given.
      'unblockReason': (unblockReason ?? '').trim().isEmpty
          ? 'Approved following corrective action review.'
          : unblockReason,
    },
  );

  Future<void> deleteVendor(String id) => api.delete('/vendors/$id');

  /// GET /vendors/export → every vendor the user may export (web Export);
  /// [gst] is the directory's GST filter ('yes' / 'no').
  Future<List<Json>> exportVendors({String? gst}) async =>
      listFrom(await api.get('/vendors/export', query: {'gst': ?gst}), const ['vendors']);

  /// POST /vendors/bulk-import `{vendors, options: {duplicateAction}}` →
  /// `{message, data: {importedCount, updatedCount, skippedCount, errors}}`.
  Future<Json> importVendors(List<Json> vendors, String duplicateAction) async => asJson(
    await api.post(
      '/vendors/bulk-import',
      body: {
        'vendors': vendors,
        'options': {'duplicateAction': duplicateAction},
      },
    ),
  );

  /// GET /vendors/activities → the latest history and review entries of the
  /// vendors assigned to the user (`{activities, total, page, totalPages}`).
  Future<List<Json>> activities({int page = 1, int limit = 50}) async =>
      listFrom(await api.get('/vendors/activities', query: {'page': page, 'limit': limit}), const ['activities']);

  /// Assigned staff (Vendors.jsx "Assign Staff Users" saves through PUT).
  Future<void> assignUsers(String id, List<StaffOption> users) async {
    final form = await buildFormData({
      'assignedUsers': users.map((u) => u.id).toList(),
      'assignedToUser': users.isEmpty ? '' : users.first.id,
      'assignedTo': users.map((u) => u.name).join(', '),
    });
    await api.put('/vendors/$id', body: form);
  }

  /// `{assignedOrders, completedOrders, totalAssigned, totalCompleted}`.
  Future<Json> vendorOrders(String id) async => asJson(await api.get('/vendors/$id/orders'));

  /// `{negotiations: [...], counts: {total, accepted, pending, rejected}}`.
  Future<Json> rateNegotiations(String id) async => asJson(await api.get('/vendors/$id/rate-negotiations'));

  Future<List<Json>> history(String id) async =>
      listFrom(await api.get('/vendors/$id/history'), const ['history']);

  // ── Reviews & ratings ──────────────────────────────────────────────────────

  Future<List<VendorReview>> reviews({String? vendorId}) async {
    final res = await api.get('/vendors/reviews', query: {'vendorId': vendorId});
    return listFrom(res, const ['reviews']).map(VendorReview.new).toList();
  }

  /// POST /vendors/:id/rate (RPC employee assessment).
  Future<void> rate(String id, Json body) => api.post('/vendors/$id/rate', body: body);

  Future<void> deleteReview(String reviewId) => api.delete('/vendors/reviews/$reviewId');

  // ── Masters ────────────────────────────────────────────────────────────────

  Future<List<VendorMaster>> categories() async =>
      listFrom(await api.get('/vendors/categories'), const ['categories']).map(VendorMaster.new).toList();

  Future<List<VendorMaster>> types() async =>
      listFrom(await api.get('/vendors/types'), const ['types']).map(VendorMaster.new).toList();

  /// kind: 'categories' | 'types'
  Future<void> saveMaster(String kind, {String? id, required String name, String status = 'active'}) {
    final body = {'name': name, 'status': status};
    return id == null ? api.post('/vendors/$kind', body: body) : api.put('/vendors/$kind/$id', body: body);
  }

  Future<void> toggleMaster(String kind, String id) => api.patch('/vendors/$kind/$id/status');

  Future<void> deleteMaster(String kind, String id) => api.delete('/vendors/$kind/$id');

  Future<List<String>> taluks({String? district}) async {
    final res = await api.get('/vendors/taluks', query: {'district': district});
    return listFrom(res, const [
      'taluks',
    ]).map((t) => str(t, const ['name'])).where((s) => s.isNotEmpty).toList();
  }

  Future<void> createTaluk(String name, String district) =>
      api.post('/vendors/taluks', body: {'name': name, 'district': district});

  /// Resolves a Google Maps link → `{latitude, longitude, pincode, pincodeSource, district}`.
  Future<Json> resolveLocation(String url) async =>
      asJson(await api.get('/vendors/resolve-location-url', query: {'url': url}));

  /// Uploads one file (vendor image, vehicle image or document) → `{url, key, name, size, fileType}`.
  Future<Json> uploadDocument(PickedUpload file) async {
    final form = await buildFormData(
      const {},
      files: {
        'file': [file],
      },
    );
    final res = asJson(await api.post('/vendors/upload-document', body: form));
    final data = res['data'] is Map ? asJson(res['data']) : res;
    return {
      'name': str(data, const ['name', 'originalName'], file.name),
      'url': str(data, const ['url'], str(res, const ['url'])),
      'key': str(data, const ['key'], str(res, const ['key'])),
      'size': numOr(data, const ['size']),
      'fileType': _fileType(file),
      'uploadedAt': DateTime.now().toIso8601String(),
    };
  }

  static String _fileType(PickedUpload f) {
    final ext = f.extension;
    if (ext == 'pdf') return 'pdf';
    if (f.isImage) return 'image';
    if (ext == 'doc' || ext == 'docx') return 'word';
    if (ext == 'xls' || ext == 'xlsx' || ext == 'csv') return 'excel';
    return 'document';
  }

  /// Website product categories (supply-line categories / subcategories).
  Future<List<Json>> productCategories() async => listFrom(await api.get('/product-categories'));

  /// Website products (supply-line product names and stock limits).
  Future<List<Json>> products() async => listFrom(await api.get('/products'), const ['products']);

  /// Active customers for the form's "Reachable Customers in Service Radius"
  /// panel (GET /customers?isActive=true, like the web vendor form).
  Future<List<Json>> activeCustomers() async =>
      listFrom(await api.get('/customers', query: {'isActive': 'true'}), const ['customers']);

  // ── Assignments ────────────────────────────────────────────────────────────

  Future<List<DistrictAssignment>> districtAssignments() async =>
      listFrom(await api.get('/vendors/district-assignments')).map(DistrictAssignment.new).toList();

  /// PUT /vendors/district-assignments/district — a district-wide rule whose
  /// [userIds] share the district's vendors round-robin. [mode] is 'create'
  /// for a new rule and 'upsert' when editing one.
  Future<String> saveDistrictRule(String district, List<String> userIds, {String mode = 'create'}) async => str(
    asJson(
      await api.put(
        '/vendors/district-assignments/district',
        body: {'district': district, 'userIds': userIds, 'mode': mode},
      ),
    ),
    const ['message'],
  );

  /// PUT /vendors/district-assignments/category — a district + product
  /// category rule (round-robin over [userIds]).
  Future<String> saveCategoryRule(
    String district,
    String category,
    List<String> userIds, {
    String mode = 'create',
  }) async => str(
    asJson(
      await api.put(
        '/vendors/district-assignments/category',
        body: {'district': district, 'category': category, 'userIds': userIds, 'mode': mode},
      ),
    ),
    const ['message'],
  );

  /// GET /vendors/district-assignments/impact → `{affectedVendorCount,
  /// vendorsPreview: [{companyName, vendorId}]}` for a rule about to go.
  Future<Json> ruleImpact({required String ruleType, required String district, String? category}) async {
    final res = asJson(
      await api.get(
        '/vendors/district-assignments/impact',
        query: {
          'ruleType': ruleType,
          'district': district,
          if (category != null && category.isNotEmpty) 'category': category,
        },
      ),
    );
    return res['data'] is Map ? asJson(res['data']) : res;
  }

  /// DELETE /vendors/district-assignments/rule; the vendors assigned through
  /// the rule move to [reassignToUserIds] (round-robin) when given.
  Future<String> deleteRule({
    required String ruleType,
    required String district,
    String? category,
    List<String>? reassignToUserIds,
  }) async => str(
    asJson(
      await api.delete(
        '/vendors/district-assignments/rule',
        body: {
          'ruleType': ruleType,
          'district': district,
          if (category != null && category.isNotEmpty) 'category': category,
          if (reassignToUserIds != null && reassignToUserIds.isNotEmpty) 'reassignToUserIds': reassignToUserIds,
        },
      ),
    ),
    const ['message'],
  );

  Future<String> assignStaffToVendor(String vendorId, String? userId) async => str(
    asJson(await api.put('/vendors/$vendorId/assign-staff', body: {'userId': userId})),
    const ['message'],
  );

  /// POST /vendors/bulk-assign-user (`{ vendorIds, userId, action: 'append' | 'replace' }`).
  Future<String> bulkAssignUser({
    required List<String> vendorIds,
    required String userId,
    String action = 'append',
  }) async => str(
    asJson(
      await api.post(
        '/vendors/bulk-assign-user',
        body: {'vendorIds': vendorIds, 'userId': userId, 'action': action},
      ),
    ),
    const ['message'],
    'Vendors assigned successfully.',
  );

  /// GET /vendors/:id/performance
  Future<Json> performance(String id) async => asJson(await api.get('/vendors/$id/performance'));

  /// Lightweight staff list (GET /users/staff-options) — any staff login may
  /// call it, unlike the full users list.
  Future<List<StaffOption>> staffOptions() async {
    final res = await api.get('/users/staff-options');
    return listFrom(res, const [
      'staff',
      'users',
    ]).map(StaffOption.new).where((s) => s.id.isNotEmpty).toList();
  }
}

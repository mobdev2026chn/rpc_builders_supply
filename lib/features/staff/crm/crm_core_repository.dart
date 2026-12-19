import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'crm_core_models.dart';

/// Every endpoint the CRM core screens (dashboard, activities, lead rules,
/// leads) call. Shapes follow Backend/src/controllers/lead.controller.js,
/// indiamartLeadAssignment.controller.js, customer / company / user routes.
class CrmCoreRepository {
  CrmCoreRepository(this._api);
  final ApiClient _api;

  /// The repository provided above [context] (tests inject a fake), or one
  /// built over the app's [ApiClient].
  static CrmCoreRepository of(BuildContext context) {
    try {
      return Provider.of<CrmCoreRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return CrmCoreRepository(context.read<ApiClient>());
    }
  }

  // ─── Leads ──────────────────────────────────────────────────────────────────

  /// GET /leads — the full (server-scoped) list; the web filters on the device.
  Future<List<CrmLead>> leads() async =>
      listFrom(await _api.get('/leads'), const ['leads', 'data']).map(CrmLead.new).toList();

  Future<CrmLead> lead(String id) async =>
      CrmLead(objectFrom(await _api.get('/leads/$id'), const ['lead', 'data']));

  Future<String> nextLeadId() async =>
      str(asJson(await _api.get('/leads/next-id')), const ['leadId', 'data.leadId']);

  /// GET /leads/enums → `{sources, leadTypes, statuses, priorities, data: {…}}`.
  Future<Json> leadEnums() async => asJson(await _api.get('/leads/enums'));

  /// GET /leads/check-phone → `{exists, blocked, message}`.
  Future<Json> checkPhone(String phone, {String? excludeId}) async => asJson(
    await _api.get(
      '/leads/check-phone',
      query: {'phone': phone, if (excludeId != null && excludeId.isNotEmpty) 'excludeId': excludeId},
    ),
  );

  Future<Json> createLead(Json body) async => asJson(await _api.post('/leads', body: body));

  Future<Json> updateLead(String id, Json body) async => asJson(await _api.put('/leads/$id', body: body));

  Future<void> updateStage(String id, String stage, {String? performedBy}) =>
      _api.patch('/leads/$id/stage', body: {'stage': stage, 'performedBy': ?performedBy});

  Future<void> markActive(String id) => _api.patch('/leads/$id/status', body: {'isActive': true});

  /// DELETE /leads/:id (kept in Deleted History) or `?converted=true` after a
  /// conversion (not a user delete).
  Future<void> deleteLead(String id, {bool converted = false}) =>
      _api.delete(converted ? '/leads/$id?converted=true' : '/leads/$id');

  Future<String> uploadLeadImage(PickedUpload file) async {
    final form = await buildFormData(
      const {},
      files: {
        'image': [file],
      },
    );
    final res = asJson(await _api.post('/leads/upload-image', body: form));
    return str(res, const ['fileUrl', 'url']);
  }

  Future<SalesPerformance> salesPerformance() async =>
      SalesPerformance(asJson(await _api.get('/leads/sales-performance')));

  /// Sales Ranking Export: GET /leads/sales-performance/export (rows under `performance`).
  Future<SalesPerformance> exportSalesPerformance() async =>
      SalesPerformance(asJson(await _api.get('/leads/sales-performance/export')));

  /// Lead History Export: GET /leads/history/export?type=converted|inactive (the web
  /// awaits it, then saves the filtered rows of the tab).
  Future<Json> exportLeadHistory(String type) async =>
      asJson(await _api.get('/leads/history/export', query: {'type': type}));

  /// GET /users (useGetUsersQuery) — the Import Leads modal resolves Assigned Staff with it.
  Future<List<Json>> users() async => listFrom(await _api.get('/users'), const ['users']);

  /// Kanban "Move to…" (handleUpdateType): PUT /leads/:id { leadType }.
  Future<void> updateLeadType(String id, String leadType) =>
      _api.put('/leads/$id', body: {'leadType': leadType});

  /// ImportLeadsModal: POST /leads/bulk-import → data {importedCount,
  /// updatedCount, skippedCount, errors[{row, customerName, reason}]}.
  Future<Json> bulkImportLeads(List<Json> leads, {required String duplicateAction}) async => asJson(
    await _api.post(
      '/leads/bulk-import',
      body: {
        'leads': leads,
        'options': {'duplicateAction': duplicateAction},
      },
    ),
  );

  // ─── CRM inactivity settings (super admin; settingsApi.js) ──────────────────

  Future<Json> crmSettings() async => objectFrom(await _api.get('/settings/crm'), const ['data']);

  Future<void> updateCrmSettings(Json body) => _api.put('/settings/crm', body: body);

  /// POST /settings/crm/run → { summary: { inactivated, reactivated } }.
  Future<Json> runCrmAutoInactivation() async => asJson(await _api.post('/settings/crm/run'));

  // Follow-ups
  Future<void> addFollowup(String leadId, Json body) => _api.post('/leads/$leadId/followups', body: body);
  Future<void> updateFollowup(String leadId, String id, Json body) =>
      _api.put('/leads/$leadId/followups/$id', body: body);
  Future<void> deleteFollowup(String leadId, String id) => _api.delete('/leads/$leadId/followups/$id');

  // Notes
  Future<void> addNote(String leadId, String content, String author) =>
      _api.post('/leads/$leadId/notes', body: {'content': content, 'author': author});
  /// The web lead detail's note modal sends `{content, author}` on edit too.
  Future<void> updateNote(String leadId, String id, String content, {String? author}) =>
      _api.put('/leads/$leadId/notes/$id', body: {'content': content, 'author': ?author});
  Future<void> deleteNote(String leadId, String id) => _api.delete('/leads/$leadId/notes/$id');

  // ─── Tasks (reminders) & follow-ups on leads / customers / companies ────────

  /// GET /leads/activities (+ /companies/activities when [withCompanies]).
  Future<ActivitiesResult> activities({String? scope, bool withCompanies = true}) async {
    final leadsRes = await _api.get('/leads/activities', query: {'scope': ?scope});
    final items = listFrom(leadsRes, const ['activities']).map(CrmActivity.new).toList();
    Object? companyError;
    if (withCompanies) {
      try {
        items.addAll(
          listFrom(await _api.get('/companies/activities'), const ['activities']).map((j) {
            return CrmActivity({...j, 'companyRecord': true});
          }),
        );
      } catch (e) {
        companyError = e;
      }
    }
    return ActivitiesResult(items, companyError: companyError);
  }

  String _taskPath(String targetType, String parentId, {String? taskId, bool followup = false}) {
    final base = switch (targetType) {
      'company' => '/companies/$parentId/tasks',
      'customer' => followup ? '/customers/$parentId/followups' : '/customers/$parentId/reminders',
      _ => followup ? '/leads/$parentId/followups' : '/leads/$parentId/reminders',
    };
    return taskId == null ? base : '$base/$taskId';
  }

  Future<void> createTask(String targetType, String parentId, Json body) =>
      _api.post(_taskPath(targetType, parentId), body: body);

  Future<void> updateTask(
    String targetType,
    String parentId,
    String taskId,
    Json body, {
    bool followup = false,
  }) => _api.put(
    _taskPath(targetType, parentId, taskId: taskId, followup: followup),
    body: body,
  );

  Future<void> deleteTask(String targetType, String parentId, String taskId) =>
      _api.delete(_taskPath(targetType, parentId, taskId: taskId));

  // ─── Pickers & related records ──────────────────────────────────────────────

  /// GET /users/staff-options — any staff may call it; scoped to the caller's
  /// Other Access list unless super admin.
  Future<List<StaffOption>> staffOptions() async => listFrom(await _api.get('/users/staff-options'), const [
    'staff',
    'users',
  ]).map(StaffOption.new).where((s) => s.id.isNotEmpty && s.isActive).toList();

  Future<List<CrmAgent>> agents() async => listFrom(await _api.get('/agents', query: {'limit': 1000}), const [
    'agents',
  ]).map(CrmAgent.new).where((a) => a.id.isNotEmpty && a.isActive).toList();

  /// GET /agents?limit=1000 with every status (the lead detail looks agent
  /// codes up in the full list).
  Future<List<Json>> allAgents() async =>
      listFrom(await _api.get('/agents', query: {'limit': 1000}), const ['agents', 'data']);

  Future<List<Json>> vendors({String? pincode}) async => listFrom(
    await _api.get(
      '/vendors',
      query: {
        if (pincode != null && RegExp(r'^\d{6}$').hasMatch(pincode)) ...{
          'pincode': pincode,
          'radiusRule': 'service-area',
        },
      },
    ),
    const ['vendors'],
  );

  Future<Json> resolveLocationUrl(String url) async =>
      asJson(await _api.get('/vendors/resolve-location-url', query: {'url': url}));

  Future<List<Json>> customers() async => listFrom(await _api.get('/customers'), const ['customers']);

  Future<Json> customer(String id) async =>
      objectFrom(await _api.get('/customers/$id'), const ['customer', 'data']);

  Future<Json> createCustomer(Json body) async =>
      objectFrom(await _api.post('/customers', body: body), const ['customer', 'data']);

  Future<List<Json>> orders() async => listFrom(await _api.get('/orders'), const ['orders']);

  Future<List<Json>> rfqs() async => listFrom(await _api.get('/rfqs'), const ['rfqs']);

  Future<List<Json>> companies() async =>
      listFrom(await _api.get('/companies', query: {'limit': 100}), const ['companies']);

  /// GET /companies?limit=1000&sortBy=name&sortOrder=asc — the "Company Name"
  /// select of the Add Lead / Add Customer pages.
  Future<List<Json>> companyOptions() async => listFrom(
    await _api.get('/companies', query: {'limit': 1000, 'sortBy': 'name', 'sortOrder': 'asc'}),
    const ['companies'],
  );

  /// GET /products — raw product documents (the Add Lead "Products" select
  /// filters them by `productType`).
  Future<List<Json>> productDocuments() async => listFrom(await _api.get('/products'), const ['data', 'products']);

  // ─── Deleted history ────────────────────────────────────────────────────────

  Future<List<DeletedRecord>> deletedLeads() async => listFrom(
    await _api.get('/deleted-records', query: {'module': 'crm-sales', 'entityType': 'lead'}),
    const ['records'],
  ).map(DeletedRecord.new).toList();

  Future<String> restoreDeleted(String id) async =>
      str(asJson(await _api.post('/deleted-records/$id/restore')), const ['message'], 'Lead restored');

  Future<void> purgeDeleted(String id) => _api.delete('/deleted-records/$id');

  /// DELETE /deleted-records/:id → the server `message` ('' when none).
  Future<String> purgeDeletedMessage(String id) async =>
      str(asJson(await _api.delete('/deleted-records/$id')), const ['message']);

  /// POST /deleted-records/:id/restore → the server `message` ('' when none).
  Future<String> restoreDeletedMessage(String id) async =>
      str(asJson(await _api.post('/deleted-records/$id/restore')), const ['message']);

  // ─── Lead assignment rules ──────────────────────────────────────────────────

  /// GET /leads/assignment-rules/indiamart-districts → `data.rules`, or (older
  /// servers) the `data.districts` rows that have users, read as Indiamart
  /// rules — the web's LeadAssignmentRules fallback.
  Future<List<AssignmentRule>> assignmentRules() async {
    final data = objectFrom(await _api.get('/leads/assignment-rules/indiamart-districts'));
    var rules = asJsonList(data['rules']);
    if (rules.isEmpty) {
      rules = [
        for (final d in asJsonList(data['districts']))
          if ((d['assignedUsers'] is List && (d['assignedUsers'] as List).isNotEmpty) ||
              (d['assignedUser'] != null && d['assignedUser'] != ''))
            {...d, 'source': 'indiamart'},
      ];
    }
    return rules.map(AssignmentRule.new).toList();
  }

  /// GET /users — the staff source of the web's Lead Rules page
  /// (useGetUsersQuery(), filtered on the device by [ruleStaffOptions]).
  Future<List<Json>> ruleUsers() async => listFrom(await _api.get('/users'), const ['users']);

  /// GET /agents?limit=1000 — every agent (any status), as the rules page
  /// and the rule modal list them.
  Future<List<CrmAgent>> ruleAgents() async => listFrom(await _api.get('/agents', query: {'limit': 1000}), const [
    'agents',
  ]).map(CrmAgent.new).where((a) => a.id.isNotEmpty).toList();

  /// PUT /leads/assignment-rules/indiamart-districts (create / edit / clear).
  Future<Json> saveAssignmentRule(Json body) async =>
      asJson(await _api.put('/leads/assignment-rules/indiamart-districts', body: body));

  Future<RuleImpact> ruleImpact(String id) async =>
      RuleImpact(objectFrom(await _api.get('/leads/assignment-rules/$id/impact')));

  Future<Json> deleteAssignmentRule(String id, {List<String> reassignToUserIds = const []}) async => asJson(
    await _api.delete(
      '/leads/assignment-rules/$id',
      body: reassignToUserIds.isEmpty ? null : {'reassignToUserIds': reassignToUserIds},
    ),
  );

  Future<AllocationStats> allocationStats({
    String? date,
    List<String> sources = const [],
    List<String> userIds = const [],
  }) async => AllocationStats(
    objectFrom(
      await _api.get(
        '/leads/assignment-rules/allocation-stats',
        query: {
          'date': ?date,
          if (sources.isNotEmpty) 'sources': sources.join(','),
          if (userIds.isNotEmpty) 'userIds': userIds.join(','),
        },
      ),
    ),
  );
}

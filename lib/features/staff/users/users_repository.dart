import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import 'users_models.dart';

/// User, role and activity-log calls (Frontend/src/store/api/userApi.js and
/// roleApi.js). Mirrors the backend routes in user.route.js, role.route.js and
/// activityLog.route.js.
class UsersRepository {
  UsersRepository(this.api);

  final ApiClient api;

  /// The repository provided above [context] (tests inject a fake), or one
  /// built on the app's [ApiClient].
  static UsersRepository of(BuildContext context) {
    try {
      return Provider.of<UsersRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return UsersRepository(context.read<ApiClient>());
    }
  }

  // ─── Users ────────────────────────────────────────────────────────────────

  /// GET /users — `scope=managed`: SuperAdmin gets every user; others get
  /// themselves, users they created and their Other Access users.
  Future<List<StaffUser>> users({bool managed = true}) async {
    final res = await api.get('/users', query: {if (managed) 'scope': 'managed'});
    return listFrom(res, const ['users']).map(StaffUser.new).where((u) => !u.isCustomer).toList();
  }

  Future<StaffUser> user(String id) async =>
      StaffUser(objectFrom(await api.get('/users/$id'), const ['user']));

  /// `{employeeId, vendorCode, agentId}` previews for the Create User form.
  Future<Json> nextIds() async => asJson(await api.get('/users/next-employee-id'));

  Future<void> createUser(Json body) => api.post('/users', body: body);

  Future<void> updateUser(String id, Json body) => api.put('/users/$id', body: body);

  Future<String> setUserStatus(String id, bool isActive) async =>
      _message(await api.patch('/users/$id/status', body: {'isActive': isActive}));

  /// Clears the user's own "Assign To" (required before suspending them).
  Future<String> removeAssignee(String id) async => _message(await api.patch('/users/$id/remove-assignee'));

  /// Super Admin only: staff whose records this user may also view.
  Future<String> updateOtherAccess(String id, List<String> userIds) async =>
      _message(await api.patch('/users/$id/other-access', body: {'otherAccessUsers': userIds}));

  Future<String> deleteUser(String id) async => _message(await api.delete('/users/$id'));

  // ─── Roles ────────────────────────────────────────────────────────────────

  Future<List<RoleRecord>> roles() async {
    final res = await api.get('/roles');
    return listFrom(res, const [
      'roles',
    ]).map(RoleRecord.new).where((r) => r.name.toLowerCase().trim() != 'customer').toList();
  }

  /// Roles a user can be given. Falls back to the unrestricted active-role list
  /// when the caller cannot open the Roles tab.
  Future<List<RoleRecord>> assignableRoles() async {
    try {
      return await roles();
    } on ApiException catch (e) {
      if (!e.isForbidden) rethrow;
      final res = await api.get('/roles/available/list');
      return listFrom(res, const [
        'roles',
      ]).map(RoleRecord.new).where((r) => r.name.toLowerCase().trim() != 'customer').toList();
    }
  }

  Future<RoleRecord> role(String id) async =>
      RoleRecord(objectFrom(await api.get('/roles/$id'), const ['role']));

  Future<void> createRole(Json body) => api.post('/roles', body: body);

  Future<void> updateRole(String id, Json body) => api.put('/roles/$id', body: body);

  Future<String> setRoleStatus(String id, bool isActive) async =>
      _message(await api.patch('/roles/$id/status', body: {'isActive': isActive}));

  Future<String> deleteRole(String id) async => _message(await api.delete('/roles/$id'));

  // ─── Activity logs ───────────────────────────────────────────────────────

  /// GET /activity-logs (or /activity-logs/user/:id). Multi-select filters are
  /// sent comma-separated, as the web does.
  Future<ActivityPage> activityLogs({
    String? userId,
    int page = 1,
    int limit = 20,
    String? search,
    List<String> actions = const [],
    List<String> modules = const [],
    List<String> statuses = const [],
    DateTime? from,
    DateTime? to,
  }) async {
    final res = await api.get(
      userId == null || userId.isEmpty ? '/activity-logs' : '/activity-logs/user/$userId',
      query: {
        'page': page,
        'limit': limit,
        'search': search,
        if (actions.isNotEmpty) 'action': actions.join(','),
        if (modules.isNotEmpty) 'module': modules.join(','),
        if (statuses.isNotEmpty) 'status': statuses.join(','),
        if (from != null) 'startDate': DateTime(from.year, from.month, from.day).toUtc().toIso8601String(),
        if (to != null)
          'endDate': DateTime(to.year, to.month, to.day, 23, 59, 59, 999).toUtc().toIso8601String(),
      },
    );
    return ActivityPage.fromJson(res);
  }

  // ─── Lookups for the user form ───────────────────────────────────────────

  Future<List<Json>> vendors() async =>
      listFrom(await api.get('/vendors', query: {'limit': 1000}), const ['vendors']);

  Future<List<Json>> agents() async =>
      listFrom(await api.get('/agents', query: {'limit': 1000}), const ['agents']);

  static String _message(dynamic res) => str(asJson(res), const ['message']);
}

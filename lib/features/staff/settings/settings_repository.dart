import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../state/idle_logout_controller.dart';

/// Settings → module / submodule keys (erpModules.js, routes guarded by
/// ModuleProtectedRoute moduleKey="Settings").
class SettingsKeys {
  SettingsKeys._();
  static const module = 'Settings';
  static const integrations = 'settings-integrations';
  static const configurations = 'settings-configurations';
  static const invoice = 'settings-invoice';
}

/// IndiaMART / WhatsApp integration settings (GET /settings/integrations/:platform).
///
/// The backend also returns webhook secrets and a push-token URL, which the
/// web panel does not display either.
class IntegrationSettings {
  IntegrationSettings(this.platform, this.raw);

  final String platform;
  final Json raw;

  bool get isIndiamart => platform == 'indiamart';
  bool get enabled => raw['enabled'] == true;
  bool get hasKey => isIndiamart ? raw['hasCrmKey'] == true : raw['hasApiToken'] == true;

  /// Last 4 characters of the stored key / token only.
  String get keyLast4 {
    if (!isIndiamart) return str(raw, const ['apiTokenLast4']);
    final masked = str(raw, const ['crmKeyMasked']).replaceAll('•', '');
    return masked.length > 4 ? masked.substring(masked.length - 4) : masked;
  }

  /// The masked key the server sends (`crmKeyMasked` / `apiTokenMasked`),
  /// shown as-is like on the web.
  String get maskedKey {
    final server = str(raw, isIndiamart ? const ['crmKeyMasked'] : const ['apiTokenMasked']);
    if (server.isNotEmpty || !hasKey) return server;
    return '••••••••${keyLast4.isEmpty ? '' : keyLast4}';
  }

  String get backendUrl => str(raw, const ['backendUrl']);
  int get syncIntervalMinutes => numOr(raw, const ['syncIntervalMinutes'], isIndiamart ? 15 : 10).toInt();
  int get initialImportDays => numOr(raw, const ['initialImportDays'], 1).toInt();
  int get followUpHours => numOr(raw, const ['followUpHours'], 2).toInt();
  List<String> get queryTypes {
    final v = raw['queryTypes'];
    return v is List ? v.map((e) => '$e').toList() : const [];
  }

  DateTime? get lastSyncAt => dateOrNull(raw, const ['lastSyncAt']);
  DateTime? get nextSyncAt => dateOrNull(raw, const ['nextSyncAt']);
  DateTime? get updatedAt => dateOrNull(raw, const ['updatedAt']);
  String get lastSyncStatus => str(raw, const ['lastSyncStatus']);
  String get lastSyncMessage => str(raw, const ['lastSyncMessage']);
  int get lastSyncCreated => numOr(raw, const ['lastSyncCreated']).toInt();
  String get updatedByName => str(raw, const ['updatedByName']);
  int get totalMessagesReceived => numOr(raw, const ['totalMessagesReceived']).toInt();

  /// Leads created from this source so far.
  int get totalLeads =>
      numOr(raw, isIndiamart ? const ['totalImported'] : const ['totalLeadsCreated']).toInt();

  /// "Active" badge on the Integrations catalogue (Integrations.jsx).
  bool get catalogConnected => enabled && (hasKey || (!isIndiamart && totalMessagesReceived > 0));

  /// "Connected — leads sync automatically" on the panel.
  bool get healthy => enabled && hasKey && !const ['invalid_key', 'error'].contains(lastSyncStatus);

  /// The panel's status headline.
  String get statusTitle => healthy
      ? 'Connected — leads sync automatically'
      : hasKey
      ? 'Sync is off'
      : 'Not connected';
}

/// One sync run (IndiamartSyncLog / WhatsappSyncLog).
class SyncLog {
  SyncLog(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  DateTime? get createdAt => dateOrNull(raw, const ['createdAt']);
  String get origin => str(raw, const ['origin']);
  String get status => str(raw, const ['status']);
  String get message => str(raw, const ['message']);
  int get fetched => numOr(raw, const ['fetched']).toInt();
  int get created => numOr(raw, const ['created']).toInt();
  int get merged => numOr(raw, const ['merged']).toInt();
  int get skipped => numOr(raw, const ['skipped']).toInt();
  DateTime? get windowStart => dateOrNull(raw, const ['windowStart']);
  DateTime? get windowEnd => dateOrNull(raw, const ['windowEnd']);
  List<String> get errorList =>
      raw['errorList'] is List ? (raw['errorList'] as List).map((e) => '$e').toList() : const [];
  List<String> get createdLeadIds =>
      raw['createdLeadIds'] is List ? (raw['createdLeadIds'] as List).map((e) => '$e').toList() : const [];
}

class SyncLogPage {
  SyncLogPage(this.logs, this.page, this.totalPages, this.total, this.summary);

  factory SyncLogPage.fromJson(dynamic response) {
    final json = asJson(response);
    final p = asJson(json['pagination']);
    return SyncLogPage(
      listFrom(json, const ['logs']).map(SyncLog.new).toList(),
      numOr(p, const ['page'], 1).toInt(),
      numOr(p, const ['totalPages'], 1).toInt(),
      numOr(p, const ['total']).toInt(),
      asJson(json['summary']),
    );
  }

  final List<SyncLog> logs;
  final int page;
  final int totalPages;
  final int total;
  final Json summary;
}

/// System Settings calls (Frontend/src/store/api/settingsApi.js).
class SettingsRepository {
  SettingsRepository(this.api);

  final ApiClient api;

  static SettingsRepository of(BuildContext context) {
    try {
      return Provider.of<SettingsRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return SettingsRepository(context.read<ApiClient>());
    }
  }

  static String _message(dynamic res, String fallback) => str(asJson(res), const ['message'], fallback);

  // ─── Invoice ─────────────────────────────────────────────────────────────

  Future<Json> invoice() async => objectFrom(await api.get('/settings/invoice'), const ['settings', 'data']);

  /// The web shows its own success text, not the server's message.
  Future<String> saveInvoice(Json body) async {
    await api.put('/settings/invoice', body: body);
    return 'Invoice settings saved successfully!';
  }

  // ─── CRM (SuperAdmin only) ───────────────────────────────────────────────

  Future<Json> crm() async => objectFrom(await api.get('/settings/crm'), const ['settings', 'data']);

  Future<IdleLogoutConfig> idleLogoutConfig() async =>
      IdleLogoutConfig.fromJson(objectFrom(await api.get('/settings/crm/idle-logout'), const ['data', 'settings']));

  Future<Json> saveCrm(Json body) async =>
      objectFrom(await api.put('/settings/crm', body: body), const ['data', 'settings']);

  // ─── Integrations ────────────────────────────────────────────────────────

  static String _base(String platform) => '/settings/integrations/$platform';

  static String _name(String platform) => platform == 'indiamart' ? 'IndiaMART' : 'WhatsApp';

  Future<IntegrationSettings> integration(String platform) async =>
      IntegrationSettings(platform, objectFrom(await api.get(_base(platform)), const ['data']));

  Future<String> saveIntegration(String platform, Json body) async =>
      _message(await api.put(_base(platform), body: body), '${_name(platform)} settings saved');

  /// IndiaMART: POST /test {crmKey?}; WhatsApp: POST /test-connection {apiToken?}.
  Future<String> testIntegration(String platform, {String? key}) async {
    final indiamart = platform == 'indiamart';
    final res = await api.post(
      '${_base(platform)}/${indiamart ? 'test' : 'test-connection'}',
      body: {if (key != null && key.isNotEmpty) (indiamart ? 'crmKey' : 'apiToken'): key},
    );
    return _message(res, indiamart ? 'Connected to IndiaMART' : 'Connected to WhatsApp Gateway');
  }

  Future<String> syncIntegration(String platform) async =>
      _message(await api.post('${_base(platform)}/sync'), '${_name(platform)} sync finished');

  Future<SyncLogPage> logs(
    String platform, {
    int page = 1,
    int limit = 10,
    String? status,
    String? origin,
  }) async {
    final res = await api.get(
      '${_base(platform)}/logs',
      query: {
        'page': page,
        'limit': limit,
        if (status != null && status != 'all') 'status': status,
        if (origin != null && origin != 'all') 'origin': origin,
      },
    );
    return SyncLogPage.fromJson(res);
  }

  Future<List<Json>> logRepeats(String platform, String logId) async =>
      listFrom(await api.get('${_base(platform)}/logs/$logId/repeats'), const ['repeats']);

  Future<List<Json>> logSkipped(String platform, String logId) async =>
      listFrom(await api.get('${_base(platform)}/logs/$logId/skipped'), const ['skipped']);
}

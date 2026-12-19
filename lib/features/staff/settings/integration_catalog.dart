import 'package:flutter/material.dart';

import '../../../core/utils/json.dart';
import 'settings_repository.dart';

/// One platform of the web's integrations catalogue (`r1e` in the live
/// bundle). IndiaMART and WhatsApp are backed by the server; the others keep
/// their settings only while the Integrations page is open, as on the web.
class IntegrationEntry {
  const IntegrationEntry({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.badge,
    required this.color,
    required this.features,
    this.config = const {},
    this.live = false,
  });

  final String id;
  final String name;
  final String category;
  final String description;
  final String badge;
  final Color color;
  final List<String> features;

  /// The web's default `config` for the platform.
  final Json config;

  /// Settings are read from and saved to the server.
  final bool live;
}

/// WhatsApp's description and badge once its server settings have loaded.
const whatsappLoadedDescription =
    'Inbound lead capture via Webhook. Incoming buyer WhatsApp messages automatically generate CRM leads.';
const whatsappLoadedBadge = 'Inbound Lead Webhook';

/// The catalogue, in the web's order.
const integrationCatalog = <IntegrationEntry>[
  IntegrationEntry(
    id: 'sendpulse',
    name: 'SendPulse',
    category: 'Email & Marketing Automation',
    description:
        'Configure SendPulse REST API to send automated transactional emails, quote notifications, and customer '
        'alerts.',
    badge: 'Email Service',
    color: Color(0xFF00A3FF),
    features: ['REST API Authentication', 'Sender Profile', 'Test Dispatcher'],
    config: {
      'apiUserId': '',
      'apiSecret': '',
      'senderName': 'RPC Builder Supply',
      'senderEmail': 'sales@rpcbuilders.com',
    },
  ),
  IntegrationEntry(
    id: 'indiamart',
    name: 'IndiaMART',
    category: 'Lead Generation & CRM Sync',
    description:
        'Connect IndiaMART Lead Manager API (v2) to automatically sync buyer inquiries, RFQs, and product calls into '
        'CRM Leads.',
    badge: 'B2B Marketplace',
    color: Color(0xFF0D9488),
    features: ['Lead Manager API v2', 'Auto-Sync Scheduler', 'CRM Lead Routing'],
    live: true,
  ),
  IntegrationEntry(
    id: 'facebook',
    name: 'Facebook',
    category: 'Lead Generation & Social Ads',
    description:
        'Connect Facebook & Instagram Lead Ads via Meta OAuth 2.0 to automatically capture Instant Form leads and '
        'stream them into CRM Leads.',
    badge: 'Meta OAuth',
    color: Color(0xFF1877F2),
    features: ['Meta OAuth 2.0', 'Instant Forms Sync', 'Auto-Assign Leads'],
    config: {
      'connectedAccountName': '',
      'connectedPageId': 'page_rpc_builder_supply_main',
      'leadFormId': 'ALL_FORMS',
      'defaultSourceTag': 'Facebook & Instagram Ads',
      'autoAssignLeads': true,
    },
  ),
  IntegrationEntry(
    id: 'instagram',
    name: 'Instagram',
    category: 'Lead Generation & Social Ads',
    description:
        'Connect Instagram Business via Meta OAuth 2.0 to automatically capture Instagram Story Ads, Lead Ads, and '
        'profile inquiries into CRM Leads.',
    badge: 'Instagram OAuth',
    color: Color(0xFFDC2743),
    features: ['Instagram Graph OAuth', 'Story & Feed Lead Ads', 'Auto-Assign Leads'],
    config: {
      'connectedInstagramHandle': '',
      'connectedPageId': 'page_rpc_builder_supply_main',
      'leadFormId': 'ALL_IG_FORMS',
      'defaultSourceTag': 'Instagram Lead Ads',
      'autoAssignLeads': true,
    },
  ),
  IntegrationEntry(
    id: 'tally',
    name: 'Tally Prime',
    category: 'Account Management & ERP Sync',
    description:
        'Connect Tally Prime XML Server Gateway to synchronize Sales Invoices, Purchase Bills, and Accounting '
        'Ledgers.',
    badge: 'Accounting & GST',
    color: Color(0xFF0F2E5A),
    features: ['XML Server Gateway', 'Sales & Purchase Vouchers', 'Auto Ledger Sync'],
    config: {
      'serverUrl': 'http://127.0.0.1:9000',
      'companyName': 'RPC BUILDER SUPPLY PRIVATE LIMITED',
      'autoSyncVouchers': true,
    },
  ),
  IntegrationEntry(
    id: 'whatsapp',
    name: 'WhatsApp',
    category: 'Lead Generation & CRM',
    description:
        'Import WhatsApp buyer enquiries automatically into CRM Lead Management. Includes scheduled sync polling and '
        'real-time Webhook listener.',
    badge: 'WhatsApp Business API',
    color: Color(0xFF25D366),
    features: ['Inbound Lead Ingestion', 'Auto Deduplication', 'Scheduled & Instant Sync'],
    config: {'backendUrl': 'https://backend.askeva.io/v1/message/send-message', 'apiToken': '', 'isActive': true},
    live: true,
  ),
];

IntegrationEntry? integrationById(String id) {
  for (final e in integrationCatalog) {
    if (e.id == id) return e;
  }
  return null;
}

/// The catalogue's status filter (web select: All Statuses / Active / Not Configured).
const catalogFilters = {'ALL': 'All Statuses', 'connected': 'Active', 'disconnected': 'Not Configured'};

/// The web's catalogue filter: [query] matches name, description or category;
/// [filter] is a key of [catalogFilters].
List<IntegrationEntry> filterCatalog(
  List<IntegrationEntry> entries, {
  required String query,
  required String filter,
  required bool Function(IntegrationEntry) connected,
  String Function(IntegrationEntry)? descriptionOf,
}) {
  final q = query.toLowerCase();
  return entries.where((e) {
    final desc = (descriptionOf?.call(e) ?? e.description).toLowerCase();
    final text = q.isEmpty || e.name.toLowerCase().contains(q) || desc.contains(q) || e.category.toLowerCase().contains(q);
    final status = filter == 'ALL' ||
        (filter == 'connected' && connected(e)) ||
        (filter == 'disconnected' && !connected(e));
    return text && status;
  }).toList();
}

/// "1 Active Integration" / "3 Active Integrations".
String activeIntegrationsLabel(int n) => '$n Active Integration${n == 1 ? '' : 's'}';

/// The catalogue's state while the Integrations page is open — the web keeps
/// it in the page component: the live platforms' status from the server, and
/// each other platform's status and settings typed in this session.
class IntegrationCatalogState extends ChangeNotifier {
  IntegrationCatalogState._();

  static final instance = IntegrationCatalogState._();

  final Map<String, IntegrationSettings> _live = {};
  final Map<String, bool> _connected = {};
  final Map<String, Json> _config = {};

  /// Back to the defaults (the web page was closed).
  void reset() {
    _live.clear();
    _connected.clear();
    _config.clear();
    notifyListeners();
  }

  IntegrationSettings? live(String id) => _live[id];

  void setLive(String id, IntegrationSettings settings) {
    _live[id] = settings;
    notifyListeners();
  }

  /// "CONNECTED" on the card / "● Connected" on the detail page.
  bool isConnected(IntegrationEntry e) =>
      e.live ? (_live[e.id]?.catalogConnected ?? false) : (_connected[e.id] ?? false);

  String descriptionOf(IntegrationEntry e) =>
      e.id == 'whatsapp' && _live.containsKey('whatsapp') ? whatsappLoadedDescription : e.description;

  String badgeOf(IntegrationEntry e) => e.id == 'whatsapp' && _live.containsKey('whatsapp') ? whatsappLoadedBadge : e.badge;

  int get activeCount => integrationCatalog.where(isConnected).length;

  Json configOf(IntegrationEntry e) => {...e.config, ...?_config[e.id]};

  void setConnected(String id, bool on) {
    _connected[id] = on;
    notifyListeners();
  }

  void setConfig(String id, Json config, {bool? connected}) {
    _config[id] = {...config};
    if (connected != null) _connected[id] = connected;
    notifyListeners();
  }

  /// The web's "Save Configuration": the platform counts as connected once its
  /// required fields are filled (Facebook / Instagram only through their
  /// connect button).
  bool saveConfig(IntegrationEntry e, Json config) {
    final filled = switch (e.id) {
      'sendpulse' => _has(config, 'apiUserId') && _has(config, 'apiSecret'),
      'facebook' || 'instagram' => isConnected(e),
      'tally' => _has(config, 'serverUrl') && _has(config, 'companyName'),
      _ => false,
    };
    setConfig(e.id, config, connected: filled || isConnected(e));
    return filled;
  }

  static bool _has(Json config, String key) => '${config[key] ?? ''}'.isNotEmpty;
}

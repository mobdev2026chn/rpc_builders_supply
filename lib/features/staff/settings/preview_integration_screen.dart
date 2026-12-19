import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'integration_catalog.dart';
import 'settings_widgets.dart';

/// Facebook's "Connect with Facebook" result on the web.
const facebookConnectedAccount = 'RPC Builder Supply (Business ID: 109845612345091)';

/// Instagram's "Connect with Instagram" result on the web.
const instagramConnectedHandle = '@rpcbuilders.supply (RPC Builder Official)';

const _facebookPages = {
  'page_rpc_builder_supply_main': 'RPC Builder Supply - Main Business Page',
  'page_rpc_construction_materials': 'RPC Construction Materials Page',
};

const _facebookForms = {
  'ALL_FORMS': 'All Active Lead Forms (Recommended)',
  'fb_lead_form_summer_2026': 'Summer 2026 Construction Materials Form',
  'fb_lead_form_cement_sand': 'Bulk Wholesale Cement & Sand Inquiry Form',
};

const _instagramAccounts = ['@rpcbuilders.supply (Official Business Profile)', '@rpc_interiors_constructions'];

const _instagramForms = {
  'ALL_IG_FORMS': 'All Active Instagram Lead Forms (Recommended)',
  'ig_story_lead_form_2026': 'Instagram Story & Reels Lead Campaign 2026',
  'ig_dm_lead_stream': 'Direct Message Inquiry Ingest',
};

/// SendPulse, Facebook, Instagram and Tally Prime. The web keeps these in the
/// page's memory only (no server calls), and so does the app:
/// [IntegrationCatalogState] holds them until the Integrations tab closes.
class PreviewIntegrationScreen extends StatefulWidget {
  const PreviewIntegrationScreen({super.key, required this.entry});

  final IntegrationEntry entry;

  @override
  State<PreviewIntegrationScreen> createState() => _PreviewIntegrationScreenState();
}

class _PreviewIntegrationScreenState extends State<PreviewIntegrationScreen> {
  final _catalog = IntegrationCatalogState.instance;
  late Json _config = _catalog.configOf(widget.entry);
  final _text = <String, TextEditingController>{};

  IntegrationEntry get _entry => widget.entry;

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_changed);
  }

  @override
  void dispose() {
    _catalog.removeListener(_changed);
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  TextEditingController _controller(String key) =>
      _text.putIfAbsent(key, () => TextEditingController(text: '${_config[key] ?? ''}'));

  /// The form as typed.
  Json get _current => {..._config, for (final e in _text.entries) e.key: e.value.text};

  void _set(String key, dynamic value) => setState(() => _config = {..._current, key: value});

  void _save() {
    _catalog.saveConfig(_entry, _current);
    showSnack(context, '${_entry.name} configuration saved successfully!');
  }

  void _toggle(bool on) {
    _catalog.setConnected(_entry.id, on);
    showSnack(context, '${on ? 'Enabled' : 'Disabled'} ${_entry.name}.');
  }

  /// Meta OAuth (Facebook / Instagram) — connects or disconnects the account.
  void _oauth(bool connect) {
    final facebook = _entry.id == 'facebook';
    final config = {
      ..._current,
      if (facebook) 'connectedAccountName': connect ? facebookConnectedAccount : '',
      if (!facebook) 'connectedInstagramHandle': connect ? instagramConnectedHandle : '',
      if (connect) 'connectedPageId': 'page_rpc_builder_supply_main',
    };
    setState(() => _config = config);
    _catalog.setConfig(_entry.id, config, connected: connect);
    showSnack(
      context,
      switch ((facebook, connect)) {
        (true, true) => 'Meta OAuth authorization successful! Connected to RPC Builder Supply Facebook Page.',
        (true, false) => 'Disconnected Facebook Meta Account.',
        (false, true) => 'Instagram Meta OAuth authorization successful! Connected to @rpcbuilders.supply.',
        (false, false) => 'Disconnected Instagram Account.',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = _catalog.isConnected(_entry);
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(_entry.name)), flexibleSpace: const AppBarSkyline()),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
        children: [
          IntegrationHeader(entry: _entry, connected: connected, description: _catalog.descriptionOf(_entry)),
          const SizedBox(height: 12),
          PanelCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Integration Status',
                        style: AppFonts.panel(size: 11.5, color: context.panel.textMuted),
                      ),
                      Text(
                        connected ? 'Enabled' : 'Disabled',
                        style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: context.panel.textPrimary),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(value: connected, onChanged: _toggle),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: const Text('Save Configuration'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...switch (_entry.id) {
            'sendpulse' => _sendPulse(),
            'facebook' => _meta(facebook: true, connected: connected),
            'instagram' => _meta(facebook: false, connected: connected),
            'tally' => _tally(),
            _ => const <Widget>[],
          },
        ],
      ),
    );
  }

  // ─── SendPulse ─────────────────────────────────────────────────────────────

  List<Widget> _sendPulse() => [
    PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SettingsBanner(
            'Log in to your SendPulse Dashboard → Account Settings → API tab to generate and copy your API User ID '
            'and API Secret.',
            title: 'Where to find SendPulse API Keys?',
          ),
          const SizedBox(height: 14),
          const SettingsSubheading('API Authentication Credentials', icon: Icons.key_rounded),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _controller('apiUserId'),
            label: 'API User ID (Client ID) *',
            hint: 'e.g. 7a94bf89d1234567890abcdef',
            icon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _controller('apiSecret'),
            label: 'API Secret (Client Secret) *',
            hint: 'Enter SendPulse API Secret',
            icon: Icons.lock_outline_rounded,
            obscureText: true,
          ),
          const SizedBox(height: 16),
          const SettingsSubheading('Sender Profile & Email Addresses', icon: Icons.mail_outline_rounded),
          const SizedBox(height: 12),
          PanelTextField(controller: _controller('senderName'), label: 'From / Sender Name *', hint: 'e.g. RPC Builder Supply'),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _controller('senderEmail'),
            label: 'From / Sender Email Address *',
            hint: 'e.g. sales@rpcbuilders.com',
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 4),
          _note('Must be a verified sender email in your SendPulse account'),
          const SizedBox(height: 14),
          _saveButton('Save SendPulse Configuration'),
        ],
      ),
    ),
    _testCard(
      title: 'Test Email Dispatcher',
      icon: Icons.send_rounded,
      color: const Color(0xFF00A3FF),
      text:
          'Send a real-time test email to verify that your SendPulse API keys, sender email, and SMTP credentials are '
          'authenticated and operational.',
      button: 'Send Test Email',
      onPressed: _testEmail,
    ),
  ];

  Future<void> _testEmail() async {
    final sent = await showPanelSheet<String>(context, title: 'Send Test Email via SendPulse', builder: (_) => const _TestEmailSheet());
    if (sent == null || !mounted) return;
    _catalog.setConnected('sendpulse', true);
    showSnack(context, 'Test email successfully dispatched to $sent!');
  }

  // ─── Facebook / Instagram ──────────────────────────────────────────────────

  List<Widget> _meta({required bool facebook, required bool connected}) {
    final c = context.panel;
    final brand = facebook ? const Color(0xFF1877F2) : const Color(0xFFDC2743);
    final account = facebook
        ? str(_config, const ['connectedAccountName'], 'RPC Builder Official (Meta Business)')
        : str(_config, const ['connectedInstagramHandle'], '@rpcbuilders.supply');
    final permissions = facebook
        ? const ['leads_retrieval', 'pages_show_list', 'pages_read_engagement', 'pages_manage_ads']
        : const ['instagram_basic', 'instagram_manage_messages', 'leads_retrieval', 'pages_show_list', 'pages_read_engagement'];
    final accountKey = facebook ? 'connectedPageId' : 'connectedInstagramHandle';
    final accountValue = str(
      _config,
      [accountKey],
      facebook ? 'page_rpc_builder_supply_main' : _instagramAccounts.first,
    );
    final accounts = facebook ? _facebookPages : {for (final a in _instagramAccounts) a: a};
    final forms = facebook ? _facebookForms : _instagramForms;
    final formValue = str(_config, const ['leadFormId'], forms.keys.first);
    final name = facebook ? 'Facebook' : 'Instagram';
    return [
      PanelCard(
        margin: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (connected)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.success.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.success.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        BrandLogo(_entry.id, size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            account,
                            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Pill(facebook ? '● OAuth Connected' : '● Instagram OAuth Connected', color: c.success, dense: true),
                    const SizedBox(height: 4),
                    _note(
                      facebook
                          ? 'Meta Token Active • Real-time Webhook Subscription Enabled'
                          : 'Linked to RPC Builder Facebook Page • Real-time Instagram Lead Ingestion Active',
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: c.danger),
                      onPressed: () => _oauth(false),
                      icon: const Icon(Icons.link_off_rounded, size: 18),
                      label: const Text('Disconnect Account'),
                    ),
                  ],
                ),
              )
            else
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: brand.withValues(alpha: c.isDark ? 0.16 : 0.07),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      facebook ? 'Connect Facebook & Instagram Lead Ads' : 'Connect Instagram Professional Account',
                      style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 4),
                    _note(
                      facebook
                          ? 'Authenticate with Meta to stream Instant Form responses directly into your CRM pipeline in '
                                'real time.'
                          : 'Authorize Meta OAuth to stream Instagram Story Ads, Lead Ads, and profile inquiries directly '
                                'into CRM Leads.',
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: brand, minimumSize: const Size.fromHeight(44)),
                      onPressed: () => _oauth(true),
                      icon: BrandGlyph(_entry.id),
                      label: Text(facebook ? 'Connect with Facebook' : 'Connect with Instagram'),
                    ),
                    const SizedBox(height: 10),
                    _note(facebook ? 'Required Meta Business Permissions:' : 'Required Instagram & Meta Permissions:'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final p in permissions) Pill(p, color: brand, dense: true)],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            SettingsSubheading(
              facebook ? 'Page & Instant Form Ingestion Settings' : 'Instagram Lead Stream & Form Mapping',
              icon: Icons.tune_rounded,
              color: brand,
            ),
            const SizedBox(height: 12),
            PanelDropdown<String>(
              key: ValueKey('$accountKey-$accountValue-$connected'),
              label: facebook ? 'Connected Facebook Page *' : 'Connected Instagram Account *',
              value: accountValue,
              items: [...accounts.keys, if (!accounts.containsKey(accountValue)) accountValue],
              itemLabel: (v) => accounts[v] ?? v,
              onChanged: connected ? (v) => _set(accountKey, v) : null,
            ),
            const SizedBox(height: 4),
            _note(
              facebook
                  ? 'Select which Facebook Business page to stream leads from'
                  : 'Select which verified Instagram Business account to sync leads from',
            ),
            const SizedBox(height: 12),
            PanelDropdown<String>(
              key: ValueKey('form-$formValue-$connected'),
              label: facebook ? 'Target Lead Gen Forms' : 'Instagram Lead Ads & Story Form Target',
              value: formValue,
              items: [...forms.keys, if (!forms.containsKey(formValue)) formValue],
              itemLabel: (v) => forms[v] ?? v,
              onChanged: connected ? (v) => _set('leadFormId', v) : null,
            ),
            const SizedBox(height: 4),
            _note(
              facebook
                  ? 'Choose which Meta instant forms should create leads in CRM'
                  : 'Target lead gen form campaigns on Instagram',
            ),
            const SizedBox(height: 12),
            PanelTextField(
              controller: _controller('defaultSourceTag'),
              label: 'Default CRM Lead Source Tag',
              hint: facebook ? 'Facebook & Instagram Ads' : 'Instagram Lead Ads',
              icon: Icons.sell_outlined,
            ),
            PanelSwitchTile(
              label: 'Auto-assign incoming $name leads via round-robin',
              value: _config['autoAssignLeads'] != false,
              onChanged: (v) => _set('autoAssignLeads', v),
            ),
            const SizedBox(height: 8),
            _saveButton('Save $name Configuration', color: brand),
          ],
        ),
      ),
      _testCard(
        title: facebook ? 'Test Meta Instant Form Ingestion' : 'Test Instagram Lead Ingestion',
        icon: Icons.science_outlined,
        color: brand,
        text: facebook
            ? 'Simulate a real-time lead submission from a Facebook Instant Form to test automatic ingestion, field '
                  'parsing, and sales team routing.'
            : 'Simulate a real-time lead submission from an Instagram Story or Lead Ad to test automatic ingestion, '
                  'field parsing, and sales team routing.',
        button: facebook ? 'Simulate Inbound Meta Lead' : 'Simulate Inbound Instagram Lead',
        onPressed: () => _simulate(facebook),
      ),
      _howItWorks(
        facebook ? 'How Facebook Lead Ads Sync Works:' : 'How Instagram Lead Sync Works:',
        facebook
            ? const [
                '1. When a prospect submits an Instant Form on Facebook or Instagram, Meta sends a leadgen webhook '
                    'event.',
                '2. RPC Builder CRM retrieves the full customer response and creates a new CRM Lead with contact '
                    'details and project requirements.',
              ]
            : const [
                '1. When a prospect interacts with your Instagram Lead Ad or Story Form, Meta triggers an instant '
                    'webhook.',
                '2. RPC Builder CRM extracts the contact phone, name, and material requirement, creating a verified '
                    'lead in CRM Leads.',
              ],
      ),
    ];
  }

  Future<void> _simulate(bool facebook) async {
    final rows = facebook
        ? const [
            ('Lead Name:', 'Kavitha Sundaram'),
            ('Mobile:', '+91 97880 01122'),
            ('City:', 'Salem, Tamil Nadu'),
            ('Ad Campaign:', 'Summer Bulk Cement & Bricks Offer 2026'),
          ]
        : const [
            ('User Handle:', '@tamil_contractors_cbe'),
            ('Buyer Name:', 'Vignesh K'),
            ('Mobile:', '+91 98421 99001'),
            ('City:', 'Coimbatore, Tamil Nadu'),
            ('Requirement:', '10 MT TMT Steel Bars & 200 bags OPC Cement'),
          ];
    final ok = await showPanelSheet<bool>(
      context,
      title: facebook ? 'Simulate Inbound Facebook Lead Ad' : 'Simulate Inbound Instagram Lead',
      builder: (ctx) => _ConfirmSheet(
        intro: facebook
            ? 'Trigger a test Meta instant form submission to verify real-time lead creation in CRM Leads.'
            : 'Trigger a test Instagram Story / Ad lead submission to verify automated CRM lead creation.',
        heading: facebook ? 'Sample Instant Form Data:' : 'Sample Instagram Lead Submission:',
        rows: rows,
        action: 'Trigger Ingest Test',
      ),
    );
    if (ok != true || !mounted) return;
    showSnack(
      context,
      facebook
          ? 'Sample Meta Instant Form lead ingested and routed to CRM Leads!'
          : 'Sample Instagram Story/Lead Ad inquiry ingested and routed to CRM Leads!',
    );
  }

  // ─── Tally Prime ───────────────────────────────────────────────────────────

  List<Widget> _tally() => [
    PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SettingsBanner(
            'Ensure Tally Prime is running on your local machine or cloud server with ODBC/XML Server enabled on Port '
            '9000 (F1: Help → Settings → Connectivity).',
            title: 'Connecting Tally Prime XML Gateway',
          ),
          const SizedBox(height: 14),
          const SettingsSubheading('Tally Prime Connection Settings', icon: Icons.dns_outlined),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _controller('serverUrl'),
            label: 'Tally Server Gateway URL & Port *',
            hint: 'http://127.0.0.1:9000',
            icon: Icons.dns_outlined,
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 4),
          _note('HTTP XML Server URL where Tally Prime is running (default port 9000)'),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _controller('companyName'),
            label: 'Tally Company Name (Exact Match) *',
            hint: 'e.g. RPC BUILDER SUPPLY PRIVATE LIMITED',
            icon: Icons.sell_outlined,
          ),
          const SizedBox(height: 4),
          _note('The exact active company name open in your Tally Prime Gateway'),
          const SizedBox(height: 16),
          const SettingsSubheading('Account Management Automated Sync', icon: Icons.sync_rounded),
          PanelSwitchTile(
            label: 'Auto-sync Sales Invoices, Purchase Bills & Ledgers directly into Tally Prime',
            value: _config['autoSyncVouchers'] != false,
            onChanged: (v) => _set('autoSyncVouchers', v),
          ),
          const SizedBox(height: 8),
          _saveButton('Save Tally Configuration'),
        ],
      ),
    ),
    _testCard(
      title: 'Test Tally Prime Connection',
      icon: Icons.dns_outlined,
      color: const Color(0xFF0F2E5A),
      text:
          'Ping your Tally Prime XML Server to verify that the HTTP Gateway is responding and the company name is '
          'recognized.',
      button: 'Ping Tally Prime Gateway',
      onPressed: _pingTally,
    ),
    _howItWorks('How Tally Prime Sync Works:', const [
      "1. When an invoice or purchase bill is generated in RPC Builder ERP, the system posts the transaction to Tally's "
          'XML Server.',
      '2. Double-entry vouchers, GST tax splits, and customer/vendor ledger accounts are generated automatically in '
          'Tally.',
    ]),
  ];

  Future<void> _pingTally() async {
    final config = _current;
    final url = str(config, const ['serverUrl']);
    final company = str(config, const ['companyName']);
    final ok = await showPanelSheet<bool>(
      context,
      title: 'Ping Tally Prime XML Server',
      builder: (ctx) => _ConfirmSheet(
        intro:
            "Send an XML Request payload to Tally Prime's HTTP server to test connectivity and verify the target "
            'company name.',
        rows: [
          ('Target Server Gateway:', url.isEmpty ? 'http://127.0.0.1:9000' : url),
          ('Target Company:', company.isEmpty ? 'RPC BUILDER SUPPLY PRIVATE LIMITED' : company),
        ],
        action: 'Execute Connection Test',
      ),
    );
    if (ok != true || !mounted) return;
    if (url.isEmpty || company.isEmpty) {
      showSnack(context, 'Please enter Tally Server URL and Company Name first.');
      return;
    }
    _catalog.setConnected('tally', true);
    showSnack(context, 'Tally Prime Gateway connection verified for: $company');
  }

  // ─── Pieces ────────────────────────────────────────────────────────────────

  Widget _note(String text) => Text(text, style: AppFonts.panel(size: 11.5, height: 1.4, color: context.panel.textMuted));

  Widget _saveButton(String label, {Color? color}) => FilledButton.icon(
    style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(46)),
    onPressed: _save,
    icon: const Icon(Icons.save_outlined),
    label: Text(label),
  );

  Widget _testCard({
    required String title,
    required IconData icon,
    required Color color,
    required String text,
    required String button,
    required VoidCallback onPressed,
  }) => PanelCard(
    margin: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSubheading(title, icon: icon, color: color),
        const SizedBox(height: 6),
        _note(text),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
          onPressed: onPressed,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(button),
        ),
      ],
    ),
  );

  Widget _howItWorks(String title, List<String> steps) => PanelCard(
    margin: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSubheading(title, icon: Icons.lightbulb_outline_rounded, color: const Color(0xFFF59E0B)),
        const SizedBox(height: 6),
        for (final s in steps) Padding(padding: const EdgeInsets.only(top: 4), child: _note(s)),
      ],
    ),
  );
}

/// The web's "Send Test Email via SendPulse" modal; pops the recipient.
class _TestEmailSheet extends StatefulWidget {
  const _TestEmailSheet();

  @override
  State<_TestEmailSheet> createState() => _TestEmailSheetState();
}

class _TestEmailSheetState extends State<_TestEmailSheet> {
  final _to = TextEditingController();
  final _subject = TextEditingController(text: 'RPC Builder Supply - SendPulse Integration Test');
  final _message = TextEditingController(
    text: 'Hello, this is a test email sent from RPC Builder CRM via SendPulse Mail Integration.',
  );

  @override
  void dispose() {
    _to.dispose();
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  void _send() {
    final to = _to.text.trim();
    if (to.isEmpty) {
      showSnack(context, 'Please enter a valid recipient email address.');
      return;
    }
    Navigator.pop(context, to);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Dispatch a test email to your inbox to confirm that SendPulse credentials and sender identity are working '
          'properly.',
          style: AppFonts.panel(size: 12, color: context.panel.textMuted),
        ),
        const SizedBox(height: 14),
        PanelTextField(
          controller: _to,
          label: 'Recipient Email Address *',
          hint: 'your.email@example.com',
          icon: Icons.mail_outline_rounded,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 12),
        PanelTextField(controller: _subject, label: 'Email Subject', hint: 'Enter subject'),
        const SizedBox(height: 12),
        PanelTextField(controller: _message, label: 'Email Message Body', maxLines: 4),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _send,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: const Text('Dispatch Test Email'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A sample-data box with Cancel / [action] (the web's simulate and ping modals).
class _ConfirmSheet extends StatelessWidget {
  const _ConfirmSheet({required this.intro, required this.rows, required this.action, this.heading});

  final String intro;
  final String? heading;
  final List<(String, String)> rows;
  final String action;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(intro, style: AppFonts.panel(size: 12, color: c.textMuted)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (heading != null) ...[
                Text(heading!, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(height: 6),
              ],
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text.rich(
                    TextSpan(
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                      children: [
                        TextSpan(text: label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(text: ' $value'),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
            ),
          ],
        ),
      ],
    );
  }
}

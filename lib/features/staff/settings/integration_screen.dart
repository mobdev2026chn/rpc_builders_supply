import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'integration_catalog.dart';
import 'preview_integration_screen.dart';
import 'settings_repository.dart';
import 'settings_widgets.dart';

/// Enquiry types per platform (`Y$e` IndiaMART / `$$e` WhatsApp on the web).
const _indiamartTypes = [
  ('W', 'Direct Enquiries', 'Buyers who enquired on your products'),
  ('B', 'Buy-Leads', 'Buy-leads you purchased / consumed'),
  ('P', 'Call Enquiries (PNS)', 'Calls to your IndiaMART number'),
  ('WA', 'WhatsApp Enquiries', 'Enquiries from WhatsApp'),
  ('BIZ', 'Catalog Views', 'Buyers who viewed your catalog'),
];

const _whatsappTypes = [
  ('TEXT', 'Direct Enquiries', 'Buyers who enquired on your products / WhatsApp'),
  ('CATALOG', 'Catalog Enquiries', 'Product enquiries sent via WhatsApp catalog'),
  ('INTERACTIVE', 'Quick-Reply Responses', 'Enquiries from interactive quick-reply buttons'),
  ('MEDIA', 'Media & Documents', 'Enquiries with product drawings, PDFs or photos'),
  ('LOCATION', 'Location Shares', 'Buyers sharing delivery or site location'),
];

const _intervals = [5, 10, 15, 30, 60];
const _importDays = [1, 2, 3, 5, 7];

/// Sync result labels (`j3` / `P3`); an unknown status has none.
const syncStatusLabels = {
  'success': 'Success',
  'no_leads': 'No new leads',
  'rate_limited': 'Too frequent',
  'invalid_key': 'Invalid key',
  'error': 'Error',
};

Tone _statusTone(String s) => switch (s) {
  'success' => Tone.emerald,
  'no_leads' => Tone.blue,
  'rate_limited' => Tone.orange,
  'invalid_key' || 'error' => Tone.rose,
  _ => Tone.slate,
};

/// Sync run types (`X$e` / `e1e`).
const syncOriginLabels = {'auto': 'Scheduled', 'manual': 'Sync now', 'test': 'Test', 'push': 'Push (real-time)'};

final _logTime = DateFormat('dd MMM, hh:mm a');
final _windowTime = DateFormat('dd MMM hh:mm a');

/// "Last sync 12 Dec 2026, 10:15 AM • Success • Next 10:30 AM" — the line
/// under the panel's status headline.
String integrationSyncLine(IntegrationSettings s) {
  final label = syncStatusLabels[s.lastSyncStatus];
  final last = s.lastSyncAt == null
      ? 'No sync yet'
      : 'Last sync ${Fmt.dateTime(s.lastSyncAt)}${label == null ? '' : ' • $label'}';
  final next = s.nextSyncAt != null && s.enabled ? ' • Next ${Fmt.time(s.nextSyncAt)}' : '';
  return '$last$next';
}

/// The integration's page: IndiaMART / WhatsApp from the server (web `Z$e` /
/// `t1e`), the other catalogue platforms as on the web's local forms.
class IntegrationScreen extends StatelessWidget {
  const IntegrationScreen({super.key, required this.platform});

  final String platform;

  static String titleFor(String platform) => integrationById(platform)?.name ?? 'Integration';

  @override
  Widget build(BuildContext context) {
    final entry = integrationById(platform);
    final title = titleFor(platform);
    return RequireAccess(
      module: SettingsKeys.module,
      submodule: SettingsKeys.integrations,
      title: title,
      child: entry == null
          ? Scaffold(
              appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
              body: const MessageView(
                icon: Icons.link_off_rounded,
                title: 'Not available',
                message: 'This integration platform does not exist.',
              ),
            )
          : entry.live
          ? _IntegrationBody(entry: entry)
          : PreviewIntegrationScreen(entry: entry),
    );
  }
}

class _IntegrationBody extends StatefulWidget {
  const _IntegrationBody({required this.entry});
  final IntegrationEntry entry;

  @override
  State<_IntegrationBody> createState() => _IntegrationBodyState();
}

class _IntegrationBodyState extends State<_IntegrationBody> {
  late final SettingsRepository _repo = SettingsRepository.of(context);
  final _form = GlobalKey<FormState>();
  final _key = TextEditingController();
  final _backendUrl = TextEditingController();
  final _followUp = TextEditingController();
  Timer? _poll;

  IntegrationSettings? _s;
  Object? _error;
  bool _editingKey = false;
  bool _keyHidden = true;
  int _interval = 15;
  int _days = 1;
  Set<String> _types = {};
  bool _enabled = false;
  bool _saving = false;
  bool _testing = false;
  bool _syncing = false;

  // Sync history
  final _logs = <SyncLog>[];
  int _logPage = 0;
  int _logPages = 1;
  int _logTotal = 0;
  bool _logsLoading = false;
  Object? _logsError;
  String _statusFilter = 'all';
  String _originFilter = 'all';

  String get _platform => widget.entry.id;
  String get _name => widget.entry.name;
  bool get _isIndiamart => _platform == 'indiamart';
  String get _keyLabel => _isIndiamart ? 'CRM (Pull API) key' : 'API Token';
  List<(String, String, String)> get _typeOptions => _isIndiamart ? _indiamartTypes : _whatsappTypes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _reloadLogs();
    });
    // The web re-reads the settings and the history every minute.
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _refreshAll(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _key.dispose();
    _backendUrl.dispose();
    _followUp.dispose();
    super.dispose();
  }

  /// Loads the settings; a background reload leaves the form as typed.
  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _error = null);
    try {
      final s = await _repo.integration(_platform);
      if (!mounted) return;
      IntegrationCatalogState.instance.setLive(_platform, s);
      setState(() {
        final first = _s == null;
        _s = s;
        if (silent && !first) return;
        // Form values as the web sets them (WhatsApp falls back to defaults).
        _enabled = _isIndiamart ? s.enabled : s.raw['enabled'] != false;
        _interval = s.syncIntervalMinutes;
        _days = s.initialImportDays;
        _followUp.text = s.raw['followUpHours'] == null && _isIndiamart ? '' : '${s.followUpHours}';
        _backendUrl.text = s.backendUrl;
        _types = s.queryTypes.isNotEmpty || _isIndiamart
            ? s.queryTypes.toSet()
            : _typeOptions.map((t) => t.$1).toSet();
        _key.clear();
        _editingKey = !s.hasKey;
      });
    } catch (e) {
      if (!mounted || silent) return;
      setState(() => _error = e);
      if (_s != null) showErrorSnack(context, e);
    }
  }

  Future<void> _reloadLogs() async {
    _logs.clear();
    _logPage = 0;
    _logPages = 1;
    await _moreLogs();
  }

  Future<void> _moreLogs() async {
    if (_logsLoading) return;
    setState(() {
      _logsLoading = true;
      _logsError = null;
    });
    try {
      final res = await _repo.logs(_platform, page: _logPage + 1, status: _statusFilter, origin: _originFilter);
      if (!mounted) return;
      setState(() {
        _logPage = res.page;
        _logPages = res.totalPages;
        _logTotal = res.total;
        _logs.addAll(res.logs);
      });
    } catch (e) {
      if (mounted) setState(() => _logsError = e);
    } finally {
      if (mounted) setState(() => _logsLoading = false);
    }
  }

  Future<void> _refreshAll({bool silent = false}) async {
    if (silent && (_saving || _logsLoading)) return;
    await Future.wait([_load(silent: silent), _reloadLogs()]);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_types.isEmpty) {
      showSnack(context, 'Select at least one type');
      return;
    }
    final typed = _key.text;
    final body = <String, dynamic>{
      'enabled': _enabled,
      if (!_isIndiamart) 'backendUrl': _backendUrl.text,
      'syncIntervalMinutes': _interval,
      'initialImportDays': _days,
      'queryTypes': _typeOptions.map((t) => t.$1).where(_types.contains).toList(),
      'followUpHours': int.tryParse(_followUp.text.trim()) ?? (_isIndiamart ? null : 0),
      if (_editingKey && typed.isNotEmpty) (_isIndiamart ? 'crmKey' : 'apiToken'): typed,
    };
    setState(() => _saving = true);
    try {
      final msg = await _repo.saveIntegration(_platform, body);
      if (!mounted) return;
      showSnack(context, msg);
      await _refreshAll();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    try {
      final msg = await _repo.testIntegration(_platform, key: _editingKey ? _key.text : null);
      if (mounted) showSnack(context, msg);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _testing = false);
      _reloadLogs();
    }
  }

  Future<void> _sync() async {
    setState(() => _syncing = true);
    try {
      final msg = await _repo.syncIntegration(_platform);
      if (mounted) showSnack(context, msg);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _syncing = false);
      _refreshAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: LiveTitle(Text(_name)), flexibleSpace: const AppBarSkyline()),
        body: _error != null
            ? MessageView.error(_error!, onRetry: _load)
            : LoadingView(message: 'Loading $_name settings…'),
      );
    }
    final p = staffPermissions(context);
    final canEdit = p.isSuperAdmin || p.canUpdate(SettingsKeys.module, SettingsKeys.integrations);
    final c = context.panel;
    final busy = _saving || _testing || _syncing;
    final catalog = IntegrationCatalogState.instance;

    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(Text(_name)),
flexibleSpace: const AppBarSkyline(),
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _refreshAll, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAll,
        child: Form(
          key: _form,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
            children: [
              IntegrationHeader(
                entry: widget.entry,
                connected: catalog.isConnected(widget.entry),
                description: catalog.descriptionOf(widget.entry),
              ),
              const SizedBox(height: 14),
              _StatusCard(settings: s),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SettingsStat(
                      label: '$_name leads',
                      value: '${s.totalLeads}',
                      color: const Color(0xFF0D9488),
                      footer: 'View in Leads',
                      onTap: () => context.push('/staff/leads?source=$_platform'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SettingsStat(label: 'Last sync', value: '${s.lastSyncCreated}', footer: 'new lead(s)'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _connectionCard(s, canEdit, c),
              _autoSyncCard(s, canEdit, busy, c),
              _historyCard(s, c),
            ],
          ),
        ),
      ),
    );
  }

  Widget _connectionCard(IntegrationSettings s, bool canEdit, PanelColors c) {
    final intervals = [..._intervals, if (!_intervals.contains(_interval)) _interval]..sort();
    final days = [..._importDays, if (!_importDays.contains(_days)) _days]..sort();
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_isIndiamart) ...[
            const SettingsSubheading(
              '1. Connect your WhatsApp account',
              icon: Icons.lock_outline_rounded,
              color: Color(0xFF0D9488),
            ),
            const SizedBox(height: 12),
            PanelTextField(
              controller: _backendUrl,
              label: 'Backend URL',
              hint: 'Leave blank to use server .env URL, or enter custom URL',
              icon: Icons.cloud_outlined,
              keyboardType: TextInputType.url,
              enabled: canEdit,
            ),
            const SizedBox(height: 12),
          ],
          if (s.hasKey && !_editingKey)
            Row(
              children: [
                Expanded(
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: _keyLabel,
                      prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                      filled: true,
                      fillColor: c.bgMuted,
                    ),
                    child: Text(s.maskedKey, style: AppFonts.mono(size: 14, color: c.textPrimary)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: canEdit ? () => setState(() => _editingKey = true) : null,
                  child: Text(_isIndiamart ? 'Change key' : 'Change token'),
                ),
              ],
            )
          else ...[
            // A raw field: PanelTextField skips its validator on empty input.
            TextFormField(
              controller: _key,
              enabled: canEdit,
              obscureText: _keyHidden,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: s.hasKey ? _keyLabel : '$_keyLabel *',
                hintText: _isIndiamart ? 'Paste the glusr_crm_key from IndiaMART' : 'Enter API Token...',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                suffixIcon: IconButton(
                  tooltip: _keyHidden ? 'Show' : 'Hide',
                  icon: Icon(_keyHidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                  onPressed: () => setState(() => _keyHidden = !_keyHidden),
                ),
              ),
              validator: (v) => s.hasKey || (v ?? '').isNotEmpty
                  ? null
                  : (_isIndiamart
                        ? 'Paste the CRM key from IndiaMART Lead Manager'
                        : 'Please enter the WhatsApp API Token'),
            ),
            const SizedBox(height: 4),
            Text(
              s.hasKey
                  ? 'Leave empty to keep the current ${_isIndiamart ? 'key' : 'token'}.'
                  : _isIndiamart
                  ? 'Stored securely; only the last 4 characters are shown after saving.'
                  : 'Stored securely; only masked preview is shown after saving.',
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
          ],
          const SizedBox(height: 12),
          PanelDropdown<int>(
            key: ValueKey('interval-$_interval'),
            label: 'Check for new leads every',
            value: _interval,
            items: intervals,
            itemLabel: (m) => m == 60 ? '1 hour' : '$m minutes',
            icon: Icons.timer_outlined,
            onChanged: canEdit ? (v) => setState(() => _interval = v ?? _interval) : null,
          ),
          const SizedBox(height: 12),
          PanelDropdown<int>(
            key: ValueKey('days-$_days'),
            label: 'First sync imports past',
            value: _days,
            items: days,
            itemLabel: (d) => '$d day${d > 1 ? 's' : ''}',
            icon: Icons.history_rounded,
            onChanged: canEdit ? (v) => setState(() => _days = v ?? _days) : null,
          ),
          const SizedBox(height: 4),
          Text(
            _isIndiamart
                ? 'Only for the first sync after connecting a key (IndiaMART allows up to 7 days per request).'
                : 'Only for the first sync after connecting a key.',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _followUp,
            label: 'Follow-up after',
            icon: Icons.alarm_rounded,
            keyboardType: TextInputType.number,
            enabled: canEdit,
            suffix: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text('hrs', style: AppFonts.panel(size: 13, color: c.textMuted)),
            ),
            validator: (v) {
              if (v.trim().isEmpty) return null;
              final n = int.tryParse(v.trim());
              return n == null || n < 0 || n > 720 ? 'Enter 0 – 720 hours' : null;
            },
          ),
          const SizedBox(height: 4),
          Text(
            'A Follow-up Call task is created this many hours after the lead arrives.',
            style: AppFonts.panel(size: 11.5, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          Text(
            'Enquiry types to import',
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
          ),
          for (final (value, label, hint) in _typeOptions)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: c.action,
              value: _types.contains(value),
              onChanged: canEdit ? (on) => setState(() => on == true ? _types.add(value) : _types.remove(value)) : null,
              title: Text(label, style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary)),
              subtitle: Text('— $hint', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            ),
          if (_types.isEmpty) Text('Select at least one type', style: AppFonts.panel(size: 12, color: c.danger)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.actionLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.action.withValues(alpha: 0.3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.place_outlined, color: c.action, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'District-Wise Lead Assignment',
                            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          Text.rich(
                            TextSpan(
                              style: AppFonts.panel(size: 12, color: c.textSecondary),
                              children: [
                                TextSpan(text: '$_name leads are automatically routed by '),
                                const TextSpan(text: 'District', style: TextStyle(fontWeight: FontWeight.w700)),
                                const TextSpan(text: ' (Tamil Nadu coverage) in CRM Sales.'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: c.action),
                  onPressed: () => context.push('/staff/crm/lead-rules?tab=$_platform'),
                  icon: const Icon(Icons.place_outlined, size: 18),
                  label: const Text('Manage District Rules →'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _autoSyncCard(IntegrationSettings s, bool canEdit, bool busy, PanelColors c) {
    final saveColor = _isIndiamart ? const Color(0xFF0D9488) : const Color(0xFFEA580C);
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: SettingsSubheading('Automatic sync', icon: Icons.sync_rounded, color: Color(0xFF0D9488)),
              ),
              Text(
                _enabled ? 'ON' : 'OFF',
                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textMuted),
              ),
              Switch.adaptive(
                value: _enabled,
                activeThumbColor: c.action,
                onChanged: canEdit ? (v) => setState(() => _enabled = v) : null,
              ),
            ],
          ),
          Text(
            'When ON, new $_name enquiries are imported into Lead Management at the interval above.',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: saveColor, minimumSize: const Size.fromHeight(46)),
            onPressed: !canEdit || busy ? null : _save,
            icon: _saving ? const _Spinner() : const Icon(Icons.save_outlined),
            label: Text('Save $_name Settings'),
          ),
          const SizedBox(height: 8),
          Tooltip(
            message: _isIndiamart
                ? 'Checks the key with IndiaMART (last 1 hour). Nothing is imported.'
                : 'Checks connectivity to the WhatsApp Gateway. Nothing is imported.',
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
              onPressed: !canEdit || busy ? null : _test,
              icon: _testing ? const _Spinner(dark: true) : const Icon(Icons.api_rounded, size: 18),
              label: const Text('Test Connection'),
            ),
          ),
          const SizedBox(height: 8),
          Tooltip(
            message: _isIndiamart
                ? 'Import new leads now (IndiaMART allows one request every 5 minutes).'
                : 'Import new leads now.',
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
              onPressed: !canEdit || busy || !s.hasKey ? null : _sync,
              icon: _syncing ? const _Spinner(dark: true) : const Icon(Icons.sync_rounded, size: 18),
              label: const Text('Sync Now'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.schedule_rounded, size: 13, color: c.textMuted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _isIndiamart
                      ? 'IndiaMART allows one request every 5 minutes — Test, Sync Now and the schedule share this '
                            'limit.'
                      : 'Sync Now checks for pending inquiries from the WhatsApp gateway.',
                  style: AppFonts.panel(size: 11, color: c.textMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _historyCard(IntegrationSettings s, PanelColors c) {
    final origins = _isIndiamart ? const ['all', 'auto', 'manual', 'test'] : const ['all', 'auto', 'manual', 'push', 'test'];
    return PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: SettingsSubheading(
                  'Sync history (last 30 days)',
                  icon: Icons.sync_rounded,
                  color: Color(0xFF0D9488),
                ),
              ),
              if (_logTotal > 0) Pill('$_logTotal total runs', color: c.info, dense: true),
            ],
          ),
          const SizedBox(height: 4),
          ChipFilterBar(
            options: const ['all', 'success', 'no_leads', 'rate_limited', 'invalid_key', 'error'],
            selected: _statusFilter,
            labelOf: (v) => v == 'all' ? 'All Results' : syncStatusLabels[v]!,
            onSelected: (v) {
              setState(() => _statusFilter = v);
              _reloadLogs();
            },
          ),
          ChipFilterBar(
            options: origins,
            selected: _originFilter,
            labelOf: (v) => v == 'all' ? 'All Types' : syncOriginLabels[v]!,
            onSelected: (v) {
              setState(() => _originFilter = v);
              _reloadLogs();
            },
          ),
          const SizedBox(height: 6),
          if (_logs.isEmpty && _logsLoading)
            const Padding(padding: EdgeInsets.all(24), child: LoadingView())
          else if (_logs.isEmpty && _logsError != null)
            MessageView.error(_logsError!, onRetry: _reloadLogs)
          else if (_logs.isEmpty)
            const MessageView(
              icon: Icons.history_toggle_off_rounded,
              title: 'No sync history records match the selected filters.',
            )
          else ...[
            for (final log in _logs) ...[
              _SyncLogCard(
                log: log,
                isIndiamart: _isIndiamart,
                onRepeats: () => _showRecords(log, repeats: true),
                onSkipped: () => _showRecords(log, repeats: false),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              '1-${_logs.length} of $_logTotal sync events (last 30 days)',
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 11.5, color: c.textMuted),
            ),
            if (_logPage < _logPages)
              Center(
                child: _logsLoading
                    ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))
                    : TextButton.icon(
                        onPressed: _moreLogs,
                        icon: const Icon(Icons.expand_more_rounded),
                        label: const Text('Load more'),
                      ),
              ),
          ],
          if (s.updatedByName.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                style: AppFonts.panel(size: 12, color: c.textSecondary),
                children: [
                  TextSpan(text: 'Settings last saved by: ', style: TextStyle(color: c.textMuted)),
                  TextSpan(
                    text: '${s.updatedByName}${s.updatedAt == null ? '' : ' on ${Fmt.dateTime(s.updatedAt)}'}',
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showRecords(SyncLog log, {required bool repeats}) async {
    await showPanelSheet<void>(
      context,
      title: repeats ? 'Repeated Leads' : 'Skipped Leads',
      builder: (_) => _RecordsSheet(
        log: log,
        isIndiamart: _isIndiamart,
        repeats: repeats,
        load: () => repeats ? _repo.logRepeats(_platform, log.id) : _repo.logSkipped(_platform, log.id),
      ),
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({this.dark = false});
  final bool dark;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 16,
    height: 16,
    child: CircularProgressIndicator(strokeWidth: 2, color: dark ? context.panel.action : Colors.white),
  );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.settings});
  final IntegrationSettings settings;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = settings;
    final healthy = s.healthy;
    final color = healthy
        ? const Color(0xFF16A34A)
        : s.hasKey
        ? const Color(0xFFEA580C)
        : const Color(0xFF94A3B8);
    final bad = const ['error', 'invalid_key', 'rate_limited'].contains(s.lastSyncStatus);
    return PanelCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(healthy ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 30, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.statusTitle, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
                const SizedBox(height: 4),
                Text(integrationSyncLine(s), style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                if (s.lastSyncMessage.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    s.lastSyncMessage,
                    style: AppFonts.panel(size: 12, color: bad ? const Color(0xFFDC2626) : c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncLogCard extends StatelessWidget {
  const _SyncLogCard({
    required this.log,
    required this.isIndiamart,
    required this.onRepeats,
    required this.onSkipped,
  });

  final SyncLog log;
  final bool isIndiamart;
  final VoidCallback onRepeats;
  final VoidCallback onSkipped;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final origin = syncOriginLabels[log.origin] ?? log.origin;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(
                label: syncStatusLabels[log.status] ?? log.status,
                tone: _statusTone(log.status),
                dense: true,
              ),
              const SizedBox(width: 6),
              // IndiaMART shows the type as a tag, WhatsApp as plain text.
              if (isIndiamart)
                Pill(origin, color: c.textMuted, dense: true)
              else
                Text(origin, style: AppFonts.panel(size: 12, color: c.textSecondary)),
              const Spacer(),
              Text(
                log.createdAt == null ? '—' : _logTime.format(log.createdAt!),
                style: AppFonts.panel(size: 11.5, color: c.textSubtle),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (log.origin == 'test')
            Text(
              isIndiamart ? '${log.fetched} found (not imported)' : 'Test ping (not imported)',
              style: AppFonts.panel(size: 12.5, color: c.textMuted),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Pill('+${log.created} new', color: c.success, dense: true),
                if (log.merged > 0)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(Icons.visibility_outlined, size: 14, color: c.info),
                    label: Text(
                      '${log.merged} repeat',
                      style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.info),
                    ),
                    onPressed: onRepeats,
                  ),
                if (log.skipped > 0)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(Icons.visibility_outlined, size: 14, color: c.textSecondary),
                    label: Text(
                      '${log.skipped} skipped',
                      style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textSecondary),
                    ),
                    onPressed: onSkipped,
                  ),
              ],
            ),
          if (log.message.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(log.message, style: AppFonts.panel(size: 12.5, height: 1.35, color: c.textPrimary)),
          ],
          if (isIndiamart && log.windowStart != null && log.windowEnd != null)
            Text(
              'Window: ${_windowTime.format(log.windowStart!)} → ${_windowTime.format(log.windowEnd!)}',
              style: AppFonts.panel(size: 11, color: c.textMuted),
            ),
          if (log.errorList.isNotEmpty)
            InkWell(
              onTap: () => showPanelSheet<void>(
                context,
                title: '${log.errorList.length} issue(s)',
                builder: (ctx) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in log.errorList)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(e, style: AppFonts.panel(size: 12.5, color: ctx.panel.danger)),
                      ),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    if (isIndiamart) ...[
                      Icon(Icons.warning_amber_rounded, size: 14, color: c.danger),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      '${log.errorList.length} issue(s) — tap to see',
                      style: AppFonts.panel(size: 11.5, color: c.danger),
                    ),
                  ],
                ),
              ),
            ),
          if (log.createdLeadIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Leads: ${log.createdLeadIds.take(6).join(', ')}${log.createdLeadIds.length > 6 ? '…' : ''}',
                style: AppFonts.panel(size: 11, color: c.textMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Repeated / skipped enquiries of one sync run (the web's two modals).
class _RecordsSheet extends StatefulWidget {
  const _RecordsSheet({required this.log, required this.isIndiamart, required this.repeats, required this.load});
  final SyncLog log;
  final bool isIndiamart;
  final bool repeats;
  final Future<List<Json>> Function() load;

  @override
  State<_RecordsSheet> createState() => _RecordsSheetState();
}

class _RecordsSheetState extends State<_RecordsSheet> {
  List<Json>? _rows;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _error = null);
    try {
      final rows = await widget.load();
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _openRecord(String type, String id) {
    if (id.isEmpty) return;
    Navigator.pop(context);
    context.push(type == 'Customer' ? '/staff/customers/$id' : '/staff/leads/$id');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final log = widget.log;
    final rows = _rows;
    final count = widget.repeats ? log.merged : log.skipped;
    // IndiaMART's repeated / skipped modals show the sync window; WhatsApp's do not.
    final window = widget.isIndiamart && log.windowStart != null && log.windowEnd != null
        ? 'Sync Window: ${_windowTime.format(log.windowStart!)} → ${_windowTime.format(log.windowEnd!)}'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (log.createdAt != null)
              Pill(Fmt.dateTime(log.createdAt), color: widget.repeats ? c.info : c.textMuted, dense: true),
            if (count > 0)
              Pill(
                widget.repeats ? '$count repeat' : '$count skipped',
                color: widget.repeats ? const Color(0xFF0891B2) : const Color(0xFFEA580C),
                dense: true,
              ),
          ],
        ),
        if (window != null) ...[
          const SizedBox(height: 8),
          Text(window, style: AppFonts.panel(size: 12, color: c.textMuted)),
        ],
        const SizedBox(height: 10),
        if (rows == null)
          SizedBox(height: 200, child: _error != null ? MessageView.error(_error!, onRetry: _fetch) : const LoadingView())
        else if (rows.isEmpty)
          SizedBox(
            height: 200,
            child: MessageView(
              icon: Icons.inbox_outlined,
              title: widget.repeats
                  ? 'No repeated lead records found for this sync run.'
                  : 'No skipped lead records found for this sync run.',
            ),
          )
        else
          for (final r in rows) ...[
            PanelCard(
              padding: const EdgeInsets.all(12),
              child: widget.repeats ? _repeatRow(r, c) : _skippedRow(r, c),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _link(String text, VoidCallback? onTap, PanelColors c) => onTap == null
      ? Text(text, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary))
      : InkWell(
          onTap: onTap,
          child: Text(text, style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.primary)),
        );

  Widget _line(String label, String value, PanelColors c) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text.rich(
      TextSpan(
        style: AppFonts.panel(size: 12, color: c.textSecondary),
        children: [
          TextSpan(text: '$label: ', style: TextStyle(color: c.textMuted)),
          TextSpan(text: value.isEmpty ? '—' : value),
        ],
      ),
    ),
  );

  Widget _repeatRow(Json r, PanelColors c) {
    final type = str(r, const ['recordType']);
    final code = str(r, const ['recordCode'], '—');
    final id = idOf(r['recordObjectId']);
    final queryTime = dateOrNull(r, const ['queryTime']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _link(code, id.isEmpty ? null : () => _openRecord(type, id), c),
            const SizedBox(width: 8),
            if (type.isNotEmpty)
              Pill(type, color: type == 'Customer' ? const Color(0xFF7C3AED) : const Color(0xFF2563EB), dense: true),
            const Spacer(),
            Pill('${numOr(r, const ['repeatCount'], 1).toInt()}', color: const Color(0xFF4F46E5), dense: true),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          str(r, const ['customerName'], '—'),
          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
        ),
        _line('Mobile', str(r, const ['mobile']), c),
        _line('District', str(r, const ['district']), c),
        _line('Assigned To', str(r, const ['assignedTo']), c),
        _line('Enquiry Time', queryTime == null ? '—' : _logTime.format(queryTime), c),
      ],
    );
  }

  Widget _skippedRow(Json r, PanelColors c) {
    final code = str(r, const ['existingRecordCode']);
    final id = idOf(r['existingRecordObjectId']);
    final type = str(r, const ['queryType']);
    final reason = str(r, const ['reason'], 'Skipped');
    final queryTime = dateOrNull(r, const ['queryTime']);
    final queryId = str(r, const ['uniqueQueryId'], '—');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onLongPress: () {
                  Clipboard.setData(ClipboardData(text: str(r, const ['uniqueQueryId'])));
                  showSnack(context, 'Copied');
                },
                child: Text(
                  '${widget.isIndiamart ? 'Query ID' : 'Lead / Message ID'}: $queryId',
                  style: AppFonts.mono(size: 11.5, color: c.textSecondary),
                ),
              ),
            ),
            if (type.isNotEmpty && type != '—') Pill(type, color: c.textMuted, dense: true),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          str(r, const ['senderName'], '—'),
          style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
        ),
        _line('Mobile', str(r, const ['senderMobile']), c),
        _line('District', str(r, const ['district']), c),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: [
              Text('Existing Record: ', style: AppFonts.panel(size: 12, color: c.textMuted)),
              id.isNotEmpty && code.isNotEmpty
                  ? _link(code, () => _openRecord(str(r, const ['existingRecordType']), id), c)
                  : Text(code.isEmpty ? '—' : code, style: AppFonts.panel(size: 12, color: c.textMuted)),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (widget.isIndiamart)
          Pill(reason, color: const Color(0xFFEA580C), dense: true)
        else
          _line('Reason', reason, c),
        if (widget.isIndiamart) _line('Enquiry Time', queryTime == null ? '—' : _logTime.format(queryTime), c),
      ],
    );
  }
}

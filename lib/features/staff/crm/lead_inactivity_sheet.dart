import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import 'crm_core_repository.dart';
import 'crm_core_widgets.dart';

// "Inactivity: <cutoff>" (super admin) on Lead Management — web:
// components/modals/panelmodals/CrmInactivityModal.jsx, GET/PUT /settings/crm
// and POST /settings/crm/run.

int? _days(Object? v) {
  final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
  return n != null && n > 0 ? n : null;
}

/// Lead rule days from GET /settings/crm (leadActivityInactivityDays).
int? leadInactivityDays(Json settings) => _days(settings['leadActivityInactivityDays']);

/// Long Follow-up conversion window days (longFollowUpConversionDays).
int? leadConversionDays(Json settings) => _days(settings['longFollowUpConversionDays']);

/// Long Follow-up cutoff time in 24h HH:mm (longFollowUpConversionTime).
String leadConversionTime(Json settings) {
  final raw = '${settings['longFollowUpConversionTime'] ?? ''}'.trim();
  return RegExp(r'^\d{1,2}:\d{2}$').hasMatch(raw) ? raw : '00:00';
}

/// Opens the Web's "Long Follow-up Conversion Setup" sheet (`PUT /settings/crm`).
Future<bool> showCrmConversionSetupSheet(BuildContext context) async {
  final res = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => const _ConversionSetupSheet(),
  );
  return res == true;
}

String _plural(int n) => n == 1 ? '' : 's';

String _part(Json o) =>
    '${numOr(o, const ['leads']).toInt()} lead(s), ${numOr(o, const ['customers']).toInt()} customer(s), '
    '${numOr(o, const ['companies']).toInt()} company(ies)';

/// formatRunSummary of the web: empty when the response has no summary.
String _summaryText(Object? summary) {
  if (summary is! Map) return '';
  final s = asJson(summary);
  return 'Made inactive: ${_part(asJson(s['inactivated']))}. Reactivated: ${_part(asJson(s['reactivated']))}.';
}

/// The rule wording of Lead Management (Leads.jsx `inactivityRuleText`):
/// "no activity in the last N day(s)" when the lead rule is set (only super
/// admins load it), else the generic limit text.
String leadInactivityRuleText(int? days) => days != null && days > 0
    ? 'no activity in the last $days day${_plural(days)}'
    : 'no activity within the CRM lead inactivity days limit';

/// Opens the CRM Inactivity Configuration sheet. Returns true when the rule
/// was saved or a check ran (the lead list should reload).
Future<bool> showCrmInactivitySheet(BuildContext context) async {
  final res = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => const _InactivitySheet(),
  );
  return res == true;
}

class _InactivitySheet extends StatefulWidget {
  const _InactivitySheet();

  @override
  State<_InactivitySheet> createState() => _InactivitySheetState();
}

class _InactivitySheetState extends State<_InactivitySheet> {
  final _leadDays = TextEditingController();
  final _orderDays = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  Json? _settings;
  Object? _error;
  bool _saving = false;
  bool _running = false;
  bool _ran = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _leadDays.dispose();
    _orderDays.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await CrmCoreRepository.of(context).crmSettings();
      if (!mounted) return;
      setState(() {
        _settings = s;
        _error = null;
        _leadDays.text = '${_days(s['leadActivityInactivityDays']) ?? ''}';
        _orderDays.text = '${_days(s['lastOrderInactivityDays']) ?? ''}';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  String? _validate(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final n = int.tryParse(t);
    return n == null || n < 1 || n > 3650 ? 'Enter 1 to 3650 days' : null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final leadDays = _days(_leadDays.text.trim());
    final days = _days(_orderDays.text.trim());
    setState(() => _saving = true);
    try {
      await CrmCoreRepository.of(context).updateCrmSettings({
        'lastOrderInactivityDays': days,
        'leadActivityInactivityDays': leadDays,
        'autoInactivationEnabled': true,
      });
      if (!mounted) return;
      final parts = [
        if (leadDays != null) 'leads with no activity in $leadDays day${_plural(leadDays)}',
        if (days != null) 'customers & companies with no orders in $days day${_plural(days)}',
      ];
      showSnack(
        context,
        parts.isNotEmpty
            ? 'Saved. Now Inactive: ${parts.join('; ')}.'
            : 'Inactivity limits cleared — automatic inactivation is off.',
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _runNow() async {
    setState(() => _running = true);
    try {
      final res = await CrmCoreRepository.of(context).runCrmAutoInactivation();
      if (!mounted) return;
      _ran = true;
      showSnack(context, 'Check complete. ${_summaryText(res['summary'])}');
      await _load();
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final s = _settings;
    final savedLead = s == null ? null : _days(s['leadActivityInactivityDays']);
    final savedOrder = s == null ? null : _days(s['lastOrderInactivityDays']);
    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: c.info.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.schedule_rounded, color: c.info, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CRM Inactivity Configuration',
                            style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          Text(
                            'Automatic Active / Inactive status for leads, customers and companies',
                            style: AppFonts.panel(size: 12, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                CrmNote(
                  'Automatic inactivity rules\n'
                  'Leads: no activity (edit, assignment, status change, follow-up, task or note) in the last N '
                  'days → Inactive. Customers & companies: no order in the last N days → Inactive. Records '
                  'created or reactivated within those days are not affected; new activity / a new order makes '
                  'them Active again. Leave a field empty to turn that rule off.',
                  color: c.info,
                ),
                const SizedBox(height: 12),
                if (_error != null && s == null)
                  MessageView.error(_error!, onRetry: _load)
                else if (s == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  _ruleBox(
                    title: 'Leads — No-Activity Limit',
                    subtitle: 'No activity on the lead in this many days → Inactive',
                    controller: _leadDays,
                    tag: savedLead != null
                        ? 'Active rule: leads with no activity in the last $savedLead day${_plural(savedLead)}'
                        : 'Lead rule off',
                    tagOn: savedLead != null,
                  ),
                  const SizedBox(height: 12),
                  _ruleBox(
                    title: 'Customers & Companies — No-Order Limit',
                    subtitle: 'No orders in this many days → Inactive (e.g. 2, 3, 30, 40)',
                    controller: _orderDays,
                    tag: savedOrder != null
                        ? 'Active rule: no orders in the last $savedOrder day${_plural(savedOrder)}'
                        : 'Customer & company rule off',
                    tagOn: savedOrder != null,
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _saving || _running || (savedLead == null && savedOrder == null)
                            ? null
                            : _runNow,
                        icon: _running
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: const Text('Run Check Now'),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: _saving ? null : () => Navigator.pop(context, _ran),
                            child: const Text('Cancel'),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: c.action),
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.save_outlined, size: 18),
                            label: const Text('Save & Apply'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ruleBox({
    required String title,
    required String subtitle,
    required TextEditingController controller,
    required String tag,
    required bool tagOn,
  }) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 10),
          SizedBox(
            width: 170,
            child: TextFormField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
              validator: _validate,
              decoration: const InputDecoration(hintText: 'Days', suffixText: 'Days', isDense: true),
            ),
          ),
          const SizedBox(height: 10),
          MiniTag(tag, color: tagOn ? c.info : c.textMuted),
        ],
      ),
    );
  }
}

class _ConversionSetupSheet extends StatefulWidget {
  const _ConversionSetupSheet();

  @override
  State<_ConversionSetupSheet> createState() => _ConversionSetupSheetState();
}

class _ConversionSetupSheetState extends State<_ConversionSetupSheet> {
  final _daysCtrl = TextEditingController(text: '5');
  final _formKey = GlobalKey<FormState>();
  TimeOfDay _time = const TimeOfDay(hour: 0, minute: 0);
  Object? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await CrmCoreRepository.of(context).crmSettings();
      if (!mounted) return;
      final days = leadConversionDays(s);
      final rawTime = leadConversionTime(s);
      final parts = rawTime.split(':');
      final hh = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0).clamp(0, 23) : 0;
      final mm = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0;
      final hasSaved = (days ?? 0) > 0 || rawTime != '00:00';
      setState(() {
        _daysCtrl.text = hasSaved ? '${days ?? 0}' : '5';
        _time = TimeOfDay(hour: hh, minute: mm);
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  String _format12h(TimeOfDay t) {
    final period = t.period == DayPeriod.am ? 'AM' : 'PM';
    final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    return '${'$h'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')} $period';
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null && mounted) setState(() => _time = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final parsed = int.tryParse(_daysCtrl.text.trim()) ?? 0;
    final daysVal = parsed > 0 ? parsed.clamp(0, 365) : 0;
    final timeVal = '${'${_time.hour}'.padLeft(2, '0')}:${'${_time.minute}'.padLeft(2, '0')}';
    final totalMins = daysVal * 1440 + _time.hour * 60 + _time.minute;
    setState(() => _saving = true);
    try {
      await CrmCoreRepository.of(context).updateCrmSettings({
        'longFollowUpConversionDays': daysVal,
        'longFollowUpConversionTime': timeVal,
      });
      if (!mounted) return;
      showSnack(
        context,
        totalMins > 0
            ? 'Lead conversion window set to $daysVal day(s) at ${_format12h(_time)}.'
            : 'Lead conversion escalation turned off.',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final daysNum = int.tryParse(_daysCtrl.text.trim()) ?? 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: _loading
          ? const SizedBox(height: 160, child: LoadingView())
          : _error != null
              ? MessageView.error(_error!, onRetry: _load)
              : Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Long Follow-up Conversion Setup',
                        style: AppFonts.panel(size: 16.5, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Set how many days and the cutoff time (AM/PM) an employee has to convert a lead in Long Follow-up status before escalating to their higher authority. Set 0 days and 12:00 AM to disable.',
                        style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _daysCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                              onChanged: (_) => setState(() {}),
                              validator: (v) {
                                final t = (v ?? '').trim();
                                final n = int.tryParse(t);
                                if (t.isEmpty || n == null || n < 0 || n > 365) return '0 - 365 days';
                                return null;
                              },
                              decoration: const InputDecoration(
                                labelText: 'Conversion Window',
                                hintText: '5',
                                suffixText: 'Days',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: InkWell(
                              onTap: _saving ? null : _pickTime,
                              borderRadius: BorderRadius.circular(10),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Time (AM / PM)',
                                  prefixIcon: Icon(Icons.access_time_rounded, size: 18),
                                  isDense: true,
                                ),
                                child: Text(_format12h(_time), style: AppFonts.panel(size: 13.5, color: c.textPrimary)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Conversion Deadline: $daysNum day(s) at ${_format12h(_time)}',
                        style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: _saving ? null : _save,
                              style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                              child: _saving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Text('Save Setup'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
    );
  }
}

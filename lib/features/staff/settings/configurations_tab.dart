import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../widgets/staff_widgets.dart';
import 'idle_logout_setting_card.dart';
import 'settings_repository.dart';
import 'settings_widgets.dart';

/// Categories matching Web `Configurations.jsx` (`crm` and `security`).
const configCategories = [
  (
    'crm',
    'CRM & Sales',
    'Duplicate mobile number rules for leads, customers & companies',
    Icons.gps_fixed_rounded,
  ),
  (
    'security',
    'Security & Roles',
    'Employee idle auto-logout & unlock OTP rules',
    Icons.shield_outlined,
  ),
];

typedef DuplicateRuleSpec = ({
  String key,
  String label,
  String description,
  String allowedBanner,
  String blockedBanner,
});

const duplicateRuleSpecs = <DuplicateRuleSpec>[
  (
    key: 'allowDuplicateLeads',
    label: 'Allow Duplicate Leads',
    description:
        'When ON, a new lead can use a mobile number that already belongs to another lead or a customer. '
        'When OFF, that lead is not created.',
    allowedBanner: 'Duplicates allowed: the same mobile number can be used for more than one lead.',
    blockedBanner:
        'Duplicates blocked: Add Lead, lead edits and Excel import reject a mobile number already used by a lead '
        'or customer.',
  ),
  (
    key: 'allowDuplicateCustomers',
    label: 'Allow Duplicate Customers',
    description:
        'When ON, a customer can use a mobile number that already belongs to another customer. '
        'When OFF, duplicate customer mobile numbers are blocked.',
    allowedBanner: 'Duplicates allowed: the same mobile number can be used for more than one customer.',
    blockedBanner:
        'Duplicates blocked: Add Customer, customer edits and Excel import reject a mobile number already used by '
        'another customer.',
  ),
  (
    key: 'allowDuplicateCompanies',
    label: 'Allow Duplicate Companies',
    description:
        'When ON, a company can use a mobile number that already belongs to another company. '
        'When OFF, duplicate company mobile numbers are blocked.',
    allowedBanner: 'Duplicates allowed: the same mobile number can be used for more than one company.',
    blockedBanner:
        'Duplicates blocked: Add Company and company edits reject a mobile number already used by another company.',
  ),
];

/// System Settings -> Configurations tab matching Web `Configurations.jsx`:
/// category selector for `CRM & Sales` and `Security & Roles`, backed by
/// `/settings/crm`.
class ConfigurationsTab extends StatefulWidget {
  const ConfigurationsTab({super.key});

  @override
  State<ConfigurationsTab> createState() => _ConfigurationsTabState();
}

class _ConfigurationsTabState extends State<ConfigurationsTab> with AutomaticKeepAliveClientMixin {
  String _category = 'crm';

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final isSuperAdmin = staffPermissions(context).isSuperAdmin;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Text(
          'System Configurations & Workflows',
          style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 3),
        Text(
          'Manage CRM duplicate mobile rules and employee security policies',
          style: AppFonts.panel(size: 12.5, color: c.textMuted),
        ),
        const SizedBox(height: 12),
        PanelCard(
          padding: const EdgeInsets.all(10),
          margin: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              for (var i = 0; i < configCategories.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _CategoryTile(
                  label: configCategories[i].$2,
                  description: configCategories[i].$3,
                  icon: configCategories[i].$4,
                  selected: _category == configCategories[i].$1,
                  onTap: () => setState(() => _category = configCategories[i].$1),
                ),
              ],
            ],
          ),
        ),
        if (!isSuperAdmin)
          SettingsBanner(
            'Only SuperAdmin can view or modify CRM duplicate mobile rules and security policies.',
            icon: Icons.lock_outline_rounded,
            color: c.info,
          )
        else if (_category == 'crm')
          const LeadDuplicateCard()
        else
          const IdleLogoutSettingCard(),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.description,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String description;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Material(
      color: selected ? c.action : c.bgCard,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: selected ? null : Border.all(color: c.borderSubtle),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: selected ? Colors.white.withValues(alpha: 0.2) : c.bgMuted,
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 18, color: selected ? Colors.white : c.textMuted),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: AppFonts.panel(
                        size: 13.5,
                        weight: FontWeight.w700,
                        color: selected ? Colors.white : c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: AppFonts.panel(
                        size: 11.5,
                        color: selected ? Colors.white.withValues(alpha: 0.88) : c.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Duplicate mobile numbers (web `LeadDuplicateSettingCard.jsx`) — PUT /settings/crm
// ═══════════════════════════════════════════════════════════════════════════

class LeadDuplicateCard extends StatefulWidget {
  const LeadDuplicateCard({super.key});

  @override
  State<LeadDuplicateCard> createState() => _LeadDuplicateCardState();
}

class _LeadDuplicateCardState extends State<LeadDuplicateCard> {
  late final SettingsRepository _repo = SettingsRepository.of(context);

  Map<String, bool>? _saved;
  Map<String, bool> _draft = {for (final r in duplicateRuleSpecs) r.key: false};
  Object? _error;
  bool _editing = false;
  bool _saving = false;
  bool _started = false;

  static Map<String, bool> _extractSettings(Json raw, [Map<String, bool>? fallback]) => {
    for (final r in duplicateRuleSpecs)
      r.key: raw.containsKey(r.key) ? raw[r.key] == true : (fallback?[r.key] ?? false),
  };

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final raw = await _repo.crm();
      if (!mounted) return;
      final parsed = _extractSettings(raw);
      setState(() {
        _saved = parsed;
        _draft = Map<String, bool>.from(parsed);
        _editing = false;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _startEdit() {
    setState(() {
      _draft = Map<String, bool>.from(_saved ?? {for (final r in duplicateRuleSpecs) r.key: false});
      _editing = true;
    });
  }

  void _cancelEdit() {
    setState(() {
      _draft = Map<String, bool>.from(_saved ?? {for (final r in duplicateRuleSpecs) r.key: false});
      _editing = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final response = await _repo.saveCrm({..._draft});
      if (!mounted) return;
      final next = _extractSettings(response, _draft);
      setState(() {
        _saved = next;
        _draft = Map<String, bool>.from(next);
        _editing = false;
      });
      showSnack(context, 'Duplicate mobile number settings saved.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!staffPermissions(context).isSuperAdmin) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }

    final c = context.panel;
    final loaded = _saved != null;
    final values = _editing ? _draft : (_saved ?? _draft);

    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SettingsSubheading(
                  'Duplicate Mobile Numbers',
                  icon: Icons.copy_all_rounded,
                  color: c.action,
                ),
              ),
              const SizedBox(width: 8),
              if (!_editing)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.action,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: loaded && !_saving ? _startEdit : null,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit'),
                )
              else ...[
                OutlinedButton(
                  onPressed: _saving ? null : _cancelEdit,
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.action,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_outlined, size: 16),
                  label: const Text('Save'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (!loaded && _error != null)
            MessageView.error(_error!, onRetry: _load)
          else if (!loaded)
            const Padding(padding: EdgeInsets.all(20), child: LoadingView())
          else
            for (var i = 0; i < duplicateRuleSpecs.length; i++) ...[
              if (i > 0) Divider(height: 24, color: c.borderSubtle),
              _DuplicateRuleRow(
                spec: duplicateRuleSpecs[i],
                enabled: values[duplicateRuleSpecs[i].key] ?? false,
                editable: _editing && !_saving,
                onChanged: (v) => setState(() => _draft = {..._draft, duplicateRuleSpecs[i].key: v}),
              ),
            ],
        ],
      ),
    );
  }
}

class _DuplicateRuleRow extends StatelessWidget {
  const _DuplicateRuleRow({
    required this.spec,
    required this.enabled,
    required this.editable,
    required this.onChanged,
  });

  final DuplicateRuleSpec spec;
  final bool enabled;
  final bool editable;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    spec.label,
                    style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    spec.description,
                    style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Pill(enabled ? 'Allowed' : 'Blocked', color: enabled ? c.success : c.danger, dense: true),
                const SizedBox(width: 4),
                Switch.adaptive(
                  value: enabled,
                  activeThumbColor: c.action,
                  onChanged: editable ? onChanged : null,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        SettingsBanner(
          enabled ? spec.allowedBanner : spec.blockedBanner,
          icon: enabled ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
          color: enabled ? c.warning : c.info,
        ),
      ],
    );
  }
}

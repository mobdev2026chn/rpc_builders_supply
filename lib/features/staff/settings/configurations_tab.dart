import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'settings_repository.dart';
import 'settings_widgets.dart';

/// Factory defaults of the web's Configurations page (`R5`). The page starts
/// from these on every visit; "Save Changes" keeps nothing on the server.
Json defaultConfigurations() => jsonDecode(jsonEncode(_defaults)) as Json;

const _defaults = {
  'crm': {
    'slaMinutes': 15,
    'defaultAssignee': 'Arun Kumar',
    'leadScoreRules': {'hasMobile': 20, 'hasBudgetAbove3Lakh': 30, 'isIndiaMARTorFB': 25, 'hasLocationInTN': 15},
    'leadStages': [
      {'id': 'new', 'name': 'New Inquiry', 'winProb': 10},
      {'id': 'contacted', 'name': 'Contacted', 'winProb': 30},
      {'id': 'quoted', 'name': 'Quotation Sent', 'winProb': 55},
      {'id': 'negotiation', 'name': 'Negotiation', 'winProb': 75},
      {'id': 'won', 'name': 'Won', 'winProb': 100},
      {'id': 'lost', 'name': 'Lost', 'winProb': 0},
    ],
    'enabledSources': {
      'IndiaMART': true,
      'Facebook': true,
      'Website': true,
      'WhatsApp': true,
      'WalkIn': false,
      'Referral': true,
    },
  },
  'inventory': {'defaultUom': 'tons', 'lowStockThresholdPercent': 15},
  'vendor': {
    'ratingWeights': {'pricing': 40, 'deliverySpeed': 30},
    'transportRatePerKm': 12,
  },
  'billing': {'gstRateStandard': 18, 'quotePrefix': 'QUO-2026-'},
  'company': {
    'companyName': 'RPC Builders & Infrastructure Pvt Ltd',
    'gstin': '33AABCK1234F1Z5',
    'supportPhone': '+91 98427 76060',
    'registeredAddress': 'No. 42, SIDCO Industrial Estate, Kurichi, Coimbatore, Tamil Nadu - 641021',
  },
};

/// (id, label, description, icon) — the web's category list (`p4e`).
const configCategories = [
  ('crm', 'CRM & Sales', 'Lead stages, SLA timers, scoring rules & sources', Icons.groups_outlined),
  ('inventory', 'Inventory & Materials', 'Stock units, reorder points & alert thresholds', Icons.shopping_bag_outlined),
  ('vendor', 'Vendors & Transport', 'Rating weights, payment terms & mileage rates', Icons.local_shipping_outlined),
  ('billing', 'Billing & GST Taxes', 'GST slabs, quotation prefixes & validity', Icons.local_offer_outlined),
  ('company', 'Company Profile', 'Legal name, GSTIN, address & support lines', Icons.domain_rounded),
  ('security', 'Security & Roles', 'Role permissions, API keys & webhooks', Icons.shield_outlined),
];

/// (key, label, description, default points) — AI lead scoring rows.
const leadScoreRows = [
  ('hasMobile', 'Valid Mobile Number', 'Provided 10-digit mobile contact', 20),
  ('hasBudgetAbove3Lakh', 'Project Budget > ₹3 Lakhs', 'Commercial bulk material buyer', 30),
  ('isIndiaMARTorFB', 'IndiaMART or Facebook Source', 'High intent verified lead channel', 25),
  ('hasLocationInTN', 'Delivery Location in Tamil Nadu', 'Within plant dispatch radius', 15),
];

const _uoms = {
  'tons': 'Tons (Metric)',
  'bags': 'Bags (50 kg)',
  'cu.m': 'Cubic Meters (cu.m)',
  'loads': 'Tipper Loads (16T / 25T)',
  'nos': 'Pieces / Numbers',
};

/// antd InputNumber with `onChange(v => set(v || fallback))`: an empty or
/// zero entry falls back; others are clamped to [min, max].
num configNumber(String text, {required num fallback, num min = 0, num? max}) {
  final n = num.tryParse(text.trim());
  if (n == null || n == 0) return fallback;
  if (n < min) return min;
  if (max != null && n > max) return max;
  return n;
}

/// Configurations tab (web `B5`): the server-backed duplicate-lead switch
/// (SuperAdmin only) and the page's workflow settings.
class ConfigurationsTab extends StatefulWidget {
  const ConfigurationsTab({super.key});

  @override
  State<ConfigurationsTab> createState() => _ConfigurationsTabState();
}

class _ConfigurationsTabState extends State<ConfigurationsTab> with AutomaticKeepAliveClientMixin {
  static const _storageKey = 'erp_configurations';

  Json _config = defaultConfigurations();
  String _category = 'crm';
  bool _saving = false;

  /// Rebuilds the fields after a reset.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty || !mounted) return;
      final saved = asJson(jsonDecode(raw));
      final base = defaultConfigurations();
      for (final entry in saved.entries) {
        final existing = base[entry.key];
        if (existing is Map && entry.value is Map) {
          base[entry.key] = {...asJson(existing), ...asJson(entry.value)};
        } else {
          base[entry.key] = entry.value;
        }
      }
      setState(() {
        _config = base;
        _generation++;
      });
    } catch (_) {}
  }

  @override
  bool get wantKeepAlive => true;

  Json _section(String key) => asJson(_config[key]);

  void _set(String section, String key, Object? value) =>
      setState(() => _config = {..._config, section: {..._section(section), key: value}});

  void _setNested(String section, String group, String key, Object? value) {
    final s = _section(section);
    _set(section, group, {...asJson(s[group]), key: value});
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(_config));
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    setState(() => _saving = false);
    showSnack(context, 'Configurations saved successfully!');
  }

  Future<void> _reset() async {
    final ok = await confirmAction(
      context,
      title: 'Reset All Configurations',
      message: 'Reset all configurations to factory system defaults?',
      confirmLabel: 'Reset',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_storageKey);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _config = defaultConfigurations();
      _generation++;
    });
    showSnack(context, 'All configurations reset to defaults.');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final category = configCategories.firstWhere((x) => x.$1 == _category);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
      children: [
        Text(
          'System Configurations & Workflows',
          style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
        ),
        const SizedBox(height: 4),
        Text(
          'Customize CRM lead routing, scoring algorithms, thresholds, and operational rules',
          style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reset Defaults'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save Changes'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ChipFilterBar(
          options: [for (final x in configCategories) x.$1],
          selected: _category,
          labelOf: (id) => configCategories.firstWhere((x) => x.$1 == id).$2,
          onSelected: (id) => setState(() => _category = id),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 10),
          child: Row(
            children: [
              Icon(category.$4, size: 16, color: c.textMuted),
              const SizedBox(width: 6),
              Expanded(child: Text(category.$3, style: AppFonts.panel(size: 12, color: c.textMuted))),
            ],
          ),
        ),
        KeyedSubtree(
          key: ValueKey('$_category-$_generation'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _categoryCards(c)),
        ),
      ],
    );
  }

  List<Widget> _categoryCards(PanelColors c) {
    switch (_category) {
      case 'crm':
        final crm = _section('crm');
        final score = asJson(crm['leadScoreRules']);
        final stages = asJsonList(crm['leadStages']);
        final sources = asJson(crm['enabledSources']);
        return [
          const LeadDuplicateCard(),
          _Card(
            title: 'Response SLA & Auto Follow-up Automation',
            icon: Icons.schedule_rounded,
            iconColor: const Color(0xFF2563EB),
            subtitle: 'Control response timer alerts and automated telecaller reminders',
            children: [
              _NumberInput(
                label: 'Target Response SLA (Minutes)',
                value: numOr(crm, const ['slaMinutes']),
                suffix: 'min',
                help: 'Shows alert on dashboard if lead is unattended past this window.',
                parse: (t) => configNumber(t, fallback: 15, min: 1, max: 120),
                onChanged: (v) => _set('crm', 'slaMinutes', v),
              ),
              _TextInput(
                label: 'Default Fallback Sales Assignee',
                value: str(crm, const ['defaultAssignee']),
                hint: 'Enter assignee name',
                icon: Icons.person_outline_rounded,
                help: 'Assigned when no matching workflow rule applies.',
                onChanged: (v) => _set('crm', 'defaultAssignee', v),
              ),
            ],
          ),
          _Card(
            title: 'AI Lead Scoring Engine Point Allocation (0-100)',
            icon: Icons.local_fire_department_outlined,
            iconColor: const Color(0xFFF59E0B),
            subtitle: 'Assign weights for buyer attributes to prioritize workable high-intent deals',
            children: [
              for (final (key, label, desc, def) in leadScoreRows)
                _RowInput(
                  label: label,
                  description: desc,
                  value: score[key] is num ? score[key] as num : def,
                  suffix: 'pts',
                  parse: (t) => (num.tryParse(t.trim()) ?? 0).clamp(0, 100),
                  onChanged: (v) => _setNested('crm', 'leadScoreRules', key, v),
                ),
            ],
          ),
          _Card(
            title: 'Lead Stages & Pipeline Win Probability (%)',
            icon: Icons.inventory_2_outlined,
            iconColor: const Color(0xFF8B5CF6),
            subtitle: 'Defines deal lifecycle stages and weighted revenue forecast calculation',
            children: [
              for (final stage in stages)
                _RowInput(
                  label: str(stage, const ['name']),
                  value: numOr(stage, const ['winProb']),
                  suffix: '%',
                  parse: (t) => (num.tryParse(t.trim()) ?? 0).clamp(0, 100),
                  onChanged: (v) => _set('crm', 'leadStages', [
                    for (final s in stages)
                      s['id'] == stage['id'] ? {...s, 'winProb': v} : s,
                  ]),
                ),
            ],
          ),
          _Card(
            title: 'Active Ingest Channels & Forms',
            icon: Icons.sync_rounded,
            iconColor: const Color(0xFF059669),
            subtitle: 'Enable or disable inbound lead capture sources',
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in sources.keys)
                    _SourceToggle(
                      name: name,
                      on: sources[name] == true,
                      onTap: () => _setNested('crm', 'enabledSources', name, sources[name] != true),
                    ),
                ],
              ),
            ],
          ),
        ];
      case 'inventory':
        final inv = _section('inventory');
        return [
          _Card(
            title: 'Material Units & Stock Thresholds',
            icon: Icons.shopping_bag_outlined,
            iconColor: const Color(0xFF2563EB),
            subtitle: 'Configure default units and low stock notifications',
            children: [
              PanelDropdown<String>(
                label: 'Default Stock Unit (UOM)',
                value: str(inv, const ['defaultUom']),
                items: _uoms.keys.toList(),
                itemLabel: (k) => _uoms[k]!,
                onChanged: (v) => _set('inventory', 'defaultUom', v),
              ),
              _NumberInput(
                label: 'Low Stock Alert Threshold (%)',
                value: numOr(inv, const ['lowStockThresholdPercent']),
                suffix: '%',
                parse: (t) => configNumber(t, fallback: 15, min: 1, max: 100),
                onChanged: (v) => _set('inventory', 'lowStockThresholdPercent', v),
              ),
            ],
          ),
        ];
      case 'vendor':
        final vendor = _section('vendor');
        final weights = asJson(vendor['ratingWeights']);
        return [
          _Card(
            title: 'Vendor Evaluation & Mileage Rates',
            icon: Icons.local_shipping_outlined,
            iconColor: const Color(0xFF0D9488),
            subtitle: 'Settings for vendor rating formula and delivery transport costs',
            children: [
              _NumberInput(
                label: 'Pricing Weight (%)',
                value: numOr(weights, const ['pricing']),
                suffix: '%',
                parse: (t) => configNumber(t, fallback: 40, max: 100),
                onChanged: (v) => _setNested('vendor', 'ratingWeights', 'pricing', v),
              ),
              _NumberInput(
                label: 'Delivery Speed Weight (%)',
                value: numOr(weights, const ['deliverySpeed']),
                suffix: '%',
                parse: (t) => configNumber(t, fallback: 30, max: 100),
                onChanged: (v) => _setNested('vendor', 'ratingWeights', 'deliverySpeed', v),
              ),
              _NumberInput(
                label: 'Transport Rate (₹/km)',
                value: numOr(vendor, const ['transportRatePerKm']),
                suffix: '₹/km',
                decimal: true,
                parse: (t) => configNumber(t, fallback: 12),
                onChanged: (v) => _set('vendor', 'transportRatePerKm', v),
              ),
            ],
          ),
        ];
      case 'billing':
        final billing = _section('billing');
        return [
          _Card(
            title: 'GST Tax Slabs & Quotation Numbering',
            icon: Icons.local_offer_outlined,
            iconColor: const Color(0xFF059669),
            subtitle: 'Standard tax calculations and invoice prefixes',
            children: [
              _NumberInput(
                label: 'Standard GST Slab (%)',
                value: numOr(billing, const ['gstRateStandard']),
                suffix: '%',
                parse: (t) => configNumber(t, fallback: 18, max: 28),
                onChanged: (v) => _set('billing', 'gstRateStandard', v),
              ),
              _TextInput(
                label: 'Quotation Prefix',
                value: str(billing, const ['quotePrefix']),
                hint: 'e.g. QUO-2026-',
                onChanged: (v) => _set('billing', 'quotePrefix', v),
              ),
            ],
          ),
        ];
      case 'company':
        final company = _section('company');
        return [
          _Card(
            title: 'RPC Company Profile & GST Details',
            icon: Icons.domain_rounded,
            iconColor: const Color(0xFF2563EB),
            subtitle: 'Printed on quotations, dispatch notes, and invoices',
            children: [
              _TextInput(
                label: 'Company Legal Name',
                value: str(company, const ['companyName']),
                hint: 'Enter company legal name',
                onChanged: (v) => _set('company', 'companyName', v),
              ),
              _TextInput(
                label: 'GSTIN Number',
                value: str(company, const ['gstin']),
                hint: '33AABCK1234F1Z5',
                mono: true,
                onChanged: (v) => _set('company', 'gstin', v),
              ),
              _TextInput(
                label: 'Support Phone',
                value: str(company, const ['supportPhone']),
                hint: '+91 98427 76060',
                icon: Icons.language_rounded,
                keyboard: TextInputType.phone,
                onChanged: (v) => _set('company', 'supportPhone', v),
              ),
              _TextInput(
                label: 'Registered Office Address',
                value: str(company, const ['registeredAddress']),
                hint: 'Street, locality, city, pincode',
                maxLines: 3,
                onChanged: (v) => _set('company', 'registeredAddress', v),
              ),
            ],
          ),
        ];
      default:
        return [
          _Card(
            title: 'Security, RBAC & API Webhooks',
            icon: Icons.shield_outlined,
            iconColor: const Color(0xFFDC2626),
            subtitle: 'Manage integration credentials and access privileges',
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.bgMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ERP Webhook Signature Key',
                      style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: c.bgCard,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: c.border),
                      ),
                      child: SelectableText(
                        'whsec_884920194829104_rpc_prod_active_live',
                        style: AppFonts.mono(size: 11, color: c.textPrimary),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Used to sign all outbound webhooks to third-party endpoints.',
                      style: AppFonts.panel(size: 11, color: c.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ];
    }
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.title,
    required this.icon,
    required this.iconColor,
    required this.subtitle,
    required this.children,
  });

  final String title;
  final IconData icon;
  final Color iconColor;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSubheading(title, icon: icon, color: iconColor),
          const SizedBox(height: 4),
          Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
          for (final child in children) ...[const SizedBox(height: 12), child],
        ],
      ),
    );
  }
}

/// A labelled number field; [parse] turns the typed text into the stored
/// value, and the field shows that value again once it loses focus.
class _NumberInput extends StatefulWidget {
  const _NumberInput({
    required this.label,
    required this.value,
    required this.parse,
    required this.onChanged,
    this.suffix,
    this.help,
    this.decimal = false,
    this.compact = false,
  });

  final String label;
  final num value;
  final num Function(String text) parse;
  final ValueChanged<num> onChanged;
  final String? suffix;
  final String? help;
  final bool decimal;
  final bool compact;

  @override
  State<_NumberInput> createState() => _NumberInputState();
}

class _NumberInputState extends State<_NumberInput> {
  late final _controller = TextEditingController(text: _text(widget.value));
  final _focus = FocusNode();

  static String _text(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _controller.text = _text(widget.value);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final field = TextField(
      controller: _controller,
      focusNode: _focus,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(widget.decimal ? r'[0-9.]' : r'[0-9]'))],
      textAlign: widget.compact ? TextAlign.center : TextAlign.start,
      decoration: InputDecoration(
        isDense: widget.compact,
        labelText: widget.compact ? null : widget.label,
        suffixText: widget.suffix,
      ),
      onChanged: (t) => widget.onChanged(widget.parse(t)),
    );
    if (widget.compact) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        field,
        if (widget.help != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(widget.help!, style: AppFonts.panel(size: 11, color: c.textMuted)),
          ),
      ],
    );
  }
}

/// Label and description on the left, a small number field on the right.
class _RowInput extends StatelessWidget {
  const _RowInput({
    required this.label,
    required this.value,
    required this.suffix,
    required this.parse,
    required this.onChanged,
    this.description,
  });

  final String label;
  final String? description;
  final num value;
  final String suffix;
  final num Function(String text) parse;
  final ValueChanged<num> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: c.bgMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary)),
                if (description != null)
                  Text(description!, style: AppFonts.panel(size: 11, color: c.textMuted)),
              ],
            ),
          ),
          SizedBox(
            width: 92,
            child: _NumberInput(
              label: label,
              value: value,
              suffix: suffix,
              compact: true,
              parse: parse,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _TextInput extends StatefulWidget {
  const _TextInput({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.icon,
    this.help,
    this.maxLines = 1,
    this.mono = false,
    this.keyboard,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final IconData? icon;
  final String? help;
  final int maxLines;
  final bool mono;
  final TextInputType? keyboard;

  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          maxLines: widget.maxLines,
          keyboardType: widget.keyboard,
          style: widget.mono ? AppFonts.mono(size: 14, color: c.textPrimary) : null,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            prefixIcon: widget.icon == null ? null : Icon(widget.icon, size: 20),
          ),
          onChanged: widget.onChanged,
        ),
        if (widget.help != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(widget.help!, style: AppFonts.panel(size: 11, color: c.textMuted)),
          ),
      ],
    );
  }
}

/// One ingest channel: tap to switch it ON / OFF.
class _SourceToggle extends StatelessWidget {
  const _SourceToggle({required this.name, required this.on, required this.onTap});
  final String name;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    const blue = Color(0xFF1E40AF);
    return Material(
      color: on ? const Color(0xFF2563EB).withValues(alpha: c.isDark ? 0.2 : 0.08) : c.bgMuted,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: on ? const Color(0xFF93C5FD) : c.borderSubtle),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                style: AppFonts.panel(
                  size: 12.5,
                  weight: FontWeight.w700,
                  color: on ? (c.isDark ? const Color(0xFF93C5FD) : blue) : c.textMuted,
                ),
              ),
              const SizedBox(width: 8),
              Pill(on ? 'ON' : 'OFF', color: on ? const Color(0xFF2563EB) : c.textMuted, dense: true),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Lead duplicate mobile numbers (web `l4e`) — SuperAdmin only, PUT /settings/crm
// ═══════════════════════════════════════════════════════════════════════════

class LeadDuplicateCard extends StatefulWidget {
  const LeadDuplicateCard({super.key});

  @override
  State<LeadDuplicateCard> createState() => _LeadDuplicateCardState();
}

class _LeadDuplicateCardState extends State<LeadDuplicateCard> {
  late final SettingsRepository _repo = SettingsRepository.of(context);
  bool? _enabled;
  Object? _error;
  bool _saving = false;
  bool _started = false;

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final s = await _repo.crm();
      if (mounted) setState(() => _enabled = s['allowDuplicateLeads'] == true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _toggle(bool value) async {
    setState(() => _saving = true);
    try {
      final saved = await _repo.saveCrm({'allowDuplicateLeads': value});
      if (!mounted) return;
      setState(
        () => _enabled = saved.containsKey('allowDuplicateLeads') ? saved['allowDuplicateLeads'] == true : value,
      );
      showSnack(
        context,
        value
            ? 'Duplicate leads allowed — a mobile number already used by a lead or customer can be used again.'
            : 'Duplicate leads blocked — a mobile number already used by a lead or customer cannot be used for a new '
                  'lead.',
      );
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only a SuperAdmin sees (and loads) this card.
    if (!staffPermissions(context).isSuperAdmin) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    final c = context.panel;
    final enabled = _enabled;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSubheading('Lead Duplicate Mobile Numbers', icon: Icons.copy_all_rounded, color: c.action),
          const SizedBox(height: 12),
          if (enabled == null && _error != null)
            MessageView.error(_error!, onRetry: _load)
          else if (enabled == null)
            const Padding(padding: EdgeInsets.all(20), child: LoadingView())
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Allow Duplicate Leads',
                        style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'When ON, a new lead can use a mobile number that already belongs to another lead or a '
                        'customer. When OFF, that lead is not created.',
                        style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  children: [
                    Pill(enabled ? 'Allowed' : 'Blocked', color: enabled ? c.success : c.danger, dense: true),
                    _saving
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          )
                        : Switch.adaptive(value: enabled, activeThumbColor: c.action, onChanged: _toggle),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            SettingsBanner(
              enabled
                  ? 'Duplicates allowed: the same mobile number can be used for more than one lead.'
                  : 'Duplicates blocked: Add Lead, lead edits and Excel import reject a mobile number already used by '
                        'a lead or customer.',
              icon: enabled ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
              color: enabled ? c.warning : c.info,
            ),
          ],
        ],
      ),
    );
  }
}

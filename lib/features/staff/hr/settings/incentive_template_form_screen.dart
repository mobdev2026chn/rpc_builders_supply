import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/json.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../widgets/panel_form.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'hr_settings_models.dart';
import 'hr_settings_widgets.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Create / Edit Incentive Template (web: AddIncentive.jsx at
// /admin/erp/hr/salary/incentives/new and /:id/edit).
// ═══════════════════════════════════════════════════════════════════════════

const _defaultLeadSources = [
  'whatsapp',
  'indiamart',
  'facebook',
  'website',
  'direct',
  'referel',
  'live_marketing',
];

const _customerTypeGroups = <String, List<String>>{
  'Individual': ['Mesthri', 'Engineer', 'Contractors', 'End user'],
  'Company': ['Manufacturers', 'Traders', 'Transport', 'Builders'],
};

final _monthFmt = DateFormat('MMM yyyy');

class IncentiveTemplateFormScreen extends StatefulWidget {
  const IncentiveTemplateFormScreen({super.key, this.incentiveId});

  /// Null when creating a new Incentive Template.
  final String? incentiveId;

  @override
  State<IncentiveTemplateFormScreen> createState() => _IncentiveTemplateFormScreenState();
}

class _IncentiveTemplateFormScreenState extends State<IncentiveTemplateFormScreen> {
  final _form = GlobalKey<FormState>();

  bool _loading = true;
  bool _saving = false;
  Object? _loadError;

  Json? _editingRecord;
  List<Employee> _employees = const [];
  List<IncentiveSettingItem> _settings = defaultIncentiveSettings;
  List<Json> _productCategories = defaultIncentiveCategories;
  List<(String value, String label)> _leadSources = [
    for (final s in _defaultLeadSources) (s, _formatSourceLabel(s)),
  ];

  final _incentiveId = TextEditingController();
  final _templateName = TextEditingController();
  final _periodDays = TextEditingController(text: '45');
  final _rewardBonusAmount = TextEditingController();
  final _rewardTourDetails = TextEditingController();
  final _description = TextEditingController();
  final _remarks = TextEditingController();

  DateTime _incentiveMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String? _approvedBy;
  List<String> _assignedEmployees = [];
  List<String> _selectedTypes = [];
  String _rewardType = 'None';

  /// Breakdown rows per Incentive Type.
  final Map<String, List<Json>> _rowsByType = {};

  /// Customer type targets per Incentive Type: `{customerType, targetCount}`.
  final Map<String, List<Json>> _customerTargetsByType = {};

  /// Selected product category key waiting to be added per type.
  final Map<String, String?> _pendingProductByType = {};

  bool get _isEdit => widget.incentiveId != null && widget.incentiveId!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    for (final c in [
      _incentiveId,
      _templateName,
      _periodDays,
      _rewardBonusAmount,
      _rewardTourDetails,
      _description,
      _remarks,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _formatSourceLabel(String value) {
    final trimmed = value.trim();
    if (trimmed == 'live_marketing') return 'Live Marketing';
    if (trimmed == 'referel') return 'Referral';
    return trimmed
        .split(RegExp(r'[_\s-]+'))
        .where((s) => s.isNotEmpty)
        .map((s) => '${s[0].toUpperCase()}${s.substring(1)}')
        .join(' ');
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final repo = HrRepository.of(context);
      final employeesFuture = repo.employees().catchError((_) => <Employee>[]);
      final settingsFuture = repo.incentiveSettings().catchError((_) => <String, dynamic>{});
      final categoriesFuture = repo.websiteCategories().catchError((_) => <Json>[]);
      final leadEnumsFuture = repo.leadEnums().catchError((_) => <String, dynamic>{});
      final agentsFuture = repo.activeAgents().catchError((_) => <Json>[]);
      final listFuture = _isEdit ? Future.value(<Json>[]) : repo.incentives().catchError((_) => <Json>[]);
      final detailFuture = _isEdit ? repo.incentiveById(widget.incentiveId!) : Future.value(<String, dynamic>{});

      final results = await Future.wait([
        employeesFuture,
        settingsFuture,
        categoriesFuture,
        leadEnumsFuture,
        agentsFuture,
        listFuture,
        detailFuture,
      ]);

      if (!mounted) return;
      _employees = results[0] as List<Employee>;
      _settings = normalizeIncentiveSettings(results[1]);

      final rawCats = results[2] as List<Json>;
      _productCategories = _buildProductCategories(rawCats);
      _leadSources = _buildLeadSources(results[3] as Json, results[4] as List<Json>);

      if (_isEdit) {
        final detail = results[6] as Json;
        final rec = detail['data'] is Map ? asJson(detail['data']) : detail;
        _hydrateEditingRecord(rec);
      } else {
        final list = results[5] as List<Json>;
        _hydrateNewRecord(list);
      }

      setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  List<Json> _buildProductCategories(List<Json> apiList) {
    final seen = <String>{};
    final out = <Json>[];
    for (final c in apiList) {
      final name = jsText(jsOr(c['name'], jsOr(c['title'], c['Title']))).trim();
      if (name.isEmpty || seen.contains(name.toLowerCase())) continue;
      seen.add(name.toLowerCase());
      final key = jsText(
        jsOr(c['_id'], jsOr(c['id'], c['slug'])),
      );
      out.add({
        'key': key.isNotEmpty ? key : name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_'),
        'category': name,
        'unit': jsTruthy(c['unit']) ? '${c['unit']}' : 'Units',
        'unitRate': jsNum(c['unitRate']).isNaN ? 0 : jsNum(c['unitRate']),
        'profitPerUnit': jsNum(c['profitPerUnit']).isNaN ? 0 : jsNum(c['profitPerUnit']),
        'incentivePercent': jsNum(jsOr(c['incentivePercent'], 5)),
      });
    }
    return out.isEmpty ? [for (final c in defaultIncentiveCategories) {...c}] : out;
  }

  List<(String, String)> _buildLeadSources(Json enums, List<Json> agents) {
    final dataObj = enums['data'] is Map ? asJson(enums['data']) : enums;
    final rawSources = dataObj['sources'] is List
        ? [for (final s in dataObj['sources'] as List) '$s']
        : [..._defaultLeadSources];
    if (!rawSources.any((s) => s.trim().toLowerCase() == 'live_marketing')) {
      rawSources.add('live_marketing');
    }

    final seen = <String>{};
    final out = <(String, String)>[];
    for (final src in rawSources) {
      final val = src.trim();
      final lower = val.toLowerCase();
      if (val.isEmpty || lower == 'agent' || seen.contains(lower)) continue;
      seen.add(lower);
      out.add((val, _formatSourceLabel(val)));
    }
    for (final a in agents) {
      if (jsText(a['status']).toLowerCase() != 'active') continue;
      final id = jsText(jsOr(a['_id'], a['id']));
      if (id.isEmpty) continue;
      final code = jsTruthy(a['agentId']) ? '[${a['agentId']}]' : jsText(jsOr(a['agentName'], 'Agent'));
      out.add(('agent:$id', code));
    }
    return out;
  }

  void _hydrateNewRecord(List<Json> existingList) {
    var maxNum = 0;
    for (final item in existingList) {
      final m = RegExp(r'^INC-(\d+)$', caseSensitive: false).firstMatch(jsText(item['incentiveId']));
      if (m != null) {
        final n = int.tryParse(m[1]!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    _incentiveId.text = 'INC-${'${maxNum + 1}'.padLeft(3, '0')}';
    final enabled = _settings.where((s) => s.enabled).toList();
    final defaultType = (enabled.isNotEmpty ? enabled : _settings).first.type;
    _selectedTypes = [defaultType];
    _rowsByType[defaultType] = [];
    _customerTargetsByType[defaultType] = [];
    _periodDays.text = '45';
    _rewardType = 'None';
  }

  void _hydrateEditingRecord(Json rec) {
    _editingRecord = rec;
    _incentiveId.text = jsText(jsOr(rec['incentiveId'], widget.incentiveId));
    _templateName.text = jsText(rec['templateName']);
    _description.text = jsText(rec['incentiveDescription']);
    _remarks.text = jsText(rec['remarks']);
    _approvedBy = jsTruthy(rec['approvedBy']) ? '${rec['approvedBy']}' : null;
    _assignedEmployees = [
      for (final e in (rec['assignedEmployees'] is List ? rec['assignedEmployees'] as List : const [])) '$e',
    ];

    final types = rec['incentiveTypes'] is List && (rec['incentiveTypes'] as List).isNotEmpty
        ? [for (final t in rec['incentiveTypes'] as List) '$t'.trim()].where((t) => t.isNotEmpty).toList()
        : jsText(rec['incentiveType']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    _selectedTypes = types;
    for (final t in types) {
      _rowsByType[t] = [];
      _customerTargetsByType[t] = [];
    }

    final byType = rec['rowsByType'];
    final hasRowsByType = byType is Map && byType.values.any((v) => v is List && v.isNotEmpty);
    if (hasRowsByType) {
      byType.forEach((tName, list) {
        if (list is! List) return;
        final t = '$tName';
        _rowsByType.putIfAbsent(t, () => []);
        for (final item in asJsonList(list)) {
          _rowsByType[t]!.add(calculateCategoryRow({...item, 'incentiveType': t}));
        }
      });
    } else {
      final fallback = rec['categoryItems'] is List && (rec['categoryItems'] as List).isNotEmpty
          ? asJsonList(rec['categoryItems'])
          : asJsonList(rec['productBreakdown']);
      for (final item in fallback) {
        final t = jsTruthy(item['incentiveType'])
            ? '${item['incentiveType']}'
            : (types.isNotEmpty ? types.first : 'Payment Received');
        _rowsByType.putIfAbsent(t, () => []);
        _rowsByType[t]!.add(calculateCategoryRow({...item, 'incentiveType': t}));
      }
    }

    final ctByType = rec['customerTypeTargetsByType'];
    if (ctByType is Map) {
      ctByType.forEach((tName, list) {
        if (list is! List) return;
        _customerTargetsByType['$tName'] = [
          for (final item in asJsonList(list))
            {'customerType': jsText(item['customerType']), 'targetCount': item['targetCount']},
        ];
      });
    } else if (rec['customerTypeTargets'] is List) {
      for (final item in asJsonList(rec['customerTypeTargets'])) {
        final t = jsTruthy(item['incentiveType'])
            ? '${item['incentiveType']}'
            : (types.isNotEmpty ? types.first : 'Payment Received');
        _customerTargetsByType.putIfAbsent(t, () => []);
        _customerTargetsByType[t]!.add({'customerType': jsText(item['customerType']), 'targetCount': item['targetCount']});
      }
    }

    final monthStr = jsText(rec['incentiveMonth']);
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(monthStr);
    if (m != null) {
      _incentiveMonth = DateTime(int.parse(m[1]!), int.parse(m[2]!));
    }

    final parsedDays =
        int.tryParse(jsText(rec['calculationPeriodDays'])) ??
        int.tryParse(RegExp(r'\d+').firstMatch(jsText(rec['calculationPeriod']))?[0] ?? '') ??
        45;
    _periodDays.text = '$parsedDays';
    _rewardType = jsTruthy(rec['rewardType']) ? '${rec['rewardType']}' : 'None';
    if (rec['rewardBonusAmount'] != null) {
      _rewardBonusAmount.text = jsText(rec['rewardBonusAmount']);
    }
    _rewardTourDetails.text = jsText(rec['rewardTourDetails']);
  }

  num _configuredPercentForType(String typeName) {
    final lower = typeName.trim().toLowerCase();
    for (final s in _settings) {
      if (s.type.trim().toLowerCase() == lower || s.key.trim().toLowerCase() == lower) {
        return s.percentage;
      }
    }
    return 5;
  }

  bool _isCategoryAdded(String typeName, Json candidate) {
    final rows = _rowsByType[typeName] ?? const [];
    final key = jsText(candidate['key']);
    final cat = jsText(candidate['category']).toLowerCase();
    return rows.any((r) => jsText(r['key']) == key || (cat.isNotEmpty && jsText(r['category']).toLowerCase() == cat));
  }

  void _toggleType(String typeName) {
    setState(() {
      if (_selectedTypes.contains(typeName)) {
        _selectedTypes.remove(typeName);
      } else {
        _selectedTypes.add(typeName);
        _rowsByType.putIfAbsent(typeName, () => []);
        _customerTargetsByType.putIfAbsent(typeName, () => []);
      }
    });
  }

  void _addProductToType(String typeName) {
    final productKey = _pendingProductByType[typeName];
    if (productKey == null || productKey.isEmpty) {
      showSnack(context, 'Please select a product category to add.');
      return;
    }
    final cat = _productCategories.where((p) => jsText(p['key']) == productKey).firstOrNull;
    if (cat == null) return;
    if (_isCategoryAdded(typeName, cat)) {
      showSnack(context, 'This product category is already added under this incentive type.');
      return;
    }
    final pct = _configuredPercentForType(typeName);
    final newRow = calculateCategoryRow({
      'key': cat['key'],
      'category': cat['category'],
      'unit': cat['unit'],
      'leadSources': const <String>[],
      'leadSource': '',
      'customerTypes': const <String>[],
      'customerType': '',
      'incentiveType': typeName,
      'targetUnits': null,
      'achievedUnits': null,
      'settledUnits': null,
      'unitRate': null,
      'profitPerUnit': null,
      'incentivePercent': pct,
    });
    setState(() {
      _rowsByType.putIfAbsent(typeName, () => []).add(newRow);
      _pendingProductByType[typeName] = null;
    });
  }

  void _updateRowField(String typeName, int index, String field, Object? value) {
    setState(() {
      final list = _rowsByType[typeName] ?? [];
      if (index < 0 || index >= list.length) return;
      list[index] = calculateCategoryRow({...list[index], field: value, 'incentiveType': typeName});
    });
  }

  Future<void> _pickMonth() async {
    var year = _incentiveMonth.year;
    var month = _incentiveMonth.month;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text('Incentive Month', style: AppFonts.panel(size: 16, weight: FontWeight.w700)),
          content: SizedBox(
            width: 300,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => setDialog(() => year--),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text('$year', style: AppFonts.panel(size: 16, weight: FontWeight.w700)),
                    IconButton(
                      onPressed: () => setDialog(() => year++),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var m = 1; m <= 12; m++)
                      ChoiceChip(
                        label: Text(DateFormat('MMM').format(DateTime(year, m))),
                        selected: month == m,
                        onSelected: (_) => setDialog(() => month = m),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(DateTime(year, month)),
              child: const Text('Select'),
            ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _incentiveMonth = picked);
  }

  Future<void> _pickMulti({
    required String title,
    required List<(String value, String label)> options,
    required List<String> selected,
    required ValueChanged<List<String>> onChanged,
  }) async {
    final next = {...selected};
    var search = '';
    final ok = await showPanelSheet<bool>(
      context,
      title: title,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final filtered = options.where((o) {
            if (search.trim().isEmpty) return true;
            return o.$2.toLowerCase().contains(search.trim().toLowerCase());
          }).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Search...',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                ),
                onChanged: (v) => setSheet(() => search = v),
              ),
              const SizedBox(height: 10),
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text('No matches found', textAlign: TextAlign.center, style: AppFonts.panel(size: 13)),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final opt = filtered[i];
                      final checked = next.contains(opt.$1);
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: checked,
                        title: Text(opt.$2, style: AppFonts.panel(size: 13)),
                        onChanged: (v) => setSheet(() {
                          if (v == true) {
                            next.add(opt.$1);
                          } else {
                            next.remove(opt.$1);
                          }
                        }),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: Text('Done (${next.length})'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    if (ok == true && mounted) {
      setState(() => onChanged(next.toList()));
    }
  }

  Json _summaryTotals() {
    final flattened = [for (final t in _selectedTypes) ...(_rowsByType[t] ?? const <Json>[])];
    final totals = calculateIncentiveTotals(flattened);
    final bonus = _rewardType == 'Bonus' ? (double.tryParse(_rewardBonusAmount.text.trim()) ?? 0) : 0.0;
    final safeBonus = bonus < 0 ? 0.0 : bonus;
    return {
      ...totals,
      'rewardBonusAmount': safeBonus,
      'targetIncentiveAmount': roundTo((totals['targetIncentiveAmount'] as num).toDouble() + safeBonus, 2),
      'incentiveAmount': roundTo((totals['incentiveAmount'] as num).toDouble() + safeBonus, 2),
    };
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    if (_selectedTypes.isEmpty) {
      showSnack(context, 'Please select at least one incentive type.');
      return;
    }

    final flattenedRows = <Json>[
      for (final t in _selectedTypes)
        for (final row in _rowsByType[t] ?? const <Json>[]) {...row, 'incentiveType': t},
    ];
    if (flattenedRows.isEmpty) {
      showSnack(context, 'Please enter at least one breakdown entry to calculate incentives.');
      return;
    }

    final filteredRowsByType = <String, List<Json>>{};
    final filteredCustomerTargetsByType = <String, List<Json>>{};
    final flattenedCustomerTargets = <Json>[];
    final focusCustomerTypes = <String>{};

    for (final t in _selectedTypes) {
      filteredRowsByType[t] = [
        for (final r in _rowsByType[t] ?? const <Json>[]) calculateCategoryRow({...r, 'incentiveType': t}),
      ];
      final ctList = [
        for (final item in _customerTargetsByType[t] ?? const <Json>[])
          {
            'customerType': item['customerType'],
            'targetCount': (num.tryParse('${item['targetCount'] ?? 0}') ?? 0).clamp(0, 1 << 30),
          },
      ];
      filteredCustomerTargetsByType[t] = ctList;
      for (final item in ctList) {
        final ctName = jsText(item['customerType']);
        if (ctName.isNotEmpty) focusCustomerTypes.add(ctName);
        flattenedCustomerTargets.add({
          'incentiveType': t,
          'customerType': ctName,
          'targetCount': item['targetCount'],
        });
      }
    }

    final totals = calculateIncentiveTotals(flattenedRows);
    final days = (int.tryParse(_periodDays.text.trim()) ?? 45).clamp(1, 365);
    final bonus = _rewardType == 'Bonus' ? ((num.tryParse(_rewardBonusAmount.text.trim()) ?? 0).clamp(0, 1 << 30)) : 0;
    final tour = _rewardType == 'Tour' ? _rewardTourDetails.text.trim() : '';
    final approver = _employees.where((e) => e.employeeId == _approvedBy).firstOrNull;
    final monthStr = '${_incentiveMonth.year}-${'${_incentiveMonth.month}'.padLeft(2, '0')}';

    final payload = <String, dynamic>{
      'incentiveId': _incentiveId.text.trim(),
      'templateName': _templateName.text.trim(),
      'isTemplate': true,
      'assignedEmployees': _assignedEmployees,
      'employeeId': '',
      'employeeName': '',
      'incentiveTypes': _selectedTypes,
      'incentiveType': _selectedTypes.join(', '),
      'rowsByType': filteredRowsByType,
      'productBreakdown': flattenedRows,
      'customerTypeTargetsByType': filteredCustomerTargetsByType,
      'customerTypeTargets': flattenedCustomerTargets,
      'focusCustomerTypes': focusCustomerTypes.toList(),
      'calculationPeriodDays': days,
      'calculationPeriod': '$days Days',
      'rewardType': _rewardType,
      'rewardBonusAmount': bonus,
      'rewardTourDetails': tour,
      'approvalStatus': jsTruthy(_editingRecord?['approvalStatus']) ? _editingRecord!['approvalStatus'] : 'Pending',
      ...totals,
      'targetIncentiveAmount': roundTo((totals['targetIncentiveAmount'] as num).toDouble() + bonus, 2),
      'incentiveAmount': roundTo((totals['incentiveAmount'] as num).toDouble() + bonus, 2),
      'incentiveMonth': monthStr,
      'approvedBy': ?_approvedBy,
      'approvedByName': approver == null ? '' : approver.name,
      'incentiveDescription': _description.text.trim(),
      'remarks': _remarks.text.trim(),
    };

    setState(() => _saving = true);
    try {
      final repo = HrRepository.of(context);
      if (_isEdit && _editingRecord != null) {
        final key = jsText(jsOr(_editingRecord!['_id'], jsOr(_editingRecord!['id'], widget.incentiveId)));
        await repo.updateIncentive(key, payload);
        if (!mounted) return;
        showSnack(context, 'Incentive template ${payload['incentiveId']} updated.');
      } else {
        await repo.createIncentive(payload);
        if (!mounted) return;
        showSnack(context, 'Incentive template ${payload['incentiveId']} submitted for Accounts verification.');
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showWebError(context, e, 'Failed to save incentive.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final availableTypes = <String>[
      for (final s in _settings.where((e) => e.enabled)) s.type,
      for (final t in _selectedTypes)
        if (!_settings.where((e) => e.enabled).any((e) => e.type.toLowerCase() == t.toLowerCase())) t,
    ];
    final employeeOptions = <(String, String)>[
      for (final e in _employees) (e.employeeId, '${e.employeeId} — ${e.name}'),
    ];
    final customerOptions = <(String, String)>[
      for (final entry in _customerTypeGroups.entries)
        for (final item in entry.value) (item, '$item (${entry.key})'),
    ];
    final summary = _summaryTotals();

    return Scaffold(
      appBar: AppBar(
        title: LiveTitle(
          Text(_isEdit ? 'Edit Incentive Template — ${jsText(jsOr(_editingRecord?['incentiveId'], widget.incentiveId))}' : 'Add Incentive Template'),
        ),
        flexibleSpace: const AppBarSkyline(),
      ),
      body: _loading
          ? const LoadingView()
          : _loadError != null
              ? MessageView.error(_loadError!, onRetry: _loadInitial)
              : Form(
                  key: _form,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
                    children: [
                      FormSection(
                        title: 'Template Details',
                        icon: Icons.emoji_events_outlined,
                        children: [
                          FieldPair(
                            SettingsTextField(controller: _incentiveId, label: 'Template ID', readOnly: true),
                            SettingsTextField(
                              controller: _templateName,
                              label: 'Incentive Template Name',
                              hint: 'e.g. Sales Executive 45-Day Overall Template',
                              requiredMessage: 'Enter incentive template name',
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Incentive Type *',
                                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final t in availableTypes)
                                    FilterChip(
                                      label: Text('$t (${numText(_configuredPercentForType(t))}%)'),
                                      selected: _selectedTypes.contains(t),
                                      onSelected: _saving ? null : (_) => _toggleType(t),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          FieldPair(
                            InkWell(
                              onTap: _saving ? null : _pickMonth,
                              borderRadius: BorderRadius.circular(12),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'Incentive Month *',
                                  prefixIcon: Icon(Icons.calendar_month_outlined, size: 20),
                                ),
                                child: Text(_monthFmt.format(_incentiveMonth), style: AppFonts.panel(size: 14)),
                              ),
                            ),
                            SettingsNumberField(
                              controller: _periodDays,
                              label: 'Calculation Period',
                              hint: '45',
                              requiredMessage: 'Enter days',
                              min: 1,
                              max: 365,
                              suffixText: 'Days',
                            ),
                          ),
                          PanelDropdown<String>(
                            label: 'Approved By',
                            hint: 'Select approver',
                            value: _approvedBy,
                            items: [for (final o in employeeOptions) o.$1],
                            itemLabel: (v) => employeeOptions.firstWhere((o) => o.$1 == v, orElse: () => (v, v)).$2,
                            onChanged: (v) => setState(() => _approvedBy = v),
                          ),
                          InkWell(
                            onTap: _saving
                                ? null
                                : () => _pickMulti(
                                    title: 'Apply to Employees',
                                    options: employeeOptions,
                                    selected: _assignedEmployees,
                                    onChanged: (v) => _assignedEmployees = v,
                                  ),
                            borderRadius: BorderRadius.circular(12),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Apply to Employees (Multi-Select)',
                                prefixIcon: Icon(Icons.group_outlined, size: 20),
                                suffixIcon: Icon(Icons.keyboard_arrow_down_rounded),
                              ),
                              child: Text(
                                _assignedEmployees.isEmpty
                                    ? 'Select employees to apply this incentive template'
                                    : '${_assignedEmployees.length} employee(s) selected',
                                style: AppFonts.panel(
                                  size: 13.5,
                                  color: _assignedEmployees.isEmpty ? c.textMuted : c.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      for (final typeName in _selectedTypes)
                        _buildTypeBreakdownSection(typeName, customerOptions),
                      FormSection(
                        title: 'Target Completion Reward (Tour / Bonus)',
                        icon: Icons.card_giftcard_rounded,
                        children: [
                          PanelDropdown<String>(
                            label: 'Tour / Bonus',
                            value: _rewardType,
                            items: const ['None', 'Bonus', 'Tour'],
                            onChanged: (v) => setState(() {
                              _rewardType = v ?? 'None';
                              if (_rewardType != 'Bonus') _rewardBonusAmount.clear();
                              if (_rewardType != 'Tour') _rewardTourDetails.clear();
                            }),
                          ),
                          if (_rewardType == 'Bonus')
                            SettingsNumberField(
                              controller: _rewardBonusAmount,
                              label: 'Bonus Amount (₹)',
                              hint: 'Enter bonus amount',
                              requiredMessage: 'Enter bonus amount',
                              min: 0,
                              decimal: false,
                            ),
                          if (_rewardType == 'Tour')
                            SettingsTextField(
                              controller: _rewardTourDetails,
                              label: 'Tour Details',
                              hint: 'Enter tour destination or details...',
                              requiredMessage: 'Enter tour details',
                            ),
                        ],
                      ),
                      FormSection(
                        title: 'Overall Incentive Summary',
                        icon: Icons.summarize_outlined,
                        children: [
                          CardFieldGrid(
                            children: [
                              CardField('Target Quantity', '${summary['totalTargetQuantity']}'),
                              CardField('Target Value', Fmt.inr(summary['totalTargetValue'] as num)),
                              CardField('Target Incentive (₹)', Fmt.inr(summary['targetIncentiveAmount'] as num)),
                            ],
                          ),
                          SettingsTextField(
                            controller: _description,
                            label: 'Incentive Description',
                            hint: 'Enter incentive description...',
                            maxLines: 2,
                          ),
                          SettingsTextField(
                            controller: _remarks,
                            label: 'Remarks',
                            hint: 'Optional remarks...',
                            maxLines: 2,
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _saving ? null : _save,
                              style: FilledButton.styleFrom(
                                backgroundColor: c.action,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(46),
                              ),
                              icon: _saving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.save_outlined, size: 18),
                              label: Text(_isEdit ? 'Update Incentive' : 'Save Incentive'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildTypeBreakdownSection(String typeName, List<(String, String)> customerOptions) {
    final c = context.panel;
    final schema = incentiveTypeFieldSchema(typeName);
    final configuredPct = _configuredPercentForType(typeName);
    final rows = _rowsByType[typeName] ?? const <Json>[];
    final customerTargets = _customerTargetsByType[typeName] ?? const <Json>[];
    final selectedCustomers = [for (final ct in customerTargets) jsText(ct['customerType'])];
    final availableProducts = [
      for (final p in _productCategories)
        if (!_isCategoryAdded(typeName, p)) (jsText(p['key']), jsText(p['category'])),
    ];

    return FormSection(
      title: '${schema.type} Breakdown (${numText(configuredPct)}%)',
      icon: Icons.analytics_outlined,
      children: [
        // Customer Type + Per-Type Target Counts
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: c.bgSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderCard),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: _saving
                    ? null
                    : () => _pickMulti(
                        title: 'Customer Type (${schema.type})',
                        options: customerOptions,
                        selected: selectedCustomers,
                        onChanged: (nextNames) {
                          final prevMap = {
                            for (final item in _customerTargetsByType[typeName] ?? const <Json>[])
                              jsText(item['customerType']): item['targetCount'],
                          };
                          _customerTargetsByType[typeName] = [
                            for (final ct in nextNames) {'customerType': ct, 'targetCount': prevMap[ct]},
                          ];
                        },
                      ),
                borderRadius: BorderRadius.circular(10),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Customer Type (${schema.type})',
                    isDense: true,
                    suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
                  ),
                  child: Text(
                    selectedCustomers.isEmpty
                        ? 'Select customer types (e.g. Mesthri, Engineer)'
                        : selectedCustomers.join(', '),
                    style: AppFonts.panel(
                      size: 13,
                      color: selectedCustomers.isEmpty ? c.textMuted : c.textPrimary,
                    ),
                  ),
                ),
              ),
              if (customerTargets.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < customerTargets.length; i++)
                      SizedBox(
                        width: 148,
                        child: TextFormField(
                          key: ValueKey('ct-$typeName-${customerTargets[i]['customerType']}'),
                          initialValue: jsText(customerTargets[i]['targetCount']),
                          keyboardType: TextInputType.number,
                          inputFormatters: [NumericInputFormatter()],
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: jsText(customerTargets[i]['customerType']),
                            hintText: 'Count',
                          ),
                          onChanged: (v) {
                            final parsed = int.tryParse(v.trim());
                            setState(() {
                              _customerTargetsByType[typeName]![i]['targetCount'] = parsed;
                            });
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        // Add Product Category row
        Row(
          children: [
            Expanded(
              child: PanelDropdown<String>(
                label: 'Product Category',
                hint: availableProducts.isEmpty ? 'All products added' : 'Select product category',
                value: _pendingProductByType[typeName],
                items: [for (final o in availableProducts) o.$1],
                itemLabel: (v) => availableProducts.firstWhere((o) => o.$1 == v, orElse: () => (v, v)).$2,
                onChanged: availableProducts.isEmpty
                    ? null
                    : (v) => setState(() => _pendingProductByType[typeName] = v),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: availableProducts.isEmpty || _saving ? null : () => _addProductToType(typeName),
              style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add'),
            ),
          ],
        ),
        if (rows.isEmpty)
          Text(
            'Select a product category above and tap "Add" for ${schema.type}.',
            style: AppFonts.panel(size: 12, color: c.textMuted),
          )
        else
          for (var i = 0; i < rows.length; i++) _buildProductRowCard(typeName, schema, i, rows[i], configuredPct),
      ],
    );
  }

  Widget _buildProductRowCard(
    String typeName,
    IncentiveTypeFieldSchema schema,
    int index,
    Json row,
    num configuredPct,
  ) {
    final c = context.panel;
    final rowKey = jsText(row['key']);
    final rowLeadSources = row['leadSources'] is List
        ? [for (final s in row['leadSources'] as List) '$s']
        : jsText(row['leadSource']).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

    return Container(
      key: ValueKey('row-$typeName-$rowKey'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.borderCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      jsText(jsOr(row['category'], schema.type)),
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    Text(jsText(row['unit']), style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _rowsByType[typeName]?.removeWhere((r) => jsText(r['key']) == rowKey);
                      }),
                icon: Icon(Icons.delete_outline_rounded, size: 19, color: c.danger),
              ),
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: _saving
                ? null
                : () => _pickMulti(
                    title: 'Lead Source — ${jsText(row['category'])}',
                    options: _leadSources,
                    selected: rowLeadSources,
                    onChanged: (nextArr) {
                      final list = _rowsByType[typeName] ?? [];
                      if (index < list.length) {
                        list[index] = calculateCategoryRow({
                          ...list[index],
                          'leadSources': nextArr,
                          'leadSource': nextArr.join(', '),
                          'incentiveType': typeName,
                        });
                      }
                    },
                  ),
            borderRadius: BorderRadius.circular(10),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Lead Source',
                isDense: true,
                suffixIcon: Icon(Icons.keyboard_arrow_down_rounded),
              ),
              child: Text(
                rowLeadSources.isEmpty ? 'Select lead source' : rowLeadSources.map(_formatSourceLabel).join(', '),
                style: AppFonts.panel(size: 12.5, color: rowLeadSources.isEmpty ? c.textMuted : c.textPrimary),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FieldPair(
            TextFormField(
              initialValue: jsText(row['targetUnits']),
              keyboardType: TextInputType.number,
              inputFormatters: [NumericInputFormatter()],
              decoration: InputDecoration(isDense: true, labelText: schema.targetLabel, hintText: 'Enter target'),
              onChanged: (v) => _updateRowField(typeName, index, 'targetUnits', v.trim().isEmpty ? null : num.tryParse(v)),
            ),
            TextFormField(
              initialValue: jsText(row['unitRate']),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [NumericInputFormatter(decimal: true)],
              decoration: InputDecoration(isDense: true, labelText: schema.rateLabel, hintText: 'Enter rate'),
              onChanged: (v) => _updateRowField(typeName, index, 'unitRate', v.trim().isEmpty ? null : num.tryParse(v)),
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            initialValue: jsText(row['profitPerUnit']),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [NumericInputFormatter(decimal: true)],
            decoration: InputDecoration(isDense: true, labelText: schema.profitLabel, hintText: 'Enter profit'),
            onChanged: (v) => _updateRowField(typeName, index, 'profitPerUnit', v.trim().isEmpty ? null : num.tryParse(v)),
          ),
          const SizedBox(height: 8),
          CardFieldGrid(
            children: [
              CardField('Target Profit', Fmt.inr(jsNum(row['targetProfit']).isNaN ? 0 : jsNum(row['targetProfit']))),
              CardField('Incentive %', '${jsText(jsOr(row['incentivePercent'], configuredPct))}%'),
              CardField('Target Incentive', Fmt.inr(jsNum(row['targetIncentive']).isNaN ? 0 : jsNum(row['targetIncentive']))),
            ],
          ),
        ],
      ),
    );
  }
}

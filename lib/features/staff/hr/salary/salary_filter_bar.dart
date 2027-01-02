import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../widgets/panel_form.dart';
import '../../widgets/staff_widgets.dart';
import '../assets/assets_models.dart';
import '../assets/assets_widgets.dart';
import 'salary_models.dart';

// ─── Reusable Paged Data Table (Web AntD Table replica) ──────────────────────

class SalaryTableCol<T> {
  const SalaryTableCol(
    this.label,
    this.builder, {
    this.width = 120,
    this.align = Alignment.centerLeft,
  });

  final String label;
  final Widget Function(T item) builder;
  final double width;
  final Alignment align;
}

class SalaryTableBlock<T> extends StatefulWidget {
  const SalaryTableBlock({
    super.key,
    required this.items,
    required this.columns,
    required this.empty,
    this.pageSize = 10,
    this.onRowTap,
    this.rowHighlight,
  });

  final List<T> items;
  final List<SalaryTableCol<T>> columns;
  final Widget empty;
  final int pageSize;
  final void Function(T item)? onRowTap;
  final bool Function(T item)? rowHighlight;

  @override
  State<SalaryTableBlock<T>> createState() => _SalaryTableBlockState<T>();
}

class _SalaryTableBlockState<T> extends State<SalaryTableBlock<T>> {
  int _page = 0;
  late int _pageSize = widget.pageSize;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final total = widget.items.length;
    if (total == 0) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: widget.empty);
    }
    final pages = (total / _pageSize).ceil();
    final page = _page.clamp(0, pages - 1);
    final start = page * _pageSize;
    final end = (start + _pageSize).clamp(0, total);
    final pageRows = widget.items.sublist(start, end);

    final headStyle = AppFonts.panel(size: 11, weight: FontWeight.w700, color: c.textMuted, letterSpacing: 0.3);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: c.bgCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.borderCard),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  color: c.bgSubtle,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (idx, col) in widget.columns.indexed)
                          Container(
                            width: col.width,
                            decoration: BoxDecoration(
                              border: idx > 0 ? Border(left: BorderSide(color: c.borderSubtle)) : null,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                            child: Align(
                              alignment: col.align,
                              child: Text(col.label.toUpperCase(), style: headStyle),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                for (var i = 0; i < pageRows.length; i++)
                  InkWell(
                    onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(pageRows[i]),
                    child: Container(
                      decoration: BoxDecoration(
                        color: widget.rowHighlight?.call(pageRows[i]) == true
                            ? const Color(0xFFFFF7ED)
                            : null,
                        border: Border(top: BorderSide(color: c.borderSubtle)),
                      ),
                      child: Row(
                        children: [
                          for (final col in widget.columns)
                            SizedBox(
                              width: col.width,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                                child: Align(
                                  alignment: col.align,
                                  child: col.builder(pageRows[i]),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text('${start + 1}-$end of $total', style: AppFonts.panel(size: 12, color: c.textMuted)),
            ),
            IconButton(
              tooltip: 'Previous page',
              visualDensity: VisualDensity.compact,
              onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded, size: 18),
            ),
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.action,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${page + 1}',
                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: Colors.white),
              ),
            ),
            IconButton(
              tooltip: 'Next page',
              visualDensity: VisualDensity.compact,
              onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
              icon: const Icon(Icons.chevron_right_rounded, size: 18),
            ),
            const SizedBox(width: 6),
            PopupMenuButton<int>(
              tooltip: 'Rows per page',
              initialValue: _pageSize,
              onSelected: (v) => setState(() {
                _pageSize = v;
                _page = 0;
              }),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 10, child: Text('10 / page')),
                PopupMenuItem(value: 20, child: Text('20 / page')),
                PopupMenuItem(value: 50, child: Text('50 / page')),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: c.bgCard,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$_pageSize / page', style: AppFonts.panel(size: 11.5, color: c.textPrimary)),
                    const SizedBox(width: 2),
                    Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: c.textMuted),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Outlined 32x32 rounded-square 3-dot action button matching `outlinedActionBtn`
/// in Web `Salary.jsx`.
Widget salaryOutlinedActionMenu({
  required BuildContext context,
  required List<PopupMenuEntry<String>> items,
  required PopupMenuItemSelected<String> onSelected,
}) {
  final c = context.panel;
  if (items.isEmpty) {
    return Text('—', style: AppFonts.panel(size: 12.5, color: c.textMuted));
  }
  return PopupMenuButton<String>(
    onSelected: onSelected,
    itemBuilder: (_) => items,
    child: Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.more_vert_rounded, size: 16, color: c.textSecondary),
    ),
  );
}

final _salaryRangeFmt = DateFormat('dd MMM yyyy');

/// Web `Salary.jsx` `FilterDataBar` + `FromToDatePicker` toolbar.
class SalaryFilterBar extends StatelessWidget {
  const SalaryFilterBar({
    super.key,
    required this.search,
    required this.onSearch,
    required this.range,
    required this.onRange,
    required this.conditionCount,
    required this.onConditions,
    required this.onReset,
  });

  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final DateTimeRange? range;
  final ValueChanged<DateTimeRange?> onRange;
  final int conditionCount;
  final VoidCallback onConditions;
  final VoidCallback onReset;

  Future<void> _pickRange(BuildContext context) async {
    final c = context.panel;
    final picked = await showModalBottomSheet<(bool, DateTimeRange?)>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: c.bgCard,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, r) in fromToPresets())
              ListTile(title: Text(label), onTap: () => Navigator.pop(ctx, (true, r))),
            ListTile(
              leading: const Icon(Icons.date_range_outlined),
              title: const Text('Custom range'),
              onTap: () async {
                final now = DateTime.now();
                final res = await showCompactDateRangePicker(
                  ctx,
                  firstDate: DateTime(now.year - 10),
                  lastDate: DateTime(now.year + 10),
                  initialRange: range,
                );
                if (!ctx.mounted || res == null) return;
                Navigator.pop(ctx, (true, res.cleared ? null : res.range));
              },
            ),
            if (range != null)
              ListTile(
                leading: Icon(Icons.close_rounded, color: c.danger),
                title: Text('Clear', style: TextStyle(color: c.danger)),
                onTap: () => Navigator.pop(ctx, (true, null)),
              ),
          ],
        ),
      ),
    );
    if (picked != null && picked.$1) onRange(picked.$2);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = conditionCount > 0;
    final r = range;
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          TextField(
            controller: search,
            onChanged: onSearch,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search employee name, ID, status...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        search.clear();
                        onSearch('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickRange(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: r == null ? c.textMuted : c.textPrimary,
                    side: BorderSide(color: r != null ? c.actionBorder : c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text(
                    r == null
                        ? 'From Date  →  To Date'
                        : '${_salaryRangeFmt.format(r.start)} → ${_salaryRangeFmt.format(r.end)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w500),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Badge(
                isLabelVisible: active,
                backgroundColor: c.action,
                label: Text('$conditionCount'),
                child: IconButton.outlined(
                  tooltip: 'Filter Data',
                  onPressed: onConditions,
                  style: IconButton.styleFrom(
                    backgroundColor: active ? c.action : null,
                    foregroundColor: active ? Colors.white : c.textSecondary,
                    side: BorderSide(color: active ? c.action : c.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.filter_alt_outlined, size: 20),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onReset,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  side: BorderSide(color: c.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Web `FilterDataBar` "Filter Data" modal for Salary Management.
Future<List<FilterCondition>?> showSalaryConditionsSheet(
  BuildContext context, {
  required List<SalaryFilterField> fields,
  required List<FilterCondition> applied,
}) {
  return showModalBottomSheet<List<FilterCondition>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _SalaryConditionsSheet(fields: fields, applied: applied),
  );
}

class _DraftCond {
  _DraftCond(this.field, this.value) : text = TextEditingController(text: value);
  String field;
  String value;
  final TextEditingController text;
}

class _SalaryConditionsSheet extends StatefulWidget {
  const _SalaryConditionsSheet({required this.fields, required this.applied});
  final List<SalaryFilterField> fields;
  final List<FilterCondition> applied;

  @override
  State<_SalaryConditionsSheet> createState() => _SalaryConditionsSheetState();
}

class _SalaryConditionsSheetState extends State<_SalaryConditionsSheet> {
  late final List<_DraftCond> _drafts = [for (final c in widget.applied) _DraftCond(c.field, c.value)];

  @override
  void dispose() {
    for (final d in _drafts) {
      d.text.dispose();
    }
    super.dispose();
  }

  SalaryFilterField _meta(String key) =>
      widget.fields.firstWhere((f) => f.key == key, orElse: () => widget.fields.first);

  void _apply() {
    Navigator.pop(context, [
      for (final d in _drafts)
        if (d.field.isNotEmpty && d.value.trim().isNotEmpty) FilterCondition(d.field, d.value),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 10, 10),
              child: Row(
                children: [
                  Icon(Icons.filter_alt_outlined, color: c.action, size: 20),
                  const SizedBox(width: 8),
                  Text('Filter Data', style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary)),
                  const SizedBox(width: 8),
                  if (_drafts.isNotEmpty)
                    Pill(
                      '${_drafts.length} ${_drafts.length == 1 ? 'filter' : 'filters'}',
                      color: tagOrange,
                      dense: true,
                    ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                children: [
                  if (_drafts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        children: [
                          Icon(Icons.filter_alt_outlined, size: 36, color: c.textMuted),
                          const SizedBox(height: 8),
                          Text(
                            'No filters added yet',
                            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Add a condition below to filter salary records',
                            textAlign: TextAlign.center,
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  for (final d in _drafts) _conditionCard(d),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _drafts.add(_DraftCond(widget.fields.first.key, ''))),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  foregroundColor: c.action,
                  backgroundColor: c.actionSoft,
                  side: BorderSide(color: c.actionBorder),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Filter Condition'),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context, const <FilterCondition>[]),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('Clear Filters', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _apply,
                        style: FilledButton.styleFrom(
                          backgroundColor: c.action,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                        label: const Text('Apply', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conditionCard(_DraftCond d) {
    final c = context.panel;
    final meta = _meta(d.field);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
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
                child: PanelDropdown<String>(
                  key: ValueKey('sal-field-${identityHashCode(d)}-${d.field}'),
                  label: 'Field',
                  value: d.field,
                  items: [for (final f in widget.fields) f.key],
                  itemLabel: (k) {
                    final f = widget.fields.firstWhere((x) => x.key == k);
                    return '${f.label} (${f.key})';
                  },
                  onChanged: (v) => setState(() {
                    d.field = v ?? d.field;
                    d.value = '';
                    d.text.clear();
                  }),
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: () => setState(() {
                  _drafts.remove(d);
                  d.text.dispose();
                }),
                icon: Icon(Icons.close_rounded, size: 18, color: c.danger),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Pill('IS', color: tagOrange, dense: true),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: meta.type == FilterFieldType.select
                ? SearchSelectField(
                    key: ValueKey('sal-val-${identityHashCode(d)}-${d.field}'),
                    label: 'Value',
                    hint: 'Select ${meta.label}',
                    title: meta.label,
                    value: d.value.isEmpty ? null : d.value,
                    options: meta.options,
                    clearable: true,
                    onChanged: (v) => setState(() => d.value = v ?? ''),
                  )
                : TextField(
                    controller: d.text,
                    onChanged: (v) => d.value = v,
                    decoration: InputDecoration(labelText: 'Value', hintText: 'Enter ${meta.label}...'),
                  ),
          ),
        ],
      ),
    );
  }
}

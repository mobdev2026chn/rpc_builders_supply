import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/staff_widgets.dart';
import 'hr_models.dart';

// Building blocks shared by the HR and Accounts screens of this module.

// ═══════════════════════════════════════════════════════════════════════════
// RecordsView — load once, search + chip filter on device, pull to refresh
// ═══════════════════════════════════════════════════════════════════════════

/// Like the shared FilterableList, but the [header] (KPI cards) receives the
/// *filtered* rows — the web pages compute their summaries after filtering —
/// and the parent can reload through a `GlobalKey<RecordsViewState<T>>`.
class RecordsView<T> extends StatefulWidget {
  const RecordsView({
    super.key,
    required this.load,
    required this.searchText,
    required this.itemBuilder,
    this.filters = const [],
    this.filterTest,
    this.filterLabel,
    this.allLabel = 'All',
    this.searchHint = 'Search…',
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyTitle = 'Nothing here yet',
    this.emptyMessage,
    this.header,
    this.noun = 'record',
    this.top,
  });

  final Future<List<T>> Function() load;
  final String Function(T item) searchText;
  final Widget Function(BuildContext context, T item, Future<void> Function() reload) itemBuilder;
  final List<String> filters;
  final bool Function(T item, String filter)? filterTest;
  final String Function(String filter)? filterLabel;
  final String allLabel;
  final String searchHint;
  final IconData emptyIcon;
  final String emptyTitle;
  final String? emptyMessage;
  final Widget Function(BuildContext context, List<T> visible, List<T> all)? header;
  final String noun;

  /// Pinned above the search field (e.g. a segmented control).
  final Widget? top;

  @override
  State<RecordsView<T>> createState() => RecordsViewState<T>();
}

class RecordsViewState<T> extends State<RecordsView<T>> {
  List<T>? _all;
  Object? _error;
  bool _loading = true;
  String _query = '';
  String? _filter;

  List<T> get all => _all ?? const [];
  List<T> get visible => _visible;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _all = data;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_all != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<T> get _visible {
    final q = _query.toLowerCase();
    return all.where((item) {
      if (_filter != null && widget.filterTest != null && !widget.filterTest!(item, _filter!)) return false;
      if (q.isEmpty) return true;
      return widget.searchText(item).toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (_all == null) {
      return Column(
        children: [
          ?widget.top,
          Expanded(
            child: _loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: reload),
          ),
        ],
      );
    }
    final items = _visible;
    final filtered = _query.isNotEmpty || _filter != null;
    return Column(
      children: [
        ?widget.top,
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: PanelSearchField(hint: widget.searchHint, onChanged: (v) => setState(() => _query = v)),
        ),
        if (widget.filters.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              children: [
                for (final f in [null, ...widget.filters])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(f == null ? widget.allLabel : (widget.filterLabel?.call(f) ?? f)),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 96),
              children: [
                if (widget.header != null) ...[
                  widget.header!(context, items, all),
                  const SizedBox(height: 10),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
                  child: Row(
                    children: [
                      Text(
                        '${items.length} ${widget.noun}${items.length == 1 ? '' : 's'}',
                        style: AppFonts.panel(size: 12.5, color: c.textMuted),
                      ),
                      const Spacer(),
                      if (_loading)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 30),
                    child: MessageView(
                      icon: widget.emptyIcon,
                      title: widget.emptyTitle,
                      message: filtered ? 'Try a different search or filter.' : widget.emptyMessage,
                    ),
                  )
                else
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    widget.itemBuilder(context, items[i], reload),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// KPI tiles
// ═══════════════════════════════════════════════════════════════════════════

class StatItem {
  const StatItem(this.label, this.value, this.icon, this.color, {this.caption, this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? caption;
  final VoidCallback? onTap;
}

/// Two-column (three on wide screens) grid of KPI tiles with an optional
/// caption line, like the web's `rpc-kpi-card` / BubbleKpiCard rows.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.items});
  final List<StatItem> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth > 640 ? 4 : 2;
        final width = (constraints.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, s) in items.indexed)
              SizedBox(
                width: width,
                child: Reveal(index: i, child: _StatTile(item: s)),
              ),
          ],
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.item});
  final StatItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: item.onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textMuted),
                ),
              ),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: c.isDark ? 0.18 : 0.1),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(item.icon, size: 14, color: item.color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              item.value,
              style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary, height: 1.1),
            ),
          ),
          if (item.caption != null) ...[
            const SizedBox(height: 2),
            Text(
              item.caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 11, color: c.textSubtle),
            ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Small pieces
// ═══════════════════════════════════════════════════════════════════════════

/// Rounded initial (or photo) avatar.
class InitialAvatar extends StatelessWidget {
  const InitialAvatar({super.key, required this.name, required this.color, this.photo = '', this.size = 40});
  final String name;
  final Color color;
  final String photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: photo.isNotEmpty
          ? AppNetworkImage(photo, fit: BoxFit.cover)
          : Center(
              child: Text(
                Fmt.initials(name),
                style: AppFonts.panel(size: size * 0.36, weight: FontWeight.w800, color: color),
              ),
            ),
    );
  }
}

/// Status pill that opens a menu of the other statuses when [onChanged] is
/// set — the mobile form of the web's EditableStatusSelect.
class StatusMenuPill extends StatelessWidget {
  const StatusMenuPill({
    super.key,
    required this.value,
    required this.options,
    required this.colorOf,
    this.onChanged,
    this.label,
  });

  final String value;
  final List<String> options;
  final Color Function(String) colorOf;
  final ValueChanged<String>? onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final color = colorOf(value);
    final pill = Pill(label ?? value, color: color, dense: true);
    if (onChanged == null) return pill;
    return PopupMenuButton<String>(
      tooltip: 'Change status',
      onSelected: (v) {
        if (v != value) onChanged!(v);
      },
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem(
            value: o,
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: colorOf(o), shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(o)),
                if (o == value) Icon(Icons.check_rounded, size: 16, color: context.panel.action),
              ],
            ),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: pill),
          Icon(Icons.arrow_drop_down_rounded, size: 18, color: color),
        ],
      ),
    );
  }
}

/// Info / warning strip.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.text, this.icon = Icons.info_outline_rounded, this.color});
  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = color ?? c.info;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: tone),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textSecondary)),
          ),
        ],
      ),
    );
  }
}

/// "Label ............ ₹1,234" line (payslip, balances).
class AmountLine extends StatelessWidget {
  const AmountLine(this.label, this.value, {super.key, this.color, this.bold = false});
  final String label;
  final String value;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppFonts.panel(
                size: 13.5,
                weight: bold ? FontWeight.w700 : FontWeight.w400,
                color: c.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: AppFonts.panel(
              size: 14,
              weight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color ?? c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// One-line meta text with an icon.
class MetaLine extends StatelessWidget {
  const MetaLine(this.icon, this.text, {super.key, this.color});
  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Icon(icon, size: 14, color: color ?? c.textSubtle),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 12, color: c.textMuted),
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Sheets
// ═══════════════════════════════════════════════════════════════════════════

class SheetAction {
  const SheetAction(this.icon, this.label, this.onTap, {this.destructive = false, this.subtitle});
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;
}

/// Bottom sheet listing row actions (the web's "⋮" dropdown).
Future<void> showActionsSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<SheetAction> actions,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) {
      final c = ctx.panel;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Text(subtitle, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                ],
              ),
            ),
            if (actions.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'View only — your role cannot change this record.',
                  style: AppFonts.panel(size: 13, color: c.textMuted),
                ),
              ),
            for (final a in actions)
              ListTile(
                leading: Icon(a.icon, color: a.destructive ? c.danger : c.action),
                title: Text(
                  a.label,
                  style: AppFonts.panel(
                    size: 14.5,
                    weight: FontWeight.w600,
                    color: a.destructive ? c.danger : c.textPrimary,
                  ),
                ),
                subtitle: a.subtitle == null ? null : Text(a.subtitle!),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                onTap: () {
                  Navigator.pop(ctx);
                  a.onTap();
                },
              ),
          ],
        ),
      );
    },
  );
}

/// Picks one value from [options] in a bottom sheet (month, status…).
Future<String?> pickFromList(
  BuildContext context, {
  required String title,
  required List<String> options,
  String? selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) {
      final c = ctx.panel;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                children: [
                  for (final o in options)
                    ListTile(
                      title: Text(o),
                      selected: o == selected,
                      selectedColor: c.action,
                      trailing: o == selected ? Icon(Icons.check_rounded, color: c.action) : null,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      onTap: () => Navigator.pop(ctx, o),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// App-bar button showing the current month filter ("All months" / "Dec 2026").
class MonthFilterButton extends StatelessWidget {
  const MonthFilterButton({super.key, required this.month, required this.options, required this.onChanged});
  final String month;
  final List<String> options;
  final ValueChanged<String> onChanged;

  static const all = 'All';

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () async {
        final picked = await pickFromList(
          context,
          title: 'Filter by month',
          options: [all, ...options],
          selected: month,
        );
        if (picked != null) onChanged(picked);
      },
      icon: const Icon(Icons.calendar_month_rounded, size: 18),
      label: Text(month == all ? 'All months' : month),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Employee picker ("Select Staff Member" with search)
// ═══════════════════════════════════════════════════════════════════════════

class EmployeePickerField extends StatelessWidget {
  const EmployeePickerField({
    super.key,
    required this.employees,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.fallbackLabel = '',
    this.loadError,
    this.onRetry,
    this.optionLabel,
  });

  /// Null while the directory is loading.
  final List<Employee>? employees;
  final Employee? selected;
  final ValueChanged<Employee> onChanged;
  final bool enabled;

  /// Shown when editing a record whose employee is not in the directory.
  final String fallbackLabel;
  final Object? loadError;
  final VoidCallback? onRetry;

  /// Option text of the web select; defaults to [Employee.pickerLabel].
  final String Function(Employee e)? optionLabel;

  String _label(Employee e) => optionLabel?.call(e) ?? e.pickerLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = selected == null ? fallbackLabel : _label(selected!);
    return FormField<Employee>(
      key: ValueKey('emp-${selected?.id}-$fallbackLabel'),
      initialValue: selected,
      validator: (_) => selected == null && fallbackLabel.isEmpty ? 'Please select an employee' : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: !enabled
            ? null
            : () async {
                if (loadError != null) {
                  onRetry?.call();
                  return;
                }
                final list = employees;
                if (list == null) return;
                final picked = await showModalBottomSheet<Employee>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  showDragHandle: true,
                  backgroundColor: c.bgCard,
                  builder: (_) => _EmployeeSheet(employees: list, selectedId: selected?.id, labelOf: _label),
                );
                if (picked != null) onChanged(picked);
              },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: 'Select Staff Member *',
            prefixIcon: const Icon(Icons.badge_outlined, size: 20),
            errorText: state.errorText,
            enabled: enabled,
            helperText: loadError != null
                ? 'Could not load the staff directory — tap to retry'
                : employees == null
                ? 'Loading staff directory…'
                : null,
            suffixIcon: enabled ? const Icon(Icons.unfold_more_rounded) : null,
          ),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 14.5, color: enabled ? c.textPrimary : c.textMuted),
          ),
        ),
      ),
    );
  }
}

/// The web select's dropdown (`showSearch`, `optionFilterProp: 'label'`):
/// every directory entry as its option label, searched on that label.
class _EmployeeSheet extends StatefulWidget {
  const _EmployeeSheet({required this.employees, required this.labelOf, this.selectedId});
  final List<Employee> employees;
  final String Function(Employee e) labelOf;
  final String? selectedId;

  @override
  State<_EmployeeSheet> createState() => _EmployeeSheetState();
}

class _EmployeeSheetState extends State<_EmployeeSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.employees.where((e) => q.isEmpty || widget.labelOf(e).toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Choose employee from directory',
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  PanelSearchField(
                    hint: 'Search',
                    debounce: const Duration(milliseconds: 120),
                    onChanged: (v) => setState(() => _q = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? const MessageView(icon: Icons.person_search_outlined, title: 'No data')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final e = list[i];
                        return ListTile(
                          selected: e.id == widget.selectedId,
                          selectedTileColor: c.actionSoft,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          title: Text(widget.labelOf(e), style: AppFonts.panel(size: 14, weight: FontWeight.w500)),
                          onTap: () => Navigator.pop(context, e),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Parses a money / number input ("25,000" → 25000).
num? parseAmount(String text) => num.tryParse(text.replaceAll(',', '').trim());

/// Formats a number for an input field (no grouping, no trailing .0).
String amountText(num? v) {
  if (v == null) return '';
  return v % 1 == 0 ? v.toInt().toString() : v.toString();
}

// ═══════════════════════════════════════════════════════════════════════════
// PagedCardList — the mobile form of the web's antd tables: one card per row,
// ten rows a page and the table's "1-10 of N" total with prev / next.
// ═══════════════════════════════════════════════════════════════════════════

class PagedCardList<T> extends StatefulWidget {
  const PagedCardList({
    super.key,
    required this.items,
    required this.itemBuilder,
    required this.onRefresh,
    required this.empty,
    this.header = const [],
    this.pageSize = 10,
    this.loading = false,
  });

  /// Rows after the page's filters.
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Future<void> Function() onRefresh;

  /// Shown instead of the cards when [items] is empty (the table's emptyText).
  final Widget empty;

  /// KPI cards and filters above the rows.
  final List<Widget> header;
  final int pageSize;

  /// A refetch is running (the web table's loading state).
  final bool loading;

  @override
  State<PagedCardList<T>> createState() => _PagedCardListState<T>();
}

class _PagedCardListState<T> extends State<PagedCardList<T>> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final total = widget.items.length;
    final pages = total == 0 ? 1 : (total / widget.pageSize).ceil();
    final page = _page.clamp(0, pages - 1);
    final start = page * widget.pageSize;
    final end = (start + widget.pageSize).clamp(0, total);
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 84),
        children: [
          for (final w in widget.header) ...[w, const SizedBox(height: 8)],
          if (widget.loading) const LinearProgressIndicator(minHeight: 2),
          if (total == 0)
            Padding(padding: const EdgeInsets.only(top: 24), child: widget.empty)
          else ...[
            for (var i = start; i < end; i++) ...[
              if (i > start) const SizedBox(height: 6),
              widget.itemBuilder(context, widget.items[i]),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${start + 1}-$end of $total',
                    style: AppFonts.panel(size: 12.5, color: c.textMuted),
                  ),
                ),
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text('${page + 1} / $pages', style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The web tables' emptyText: an icon, a title and a hint line.
class TableEmpty extends StatelessWidget {
  const TableEmpty({super.key, required this.icon, required this.title, this.message});
  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => MessageView(icon: icon, title: title, message: message);
}

/// "View Only" — shown in place of the row's ⋮ menu when the role has neither
/// update nor delete rights.
class ViewOnlyLabel extends StatelessWidget {
  const ViewOnlyLabel({super.key});

  @override
  Widget build(BuildContext context) =>
      Text('View Only', style: AppFonts.panel(size: 11, color: context.panel.textMuted));
}

/// Labelled value in a row card ("Punch In  09:30 AM").
class CardField extends StatelessWidget {
  const CardField(this.label, this.value, {super.key, this.valueColor, this.bold = false});
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: AppFonts.panel(size: 10, weight: FontWeight.w600, color: c.textSubtle)),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(
            size: 12.5,
            weight: bold ? FontWeight.w700 : FontWeight.w500,
            color: valueColor ?? c.textPrimary,
          ),
        ),
      ],
    );
  }
}

/// Cells of a row card laid out two per line.
class CardFieldGrid extends StatelessWidget {
  const CardFieldGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cons) {
        final w = (cons.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 5,
          children: [for (final ch in children) SizedBox(width: w, child: ch)],
        );
      },
    );
  }
}

/// The web's `Y.error(e?.data?.message || e?.message || fallback)` toast.
void showWebError(BuildContext context, Object error, String fallback) {
  final m = error is ApiException ? error.message.trim() : '';
  showSnack(context, m.isEmpty ? fallback : m);
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/brand_logos.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/staff_widgets.dart';
export '../widgets/staff_widgets.dart' show CompactDateRangeResult, showCompactDateRangePicker;

// Local building blocks for the CRM core screens (dashboard, activities, lead
// rules, leads). Kept in this folder so the shared widgets stay untouched.

/// Page guard with a page key and action (RequireAccess only takes
/// module / submodule). Mirrors `ModuleProtectedRoute pageKey= action=`.
class CrmPageGate extends StatelessWidget {
  const CrmPageGate({
    super.key,
    required this.module,
    required this.submodule,
    required this.page,
    required this.title,
    required this.child,
    this.action = 'view',
  });

  final String module;
  final String submodule;
  final String page;
  final String action;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final ok =
        p.hasPermission(module, submodule: submodule, page: page, action: action) ||
        p.hasPermission(module, submodule: submodule, action: action);
    if (ok) return child;
    return Scaffold(
      appBar: AppBar(title: LiveTitle(Text(title)), flexibleSpace: const AppBarSkyline()),
      body: const MessageView(
        icon: Icons.lock_outline_rounded,
        title: 'Access restricted',
        message: 'Your role does not allow this action. Contact your administrator if you need access.',
      ),
    );
  }
}

/// Red inline error box shown at the top of forms and sheets.
class CrmErrorBanner extends StatelessWidget {
  const CrmErrorBanner(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.dangerLight,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.danger.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 13, color: c.danger)),
          ),
        ],
      ),
    );
  }
}

/// Info / warning note box.
class CrmNote extends StatelessWidget {
  const CrmNote(this.message, {super.key, this.color, this.icon = Icons.info_outline_rounded});
  final String message;
  final Color? color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = color ?? c.info;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tone.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: tone),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.35)),
          ),
        ],
      ),
    );
  }
}

/// Empty placeholder inside a section.
class CrmEmptyCard extends StatelessWidget {
  const CrmEmptyCard(this.text, {super.key, this.icon = Icons.inbox_outlined});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      child: Row(
        children: [
          Icon(icon, size: 20, color: c.textSubtle),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: AppFonts.panel(size: 13, color: c.textMuted)),
          ),
        ],
      ),
    );
  }
}

/// Two-column grid of [KpiTile]s.
class KpiGrid extends StatelessWidget {
  const KpiGrid({super.key, required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cols = box.maxWidth > 640 ? 4 : 2;
        double widthFor(int perRow) => (box.maxWidth - (perRow - 1) * 8) / perRow;
        // The tiles of an unfinished last row share its full width, so a
        // lone last tile spans the row instead of leaving a gap beside it.
        final lastRow = tiles.length % cols;
        final firstOfLastRow = tiles.length - lastRow;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, t) in tiles.indexed)
              SizedBox(
                width: lastRow > 0 && i >= firstOfLastRow ? widthFor(lastRow) : widthFor(cols),
                child: Reveal(index: i, child: t),
              ),
          ],
        );
      },
    );
  }
}

/// Icon button with a small count badge (filters).
class BadgeIconButton extends StatelessWidget {
  const BadgeIconButton({
    super.key,
    required this.icon,
    required this.count,
    required this.onPressed,
    this.tooltip,
  });
  final IconData icon;
  final int count;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Badge(
      isLabelVisible: count > 0,
      backgroundColor: context.panel.action,
      label: Text('$count'),
      child: Icon(icon),
    ),
  );
}

// ─── Charts ──────────────────────────────────────────────────────────────────

class BarDatum {
  const BarDatum(this.label, this.value, this.color, {this.display, this.onTap});
  final String label;
  final num value;
  final Color color;
  final String? display;
  final VoidCallback? onTap;
}

/// Horizontal bar rows (label · bar · value), scaled to the largest value.
/// Tapping or hovering a row opens the web's bar tooltip: the category over
/// "N [name]". A row with its own [BarDatum.onTap] keeps that tap instead.
class BarRows extends StatelessWidget {
  const BarRows({
    super.key,
    required this.data,
    this.labelWidth = 118,
    this.empty = 'No data for this period.',
    this.name = 'Count',
  });
  final List<BarDatum> data;
  final double labelWidth;
  final String empty;

  /// The series name in the tooltip (the web's `<Bar name="Count">`).
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (data.isEmpty || data.every((d) => d.value <= 0)) {
      if (empty.isEmpty) return const SizedBox(height: 24);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(empty, style: AppFonts.panel(size: 13, color: c.textMuted)),
      );
    }
    final max = data.map((d) => d.value).reduce(math.max);
    Widget row(BarDatum d) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(
              d.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final frac = max <= 0 ? 0.0 : (d.value / max).clamp(0.0, 1.0).toDouble();
                return Stack(
                  children: [
                    Container(
                      height: 12,
                      decoration: BoxDecoration(
                        color: c.bgMuted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    GrowingBar(
                      height: 12,
                      width: math.max(frac * box.maxWidth, d.value > 0 ? 4 : 0),
                      decoration: BoxDecoration(
                        color: d.color,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30),
            child: Text(
              d.display ?? Fmt.number(d.value),
              textAlign: TextAlign.right,
              style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
    return Column(
      children: [
        for (final d in data)
          if (d.onTap != null)
            InkWell(onTap: d.onTap, borderRadius: BorderRadius.circular(8), child: row(d))
          else
            kit.ChartTip(
              title: d.label,
              rows: [kit.ChartTipRow(d.display ?? Fmt.number(d.value), name: name, color: d.color)],
              child: row(d),
            ),
      ],
    );
  }
}

/// Donut chart with a legend: each slice's count and share (the web's slice
/// label `pct%`). Tapping or hovering a slice, or tapping its legend row,
/// lifts it and shows its count, name and share in the middle (the web's
/// hover tooltip "name : value"); the web's pies have no centre total.
class DonutChart extends StatefulWidget {
  const DonutChart({
    super.key,
    required this.data,
    this.size = 132,
    this.percent = true,
    this.empty = 'No data for this period.',
  });
  final List<BarDatum> data;
  final double size;

  /// Whether each legend row adds the slice's share after its count.
  final bool percent;

  /// Text shown when there is nothing to draw; empty means a blank area (as the web's Recharts pie).
  final String empty;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final slices = widget.data.where((d) => d.value > 0).toList();
    final total = slices.fold<num>(0, (s, d) => s + d.value);
    if (total <= 0) {
      if (widget.empty.isEmpty) return const SizedBox(height: 24);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(widget.empty, style: AppFonts.panel(size: 13, color: c.textMuted)),
      );
    }
    final picked = _picked != null && _picked! < slices.length ? _picked : null;
    return Row(
      children: [
        SizedBox(
          width: widget.size,
          height: widget.size,
          child: kit.InteractiveDonut(
            size: widget.size,
            thickness: widget.size * 0.16,
            slices: [for (final d in slices) kit.ChartSlice(d.label, d.value, d.color)],
            track: c.bgMuted,
            selected: picked,
            onSelected: (i) => setState(() => _picked = i),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < slices.length; i++)
                InkWell(
                  onTap: () => setState(() => _picked = i),
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: slices[i].color, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            slices[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppFonts.panel(
                              size: 12.5,
                              weight: picked == i ? FontWeight.w700 : FontWeight.w400,
                              color: picked == i ? c.textPrimary : c.textSecondary,
                            ),
                          ),
                        ),
                        Text(
                          slices[i].display ?? Fmt.number(slices[i].value),
                          style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary),
                        ),
                        if (widget.percent)
                          SizedBox(
                            width: 40,
                            child: Text(
                              '${(slices[i].value / total * 100).round()}%',
                              textAlign: TextAlign.right,
                              style: AppFonts.panel(size: 11.5, color: c.textMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Pickers ─────────────────────────────────────────────────────────────────

/// Bottom sheet with search + checkboxes. Returns the new selection, or null
/// when dismissed.
Future<List<T>?> pickMany<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required List<T> selected,
  required String Function(T) labelOf,
  String Function(T)? subtitleOf,
}) {
  return showModalBottomSheet<List<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _PickSheet<T>(
      title: title,
      options: options,
      selected: selected,
      labelOf: labelOf,
      subtitleOf: subtitleOf,
      multiple: true,
    ),
  );
}

/// Searchable single-choice bottom sheet.
Future<T?> pickOne<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  T? selected,
  required String Function(T) labelOf,
  String Function(T)? subtitleOf,
}) async {
  final res = await showModalBottomSheet<List<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _PickSheet<T>(
      title: title,
      options: options,
      selected: [?selected],
      labelOf: labelOf,
      subtitleOf: subtitleOf,
      multiple: false,
    ),
  );
  return res == null || res.isEmpty ? null : res.first;
}

class _PickSheet<T> extends StatefulWidget {
  const _PickSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.multiple,
    this.subtitleOf,
  });

  final String title;
  final List<T> options;
  final List<T> selected;
  final String Function(T) labelOf;
  final String Function(T)? subtitleOf;
  final bool multiple;

  @override
  State<_PickSheet<T>> createState() => _PickSheetState<T>();
}

class _PickSheetState<T> extends State<_PickSheet<T>> {
  late final List<T> _picked = [...widget.selected];
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final visible = widget.options.where((o) {
      if (q.isEmpty) return true;
      return '${widget.labelOf(o)} ${widget.subtitleOf?.call(o) ?? ''}'.toLowerCase().contains(q);
    }).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                  if (widget.multiple && _picked.isNotEmpty)
                    TextButton(onPressed: () => setState(_picked.clear), child: const Text('Clear')),
                ],
              ),
            ),
            if (widget.options.length > 6)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: PanelSearchField(
                  hint: 'Search…',
                  debounce: Duration.zero,
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text('No options', style: AppFonts.panel(size: 13, color: c.textMuted)),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final o = visible[i];
                        final on = _picked.contains(o);
                        final sub = widget.subtitleOf?.call(o) ?? '';
                        final title = Text(
                          widget.labelOf(o),
                          style: AppFonts.panel(size: 14, color: c.textPrimary),
                        );
                        final subtitle = sub.isEmpty
                            ? null
                            : Text(sub, style: AppFonts.panel(size: 12, color: c.textMuted));
                        if (!widget.multiple) {
                          return ListTile(
                            dense: true,
                            title: title,
                            subtitle: subtitle,
                            trailing: on ? Icon(Icons.check_rounded, color: c.action) : null,
                            onTap: () => Navigator.pop(context, [o]),
                          );
                        }
                        return CheckboxListTile(
                          dense: true,
                          value: on,
                          activeColor: c.action,
                          title: title,
                          subtitle: subtitle,
                          onChanged: (v) => setState(() => v == true ? _picked.add(o) : _picked.remove(o)),
                        );
                      },
                    ),
            ),
            if (widget.multiple)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.action,
                        minimumSize: const Size.fromHeight(46),
                      ),
                      onPressed: () => Navigator.pop(context, _picked),
                      child: Text('Apply (${_picked.length})'),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Read-only field that opens [pickMany] / [pickOne] and shows the current
/// selection as text (used for multi-selects in forms).
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.text,
    required this.onTap,
    this.icon,
    this.required = false,
    this.errorText,
    this.enabled = true,
    this.helper,
  });

  final String label;
  final String text;
  final VoidCallback onTap;
  final IconData? icon;
  final bool required;
  final String? errorText;
  final bool enabled;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        isEmpty: text.isEmpty,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          prefixIcon: icon == null ? null : Icon(icon, size: 20),
          suffixIcon: Icon(Icons.arrow_drop_down_rounded, color: enabled ? c.textMuted : c.textSubtle),
          errorText: errorText,
          helperText: helper,
          helperMaxLines: 2,
          enabled: enabled,
        ),
        child: Text(
          text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppFonts.panel(size: 14.5, color: enabled ? c.textPrimary : c.textMuted),
        ),
      ),
    );
  }
}

/// Multi-select chip group used inside filter sheets.
class MultiChipGroup extends StatelessWidget {
  const MultiChipGroup({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.labelOf,
  });

  final String title;
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final String Function(String)? labelOf;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in options)
                FilterChip(
                  label: Text(labelOf?.call(o) ?? o),
                  selected: selected.contains(o),
                  selectedColor: c.actionSoft,
                  checkmarkColor: c.action,
                  side: BorderSide(color: selected.contains(o) ? c.actionBorder : c.border),
                  labelStyle: AppFonts.panel(
                    size: 12.5,
                    weight: selected.contains(o) ? FontWeight.w700 : FontWeight.w500,
                    color: selected.contains(o) ? c.action : c.textSecondary,
                  ),
                  onSelected: (on) => onChanged(on ? ({...selected, o}) : ({...selected}..remove(o))),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Timeline ────────────────────────────────────────────────────────────────

class TimelineEntry {
  const TimelineEntry({
    required this.icon,
    required this.title,
    this.body = '',
    this.meta = '',
    this.color,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String body;
  final String meta;
  final Color? color;
  final Widget? trailing;
  final VoidCallback? onTap;
}

class CrmTimeline extends StatelessWidget {
  const CrmTimeline({super.key, required this.entries, required this.empty});
  final List<TimelineEntry> entries;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (entries.isEmpty) return CrmEmptyCard(empty);
    return PanelCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.borderSubtle),
            InkWell(
              onTap: entries[i].onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: (entries[i].color ?? c.action).withValues(alpha: c.isDark ? 0.2 : 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(entries[i].icon, size: 16, color: entries[i].color ?? c.action),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entries[i].title,
                            style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          if (entries[i].body.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                entries[i].body,
                                style: AppFonts.panel(size: 13, color: c.textSecondary, height: 1.4),
                              ),
                            ),
                          if (entries[i].meta.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                entries[i].meta,
                                style: AppFonts.panel(size: 11.5, color: c.textSubtle),
                              ),
                            ),
                        ],
                      ),
                    ),
                    ?entries[i].trailing,
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── Small helpers ───────────────────────────────────────────────────────────

/// "Overdue by 2h" / "In 3d" / "Completed" like the web's due tag.
String dueText(DateTime? due, {bool completed = false}) {
  if (completed) return 'Completed';
  if (due == null) return 'No due date';
  final diff = due.difference(DateTime.now());
  String span(Duration d) {
    final a = d.abs();
    if (a.inDays >= 1) return '${a.inDays}d';
    if (a.inHours >= 1) return '${a.inHours}h';
    return '${math.max(a.inMinutes, 1)}m';
  }

  return diff.isNegative ? 'Overdue by ${span(diff)}' : 'In ${span(diff)}';
}

/// Small rounded tag (lighter than [Pill], for secondary info).
class MiniTag extends StatelessWidget {
  const MiniTag(this.label, {super.key, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.panel.isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[RpcIcon(icon!, size: 11, color: color), const SizedBox(width: 3)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Round avatar with initials.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar(this.name, {super.key, this.size = 34, this.color});
  final String name;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = color ?? context.panel.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tone.withValues(alpha: context.panel.isDark ? 0.25 : 0.12),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        Fmt.initials(name),
        style: AppFonts.panel(size: size * 0.36, weight: FontWeight.w800, color: tone),
      ),
    );
  }
}

// ─── Web-parity blocks: KPI card, dropdown filter row, pager, chips ─────────

/// KPI card like the web's `KpiCard` / `rpc-kpi-card`: coloured title, big
/// value, optional caption (subtext) and tag.
class CrmKpiCard extends StatelessWidget {
  const CrmKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.color,
    required this.icon,
    this.subtext,
    this.tag,
    this.onTap,
    this.trailing,
  });

  final String title;
  final String value;
  final Color color;
  final IconData icon;
  final String? subtext;
  final String? tag;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(
                    size: 10.5,
                    weight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: color,
                  ),
                ),
              ),
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: c.isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: RpcIcon(icon, size: 15, color: color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: AppFonts.panel(
                      size: 22,
                      weight: FontWeight.w800,
                      color: c.textPrimary,
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              if (tag != null) Flexible(child: MiniTag(tag!, color: color)),
              ?trailing,
            ],
          ),
          if (subtext != null) ...[
            const SizedBox(height: 3),
            Text(
              subtext!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 11, color: c.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// One web "Select" filter as a chip: shows the placeholder ("All Sources")
/// when empty, otherwise the selection; tap opens a picker.
class DropdownFilterChip extends StatelessWidget {
  const DropdownFilterChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.trailingMargin = 6,
  });
  final String label;
  final bool active;
  final VoidCallback onTap;
  final double trailingMargin;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: EdgeInsets.only(right: trailingMargin),
      child: InputChip(
        onPressed: onTap,
        selected: active,
        showCheckmark: false,
        selectedColor: c.actionSoft,
        side: BorderSide(color: active ? c.actionBorder : c.border),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(
                    size: 12.5,
                    weight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? c.action : c.textSecondary,
                  ),
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: active ? c.action : c.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Horizontal row of [DropdownFilterChip]s followed by the web's Reset button.
class FilterChipRow extends StatelessWidget {
  const FilterChipRow({super.key, required this.chips, required this.onReset, required this.canReset});
  final List<Widget> chips;
  final VoidCallback onReset;
  final bool canReset;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        children: [
          ...chips,
          ActionChip(
            avatar: const Icon(Icons.restart_alt_rounded, size: 16),
            label: const Text('Reset'),
            onPressed: canReset ? onReset : null,
          ),
        ],
      ),
    );
  }
}

/// Label for a multi-select filter: placeholder, the single value, or "N selected".
String filterLabel(String placeholder, Iterable<String> selectedLabels) {
  final list = selectedLabels.toList();
  if (list.isEmpty) return placeholder;
  if (list.length == 1) return list.first;
  return '${list.first} +${list.length - 1}';
}

/// Picks a multi-select string filter through [pickMany].
Future<Set<String>?> pickFilter(
  BuildContext context, {
  required String title,
  required List<String> options,
  required Set<String> selected,
  String Function(String)? labelOf,
}) async {
  final res = await pickMany<String>(
    context,
    title: title,
    options: options,
    selected: selected.toList(),
    labelOf: labelOf ?? (s) => s,
  );
  return res?.toSet();
}

/// Ant-design style paging footer: "1-10 of 42 leads", ‹ › and page size.
class PagerBar extends StatelessWidget {
  const PagerBar({
    super.key,
    required this.total,
    required this.page,
    required this.pageSize,
    required this.onPage,
    required this.onPageSize,
    this.sizes = const [10, 25, 50, 100],
    this.noun = '',
  });

  final int total;
  final int page;
  final int pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int> onPageSize;
  final List<int> sizes;
  final String noun;

  static int pages(int total, int size) => total <= 0 ? 1 : ((total + size - 1) ~/ size);

  /// The rows of [all] on [page] (clamped).
  static List<T> slice<T>(List<T> all, int page, int size) {
    final p = page.clamp(1, pages(all.length, size));
    final start = (p - 1) * size;
    return all.sublist(start.clamp(0, all.length), (start + size).clamp(0, all.length));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final count = pages(total, pageSize);
    final p = page.clamp(1, count);
    final start = total == 0 ? 0 : (p - 1) * pageSize + 1;
    final end = (p * pageSize).clamp(0, total);
    final text = total > 0 ? '$start-$end of $total${noun.isEmpty ? '' : ' $noun'}' : '0 of 0';
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
          ),
          IconButton(
            tooltip: 'Previous page',
            visualDensity: VisualDensity.compact,
            onPressed: p > 1 ? () => onPage(p - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text(
            '$p / $count',
            style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
          ),
          IconButton(
            tooltip: 'Next page',
            visualDensity: VisualDensity.compact,
            onPressed: p < count ? () => onPage(p + 1) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
          PopupMenuButton<int>(
            tooltip: 'Rows per page',
            initialValue: pageSize,
            onSelected: onPageSize,
            itemBuilder: (_) => [for (final s in sizes) PopupMenuItem(value: s, child: Text('$s / page'))],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Text(
                '$pageSize / page',
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.action),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Orange monospace chip for record IDs (lead ID, customer ID…), like the web.
class IdChip extends StatelessWidget {
  const IdChip(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: c.actionSoft,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.actionBorder),
      ),
      child: Text(
        id,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppFonts.mono(size: 11, weight: FontWeight.w600, color: c.action),
      ),
    );
  }
}

/// Grey subtitle line under the AppBar title (the web page header subtitle).
class PageSubtitle extends StatelessWidget {
  const PageSubtitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Text(text, style: AppFonts.panel(size: 12.5, color: context.panel.textMuted, height: 1.35)),
  );
}

/// The web page-header button row (ViewSwitcher actions / header Space):
/// Refresh, Deleted History, Import, Export, "+ Add …" — always visible, never
/// hidden in an overflow menu.
class CrmHeaderActions extends StatelessWidget {
  const CrmHeaderActions({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(14, 8, 14, 0),
  });
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: children),
  );
}

/// Secondary (ghost) header button.
class CrmHeaderButton extends StatelessWidget {
  const CrmHeaderButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primaryColor,
    this.loading = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// Filled with this colour (the web's primary "+ Add …" buttons).
  final Color? primaryColor;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final iconWidget = loading
        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(icon, size: 16);
    const pad = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
    final text = Text(label, style: AppFonts.panel(size: 13, weight: FontWeight.w600));
    if (primaryColor != null) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: pad,
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: loading ? null : onPressed,
        icon: iconWidget,
        label: text,
      );
    }
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textSecondary,
        side: BorderSide(color: c.border),
        padding: pad,
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: loading ? null : onPressed,
      icon: iconWidget,
      label: text,
    );
  }
}

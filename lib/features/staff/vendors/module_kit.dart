import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/motion.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';

// Small building blocks shared by the Vendor Management and Inventory
// screens: hand-drawn charts, star ratings, searchable picker sheets and
// compact info widgets. (Local to these two modules; no new packages.)

// ─── Charts ──────────────────────────────────────────────────────────────────

class ChartSlice {
  const ChartSlice(this.label, this.value, this.color);
  final String label;
  final num value;
  final Color color;
}

/// Donut chart with a legend: each slice's count and share. Tapping or
/// hovering a slice, or tapping its legend row, lifts it and shows its count,
/// name and share in the middle (the web's hover tooltip); otherwise the
/// middle shows [centerValue] (the total by default; '' leaves it blank, as
/// the web's pies) over [centerLabel].
class DonutChart extends StatefulWidget {
  const DonutChart({super.key, required this.slices, this.centerValue, this.centerLabel, this.size = 132});

  final List<ChartSlice> slices;
  final String? centerValue;
  final String? centerLabel;
  final double size;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final slices = widget.slices;
    final total = slices.fold<num>(0, (s, e) => s + e.value);
    final value = widget.centerValue ?? '$total';
    final picked = _picked != null && _picked! < slices.length ? _picked : null;
    return Row(
      children: [
        SizedBox(
          width: widget.size,
          height: widget.size,
          child: kit.InteractiveDonut(
            size: widget.size,
            thickness: widget.size * 0.15,
            slices: [for (final s in slices) kit.ChartSlice(s.label, s.value, s.color)],
            track: c.bgMuted,
            selected: picked,
            onSelected: (i) => setState(() => _picked = i),
            center: value.isEmpty && widget.centerLabel == null
                ? null
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (value.isNotEmpty)
                        Text(value, style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: c.textPrimary)),
                      if (widget.centerLabel != null)
                        Text(widget.centerLabel!, style: AppFonts.panel(size: 10.5, color: c.textMuted)),
                    ],
                  ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (slices.isEmpty) Text('No data yet', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
              for (var i = 0; i < slices.length; i++)
                InkWell(
                  onTap: slices[i].value > 0 ? () => setState(() => _picked = i) : null,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: slices[i].color, borderRadius: BorderRadius.circular(3)),
                        ),
                        const SizedBox(width: 8),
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
                          total > 0
                              ? '${slices[i].value} · ${(slices[i].value / total * 100).round()}%'
                              : '${slices[i].value}',
                          style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textPrimary),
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

/// Labelled horizontal bar (category breakdowns, top lists). Tapping or
/// hovering it opens a tooltip with the label, value and caption.
class BarRow extends StatelessWidget {
  const BarRow({
    super.key,
    required this.label,
    required this.value,
    required this.fraction,
    required this.color,
    this.caption,
  });

  final String label;
  final String value;
  final double fraction;
  final Color color;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return kit.ChartTip(
      title: label,
      rows: [
        kit.ChartTipRow(value, color: color),
        if (caption != null) kit.ChartTipRow(caption!),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  value,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                ),
              ],
            ),
            if (caption != null) Text(caption!, style: AppFonts.panel(size: 11, color: c.textMuted)),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 7,
                color: c.bgMuted,
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: fraction.isNaN ? 0 : fraction.clamp(0.0, 1.0),
                  child: Container(color: color),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Ratings ─────────────────────────────────────────────────────────────────

const ratingColor = Color(0xFFF59E0B);

/// Read-only star row (supports halves).
class StarRating extends StatelessWidget {
  const StarRating(this.value, {super.key, this.size = 15});
  final num value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final v = value.toDouble();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            v >= i
                ? Icons.star_rounded
                : v >= i - 0.5
                ? Icons.star_half_rounded
                : Icons.star_outline_rounded,
            size: size,
            color: ratingColor,
          ),
      ],
    );
  }
}

/// Tappable 1–5 star selector with a label (rating forms).
class StarInput extends StatelessWidget {
  const StarInput({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.big = false,
  });
  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppFonts.panel(
              size: big ? 14 : 13,
              weight: big ? FontWeight.w700 : FontWeight.w500,
              color: big ? c.textPrimary : c.textSecondary,
            ),
          ),
        ),
        for (var i = 1; i <= 5; i++)
          InkResponse(
            radius: big ? 22 : 18,
            onTap: () => onChanged(i),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                size: big ? 30 : 24,
                color: ratingColor,
              ),
            ),
          ),
      ],
    );
  }
}

// ─── Picker sheets ───────────────────────────────────────────────────────────

/// Result of [pickOne]; `value == null` means the user chose "clear".
class PickResult<T> {
  const PickResult(this.value);
  final T? value;
}

/// Searchable single-choice bottom sheet. Returns null when dismissed.
Future<PickResult<T>?> pickOne<T>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required String Function(T) label,
  String Function(T)? subtitle,
  T? selected,
  String? clearLabel,
}) {
  return showModalBottomSheet<PickResult<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) => _PickOneSheet<T>(
      title: title,
      options: options,
      label: label,
      subtitle: subtitle,
      selected: selected,
      clearLabel: clearLabel,
    ),
  );
}

class _PickOneSheet<T> extends StatefulWidget {
  const _PickOneSheet({
    required this.title,
    required this.options,
    required this.label,
    this.subtitle,
    this.selected,
    this.clearLabel,
  });
  final String title;
  final List<T> options;
  final String Function(T) label;
  final String Function(T)? subtitle;
  final T? selected;
  final String? clearLabel;

  @override
  State<_PickOneSheet<T>> createState() => _PickOneSheetState<T>();
}

class _PickOneSheetState<T> extends State<_PickOneSheet<T>> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final items = widget.options.where((o) {
      if (q.isEmpty) return true;
      final text = '${widget.label(o)} ${widget.subtitle?.call(o) ?? ''}'.toLowerCase();
      return text.contains(q);
    }).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text(
                widget.title,
                style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            if (widget.options.length > 6)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: PanelSearchField(onChanged: (v) => setState(() => _q = v), debounce: Duration.zero),
              ),
            if (widget.clearLabel != null)
              ListTile(
                leading: Icon(Icons.remove_circle_outline_rounded, color: c.danger),
                title: Text(widget.clearLabel!, style: AppFonts.panel(size: 14, color: c.danger)),
                onTap: () => Navigator.pop(context, PickResult<T>(null)),
              ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text('No matches', style: AppFonts.panel(size: 13, color: c.textMuted)),
                    )
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final o = items[i];
                        final on = o == widget.selected;
                        final sub = widget.subtitle?.call(o) ?? '';
                        return ListTile(
                          dense: true,
                          title: Text(
                            widget.label(o),
                            style: AppFonts.panel(
                              size: 14,
                              weight: on ? FontWeight.w700 : FontWeight.w500,
                              color: c.textPrimary,
                            ),
                          ),
                          subtitle: sub.isEmpty
                              ? null
                              : Text(sub, style: AppFonts.panel(size: 12, color: c.textMuted)),
                          trailing: on ? Icon(Icons.check_rounded, color: c.action) : null,
                          onTap: () => Navigator.pop(context, PickResult<T>(o)),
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

/// Searchable multi-choice bottom sheet. Returns null when dismissed.
Future<List<String>?> pickMany(
  BuildContext context, {
  required String title,
  required List<String> options,
  required List<String> selected,
}) {
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (_) => _PickManySheet(title: title, options: options, selected: selected),
  );
}

class _PickManySheet extends StatefulWidget {
  const _PickManySheet({required this.title, required this.options, required this.selected});
  final String title;
  final List<String> options;
  final List<String> selected;

  @override
  State<_PickManySheet> createState() => _PickManySheetState();
}

class _PickManySheetState extends State<_PickManySheet> {
  late final Set<String> _on = {...widget.selected};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final items = widget.options.where((o) => q.isEmpty || o.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                Text('${_on.length} selected', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
              ],
            ),
          ),
          if (widget.options.length > 6)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: PanelSearchField(onChanged: (v) => setState(() => _q = v), debounce: Duration.zero),
            ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text('Nothing to choose', style: AppFonts.panel(size: 13, color: c.textMuted)),
                  )
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final o = items[i];
                      return CheckboxListTile(
                        dense: true,
                        value: _on.contains(o),
                        activeColor: c.action,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(o, style: AppFonts.panel(size: 14, color: c.textPrimary)),
                        onChanged: (v) => setState(() => v == true ? _on.add(o) : _on.remove(o)),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.action,
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: () => Navigator.pop(context, widget.options.where(_on.contains).toList()),
                child: const Text('Done'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Read-only field that opens a picker (looks like the other inputs).
class PickerField extends StatelessWidget {
  const PickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon,
    this.required = false,
    this.hint,
    this.enabled = true,
    this.errorText,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final IconData? icon;
  final bool required;
  final String? hint;
  final bool enabled;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormField<String>(
      key: ValueKey('$label-$value-$errorText'),
      initialValue: value,
      validator: (_) => required && value.trim().isEmpty ? 'Please choose $label' : null,
      builder: (state) => InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: value.isEmpty,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: hint,
            enabled: enabled,
            errorText: state.errorText ?? errorText,
            prefixIcon: icon == null ? null : Icon(icon, size: 20),
            suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
          ),
          child: Text(value, style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
        ),
      ),
    );
  }
}

// ─── Small info widgets ──────────────────────────────────────────────────────

/// Icon + text line used in cards.
class MetaLine extends StatelessWidget {
  const MetaLine(this.icon, this.text, {super.key, this.color, this.maxLines = 1});
  final IconData icon;
  final String text;
  final Color? color;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 14, color: color ?? c.textSubtle),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 12, color: color ?? c.textMuted),
          ),
        ),
      ],
    );
  }
}

/// Faint inline "nothing here" message inside a section.
class InlineEmpty extends StatelessWidget {
  const InlineEmpty(this.text, {super.key, this.icon = Icons.inbox_outlined});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Column(
        children: [
          Icon(icon, size: 30, color: c.textSubtle),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: AppFonts.panel(size: 13, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Coloured banner (blocked vendor, pending application, warnings).
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    required this.color,
    this.actions,
  });
  final IconData icon;
  final String title;
  final String? message;
  final Color color;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: color),
                    ),
                    if (message != null && message!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(message!, style: AppFonts.panel(size: 12.5, color: c.textSecondary, height: 1.35)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (actions != null && actions!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: actions!),
          ],
        ],
      ),
    );
  }
}

/// Grid of KPI tiles, two per row.
class KpiGrid extends StatelessWidget {
  const KpiGrid({super.key, required this.tiles});
  final List<KpiTile> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < tiles.length ? 8 : 0),
          child: Row(
            children: [
              Expanded(child: Reveal(index: i, child: tiles[i])),
              const SizedBox(width: 8),
              Expanded(child: i + 1 < tiles.length ? Reveal(index: i + 1, child: tiles[i + 1]) : const SizedBox()),
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

/// Error box shown at the top of a form when the server rejects a save.
class FormErrorBox extends StatelessWidget {
  const FormErrorBox(this.message, {super.key});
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

/// Text input inside a bottom sheet / dialog with a save button that shows
/// progress; used for quick "add new category / brand / unit" entries.
Future<String?> promptName(
  BuildContext context, {
  required String title,
  String label = 'Name',
  String initial = '',
}) {
  return promptText(context, title: title, label: label, confirmLabel: 'Save', initial: initial, maxLines: 1);
}

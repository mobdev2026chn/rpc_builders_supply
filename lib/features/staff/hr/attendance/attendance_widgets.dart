import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../widgets/common.dart';
import '../../widgets/staff_widgets.dart';
import 'attendance_models.dart';

// Form inputs and list pieces of the Attendance screens: antd tags, the
// searchable / SelectWithAdd select, date and time pickers with the web's
// rule messages, row cards and a small inline pager for the secondary tables.

/// antd `<Tag color=…>`.
class AntTag extends StatelessWidget {
  const AntTag(this.text, this.color, {super.key, this.dense = false});
  final String text;

  /// antd preset name (`success`, `error`, `purple`…).
  final String color;
  final bool dense;

  @override
  Widget build(BuildContext context) => Pill(text, color: antColor(color, context.panel), dense: dense);
}

/// antd `<Badge status=… text=…>`: a coloured dot and a label.
class AntBadge extends StatelessWidget {
  const AntBadge(this.text, this.status, {super.key, this.size = 10});
  final String text;
  final String status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final color = status == 'default' ? c.textSubtle : antColor(status, c);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: size, color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// antd `<Alert>`: an icon, a message, an optional description and action.
class AttAlert extends StatelessWidget {
  const AttAlert({super.key, required this.message, this.description, this.warning = false, this.action});
  final String message;
  final String? description;
  final bool warning;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = warning ? c.warning : c.info;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tone.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(warning ? Icons.warning_amber_rounded : Icons.info_outline_rounded, size: 18, color: tone),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: AppFonts.panel(
                    size: 12.5,
                    height: 1.4,
                    weight: description == null ? FontWeight.w400 : FontWeight.w600,
                    color: description == null ? c.textSecondary : c.textPrimary,
                  ),
                ),
                if (description != null) ...[
                  const SizedBox(height: 2),
                  Text(description!, style: AppFonts.panel(size: 12, height: 1.4, color: c.textSecondary)),
                ],
                if (action != null) ...[const SizedBox(height: 8), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _label(String label, bool required) => required ? '$label *' : label;

// ─── Text, select, date and time inputs ───────────────────────────────────────

/// Text input with the antd rule's own "required" message.
class AttTextField extends StatelessWidget {
  const AttTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.requiredMessage,
    this.maxLines = 1,
    this.readOnly = false,
    this.keyboardType,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;

  /// Set when the field is required.
  final String? requiredMessage;
  final int maxLines;
  final bool readOnly;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      maxLines: maxLines,
      onChanged: onChanged,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      style: readOnly ? AppFonts.panel(size: 14.5, weight: FontWeight.w600, color: c.textPrimary) : null,
      decoration: InputDecoration(
        labelText: _label(label, requiredMessage != null),
        hintText: hint,
        alignLabelWithHint: maxLines > 1,
        filled: readOnly ? true : null,
        fillColor: readOnly ? c.bgSubtle : null,
      ),
      validator: (v) => requiredMessage != null && (v ?? '').trim().isEmpty ? requiredMessage : null,
    );
  }
}

/// Read-only input showing a computed value (auto-calculated hours / days).
class AttReadOnlyField extends StatefulWidget {
  const AttReadOnlyField({super.key, required this.label, required this.value, this.requiredMessage});
  final String label;
  final String value;
  final String? requiredMessage;

  @override
  State<AttReadOnlyField> createState() => _AttReadOnlyFieldState();
}

class _AttReadOnlyFieldState extends State<AttReadOnlyField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(AttReadOnlyField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AttTextField(
    controller: _controller,
    label: widget.label,
    readOnly: true,
    requiredMessage: widget.requiredMessage,
  );
}

/// antd `Select showSearch` (and SelectWithAdd with [onAdd]): a read-only
/// field opening a searchable option sheet. [options] are (label, value).
class AttSelectField extends StatelessWidget {
  const AttSelectField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.hint,
    this.requiredMessage,
    this.clearable = false,
    this.onAdd,
  });

  final String label;
  final String? value;
  final List<(String, String)> options;
  final ValueChanged<String?> onChanged;
  final String? hint;
  final String? requiredMessage;
  final bool clearable;

  /// SelectWithAdd's `onAddOption`, called with the typed option.
  final ValueChanged<String>? onAdd;

  /// The option label, or the raw value when no option has it (antd shows it).
  String _text() {
    final v = value;
    if (v == null || v.isEmpty) return '';
    for (final o in options) {
      if (o.$2 == v) return o.$1;
    }
    return v;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = _text();
    return FormField<String>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      validator: (_) => requiredMessage != null && (value ?? '').isEmpty ? requiredMessage : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final picked = await showModalBottomSheet<String>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            backgroundColor: c.bgCard,
            builder: (_) => _OptionSheet(title: label, options: options, selected: value, onAdd: onAdd),
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: _label(label, requiredMessage != null),
            hintText: hint,
            errorText: state.errorText,
            suffixIcon: clearable && text.isNotEmpty
                ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
                : const Icon(Icons.unfold_more_rounded),
          ),
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 14.5, color: c.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _OptionSheet extends StatefulWidget {
  const _OptionSheet({required this.title, required this.options, required this.selected, this.onAdd});
  final String title;
  final List<(String, String)> options;
  final String? selected;
  final ValueChanged<String>? onAdd;

  @override
  State<_OptionSheet> createState() => _OptionSheetState();
}

class _OptionSheetState extends State<_OptionSheet> {
  final _add = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  /// SelectWithAdd `addOption`: reuse a same-named option, else add the text.
  void _addOption() {
    final label = _add.text.trim();
    if (label.isEmpty) return;
    String? existing;
    for (final o in widget.options) {
      if (o.$2.trim().toLowerCase() == label.toLowerCase()) existing = o.$2;
    }
    final value = existing ?? label;
    widget.onAdd!(value);
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.options.where((o) => q.isEmpty || o.$1.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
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
                    widget.title,
                    style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  PanelSearchField(hint: 'Search', debounce: Duration.zero, onChanged: (v) => setState(() => _q = v)),
                ],
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? const MessageView(icon: Icons.search_off_rounded, title: 'No data')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final o = list[i];
                        final selected = o.$2 == widget.selected;
                        return ListTile(
                          selected: selected,
                          selectedColor: c.action,
                          selectedTileColor: c.actionSoft,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          title: Text(o.$1, style: AppFonts.panel(size: 14, weight: FontWeight.w500)),
                          trailing: selected ? Icon(Icons.check_rounded, color: c.action) : null,
                          onTap: () => Navigator.pop(context, o.$2),
                        );
                      },
                    ),
            ),
            if (widget.onAdd != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _add,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addOption(),
                        decoration: const InputDecoration(hintText: 'Add a new option', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                      onPressed: _addOption,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

final _dmy = DateFormat('dd-MM-yyyy');

/// antd DatePicker (`format="DD-MM-YYYY"`) with the rule's message.
class AttDateField extends StatelessWidget {
  const AttDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.requiredMessage,
    this.firstDate,
    this.lastDate,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final String? requiredMessage;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final text = value == null ? '' : _dmy.format(value!);
    return FormField<DateTime>(
      key: ValueKey('$label-$text'),
      initialValue: value,
      validator: (_) => requiredMessage != null && value == null ? requiredMessage : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final now = DateTime.now();
          final first = firstDate ?? DateTime(now.year - 10);
          final last = lastDate ?? DateTime(now.year + 10);
          var initial = value ?? now;
          if (initial.isBefore(first)) initial = first;
          if (initial.isAfter(last)) initial = last;
          final d = await showDatePicker(context: context, initialDate: initial, firstDate: first, lastDate: last);
          if (d != null) onChanged(d);
        },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: _label(label, requiredMessage != null),
            errorText: state.errorText,
            suffixIcon: const Icon(Icons.event_outlined, size: 20),
          ),
          child: Text(text, style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
        ),
      ),
    );
  }
}

final _hm12 = DateFormat('hh:mm a');

/// antd TimePicker (`HH:mm`, or `hh:mm A` with [use12Hours]); [help] is the
/// red line under the field (the late-fine notice).
class AttTimeField extends StatelessWidget {
  const AttTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.requiredMessage,
    this.use12Hours = false,
    this.help,
  });

  final String label;
  final TimeOfDay? value;
  final ValueChanged<TimeOfDay> onChanged;
  final String? requiredMessage;
  final bool use12Hours;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final v = value;
    final text = v == null ? '' : (use12Hours ? _hm12.format(DateTime(2000, 1, 1, v.hour, v.minute)) : hhmm(v));
    return FormField<TimeOfDay>(
      key: ValueKey('$label-$text'),
      initialValue: value,
      validator: (_) => requiredMessage != null && value == null ? requiredMessage : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final t = await showTimePicker(
            context: context,
            initialTime: value ?? TimeOfDay.now(),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: !use12Hours),
              child: child!,
            ),
          );
          if (t != null) onChanged(t);
        },
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: _label(label, requiredMessage != null),
            errorText: state.errorText ?? help,
            errorMaxLines: 3,
            suffixIcon: const Icon(Icons.schedule_rounded, size: 20),
          ),
          child: Text(text, style: AppFonts.panel(size: 14.5, color: c.textPrimary)),
        ),
      ),
    );
  }
}

// ─── Lists ────────────────────────────────────────────────────────────────────

/// Card of one table row: a title block, the row's ⋮ menu and its cells.
class RowCard extends StatelessWidget {
  const RowCard({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.onTitleTap,
    this.onMenu,
    this.menuPlaceholder,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final VoidCallback? onTitleTap;
  final VoidCallback? onMenu;

  /// Shown in place of the menu when the row has no actions ("—").
  final String? menuPlaceholder;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final titleText = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: onTitleTap != null ? c.primary : c.textPrimary),
    );
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ?leading,
                    if (onTitleTap != null) InkWell(onTap: onTitleTap, child: titleText) else titleText,
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(subtitle!, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
                  ],
                ),
              ),
              if (onMenu != null)
                IconButton(
                  tooltip: 'Actions',
                  visualDensity: VisualDensity.compact,
                  onPressed: onMenu,
                  icon: Icon(Icons.more_vert_rounded, color: c.textSecondary),
                )
              else if (menuPlaceholder != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 10, 0),
                  child: Text(menuPlaceholder!, style: AppFonts.panel(size: 13, color: c.textMuted)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Wrap(spacing: 12, runSpacing: 8, children: children),
          ),
        ],
      ),
    );
  }
}

/// A labelled cell of a [RowCard]; [child] replaces the text value.
class CellField extends StatelessWidget {
  const CellField(this.label, {super.key, this.value, this.child, this.color, this.bold = false, this.wide = false});
  final String label;
  final String? value;
  final Widget? child;
  final Color? color;
  final bool bold;

  /// Takes the card's full width (long text such as a reason).
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return LayoutBuilder(
      builder: (context, cons) {
        return SizedBox(
          width: wide ? cons.maxWidth : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: wide ? 0 : 130, maxWidth: wide ? double.infinity : 200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSubtle),
                ),
                const SizedBox(height: 2),
                child ??
                    Text(
                      value ?? '—',
                      maxLines: wide ? 4 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(
                        size: 13,
                        weight: bold ? FontWeight.w700 : FontWeight.w500,
                        color: color ?? c.textPrimary,
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A paged list inside a scroll view (the My Assets tables, history drawer).
class InlinePager<T> extends StatefulWidget {
  const InlinePager({super.key, required this.items, required this.pageSize, required this.itemBuilder, this.empty});
  final List<T> items;
  final int pageSize;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final Widget? empty;

  @override
  State<InlinePager<T>> createState() => _InlinePagerState<T>();
}

class _InlinePagerState<T> extends State<InlinePager<T>> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final total = widget.items.length;
    if (total == 0) return widget.empty ?? const SizedBox.shrink();
    final pages = (total / widget.pageSize).ceil();
    final page = _page.clamp(0, pages - 1);
    final start = page * widget.pageSize;
    final end = (start + widget.pageSize).clamp(0, total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = start; i < end; i++) ...[
          if (i > start) const SizedBox(height: 8),
          widget.itemBuilder(context, widget.items[i]),
        ],
        if (pages > 1)
          Row(
            children: [
              Expanded(
                child: Text('${start + 1}-$end of $total', style: AppFonts.panel(size: 12.5, color: c.textMuted)),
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
    );
  }
}

/// Section heading inside a tab ("My Asset Requests").
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 2),
    child: Text(
      text,
      style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: context.panel.textPrimary),
    ),
  );
}

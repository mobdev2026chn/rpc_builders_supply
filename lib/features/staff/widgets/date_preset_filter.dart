import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';

// The web panel's shared dashboard date filter (its `sM('today')` hook and the
// popover beside each dashboard title): Today / Last Week / This Month /
// This Year / Custom, defaulting to Today. Filtering is client-side on each
// record's own date, so screens call [DatePresetValue.contains].

enum DatePreset {
  today('Today'),
  lastWeek('Last Week'),
  thisMonth('This Month'),
  thisYear('This Year'),
  custom('Custom');

  const DatePreset(this.label);
  final String label;
}

DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime _endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

/// A preset, plus the From / To dates when it is [DatePreset.custom].
@immutable
class DatePresetValue {
  const DatePresetValue(this.preset, [this.custom]);

  /// The web's default.
  static const today = DatePresetValue(DatePreset.today);

  final DatePreset preset;
  final DateTimeRange? custom;

  /// The dates covered, start of the first day to end of the last
  /// (Last Week = today and the 6 days before it).
  DateTimeRange get range {
    final now = DateTime.now();
    final end = _endOfDay(now);
    return switch (preset) {
      DatePreset.lastWeek => DateTimeRange(start: _startOfDay(now.subtract(const Duration(days: 6))), end: end),
      DatePreset.thisMonth => DateTimeRange(start: DateTime(now.year, now.month), end: end),
      DatePreset.thisYear => DateTimeRange(start: DateTime(now.year), end: end),
      DatePreset.custom when custom != null => DateTimeRange(
        start: _startOfDay(custom!.start),
        end: _endOfDay(custom!.end),
      ),
      _ => DateTimeRange(start: _startOfDay(now), end: end),
    };
  }

  /// Whether [date] (local or UTC) falls in [range]; null dates never do.
  bool contains(DateTime? date) {
    if (date == null) return false;
    final d = date.toLocal();
    final r = range;
    return !d.isBefore(r.start) && !d.isAfter(r.end);
  }

  /// "Today (11 Dec 2026)" / "This Month: 01 Dec 2026 – 11 Dec 2026".
  String get label {
    final f = DateFormat('dd MMM yyyy');
    final r = range;
    return preset == DatePreset.today
        ? 'Today (${f.format(r.start)})'
        : '${preset.label}: ${f.format(r.start)} – ${f.format(r.end)}';
  }

  @override
  bool operator ==(Object other) =>
      other is DatePresetValue &&
      other.preset == preset &&
      other.custom?.start == custom?.start &&
      other.custom?.end == custom?.end;

  @override
  int get hashCode => Object.hash(preset, custom?.start, custom?.end);
}

/// The filter button: calendar icon and [DatePresetValue.label]; opens the
/// preset sheet and reports a new choice through [onChanged].
class DatePresetButton extends StatelessWidget {
  const DatePresetButton({super.key, required this.value, required this.onChanged});

  final DatePresetValue value;
  final ValueChanged<DatePresetValue> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = value.preset != DatePreset.today;
    return OutlinedButton.icon(
      onPressed: () async {
        final picked = await showDatePresetSheet(context, value);
        if (picked != null && picked != value) onChanged(picked);
      },
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: active ? c.action : c.textSecondary,
        backgroundColor: active ? c.actionSoft : null,
        side: BorderSide(color: active ? c.actionBorder : c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      icon: const Icon(Icons.calendar_month_outlined, size: 18),
      // OutlinedButton.icon already gives the label a Flexible.
      label: Text(
        value.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppFonts.panel(size: 12.5, weight: FontWeight.w600),
      ),
    );
  }
}

/// Opens the preset sheet; returns the new choice, or null when dismissed.
Future<DatePresetValue?> showDatePresetSheet(BuildContext context, DatePresetValue value) =>
    showModalBottomSheet<DatePresetValue>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _DatePresetSheet(value: value),
    );

/// The presets with the dates each covers, and for Custom a From / To pair
/// (no future dates, To not before From) applied together.
class _DatePresetSheet extends StatefulWidget {
  const _DatePresetSheet({required this.value});
  final DatePresetValue value;

  @override
  State<_DatePresetSheet> createState() => _DatePresetSheetState();
}

class _DatePresetSheetState extends State<_DatePresetSheet> {
  late DatePreset _picked = widget.value.preset;
  late DateTime? _from = widget.value.preset == DatePreset.custom ? widget.value.custom?.start : null;
  late DateTime? _to = widget.value.preset == DatePreset.custom ? widget.value.custom?.end : null;

  static final _short = DateFormat('dd MMM');
  static final _field = DateFormat('dd-MM-yyyy');

  bool get _canApply => _from != null && _to != null && !_startOfDay(_to!).isBefore(_startOfDay(_from!));

  Future<void> _pickDate({required bool from}) async {
    final today = DateTime.now();
    final first = from ? DateTime(2000) : (_from ?? DateTime(2000));
    var initial = (from ? _from : _to) ?? today;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(today)) initial = today;
    final picked = await showDatePicker(context: context, firstDate: first, lastDate: today, initialDate: initial);
    if (picked == null || !mounted) return;
    setState(() {
      if (from) {
        _from = picked;
        if (_to != null && _to!.isBefore(picked)) _to = null;
      } else {
        _to = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    Widget dateField(String label, DateTime? value, {required bool from}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary)),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: () => _pickDate(from: from),
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text(value == null ? 'Select date' : _field.format(value)),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
          ),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Date range',
                style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
              ),
            ),
            for (final preset in DatePreset.values)
              Builder(
                builder: (context) {
                  final on = preset == _picked;
                  final range = preset == DatePreset.custom ? null : DatePresetValue(preset).range;
                  return ListTile(
                    leading: Icon(
                      preset == DatePreset.custom ? Icons.date_range_outlined : Icons.calendar_today_outlined,
                      color: on ? c.action : c.textMuted,
                    ),
                    title: Text(
                      preset.label,
                      style: AppFonts.panel(
                        size: 14.5,
                        weight: on ? FontWeight.w700 : FontWeight.w500,
                        color: on ? c.action : c.textPrimary,
                      ),
                    ),
                    trailing: range == null
                        ? null
                        : Text(
                            preset == DatePreset.today
                                ? _short.format(range.start)
                                : '${_short.format(range.start)} – ${_short.format(range.end)}',
                            style: AppFonts.panel(size: 12.5, color: c.textMuted),
                          ),
                    onTap: () => preset == DatePreset.custom
                        ? setState(() => _picked = preset)
                        : Navigator.pop(context, DatePresetValue(preset)),
                  );
                },
              ),
            if (_picked == DatePreset.custom)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        dateField('From Date', _from, from: true),
                        const SizedBox(width: 12),
                        dateField('To Date', _to, from: false),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _canApply
                              ? () => Navigator.pop(
                                  context,
                                  DatePresetValue(DatePreset.custom, DateTimeRange(start: _from!, end: _to!)),
                                )
                              : null,
                          child: const Text('Apply'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else
              const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

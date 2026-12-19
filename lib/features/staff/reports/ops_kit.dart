import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../../../widgets/motion.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/staff_widgets.dart';

// Small helpers shared by the operations modules (Documents, Vehicles,
// Planning, Lab and Reports). Kept local to these modules on purpose.

/// Returns the repository registered in the widget tree (tests inject fakes
/// this way) or builds one over the app's shared [ApiClient].
T opsRepo<T>(BuildContext context, T Function(ApiClient api) create) {
  try {
    return Provider.of<T>(context, listen: false);
  } on ProviderNotFoundException {
    return create(context.read<ApiClient>());
  }
}

/// Opens an uploaded file (S3 URL) in the device's viewer.
Future<void> openFileUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  if (url.trim().isEmpty || uri == null || !uri.hasScheme) {
    showSnack(context, 'No file is attached.');
    return;
  }
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) showSnack(context, 'Could not open the file.');
  } catch (_) {
    if (context.mounted) showSnack(context, 'Could not open the file.');
  }
}

/// Launches `tel:` / `mailto:` / WhatsApp links.
Future<void> openContact(BuildContext context, Uri uri) async {
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) showSnack(context, 'No app available for this action.');
  } catch (_) {
    if (context.mounted) showSnack(context, 'No app available for this action.');
  }
}

Uri waUri(String phone) {
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  return Uri.parse('https://wa.me/${digits.length == 10 ? '91$digits' : digits}');
}

String fileSizeLabel(num? bytes) {
  final b = (bytes ?? 0).toDouble();
  if (b <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  final i = math.min(units.length - 1, (math.log(b) / math.log(1024)).floor());
  final v = b / math.pow(1024, i);
  return '${v.toStringAsFixed(i == 0 || v >= 100 ? 0 : 1)} ${units[i]}';
}

bool looksLikeImage(String nameOrUrl, [String mime = '']) =>
    mime.startsWith('image/') ||
    RegExp(r'\.(png|jpe?g|webp|gif|avif|bmp)(\?|$)', caseSensitive: false).hasMatch(nameOrUrl);

String ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Whole days from today until [d] (negative when past), like the web's
/// `Math.ceil((date - now) / 86400000)`.
int? daysUntil(DateTime? d) {
  if (d == null) return null;
  return (d.difference(DateTime.now()).inMinutes / (60 * 24)).ceil();
}

/// Maps free-form statuses to the panel's semantic colours.
Color statusColor(PanelColors c, String status) {
  final s = status.toLowerCase();
  bool has(List<String> keys) => keys.any(s.contains);
  if (has([
    'inactive',
    'expired',
    'overdue',
    'critical',
    'reject',
    'fail',
    'cancel',
    'drop',
    'lost',
    'decommission',
  ])) {
    return c.danger;
  }
  if (has([
    'revision',
    'pending',
    'due soon',
    'hold',
    'submitted',
    'maintenance',
    'high',
    'urgent',
    'review',
    'soon',
  ])) {
    return c.warning;
  }
  if (has([
    'verified',
    'approved',
    'completed',
    'active',
    'resolved',
    'pass',
    'paid',
    'converted',
    'valid',
    'deliver',
  ])) {
    return c.success;
  }
  if (has([
    'progress',
    'transit',
    'contacted',
    'assigned',
    'quotation',
    'negotiation',
    'scheduled',
    'new',
    'medium',
  ])) {
    return c.info;
  }
  return c.textMuted;
}

/// Red banner for a server error at the top of a form.
class FormErrorBanner extends StatelessWidget {
  const FormErrorBanner(this.message, {super.key});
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

/// Two-column grid of [KpiTile]s.
class KpiGrid extends StatelessWidget {
  const KpiGrid({super.key, required this.tiles, this.columns = 2});
  final List<Widget> tiles;
  final int columns;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 10.0;
        final w = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (i, t) in tiles.indexed) SizedBox(width: w, child: Reveal(index: i, child: t)),
          ],
        );
      },
    );
  }
}

/// Scrollable empty / error placeholder that still supports pull-to-refresh.
class RefreshableMessage extends StatelessWidget {
  const RefreshableMessage({super.key, required this.onRefresh, required this.child});
  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [const SizedBox(height: 60), child],
    ),
  );
}

/// Small rounded tag with an icon (expiry state, file count…).
class MiniTag extends StatelessWidget {
  const MiniTag(this.label, {super.key, required this.color, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 3)],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}

/// Field that opens a searchable bottom-sheet picker (employees, vehicles,
/// job workers…). [value] is matched against [items] with [idOf].
class SearchPickerField<T> extends StatelessWidget {
  const SearchPickerField({
    super.key,
    required this.label,
    required this.items,
    required this.value,
    required this.labelOf,
    required this.idOf,
    required this.onChanged,
    this.subtitleOf,
    this.icon = Icons.search_rounded,
    this.required = false,
    this.enabled = true,
    this.loading = false,
    this.hint,
  });

  final String label;
  final List<T> items;
  final String? value;
  final String Function(T) labelOf;
  final String? Function(T)? subtitleOf;
  final String Function(T) idOf;
  final ValueChanged<T?> onChanged;
  final IconData icon;
  final bool required;
  final bool enabled;
  final bool loading;
  final String? hint;

  T? get _selected {
    for (final i in items) {
      if (idOf(i) == value) return i;
    }
    return null;
  }

  Future<void> _open(BuildContext context) async {
    final picked = await showSearchPicker<T>(
      context,
      title: label,
      items: items,
      labelOf: labelOf,
      subtitleOf: subtitleOf,
      idOf: idOf,
      selectedId: value,
      allowClear: !required,
    );
    if (picked != null) onChanged(picked.item);
  }

  @override
  Widget build(BuildContext context) {
    final sel = _selected;
    final text = sel == null ? '' : labelOf(sel);
    return FormField<String>(
      key: ValueKey('$label-$value-${items.length}'),
      initialValue: value,
      validator: (_) => required && (value == null || value!.isEmpty) ? 'Please choose $label' : null,
      builder: (state) => InkWell(
        onTap: enabled && !loading ? () => _open(context) : null,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: hint,
            enabled: enabled,
            prefixIcon: Icon(icon, size: 20),
            errorText: state.errorText,
            suffixIcon: loading
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : const Icon(Icons.arrow_drop_down_rounded),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.panel(size: 14.5, color: context.panel.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// Result of [showSearchPicker]; `item == null` means "cleared".
class PickerResult<T> {
  const PickerResult(this.item);
  final T? item;
}

/// Searchable bottom-sheet list. Returns null when dismissed.
Future<PickerResult<T>?> showSearchPicker<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) labelOf,
  required String Function(T) idOf,
  String? Function(T)? subtitleOf,
  String? selectedId,
  bool allowClear = true,
}) {
  return showModalBottomSheet<PickerResult<T>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) => _PickerSheet<T>(
      title: title,
      items: items,
      labelOf: labelOf,
      subtitleOf: subtitleOf,
      selectedId: selectedId,
      idOf: idOf,
      allowClear: allowClear,
    ),
  );
}

class _PickerSheet<T> extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.items,
    required this.labelOf,
    required this.subtitleOf,
    required this.selectedId,
    required this.idOf,
    required this.allowClear,
  });
  final String title;
  final List<T> items;
  final String Function(T) labelOf;
  final String? Function(T)? subtitleOf;
  final String? selectedId;
  final String Function(T) idOf;
  final bool allowClear;

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final q = _q.toLowerCase();
    final list = widget.items
        .where(
          (i) =>
              q.isEmpty ||
              '${widget.labelOf(i)} ${widget.subtitleOf?.call(i) ?? ''}'.toLowerCase().contains(q),
        )
        .toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: AppFonts.panel(size: 17, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                  if (widget.allowClear && widget.selectedId != null)
                    TextButton(
                      onPressed: () => Navigator.pop(context, PickerResult<T>(null)),
                      child: const Text('Clear'),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: PanelSearchField(hint: 'Search…', onChanged: (v) => setState(() => _q = v)),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: list.isEmpty
                  ? const MessageView(icon: Icons.search_off_rounded, title: 'No matches')
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final item = list[i];
                        final sub = widget.subtitleOf?.call(item);
                        final on = widget.idOf(item) == widget.selectedId;
                        return ListTile(
                          title: Text(widget.labelOf(item)),
                          subtitle: sub == null || sub.isEmpty ? null : Text(sub),
                          trailing: on ? Icon(Icons.check_rounded, color: c.action) : null,
                          onTap: () => Navigator.pop(context, PickerResult<T>(item)),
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

// ─── Charts (drawn with the shared chart kit — no chart package) ────────────

const chartPalette = <Color>[
  Color(0xFF3B82F6),
  Color(0xFF10B981),
  Color(0xFFF97316),
  Color(0xFF8B5CF6),
  Color(0xFF06B6D4),
  Color(0xFFEC4899),
  Color(0xFFEAB308),
  Color(0xFF6366F1),
  Color(0xFF14B8A6),
  Color(0xFFEF4444),
];

Color? parseHexColor(String hex) {
  final h = hex.replaceAll('#', '').trim();
  if (h.length != 6) return null;
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

class ChartPoint {
  const ChartPoint(this.label, this.value, {this.color});
  final String label;
  final num value;
  final Color? color;
}

class ChartSeries {
  const ChartSeries(this.name, this.color, this.values);
  final String name;
  final Color color;
  final List<num> values;
}

/// Horizontal bars — reads well on a phone for category breakdowns. Each row
/// shows its value (and share, with [showShare]); tapping or hovering a row
/// shows the tooltip: the category, then the value with [seriesName].
class HorizontalBarChart extends StatelessWidget {
  const HorizontalBarChart({
    super.key,
    required this.points,
    this.valueLabel,
    this.seriesName = '',
    this.showShare = false,
  });
  final List<ChartPoint> points;
  final String Function(num)? valueLabel;

  /// What the values are ("Count"), after the value in the tooltip.
  final String seriesName;

  /// Each row's share of the total beside its value and in the tooltip.
  final bool showShare;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final max = points.fold<num>(0, (m, p) => p.value > m ? p.value : m);
    final total = points.fold<num>(0, (s, p) => s + p.value);
    String fmt(num v) => valueLabel?.call(v) ?? Fmt.number(v);
    Widget row(int i) {
      final p = points[i];
      final color = p.color ?? chartPalette[i % chartPalette.length];
      final share = '${total > 0 ? (p.value / total * 100).round() : 0}%';
      return kit.ChartTip(
        title: p.label,
        rows: [
          kit.ChartTipRow(fmt(p.value), name: seriesName, color: color),
          if (showShare) kit.ChartTipRow(share, name: 'of total'),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.panel(size: 12.5, color: c.textSecondary),
                    ),
                  ),
                  Text(
                    showShare ? '${fmt(p.value)} · $share' : fmt(p.value),
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: max <= 0 ? 0 : (p.value / max).toDouble().clamp(0.0, 1.0),
                  backgroundColor: c.bgMuted,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(children: [for (var i = 0; i < points.length; i++) row(i)]);
  }
}

/// Donut chart with a legend of values and shares underneath. Tapping (or
/// hovering) a slice, or tapping its legend entry, lifts the slice and shows
/// its value, name and share in the centre. Points without a colour take
/// [palette] in order.
class DonutChart extends StatefulWidget {
  const DonutChart({
    super.key,
    required this.points,
    this.size = 150,
    this.centerLabel,
    this.valueLabel,
    this.palette = chartPalette,
  });
  final List<ChartPoint> points;
  final double size;
  final String? centerLabel;
  final String Function(num)? valueLabel;
  final List<Color> palette;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _selected;

  /// The selection when a legend entry went down: the tap outside the donut
  /// clears it first, and a second tap on the chosen entry should still clear.
  int? _downSelected;

  @override
  void didUpdateWidget(DonutChart old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.points.length) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final points = widget.points;
    final total = points.fold<num>(0, (s, p) => s + p.value);
    String fmt(num v) => widget.valueLabel?.call(v) ?? Fmt.number(v);
    final colors = [
      for (var i = 0; i < points.length; i++) points[i].color ?? widget.palette[i % widget.palette.length],
    ];
    return Column(
      children: [
        kit.InteractiveDonut(
          size: widget.size,
          thickness: widget.size * 0.16,
          slices: [for (var i = 0; i < points.length; i++) kit.ChartSlice(points[i].label, points[i].value, colors[i])],
          valueFormat: fmt,
          track: c.bgMuted,
          selected: _selected,
          onSelected: (i) => setState(() => _selected = i),
          center: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.valueLabel?.call(total) ?? Fmt.compact(total),
                style: AppFonts.panel(size: 17, weight: FontWeight.w800, color: c.textPrimary),
              ),
              if (widget.centerLabel != null)
                Text(widget.centerLabel!, style: AppFonts.panel(size: 11, color: c.textMuted)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < points.length; i++)
              Listener(
                onPointerDown: (_) => _downSelected = _selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _selected = _downSelected == i ? null : i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    decoration: BoxDecoration(
                      color: _selected == i ? c.bgMuted : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            '${points[i].label} · ${fmt(points[i].value)}'
                            '${total > 0 ? ' · ${(points[i].value / total * 100).round()}%' : ''}',
                            style: AppFonts.panel(size: 11.5, color: c.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Multi-series area trend with a value axis, x labels under the points, a
/// legend for two or more series ([showLegend] overrides) and a crosshair
/// tooltip on tap, drag or hover. [valueFormat] formats the tooltip values
/// (default: numbers in full), [axisFormat] the axis ticks (e.g.
/// [kit.chartAxisMoney]; plain compact numbers by default).
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.labels,
    required this.series,
    this.height = 170,
    this.valueFormat,
    this.axisFormat,
    this.showLegend,
  });
  final List<String> labels;
  final List<ChartSeries> series;
  final double height;
  final kit.ChartFormat? valueFormat;
  final kit.ChartFormat? axisFormat;
  final bool? showLegend;

  @override
  Widget build(BuildContext context) => kit.CartesianChart(
    kind: kit.ChartKind.area,
    labels: labels,
    series: [for (final s in series) kit.ChartSeries(s.name, s.values, s.color)],
    height: height,
    valueFormat: valueFormat,
    axisFormat: axisFormat,
    showLegend: showLegend,
  );
}

/// A titled card wrapping a chart, with an empty message when there is no data.
class ChartCard extends StatelessWidget {
  const ChartCard({
    super.key,
    required this.title,
    required this.child,
    this.isEmpty = false,
    this.emptyText,
  });
  final String title;
  final Widget child;
  final bool isEmpty;
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary),
          ),
          const SizedBox(height: 14),
          if (isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(
                emptyText ?? 'No data for this period',
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 13, color: c.textMuted),
              ),
            )
          else
            child,
        ],
      ),
    );
  }
}

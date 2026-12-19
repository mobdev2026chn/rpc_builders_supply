import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/motion.dart';
import '../widgets/chart_kit.dart' as kit;
import '../widgets/staff_widgets.dart';

// Charts for the HR and Accounts dashboards (no chart package), drawn with
// the shared chart kit: value axes, category labels, legends with values and
// a tooltip on tap, drag or hover, like the web's recharts. Categorical
// colours come from a CVD-validated 8-slot palette, assigned in fixed order,
// with a separate step set for dark mode; every chart has a legend or value
// labels so colour never carries meaning alone.

const _seriesLight = [
  Color(0xFF257DE0),
  Color(0xFFF47230),
  Color(0xFF00B894),
  Color(0xFFF2A600),
  Color(0xFFEE7FAC),
  Color(0xFF008A17),
  Color(0xFF6A4CE2),
  Color(0xFFEC4647),
];

const _seriesDark = [
  Color(0xFF338CED),
  Color(0xFFE76624),
  Color(0xFF00A888),
  Color(0xFFD28E05),
  Color(0xFFE24D8B),
  Color(0xFF0AAC23),
  Color(0xFF9887EF),
  Color(0xFFEB6263),
];

/// Categorical slot [i] (0-based) for the current theme.
Color seriesColor(BuildContext context, int i) {
  final list = context.panel.isDark ? _seriesDark : _seriesLight;
  return list[i % list.length];
}

class ChartDatum {
  const ChartDatum(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

/// Keeps the first [max] − 1 entries and folds the rest into "Other" so a
/// ninth hue is never generated.
List<(String, double)> foldToOther(List<(String, double)> items, {int max = 8}) {
  if (items.length <= max) return items;
  final sorted = [...items]..sort((a, b) => b.$2.compareTo(a.$2));
  final head = sorted.take(max - 1).toList();
  final rest = sorted.skip(max - 1).fold<double>(0, (s, e) => s + e.$2);
  return [...head, ('Other', rest)];
}

// ═══════════════════════════════════════════════════════════════════════════
// Card + legend
// ═══════════════════════════════════════════════════════════════════════════

class ChartCard extends StatelessWidget {
  const ChartCard({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.empty,
    required this.child,
  });
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// When set, shown instead of [child] (no data).
  final String? empty;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppFonts.panel(size: 15.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    if (subtitle != null)
                      Text(subtitle!, style: AppFonts.panel(size: 12, color: c.textMuted)),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          if (empty != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(empty!, style: AppFonts.panel(size: 13, color: c.textMuted)),
              ),
            )
          else
            child,
        ],
      ),
    );
  }
}

class LegendDot extends StatelessWidget {
  const LegendDot({super.key, required this.label, required this.color, this.value});
  final String label;
  final Color color;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    // Label and value share one text so a long value wraps instead of overflowing.
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              style: AppFonts.panel(size: 12.5, color: c.textSecondary),
              children: [
                TextSpan(text: label),
                if (value != null) ...[
                  const TextSpan(text: '  '),
                  TextSpan(
                    text: value,
                    style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ],
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Donut (department distribution, financial summary, receivables vs payables)
// ═══════════════════════════════════════════════════════════════════════════

/// A donut with a legend of values and shares. Tapping (or hovering) a slice,
/// or tapping its legend row, lifts the slice and shows its value, name and
/// share in the centre; [format] formats the values.
class DonutChart extends StatefulWidget {
  const DonutChart({
    super.key,
    required this.data,
    this.centerValue,
    this.centerLabel,
    this.format,
    this.size = 150,
  });

  final List<ChartDatum> data;
  final String? centerValue;
  final String? centerLabel;
  final String Function(double)? format;
  final double size;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart> {
  int? _selected;

  /// The selection when a legend row went down: the tap outside the donut
  /// clears it first, and a second tap on the chosen row should still clear.
  int? _downSelected;

  @override
  void didUpdateWidget(DonutChart old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= widget.data.length) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final data = widget.data;
    final size = widget.size;
    final total = data.fold<double>(0, (s, d) => s + d.value);
    String fmt(double v) => widget.format?.call(v) ?? Fmt.number(v);
    final chart = kit.InteractiveDonut(
      size: size,
      slices: [for (final d in data) kit.ChartSlice(d.label, d.value, d.color)],
      valueFormat: (v) => fmt(v.toDouble()),
      track: c.bgMuted,
      selected: _selected,
      onSelected: (i) => setState(() => _selected = i),
      center: widget.centerValue == null && widget.centerLabel == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.centerValue != null)
                  Text(
                    widget.centerValue!,
                    style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary),
                  ),
                if (widget.centerLabel != null)
                  Text(widget.centerLabel!, style: AppFonts.panel(size: 11, color: c.textMuted)),
              ],
            ),
    );
    final legend = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, d) in data.indexed)
          Listener(
            onPointerDown: (_) => _downSelected = _selected,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _selected = _downSelected == i ? null : i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                decoration: BoxDecoration(
                  color: _selected == i ? c.bgMuted : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: LegendDot(
                  label: d.label,
                  color: d.color,
                  value: '${fmt(d.value)}${total > 0 ? '  ·  ${(d.value / total * 100).round()}%' : ''}',
                ),
              ),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= size + 150) {
          return Row(
            children: [
              chart,
              const SizedBox(width: 16),
              Expanded(child: legend),
            ],
          );
        }
        return Column(children: [chart, const SizedBox(height: 12), legend]);
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Semicircle gauge (attendance rate)
// ═══════════════════════════════════════════════════════════════════════════

class GaugeChart extends StatelessWidget {
  const GaugeChart({super.key, required this.percent, required this.color, required this.caption});
  final double percent;
  final Color color;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SizedBox(
      height: 120,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          ChartReveal(
            style: ChartRevealStyle.arc,
            chart: CustomPaint(
              size: const Size(220, 120),
              painter: _GaugePainter(
                value: (percent / 100).clamp(0, 1).toDouble(),
                color: color,
                track: c.bgMuted,
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${percent.round()}%',
                style: AppFonts.panel(size: 24, weight: FontWeight.w800, color: c.textPrimary),
              ),
              Text(caption, style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.value, required this.color, required this.track});
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final r = math.min(size.width / 2, size.height) - stroke / 2;
    final rect = Rect.fromCircle(center: Offset(size.width / 2, size.height - 2), radius: r);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, math.pi, math.pi, false, p..color = track);
    if (value > 0) canvas.drawArc(rect, math.pi, math.pi * value, false, p..color = color);
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) => old.value != value || old.color != color;
}

// ═══════════════════════════════════════════════════════════════════════════
// Horizontal bars (department salary, expense breakdown)
// ═══════════════════════════════════════════════════════════════════════════

/// One row per category: the name, the bar and its value (and share, with
/// [showShare]). Tapping or hovering a row shows the tooltip: the category,
/// then the value with [seriesName] ("Amount (₹)", "Avg Salary").
class HBarChart extends StatelessWidget {
  const HBarChart({
    super.key,
    required this.data,
    required this.format,
    this.seriesName = '',
    this.showShare = false,
  });
  final List<ChartDatum> data;
  final String Function(double) format;

  /// What the values are, after the value in the tooltip.
  final String seriesName;

  /// Each row's share of the total beside its value and in the tooltip.
  final bool showShare;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final maxV = data.fold<double>(0, (m, d) => math.max(m, d.value));
    final total = data.fold<double>(0, (s, d) => s + d.value);
    String share(ChartDatum d) => '${total > 0 ? (d.value / total * 100).round() : 0}%';
    String valueText(ChartDatum d) => showShare ? '${format(d.value)} · ${share(d)}' : format(d.value);
    final valueStyle = AppFonts.panel(size: 12, weight: FontWeight.w700, color: c.textPrimary);
    // One value column as wide as the widest value, so the bars share a scale.
    var widest = 0.0;
    for (final d in data) {
      final tp = TextPainter(
        text: TextSpan(text: valueText(d), style: valueStyle),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, tp.width);
      tp.dispose();
    }
    return LayoutBuilder(
      builder: (context, box) {
        final valueW = math.min(widest + 2, box.maxWidth * 0.4);
        return Column(
          children: [
            for (final d in data)
              kit.ChartTip(
                title: d.label,
                rows: [
                  kit.ChartTipRow(format(d.value), name: seriesName, color: d.color),
                  if (showShare) kit.ChartTipRow(share(d), name: 'of total'),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 92,
                        child: Text(
                          d.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 12, color: c.textSecondary),
                        ),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, cons) => Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              height: 14,
                              width: maxV <= 0 ? 2 : math.max(2, cons.maxWidth * d.value / maxV),
                              decoration: BoxDecoration(
                                color: d.color,
                                borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: valueW,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(valueText(d), maxLines: 1, style: valueStyle),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Grouped columns (weekly attendance) and area trend (monthly revenue vs
// expenses): value axis, category labels, legend and a tooltip on tap, drag
// or hover (a highlighted band for columns, a crosshair for the trend).
// ═══════════════════════════════════════════════════════════════════════════

class ChartSeries {
  const ChartSeries(this.name, this.color, this.values);
  final String name;
  final Color color;
  final List<double> values;
}

List<kit.ChartSeries> _kitSeries(List<ChartSeries> series) => [
  for (final s in series) kit.ChartSeries(s.name, s.values, s.color),
];

/// Grouped columns. [format] formats the tooltip values (default: numbers in
/// full); [axisFormat] the axis ticks (default: whole counts in full).
class GroupedBarChart extends StatelessWidget {
  const GroupedBarChart({
    super.key,
    required this.labels,
    required this.series,
    this.format,
    this.axisFormat,
    this.height = 170,
  });
  final List<String> labels;
  final List<ChartSeries> series;
  final String Function(double)? format;
  final kit.ChartFormat? axisFormat;
  final double height;

  @override
  Widget build(BuildContext context) {
    final f = format;
    return kit.CartesianChart(
      labels: labels,
      series: _kitSeries(series),
      height: height,
      valueFormat: f == null ? null : (v) => f(v.toDouble()),
      axisFormat: axisFormat,
    );
  }
}

/// Area trend. [format] formats the tooltip values; [axisFormat] the axis
/// ticks (e.g. [kit.chartAxisMoney]; plain compact numbers by default).
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.labels,
    required this.series,
    required this.format,
    this.axisFormat,
    this.height = 200,
  });
  final List<String> labels;
  final List<ChartSeries> series;
  final String Function(double) format;
  final kit.ChartFormat? axisFormat;
  final double height;

  @override
  Widget build(BuildContext context) => kit.CartesianChart(
    kind: kit.ChartKind.area,
    labels: labels,
    series: _kitSeries(series),
    height: height,
    valueFormat: (v) => format(v.toDouble()),
    axisFormat: axisFormat,
  );
}

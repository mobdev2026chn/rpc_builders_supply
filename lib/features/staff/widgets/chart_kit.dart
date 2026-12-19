import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/motion.dart';

// Shared chart pieces for the staff dashboards: a cartesian chart (bars,
// grouped / stacked bars, lines, areas) with value axis, category labels,
// gridlines, legend and a touch / hover tooltip; an interactive donut; and a
// tap / hover tooltip for any mark (bar rows, gauges). The web dashboards use
// recharts, whose charts all show a tooltip on hover — on a phone the same
// readout opens on tap or drag.

typedef ChartFormat = String Function(num value);

/// Axis ticks: in full under 10,000, compact above (12K, 1.5L, 2Cr).
String chartAxisNumber(num v) => v.abs() >= 10000 ? Fmt.compact(v) : Fmt.number(v);

/// Money axis ticks: ₹ compact (₹500, ₹12K, ₹1.5L, ₹2Cr), without a bare ".0" (₹1L, not ₹1.0L).
String chartAxisMoney(num v) => Fmt.inrCompact(v).replaceFirst(RegExp(r'\.0(?=[A-Za-z]+$)'), '');

/// Clean tick values from [minV] to at least [maxV] (about [count] steps).
/// Whole-number data never gets fractional ticks (a 2.5 step becomes 3, as
/// recharts' `allowDecimals={false}` rounds its step up).
List<double> chartNiceTicks(double maxV, {double minV = 0, int count = 4, bool whole = false}) {
  if (!(maxV > minV)) return [for (var i = 0; i <= count; i++) minV + i.toDouble()];
  final raw = (maxV - minV) / count;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final r = raw / mag;
  var step = (r <= 1 ? 1 : (r <= 2 ? 2 : (r <= 2.5 ? 2.5 : (r <= 5 ? 5 : 10)))) * mag;
  if (whole) step = math.max(1, step.ceilToDouble());
  final lo = (minV / step).floor() * step;
  final hi = (maxV / step).ceil() * step;
  return [for (var v = lo; v <= hi + step / 2; v += step) double.parse(v.toStringAsFixed(6))];
}

/// One series of a [CartesianChart].
class ChartSeries {
  const ChartSeries(this.name, this.values, this.color, {this.colors});
  final String name;
  final List<num> values;
  final Color color;

  /// Optional per-point bar colours (the web's per-cell fills); [color] fills the rest.
  final List<Color>? colors;

  Color colorAt(int i) {
    final c = colors;
    return c != null && i < c.length ? c[i] : color;
  }
}

enum ChartKind {
  /// One bar per category (grouped side by side when there are several series).
  bars,

  /// Series stacked in one bar per category.
  stacked,

  /// Lines with point markers.
  line,

  /// Lines with a soft fill down to the axis.
  area,
}

// ─── Tooltip card ─────────────────────────────────────────────────────────────

/// One row of a chart tooltip: the value leads, the series name follows,
/// keyed by a short stroke of the series colour.
class ChartTipRow {
  const ChartTipRow(this.value, {this.name = '', this.color});
  final String value;
  final String name;
  final Color? color;
}

/// The tooltip card every chart uses.
class ChartTipCard extends StatelessWidget {
  const ChartTipCard({super.key, this.title, required this.rows});
  final String? title;
  final List<ChartTipRow> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null && title!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                title!,
                style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textSecondary),
              ),
            ),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (r.color != null) ...[
                    Container(
                      width: 12,
                      height: 3,
                      decoration: BoxDecoration(color: r.color, borderRadius: BorderRadius.circular(2)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    r.value,
                    style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                  if (r.name.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 11.5, color: c.textMuted),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Wraps a mark (a bar row, a gauge, a legend row) with the chart tooltip:
/// it opens on tap on a phone and on hover with a mouse.
class ChartTip extends StatelessWidget {
  const ChartTip({super.key, this.title, required this.rows, required this.child});
  final String? title;
  final List<ChartTipRow> rows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final value = AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary);
    final muted = AppFonts.panel(size: 11.5, color: c.textMuted);
    final lines = <List<InlineSpan>>[
      if (title != null && title!.isNotEmpty)
        [
          TextSpan(
            text: title,
            style: AppFonts.panel(size: 11.5, weight: FontWeight.w600, color: c.textSecondary),
          ),
        ],
      for (final r in rows)
        [
          if (r.color != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Container(
                width: 12,
                height: 3,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(color: r.color, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          TextSpan(text: r.value, style: value),
          if (r.name.isNotEmpty) TextSpan(text: '  ${r.name}', style: muted),
        ],
    ];
    return Tooltip(
      triggerMode: TooltipTriggerMode.tap,
      waitDuration: Duration.zero,
      showDuration: const Duration(seconds: 3),
      preferBelow: false,
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      richMessage: TextSpan(
        children: [
          for (var i = 0; i < lines.length; i++) ...[if (i > 0) const TextSpan(text: '\n'), ...lines[i]],
        ],
      ),
      child: child,
    );
  }
}

/// The legend of a chart with two or more series: a swatch (a short line
/// for lines) and the name, in text colours.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.items, this.lines = false});
  final List<(String, Color)> items;
  final bool lines;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        for (final (name, color) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: lines ? 14 : 10,
                height: lines ? 3 : 10,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(lines ? 2 : 3)),
              ),
              const SizedBox(width: 6),
              Text(name, style: AppFonts.panel(size: 11.5, color: c.textSecondary)),
            ],
          ),
      ],
    );
  }
}

// ─── Cartesian chart ──────────────────────────────────────────────────────────

/// Bars / grouped bars / stacked bars / lines / areas over category [labels],
/// with a value axis, category labels, hairline gridlines, a legend for two
/// or more series and a tooltip on tap, drag or hover (a crosshair for lines,
/// a highlighted band for bars). [valueFormat] formats tooltip values,
/// [axisFormat] the axis ticks; [tooltipTitle] replaces the category label
/// as the tooltip heading (e.g. a full date).
class CartesianChart extends StatefulWidget {
  const CartesianChart({
    super.key,
    required this.labels,
    required this.series,
    this.kind = ChartKind.bars,
    this.height = 220,
    this.valueFormat,
    this.axisFormat,
    this.showLegend,
    this.tooltipTitle,
    this.showValues = false,
    this.stackTotal = true,
    this.tooltipRows,
    this.labelAngle = 0,
  });

  final List<String> labels;
  final List<ChartSeries> series;
  final ChartKind kind;
  final double height;
  final ChartFormat? valueFormat;
  final ChartFormat? axisFormat;

  /// Defaults to two or more series.
  final bool? showLegend;
  final String Function(int index)? tooltipTitle;

  /// The value on each bar's cap (single-series bars), when it fits.
  final bool showValues;

  /// A "Total" row in a stacked chart's tooltip.
  final bool stackTotal;

  /// The tooltip rows of category `index`, in place of one row per series
  /// (e.g. to list a figure that is not plotted).
  final List<ChartTipRow> Function(int index)? tooltipRows;

  /// Slants the category labels by this many degrees (the web's `angle={-25}`
  /// on phones) when level ones would not all fit, each rising to the right
  /// and ending under its slot, so long names still label every category;
  /// 0 keeps them level (skipping some when crowded). The sign is ignored.
  final double labelAngle;

  @override
  State<CartesianChart> createState() => _CartesianChartState();
}

class _CartesianChartState extends State<CartesianChart> {
  int? _active;

  void _set(int? i) {
    if (i != _active) setState(() => _active = i);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final legend = widget.showLegend ?? widget.series.length > 1;
    final axisStyle = AppFonts.panel(size: 10.5, color: c.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, box) {
              final g = _Geometry.of(widget, box.biggest, axisStyle);
              if (g == null) return const SizedBox.shrink();
              final active = _active != null && _active! < g.n ? _active : null;
              return TapRegion(
                onTapOutside: (_) => _set(null),
                child: MouseRegion(
                  onHover: (e) => _set(g.indexAt(e.localPosition.dx)),
                  onExit: (_) => _set(null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) {
                      final i = g.indexAt(d.localPosition.dx);
                      _set(i == _active ? null : i);
                    },
                    onHorizontalDragStart: (d) => _set(g.indexAt(d.localPosition.dx)),
                    onHorizontalDragUpdate: (d) => _set(g.indexAt(d.localPosition.dx)),
                    onLongPressStart: (d) => _set(g.indexAt(d.localPosition.dx)),
                    onLongPressMoveUpdate: (d) => _set(g.indexAt(d.localPosition.dx)),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: motionDuration(context, 800),
                            curve: Curves.easeOutCubic,
                            builder: (context, t, _) => CustomPaint(
                              painter: _CartesianPainter(
                                g: g,
                                chart: widget,
                                t: t,
                                active: active,
                                grid: c.borderSubtle,
                                cursor: c.textMuted.withValues(alpha: 0.10),
                                crosshair: c.textMuted.withValues(alpha: 0.55),
                                surface: c.bgCard,
                                axisStyle: axisStyle,
                                valueStyle: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSecondary),
                              ),
                            ),
                          ),
                        ),
                        if (active != null)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomSingleChildLayout(
                                delegate: _TipLayout(g.xAt(active), g.plot),
                                child: _tip(g, active),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (legend) ...[
          const SizedBox(height: 10),
          ChartLegend(items: [for (final s in widget.series) (s.name, s.color)], lines: widget.kind == ChartKind.line),
        ],
      ],
    );
  }

  Widget _tip(_Geometry g, int i) {
    final title = widget.tooltipTitle?.call(i) ?? (i < widget.labels.length ? widget.labels[i] : '');
    final custom = widget.tooltipRows?.call(i);
    if (custom != null) return ChartTipCard(title: title, rows: custom);
    final fmt = widget.valueFormat ?? ((num v) => Fmt.number(v));
    final multi = widget.series.length > 1;
    final rows = [
      for (final s in widget.series)
        ChartTipRow(fmt(i < s.values.length ? s.values[i] : 0), name: multi ? s.name : '', color: s.colorAt(i)),
    ];
    if (widget.kind == ChartKind.stacked && multi && widget.stackTotal) {
      num total = 0;
      for (final s in widget.series) {
        total += i < s.values.length ? s.values[i] : 0;
      }
      rows.add(ChartTipRow(fmt(total), name: 'Total'));
    }
    return ChartTipCard(title: title, rows: rows);
  }
}

/// Places the tooltip beside the active category, at the top of the plot.
class _TipLayout extends SingleChildLayoutDelegate {
  _TipLayout(this.x, this.plot);
  final double x;
  final Rect plot;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: math.min(230, constraints.maxWidth));

  @override
  Offset getPositionForChild(Size size, Size child) {
    var left = x + 12;
    if (left + child.width > size.width) left = x - 12 - child.width;
    left = left.clamp(0.0, math.max(0.0, size.width - child.width)).toDouble();
    final top = plot.top.clamp(0.0, math.max(0.0, size.height - child.height)).toDouble();
    return Offset(left, top);
  }

  @override
  bool shouldRelayout(_TipLayout old) => old.x != x || old.plot != plot;
}

/// The plot area, value scale and category slots of a [CartesianChart].
class _Geometry {
  _Geometry({
    required this.plot,
    required this.n,
    required this.ticks,
    required this.tickLabels,
    required this.labelEvery,
    required this.labelWidth,
    this.slanted = false,
  });

  final Rect plot;
  final int n;
  final List<double> ticks;
  final List<String> tickLabels;

  /// Every [labelEvery]-th category label is drawn when they don't all fit.
  final int labelEvery;
  final double labelWidth;

  /// The category labels are slanted by the chart's labelAngle.
  final bool slanted;

  double get lo => ticks.first;
  double get hi => ticks.last;
  double get slot => plot.width / n;
  double xAt(int i) => plot.left + slot * (i + 0.5);
  double yAt(num v) => plot.bottom - plot.height * ((v - lo) / (hi - lo));
  int indexAt(double dx) => ((dx - plot.left) / slot).floor().clamp(0, n - 1);

  static _Geometry? of(CartesianChart w, Size size, TextStyle axisStyle) {
    final n = w.labels.isNotEmpty ? w.labels.length : w.series.fold<int>(0, (m, s) => math.max(m, s.values.length));
    if (n == 0 || !size.width.isFinite || size.width <= 0) return null;
    num v(ChartSeries s, int i) => i < s.values.length ? s.values[i] : 0;
    var maxV = 0.0, minV = 0.0;
    var whole = true;
    for (var i = 0; i < n; i++) {
      if (w.kind == ChartKind.stacked) {
        var pos = 0.0, neg = 0.0;
        for (final s in w.series) {
          final x = v(s, i).toDouble();
          if (x >= 0) {
            pos += x;
          } else {
            neg += x;
          }
        }
        maxV = math.max(maxV, pos);
        minV = math.min(minV, neg);
      }
      for (final s in w.series) {
        final x = v(s, i);
        if (x != x.roundToDouble()) whole = false;
        if (w.kind != ChartKind.stacked) {
          maxV = math.max(maxV, x.toDouble());
          minV = math.min(minV, x.toDouble());
        }
      }
    }
    final ticks = chartNiceTicks(maxV, minV: minV, whole: whole);
    final fmt = w.axisFormat ?? chartAxisNumber;
    final tickLabels = [for (final t in ticks) fmt(t)];
    var axisW = 0.0;
    for (final s in tickLabels) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: axisStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      axisW = math.max(axisW, tp.width);
    }
    var widest = 0.0, lineH = 0.0;
    for (final l in w.labels) {
      final tp = TextPainter(
        text: TextSpan(text: l, style: axisStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      widest = math.max(widest, math.min(tp.width, 90));
      lineH = math.max(lineH, tp.height);
    }
    final top = w.showValues ? 18.0 : 8.0;
    final left = axisW + 8, right = size.width - 6;
    if (right <= left) return null;
    final slot = (right - left) / n;
    var every = math.max(1, ((widest + 8) / slot).ceil());
    // Labels slant (when asked to) only if level ones would skip some; then
    // they take the height of their slant under the plot, and need only a
    // line's height of room across it.
    final angle = w.labelAngle.abs().clamp(0.0, 90.0) * math.pi / 180;
    final slant = every > 1 && angle > 0 ? angle : 0.0;
    if (slant > 0) every = math.max(1, ((lineH / math.sin(slant) + 2) / slot).ceil());
    final below = slant == 0 ? 22.0 : 8 + widest * math.sin(slant) + lineH * math.cos(slant);
    final plot = Rect.fromLTRB(left, top, right, size.height - below);
    if (plot.width <= 0 || plot.height <= 0) return null;
    return _Geometry(
      plot: plot,
      n: n,
      ticks: ticks,
      tickLabels: tickLabels,
      labelEvery: every,
      labelWidth: math.max(slot * every - 4, 24),
      slanted: slant > 0,
    );
  }
}

class _CartesianPainter extends CustomPainter {
  _CartesianPainter({
    required this.g,
    required this.chart,
    required this.t,
    required this.active,
    required this.grid,
    required this.cursor,
    required this.crosshair,
    required this.surface,
    required this.axisStyle,
    required this.valueStyle,
  });

  final _Geometry g;
  final CartesianChart chart;
  final double t;
  final int? active;
  final Color grid;
  final Color cursor;
  final Color crosshair;
  final Color surface;
  final TextStyle axisStyle;
  final TextStyle valueStyle;

  num _v(ChartSeries s, int i) => i < s.values.length ? s.values[i] : 0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = g.plot;
    final lines = chart.kind == ChartKind.line || chart.kind == ChartKind.area;

    // Highlighted band behind the active bar group.
    if (active != null && !lines) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(g.xAt(active!) - g.slot / 2 + 1, plot.top, g.xAt(active!) + g.slot / 2 - 1, plot.bottom),
          const Radius.circular(6),
        ),
        Paint()..color = cursor,
      );
    }

    // Gridlines and value axis.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k < g.ticks.length; k++) {
      final y = g.yAt(g.ticks[k]).roundToDouble() + 0.5;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      _text(canvas, g.tickLabels[k], Offset(0, y - 7), plot.left - 6, align: TextAlign.right);
    }

    // Category labels.
    for (var i = 0; i < g.n; i += g.labelEvery) {
      if (i >= chart.labels.length) break;
      final x = g.xAt(i);
      final style = i == active ? axisStyle.copyWith(fontWeight: FontWeight.w700) : axisStyle;
      if (g.slanted) {
        _slanted(canvas, chart.labels[i], Offset(x, plot.bottom + 6), style);
        continue;
      }
      _text(
        canvas,
        chart.labels[i],
        Offset(x - g.labelWidth / 2, plot.bottom + 6),
        g.labelWidth,
        align: TextAlign.center,
        style: style,
      );
    }

    if (lines) {
      _paintLines(canvas);
    } else {
      _paintBars(canvas);
    }
  }

  void _paintBars(Canvas canvas) {
    final series = chart.series;
    final zero = g.yAt(0);
    if (chart.kind == ChartKind.stacked) {
      final w = math.min(24.0, g.slot * 0.6);
      for (var i = 0; i < g.n; i++) {
        var pos = zero, neg = zero;
        final x = g.xAt(i);
        final visible = [
          for (var k = 0; k < series.length; k++)
            if (_v(series[k], i) != 0) k,
        ];
        for (var j = 0; j < visible.length; j++) {
          final s = series[visible[j]];
          final h = (zero - g.yAt(_v(s, i))) * t;
          final last = j == visible.length - 1;
          Rect r;
          if (h >= 0) {
            r = Rect.fromLTRB(x - w / 2, pos - h, x + w / 2, pos - (j > 0 ? 2 : 0));
            pos -= h;
          } else {
            r = Rect.fromLTRB(x - w / 2, neg + (j > 0 ? 2 : 0), x + w / 2, neg - h);
            neg -= h;
          }
          if (r.height <= 0) continue;
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              r,
              topLeft: last && h >= 0 ? const Radius.circular(4) : Radius.zero,
              topRight: last && h >= 0 ? const Radius.circular(4) : Radius.zero,
            ),
            Paint()..color = _dim(s.colorAt(i), i),
          );
        }
      }
      return;
    }
    final m = series.length;
    final groupW = math.min(g.slot * 0.72, m * 24.0 + (m - 1) * 2);
    final w = (groupW - (m - 1) * 2) / m;
    for (var i = 0; i < g.n; i++) {
      final left = g.xAt(i) - groupW / 2;
      for (var k = 0; k < m; k++) {
        final v = _v(series[k], i);
        final y = zero - (zero - g.yAt(v)) * t;
        final x0 = left + k * (w + 2);
        final r = Rect.fromLTRB(x0, math.min(y, zero), x0 + w, math.max(y, zero));
        if (r.height > 0) {
          final up = v >= 0;
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              r,
              topLeft: up ? const Radius.circular(4) : Radius.zero,
              topRight: up ? const Radius.circular(4) : Radius.zero,
              bottomLeft: up ? Radius.zero : const Radius.circular(4),
              bottomRight: up ? Radius.zero : const Radius.circular(4),
            ),
            Paint()..color = _dim(series[k].colorAt(i), i),
          );
        }
        if (chart.showValues && m == 1 && t >= 1) {
          final label = (chart.valueFormat ?? chartAxisNumber)(v);
          final tp = TextPainter(
            text: TextSpan(text: label, style: valueStyle),
            textDirection: TextDirection.ltr,
          )..layout();
          if (tp.width <= g.slot - 2) {
            tp.paint(canvas, Offset(g.xAt(i) - tp.width / 2, math.min(y, zero) - tp.height - 2));
          }
        }
      }
    }
  }

  void _paintLines(Canvas canvas) {
    final plot = g.plot;
    if (active != null) {
      final x = g.xAt(active!);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = crosshair
          ..strokeWidth = 1,
      );
    }
    final dots = g.n <= 16;
    final zero = g.yAt(math.max(0, g.lo));
    for (final s in chart.series) {
      final pts = [for (var i = 0; i < g.n; i++) Offset(g.xAt(i), zero - (zero - g.yAt(_v(s, i))) * t)];
      if (pts.isEmpty) continue;
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        final midX = (pts[i - 1].dx + pts[i].dx) / 2;
        line.cubicTo(midX, pts[i - 1].dy, midX, pts[i].dy, pts[i].dx, pts[i].dy);
      }
      if (chart.kind == ChartKind.area) {
        final fill = Path.from(line)
          ..lineTo(pts.last.dx, zero)
          ..lineTo(pts.first.dx, zero)
          ..close();
        canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [s.color.withValues(alpha: 0.28), s.color.withValues(alpha: 0.02)],
            ).createShader(plot),
        );
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      for (var i = 0; i < pts.length; i++) {
        final on = i == active;
        if (!dots && !on) continue;
        final r = on ? 5.5 : 3.5;
        canvas.drawCircle(pts[i], r + 2, Paint()..color = surface);
        canvas.drawCircle(pts[i], r, Paint()..color = s.color);
      }
    }
  }

  /// Bars outside the active group step back while one is highlighted.
  Color _dim(Color c, int i) => active == null || active == i ? c : c.withValues(alpha: c.a * 0.45);

  void _text(Canvas canvas, String s, Offset at, double width, {TextAlign align = TextAlign.left, TextStyle? style}) {
    if (width <= 0) return;
    final tp = TextPainter(
      text: TextSpan(text: s, style: style ?? axisStyle),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(canvas, at);
  }

  /// A category label slanted by the chart's labelAngle, its end at [at]
  /// (recharts' textAnchor "end"), cut short rather than run off the left edge.
  void _slanted(Canvas canvas, String s, Offset at, TextStyle style) {
    final a = chart.labelAngle.abs().clamp(0.0, 90.0) * math.pi / 180;
    final room = math.min(90.0, (at.dx - 2) / math.cos(a));
    if (room <= 0) return;
    final tp = TextPainter(
      text: TextSpan(text: s, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: room);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(-a);
    tp.paint(canvas, Offset(-tp.width, 0));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CartesianPainter old) =>
      old.t != t ||
      old.active != active ||
      old.chart != chart ||
      old.g.plot != g.plot ||
      old.grid != grid ||
      old.surface != surface;
}

// ─── Donut ────────────────────────────────────────────────────────────────────

/// One slice of an [InteractiveDonut].
class ChartSlice {
  const ChartSlice(this.label, this.value, this.color);
  final String label;
  final num value;
  final Color color;
}

/// A donut whose slices answer a tap (or hover): the slice lifts and the
/// centre shows its name, value and share; tap again or elsewhere to go back
/// to [center]. [selected] / [onSelected] let a legend drive the selection.
class InteractiveDonut extends StatefulWidget {
  const InteractiveDonut({
    super.key,
    required this.slices,
    this.size = 150,
    this.thickness = 22,
    this.valueFormat,
    this.center,
    this.track,
    this.gap = 2,
    this.selected,
    this.onSelected,
    this.reveal = true,
  });

  final List<ChartSlice> slices;
  final double size;
  final double thickness;
  final ChartFormat? valueFormat;

  /// What the centre shows when no slice is selected.
  final Widget? center;

  /// The ring under the slices (shown alone when every value is 0).
  final Color? track;
  final double gap;
  final int? selected;
  final ValueChanged<int?>? onSelected;
  final bool reveal;

  @override
  State<InteractiveDonut> createState() => _InteractiveDonutState();
}

class _InteractiveDonutState extends State<InteractiveDonut> {
  int? _own;

  int? get _active => widget.onSelected != null ? widget.selected : _own;

  void _set(int? i) {
    if (i == _active) return;
    if (widget.onSelected != null) {
      widget.onSelected!(i);
    } else {
      setState(() => _own = i);
    }
  }

  num get _total => widget.slices.fold<num>(0, (s, e) => s + (e.value > 0 ? e.value : 0));

  /// The slice under [p], or null off the ring.
  int? _hit(Offset p) {
    final r = widget.size / 2;
    final d = p - Offset(r, r);
    final dist = d.distance;
    if (dist < r - widget.thickness - 10 || dist > r + 8) return null;
    final total = _total;
    if (total <= 0) return null;
    var a = math.atan2(d.dy, d.dx) + math.pi / 2;
    if (a < 0) a += 2 * math.pi;
    final f = a / (2 * math.pi);
    var acc = 0.0;
    for (var i = 0; i < widget.slices.length; i++) {
      final v = widget.slices[i].value;
      if (v <= 0) continue;
      acc += v / total;
      if (f <= acc) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final active = _active != null && _active! < widget.slices.length ? _active : null;
    final fmt = widget.valueFormat ?? ((num v) => Fmt.number(v));
    Widget painted(double t) => CustomPaint(
      size: Size.square(widget.size),
      painter: _DonutKitPainter(
        slices: widget.slices,
        thickness: widget.thickness,
        track: widget.track ?? c.borderSubtle,
        gap: widget.gap,
        active: active,
        t: t,
      ),
    );
    final s = active == null ? null : widget.slices[active];
    final total = _total;
    final centre = s == null
        ? widget.center
        : Padding(
            padding: EdgeInsets.all(widget.thickness * 0.6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fmt(s.value),
                  maxLines: 1,
                  style: AppFonts.panel(size: 15, weight: FontWeight.w800, color: c.textPrimary),
                ),
                Text(
                  s.label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: c.textSecondary),
                ),
                if (total > 0)
                  Text(
                    '${(s.value / total * 100).toStringAsFixed(1)}%',
                    style: AppFonts.panel(size: 10.5, color: c.textMuted),
                  ),
              ],
            ),
          );
    // Sized to the donut even when the parent forces a wider box, so taps
    // map onto the ring.
    return Align(
      widthFactor: 1,
      heightFactor: 1,
      child: TapRegion(
        onTapOutside: (_) => _set(null),
        child: MouseRegion(
          onHover: (e) => _set(_hit(e.localPosition)),
          onExit: (_) => _set(null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final i = _hit(d.localPosition);
              _set(i == active ? null : i);
            },
            child: SizedBox.square(
              dimension: widget.size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (widget.reveal)
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: motionDuration(context, 900),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, _) => painted(t),
                    )
                  else
                    painted(1),
                  ?centre,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DonutKitPainter extends CustomPainter {
  _DonutKitPainter({
    required this.slices,
    required this.thickness,
    required this.track,
    required this.gap,
    required this.active,
    required this.t,
  });

  final List<ChartSlice> slices;
  final double thickness;
  final Color track;
  final double gap;
  final int? active;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - thickness / 2 - 3;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness,
    );
    final total = slices.fold<num>(0, (s, e) => s + (e.value > 0 ? e.value : 0));
    if (total <= 0) return;
    final shown = slices.where((e) => e.value > 0).length;
    final gapA = shown > 1 ? gap / radius : 0.0;
    var start = -math.pi / 2;
    final sweepAll = 2 * math.pi * t;
    for (var i = 0; i < slices.length; i++) {
      final v = slices[i].value;
      if (v <= 0) continue;
      final full = 2 * math.pi * v / total;
      final end = math.min(start + full, -math.pi / 2 + sweepAll);
      final sweep = end - start - gapA;
      if (sweep > 0) {
        final on = i == active;
        final dimmed = active != null && !on;
        canvas.drawArc(
          on ? Rect.fromCircle(center: center, radius: radius) : rect,
          start + gapA / 2,
          sweep,
          false,
          Paint()
            ..color = dimmed ? slices[i].color.withValues(alpha: 0.45) : slices[i].color
            ..style = PaintingStyle.stroke
            ..strokeWidth = on ? thickness + 6 : thickness,
        );
      }
      start += full;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutKitPainter old) =>
      old.slices != slices || old.active != active || old.t != t || old.track != track || old.thickness != thickness;
}

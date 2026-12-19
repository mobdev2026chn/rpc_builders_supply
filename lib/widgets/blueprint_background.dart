import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// The admin-login backdrop: a deep navy gradient and blueprint grid with a
/// living construction scene on top.
///
/// * Soft blue, cyan and orange light drifts slowly across the sky.
/// * Every few seconds a scan of light sweeps across the blueprint grid.
/// * Along the top, drafting strokes trace themselves along the grid lines,
///   like dimension lines being drawn on a blueprint.
/// * Along the bottom a skyline rises when the screen opens, its window
///   lights slowly switching on and off, while an orange tower crane slews,
///   runs its trolley and lowers a swaying steel beam onto a building site
///   where welding sparks fly.
/// * On the road in front, a cement mixer and a brick delivery truck drive
///   past in opposite lanes, wheels turning and headlights on.
///
/// With [animated] false only the gradient, light and grid are drawn,
/// without movement. When the platform asks for reduced
/// motion the whole scene is drawn once, finished and still.
///
/// The light theme is a daytime scene: a pale sky, blue blueprint lines and
/// light grey buildings. [dark] makes it the navy night of the web admin
/// login (the web's `data-panel-theme="dark"` colours).
class BlueprintBackground extends StatefulWidget {
  const BlueprintBackground({super.key, required this.child, this.animated = true, this.dark = false});

  final Widget child;

  /// Dark theme: the navy night scene instead of the daytime one.
  final bool dark;

  /// Draws the skyline scene and animates it.
  final bool animated;

  @override
  State<BlueprintBackground> createState() => _BlueprintBackgroundState();
}

class _BlueprintBackgroundState extends State<BlueprintBackground> with SingleTickerProviderStateMixin {
  /// Scene time used when nothing moves: long after the opening animation.
  static const _settledTime = 600.0;

  late final Ticker _ticker = createTicker((elapsed) => _time.value = elapsed.inMicroseconds / 1e6);
  final _time = ValueNotifier<double>(0);
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant BlueprintBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    _still = !widget.animated || MediaQuery.disableAnimationsOf(context);
    if (_still) {
      if (_ticker.isActive) _ticker.stop();
      _time.value = widget.animated ? _settledTime : 0;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.dark ? _Palette.night : _Palette.day;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: widget.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.background,
            stops: const [0, 0.45, 0.85, 1],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ScenePainter(
                    time: _time,
                    padding: MediaQuery.paddingOf(context),
                    scene: widget.animated,
                    still: _still,
                    palette: palette,
                  ),
                ),
              ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

// ── Palette ────────────────────────────────────────────────────────────────

const _sky = Color(0xFF38BDF8);
const _skyLight = Color(0xFF7DD3FC);
const _orange = Color(0xFFF97316);
const _amber = Color(0xFFFDBA74);
const _gridStep = 44.0;

/// The scene colours that differ between the daytime (light theme) and night
/// (dark theme, from AdminLogin.css) scenes; everything else is shared.
class _Palette {
  const _Palette({
    required this.background,
    required this.glowBlue,
    required this.glowCyan,
    required this.ground,
    required this.road,
    required this.towerFront,
    required this.towerBack,
    required this.line,
    required this.lineLight,
    required this.penTip,
    required this.windowWarm,
    required this.windowCool,
    required this.windowOff,
    required this.cable,
  });

  final List<Color> background;
  final Color glowBlue;
  final Color glowCyan;
  final Color ground;
  final Color road;
  final List<Color> towerFront;
  final List<Color> towerBack;

  /// Blueprint lines: the grid, building outlines and road edges.
  final Color line;

  /// Drafting strokes, the sweep's highlights and the site's frame.
  final Color lineLight;

  /// Centre of the drafting pen's glowing tip.
  final Color penTip;

  /// Lit and unlit windows.
  final Color windowWarm;
  final Color windowCool;
  final Color windowOff;

  /// The crane's hoist cable and slings.
  final Color cable;

  static const day = _Palette(
    background: [Color(0xFFE0F2FE), Color(0xFFEEF4FA), Color(0xFFF1F5F9), Color(0xFFFFF7ED)],
    glowBlue: Color(0x1A2563EB),
    glowCyan: Color(0x1A0EA5E9),
    ground: Color(0xFFCBD5E1),
    road: Color(0xFFE2E8F0),
    towerFront: [Color(0xFFA9B7CA), Color(0xFF93A3BA)],
    towerBack: [Color(0xFFD5DEEA), Color(0xFFC3CEDD)],
    line: Color(0xFF2563EB),
    lineLight: Color(0xFF3B82F6),
    penTip: Color(0xFF1D4ED8),
    windowWarm: Color(0xFFFFFFFF),
    windowCool: Color(0xFFE0F2FE),
    windowOff: Color(0xFF475569),
    cable: Color(0xFF475569),
  );

  static const night = _Palette(
    background: [Color(0xFF050A16), Color(0xFF091124), Color(0xFF0E172E), Color(0xFF060C18)],
    glowBlue: Color(0x382563EB),
    glowCyan: Color(0x290EA5E9),
    ground: Color(0xFF04080F),
    road: Color(0xFF081022),
    towerFront: [Color(0xFF111E38), Color(0xFF0A1428)],
    towerBack: [Color(0xFF0C1730), Color(0xFF081020)],
    line: _sky,
    lineLight: _skyLight,
    penTip: Colors.white,
    windowWarm: _amber,
    windowCool: Color(0xFFBAE6FD),
    windowOff: Color(0xFF93C5FD),
    cable: Color(0xFFE2E8F0),
  );
}

/// Deterministic pseudo-random number in [0, 1) for the given integers.
double _hash(int a, [int b = 0, int c = 0]) {
  var h = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791);
  h = (h ^ (h >> 13)) * 0x5bd1e995;
  h ^= h >> 15;
  return (h & 0xFFFF) / 0x10000;
}

double _unit(double v) => v.clamp(0.0, 1.0);

/// How far a building that starts rising at [delay] has risen at time [t].
double _rise(double t, double delay, [double duration = 0.9]) =>
    Curves.easeOutCubic.transform(_unit((t - delay) / duration));

// ── Skyline layout ─────────────────────────────────────────────────────────

class _Tower {
  const _Tower(this.left, this.width, this.height, this.delay, this.seed, this.roof);

  final double left;
  final double width;
  final double height;
  final double delay;
  final int seed;

  /// 0 flat, 1 antenna, 2 water tank, 3 stepped top.
  final int roof;

  double get right => left + width;
}

class _Skyline {
  _Skyline(this.back, this.front, this.site, this.craneX);

  final List<_Tower> back;
  final List<_Tower> front;

  /// The building under construction beneath the crane's jib.
  final _Tower site;
  final double craneX;

  static final _cache = <String, _Skyline>{};

  static _Skyline of(double width, double maxH) {
    final key = '${width.round()}:${maxH.round()}';
    if (_cache.length > 6 && !_cache.containsKey(key)) _cache.clear();
    return _cache.putIfAbsent(key, () => _generate(width, maxH));
  }

  static _Skyline _generate(double width, double maxH) {
    final rnd = math.Random(11);
    final craneX = width * 0.8;
    final site = _Tower(craneX - 96, 48, maxH * 0.6, 0.45 + (craneX - 96) / width * 0.9, 999, 0);

    // Far row: taller, darker, packed close together.
    final back = <_Tower>[];
    var x = -8.0;
    for (var i = 0; x < width + 8; i++) {
      final w = 24 + rnd.nextDouble() * 34;
      final h = maxH * (0.5 + rnd.nextDouble() * 0.4);
      back.add(_Tower(x, w, h, 0.05 + x / width * 0.7 + rnd.nextDouble() * 0.15, 100 + i, rnd.nextInt(4)));
      x += w + 2 + rnd.nextDouble() * 6;
    }

    // Near row: lower, with lit windows; leaves room for the site and keeps
    // the buildings around the crane's mast low.
    final front = <_Tower>[];
    x = -14;
    for (var i = 0; x < width + 10; i++) {
      final w = 30 + rnd.nextDouble() * 34;
      if (x + w > site.left - 4 && x < site.right + 4) {
        x = site.right + 6;
        continue;
      }
      var h = maxH * (0.28 + rnd.nextDouble() * 0.4);
      if (x < craneX + 26 && x + w > craneX - 26) h = math.min(h, maxH * 0.36);
      front.add(_Tower(x, w, h, 0.35 + x / width * 0.9 + rnd.nextDouble() * 0.15, i, rnd.nextInt(4)));
      x += w + 4 + rnd.nextDouble() * 10;
    }
    return _Skyline(back, front, site, craneX);
  }
}

// ── Painter ────────────────────────────────────────────────────────────────

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.time,
    required this.padding,
    required this.scene,
    required this.still,
    required this.palette,
  }) : super(repaint: time);

  final ValueListenable<double> time;
  final EdgeInsets padding;
  final bool scene;
  final bool still;
  final _Palette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    _paintGlows(canvas, size, still ? 0 : t);
    _paintGrid(canvas, size);
    if (!scene) return;
    if (!still) {
      _paintSweep(canvas, size, t);
      _paintDrafting(canvas, size, t);
    }
    _paintSkyline(canvas, size, t);
  }

  // Drifting light: blue top-left, cyan bottom-right, orange top-right.
  void _paintGlows(Canvas canvas, Size size, double t) {
    final shortest = size.shortestSide;
    void glow(double ax, double ay, double radius, Color color) {
      final center = Offset((ax + 1) / 2 * size.width, (ay + 1) / 2 * size.height);
      final paint = Paint()
        ..shader = ui.Gradient.radial(center, radius * shortest, [color, color.withValues(alpha: 0)]);
      canvas.drawRect(Offset.zero & size, paint);
    }

    glow(-0.7 + 0.2 * math.sin(t * 0.11), -0.7 + 0.15 * math.cos(t * 0.09), 1.0, palette.glowBlue);
    glow(0.7 + 0.18 * math.cos(t * 0.08 + 1), 0.7 + 0.12 * math.sin(t * 0.1), 0.9, palette.glowCyan);
    final breathe = 0.12 * (0.75 + 0.25 * math.sin(t * 0.5));
    glow(
      0.4 + 0.28 * math.sin(t * 0.07 + 2),
      -0.6 + 0.18 * math.cos(t * 0.12),
      0.6,
      _orange.withValues(alpha: breathe),
    );
  }

  void _gridLines(Canvas canvas, Size size, Paint paint) {
    for (double x = 0; x <= size.width; x += _gridStep) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += _gridStep) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  static Size? _pointsSize;
  static List<Offset> _points = const [];

  List<Offset> _gridPoints(Size size) {
    if (_pointsSize != size) {
      _pointsSize = size;
      _points = [
        for (double x = 0; x <= size.width; x += _gridStep)
          for (double y = 0; y <= size.height; y += _gridStep) Offset(x, y),
      ];
    }
    return _points;
  }

  void _paintGrid(Canvas canvas, Size size) {
    _gridLines(
      canvas,
      size,
      Paint()
        ..color = palette.line.withValues(alpha: 0.08)
        ..strokeWidth = 1,
    );
    canvas.drawPoints(
      ui.PointMode.points,
      _gridPoints(size),
      Paint()
        ..color = palette.line.withValues(alpha: 0.2)
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round,
    );
  }

  // A band of light that sweeps diagonally across the grid every 9 s.
  void _paintSweep(Canvas canvas, Size size, double t) {
    const start = 2.4, period = 9.0, run = 3.6, half = 110.0;
    if (t < start) return;
    final phase = (t - start) % period;
    if (phase > run) return;
    final s = -0.2 + 1.4 * Curves.easeInOutSine.transform(phase / run);
    final diagonal = Offset(size.width, size.height);
    final dir = diagonal / diagonal.distance;
    final center = dir * (s * diagonal.distance);
    Paint band(Color color) => Paint()
      ..shader = ui.Gradient.linear(
        center - dir * half,
        center + dir * half,
        [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
        const [0, 0.5, 1],
      );

    canvas.drawRect(Offset.zero & size, band(palette.line.withValues(alpha: 0.06)));
    _gridLines(canvas, size, band(palette.line.withValues(alpha: 0.4))..strokeWidth = 1.2);
    canvas.drawPoints(
      ui.PointMode.points,
      _gridPoints(size),
      band(palette.lineLight.withValues(alpha: 0.8))
        ..strokeWidth = 3.6
        ..strokeCap = StrokeCap.round,
    );
  }

  // Blueprint strokes that draw themselves along the grid near the top.
  void _paintDrafting(Canvas canvas, Size size, double t) {
    final top = padding.top + 6;
    final bottom = padding.top + (size.height * 0.13).clamp(60.0, 130.0);
    final rows = <double>[for (var y = (top / _gridStep).ceil() * _gridStep; y <= bottom; y += _gridStep) y];
    final cols = (size.width / _gridStep).floor();
    if (rows.isEmpty || cols < 4) return;
    const period = 4.4;
    for (var slot = 0; slot < 2; slot++) {
      final local = t - 0.8 - slot * period / 2;
      if (local < 0) continue;
      final n = (local / period).floor();
      _paintTrace(canvas, rows, cols, slot * 7919 + n * 31, local - n * period);
    }
  }

  void _paintTrace(Canvas canvas, List<double> rows, int cols, int seed, double phase) {
    const draw = 1.5, hold = 1.3, fade = 0.8;
    if (phase > draw + hold + fade) return;
    final progress = Curves.easeInOutCubic.transform(_unit(phase / draw));
    final alpha = phase < draw + hold ? 1.0 : 1 - (phase - draw - hold) / fade;

    final kind = (_hash(seed, 1) * 3).floor();
    final span = 2 + (_hash(seed, 2) * 3).floor();
    final c0 = (_hash(seed, 3) * math.max(0, cols - span)).floor();
    final y0 = rows[(_hash(seed, 4) * rows.length).floor()];
    final x0 = c0 * _gridStep, x1 = (c0 + span) * _gridStep;
    final up = y0 - _gridStep > padding.top + 4;
    final y1 = up ? y0 - _gridStep : y0 + _gridStep;

    final path = Path()..moveTo(x0, y0);
    switch (kind) {
      case 0: // dimension line
        path.lineTo(x1, y0);
      case 1: // across, then a riser
        path
          ..lineTo(x1, y0)
          ..lineTo(x1, y1);
      default: // a room outline
        path
          ..lineTo(x1, y0)
          ..lineTo(x1, y1)
          ..lineTo(x0, y1)
          ..close();
    }
    final metric = path.computeMetrics().first;
    final length = metric.length * progress;
    final drawn = metric.extractPath(0, length);

    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = palette.lineLight.withValues(alpha: 0.18 * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = palette.lineLight.withValues(alpha: 0.75 * alpha),
    );

    final tick = Paint()
      ..color = palette.lineLight.withValues(alpha: 0.85 * alpha)
      ..strokeWidth = 1.3;
    void slash(Offset p) => canvas.drawLine(p + const Offset(-3.5, 3.5), p + const Offset(3.5, -3.5), tick);
    slash(Offset(x0, y0));

    if (progress < 1) {
      // Glowing pen tip.
      final tip = metric.getTangentForOffset(length)?.position;
      if (tip != null) {
        canvas.drawCircle(tip, 5, Paint()..color = palette.lineLight.withValues(alpha: 0.35 * alpha));
        canvas.drawCircle(tip, 1.8, Paint()..color = palette.penTip.withValues(alpha: alpha));
      }
      return;
    }
    final end = kind == 0
        ? Offset(x1, y0)
        : kind == 1
        ? Offset(x1, y1)
        : Offset(x0, y0);
    if (kind != 2) slash(end);
    // Survey ping where the stroke ends.
    final since = phase - draw;
    if (since < 0.7) {
      final k = since / 0.7;
      canvas.drawCircle(
        end,
        4 + 14 * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = palette.lineLight.withValues(alpha: 0.6 * (1 - k)),
      );
    }
  }

  /// Height of the two-lane road in front of the skyline.
  static const _road = 14.0;

  /// Scene time by which every building has finished rising.
  static const _settledAt = 2.6;

  ui.Picture? _behindCrane;
  ui.Picture? _inFront;
  Object? _skylineKey;

  static ui.Picture _record(void Function(Canvas canvas) draw) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    return recorder.endRecording();
  }

  void _paintSkyline(Canvas canvas, Size size, double t) {
    final ground = size.height - padding.bottom - 2;
    final base = ground - _road; // the buildings stand behind the road
    final maxH = (size.height * 0.1).clamp(56.0, 110.0);
    final sky = _Skyline.of(size.width, maxH);

    canvas.drawRect(Rect.fromLTRB(0, ground, size.width, size.height), Paint()..color = palette.ground);
    if (still || t >= _settledAt) {
      // Once risen, the buildings only change when a window light flips, so
      // they are recorded once a second and replayed on every frame; only the
      // moving parts are drawn fresh.
      final epoch = still ? -1 : t.floor();
      final key = (size, base, epoch, palette);
      if (key != _skylineKey) {
        _skylineKey = key;
        _behindCrane?.dispose();
        _inFront?.dispose();
        final lightsAt = still ? t : epoch.toDouble();
        _behindCrane = _record((c) {
          for (final b in sky.back) {
            _paintTower(c, b, base, t, lightsAt, front: false);
          }
          _paintSite(c, sky.site, base, t);
        });
        _inFront = _record((c) {
          for (final b in sky.front) {
            _paintTower(c, b, base, t, lightsAt, front: true);
          }
        });
      }
      canvas.drawPicture(_behindCrane!);
    } else {
      for (final b in sky.back) {
        _paintTower(canvas, b, base, t, t, front: false);
      }
      _paintSite(canvas, sky.site, base, t);
    }
    _paintBeacons(canvas, sky.back, base, t);
    _paintSiteSparks(canvas, sky.site, base, t);
    _paintCrane(canvas, sky.craneX, base, maxH, sky.site, t);
    if (still || t >= _settledAt) {
      canvas.drawPicture(_inFront!);
    } else {
      for (final b in sky.front) {
        _paintTower(canvas, b, base, t, t, front: true);
      }
    }
    _paintBeacons(canvas, sky.front, base, t);

    // Haze where the buildings meet the road.
    canvas.drawRect(
      Rect.fromLTRB(0, base - 16, size.width, base),
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, base - 16), Offset(0, base), [
          palette.line.withValues(alpha: 0),
          palette.line.withValues(alpha: 0.1),
        ]),
    );
    _paintRoad(canvas, size, base, ground, t);
    canvas.drawLine(
      Offset(0, ground),
      Offset(size.width, ground),
      Paint()
        ..color = palette.line.withValues(alpha: 0.4)
        ..strokeWidth = 1,
    );
  }

  // ── Road traffic ──────────────────────────────────────────────────────────

  /// Vehicles are drawn facing right, from the rear bumper at x 0 to the
  /// front bumper at [_vehicleLength], with the wheels touching y 0.
  static const _vehicleLength = 62.0;

  void _paintRoad(Canvas canvas, Size size, double top, double bottom, double t) {
    canvas.drawRect(Rect.fromLTRB(0, top, size.width, bottom), Paint()..color = palette.road);
    canvas.drawLine(
      Offset(0, top),
      Offset(size.width, top),
      Paint()
        ..color = palette.line.withValues(alpha: 0.3)
        ..strokeWidth = 1,
    );
    final mid = (top + bottom) / 2;
    final dash = Paint()
      ..color = _amber.withValues(alpha: 0.28)
      ..strokeWidth = 1;
    for (double x = 4; x < size.width; x += 18) {
      canvas.drawLine(Offset(x, mid), Offset(x + 9, mid), dash);
    }

    // Far lane: a brick delivery truck heading left, a little smaller.
    _drive(
      canvas,
      size,
      t,
      lane: top + _road * 0.42,
      start: 6.5,
      cross: 12,
      period: 19,
      rightward: false,
      scale: 0.86,
      parkedAt: 0.62,
      draw: _paintBrickTruck,
    );
    // Near lane: a cement mixer heading right.
    _drive(
      canvas,
      size,
      t,
      lane: bottom - 1,
      start: 2.6,
      cross: 10,
      period: 16,
      rightward: true,
      scale: 1,
      parkedAt: 0.18,
      draw: _paintMixer,
    );
  }

  /// Moves a vehicle across the road: it enters [start] s into the scene,
  /// takes [cross] s to pass and comes round again every [period] s.
  void _drive(
    Canvas canvas,
    Size size,
    double t, {
    required double lane,
    required double start,
    required double cross,
    required double period,
    required bool rightward,
    required double scale,
    required double parkedAt,
    required void Function(Canvas canvas, double distance, double t) draw,
  }) {
    final length = _vehicleLength * scale;
    double rear, travelled;
    if (still) {
      rear = size.width * parkedAt + (rightward ? 0 : length);
      travelled = 0;
    } else {
      if (t < start) return;
      final local = (t - start) % period;
      if (local > cross) return;
      travelled = local * (size.width + length) / cross;
      rear = rightward ? -length + travelled : size.width + length - travelled;
    }
    canvas.save();
    canvas.translate(rear, lane);
    // Heading left is the same drawing mirrored.
    canvas.scale(rightward ? scale : -scale, scale);
    draw(canvas, travelled / scale, t);
    canvas.restore();
  }

  void _paintMixer(Canvas canvas, double distance, double t) {
    _headlightBeam(canvas, Offset(_vehicleLength - 1, -10));
    final dark = Paint()..color = const Color(0xFF1E293B);
    canvas.drawRect(Rect.fromLTRB(2, -8, 60, -4.5), dark);

    // Drum supports and the discharge chute at the rear.
    final frame = Paint()
      ..color = const Color(0xFF475569)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(39, -8), Offset(39, -19), frame);
    canvas.drawLine(Offset(11, -8), Offset(13, -12), frame);
    canvas.drawLine(
      Offset(8, -19),
      Offset(3, -12),
      Paint()
        ..color = const Color(0xFF94A3B8)
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );

    // The drum, tilted up at the back, its stripes turning as it mixes.
    canvas.save();
    canvas.translate(25, -16.5);
    canvas.rotate(-0.22);
    final drum = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 36, height: 15),
      const Radius.circular(7.5),
    );
    canvas.drawRRect(
      drum,
      Paint()
        ..shader = ui.Gradient.linear(const Offset(0, -7.5), const Offset(0, 7.5), const [
          Color(0xFFE2E8F0),
          Color(0xFF94A3B8),
        ]),
    );
    canvas.save();
    canvas.clipRRect(drum);
    final stripe = Paint()
      ..color = _orange.withValues(alpha: 0.85)
      ..strokeWidth = 2.6;
    final turn = still ? 0.0 : (t * 7) % 9;
    for (double x = -30 + turn; x < 30; x += 9) {
      canvas.drawLine(Offset(x - 5, 8), Offset(x + 5, -8), stripe);
    }
    canvas.restore();
    canvas.drawRRect(
      drum,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0xFF475569),
    );
    canvas.restore();

    _paintCab(canvas, 44, const Color(0xFFF97316), const Color(0xFFC2410C));
    _exhaust(canvas, Offset(44.5, -22), t);
    _taillight(canvas);
    for (final x in const [12.0, 21.0, 52.0]) {
      _wheel(canvas, Offset(x, -4.2), distance);
    }
  }

  void _paintBrickTruck(Canvas canvas, double distance, double t) {
    _headlightBeam(canvas, Offset(_vehicleLength - 1, -10));
    canvas.drawRect(Rect.fromLTRB(2, -8, 60, -4.5), Paint()..color = const Color(0xFF1E293B));
    canvas.drawRect(Rect.fromLTRB(1, -10, 42, -8), Paint()..color = const Color(0xFF475569));
    canvas.drawRect(Rect.fromLTRB(41.5, -19, 43, -10), Paint()..color = const Color(0xFF64748B));

    // Three staggered courses of bricks, strapped down.
    const bw = 5.6, bh = 2.8, gap = 0.6;
    final brickA = Paint()..color = const Color(0xFFC2410C);
    final brickB = Paint()..color = const Color(0xFFEA580C);
    var top = -10.0;
    for (var row = 0; row < 3; row++) {
      top -= bh + gap;
      var i = row;
      for (double x = 3 + (row.isOdd ? bw / 2 : 0); x + bw <= 40.5; x += bw + gap, i++) {
        canvas.drawRect(Rect.fromLTWH(x, top, bw, bh), i.isEven ? brickA : brickB);
      }
    }
    final strap = Paint()
      ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    for (final x in const [13.0, 31.0]) {
      canvas.drawLine(Offset(x, top), Offset(x, -8), strap);
    }

    _paintCab(canvas, 44, const Color(0xFF3B82F6), const Color(0xFF1E40AF));
    _exhaust(canvas, Offset(44.5, -22), t);
    _taillight(canvas);
    for (final x in const [10.0, 18.5, 52.0]) {
      _wheel(canvas, Offset(x, -4.2), distance);
    }
  }

  /// A cab from [x] to x + 16 with a sloped windscreen, bumper and headlight.
  void _paintCab(Canvas canvas, double x, Color color, Color shade) {
    final cab = Path()
      ..moveTo(x, -7)
      ..lineTo(x, -21)
      ..lineTo(x + 9, -21)
      ..lineTo(x + 15, -13)
      ..lineTo(x + 16, -7)
      ..close();
    canvas.drawPath(cab, Paint()..shader = ui.Gradient.linear(Offset(0, -21), Offset(0, -7), [color, shade]));
    final window = Path()
      ..moveTo(x + 3, -19)
      ..lineTo(x + 8.5, -19)
      ..lineTo(x + 13, -13.5)
      ..lineTo(x + 3, -13.5)
      ..close();
    canvas.drawPath(window, Paint()..color = const Color(0xFFBAE6FD).withValues(alpha: 0.85));
    canvas.drawRect(Rect.fromLTWH(x + 14.5, -7.5, 3, 2.5), Paint()..color = const Color(0xFF94A3B8));
    canvas.drawCircle(Offset(x + 15.4, -10), 1.1, Paint()..color = const Color(0xFFFFF7D6));
  }

  void _headlightBeam(Canvas canvas, Offset from) {
    const reach = 44.0;
    final beam = Path()
      ..moveTo(from.dx, from.dy - 1)
      ..lineTo(from.dx + reach, from.dy - 7)
      ..lineTo(from.dx + reach, from.dy + 8)
      ..lineTo(from.dx, from.dy + 1)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = ui.Gradient.linear(from, from + const Offset(reach, 0), const [
          Color(0x55FFF1C2),
          Color(0x00FFF1C2),
        ]),
    );
  }

  void _taillight(Canvas canvas) {
    canvas.drawCircle(Offset(1.5, -8), 3, Paint()..color = const Color(0xFFEF4444).withValues(alpha: 0.25));
    canvas.drawRect(Rect.fromLTWH(0.6, -9, 1.8, 2.6), Paint()..color = const Color(0xFFEF4444));
  }

  /// Exhaust stack with puffs drifting up and back.
  void _exhaust(Canvas canvas, Offset pipe, double t) {
    canvas.drawLine(
      pipe + const Offset(0, 5),
      pipe,
      Paint()
        ..color = const Color(0xFF64748B)
        ..strokeWidth = 1.2,
    );
    if (still) return;
    for (var k = 0; k < 3; k++) {
      final age = (t * 0.9 + k / 3) % 1.0;
      canvas.drawCircle(
        pipe + Offset(-10 * age, -9 * age),
        1.4 + 3 * age,
        Paint()..color = const Color(0xFF94A3B8).withValues(alpha: 0.28 * (1 - age)),
      );
    }
  }

  /// A tyre with three spokes that turn with the distance travelled.
  void _wheel(Canvas canvas, Offset c, double distance) {
    const r = 4.2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0B1120));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF334155),
    );
    final spoke = Paint()
      ..color = const Color(0xFF64748B)
      ..strokeWidth = 0.8;
    final turn = distance / r;
    for (var k = 0; k < 3; k++) {
      final a = turn + k * 2 * math.pi / 3;
      canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * (r - 0.8), spoke);
    }
    canvas.drawCircle(c, 1.6, Paint()..color = const Color(0xFF94A3B8));
  }

  /// [t] sets how far the building has risen; [lightsAt] which windows are lit.
  void _paintTower(Canvas canvas, _Tower b, double ground, double t, double lightsAt, {required bool front}) {
    final p = _rise(t, b.delay);
    if (p <= 0) return;
    final rect = Rect.fromLTWH(b.left, ground - b.height * p, b.width, b.height * p);
    final fill = Paint()
      ..shader = ui.Gradient.linear(
        rect.topCenter,
        rect.bottomCenter,
        front ? palette.towerFront : palette.towerBack,
      );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = palette.line.withValues(alpha: front ? 0.25 : 0.14);

    canvas.drawRect(rect, fill);
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, ground)
        ..lineTo(rect.left, rect.top)
        ..lineTo(rect.right, rect.top)
        ..lineTo(rect.right, ground),
      edge,
    );
    if (p < 0.85) return;
    final done = _unit((p - 0.85) / 0.15);
    _paintRoof(canvas, b, rect, done, fill, edge);
    _paintWindows(canvas, b, rect, lightsAt, done, front);
  }

  Offset _antennaTip(_Tower b, double roof) => Offset(b.left + b.width * 0.7, roof - 9 - (b.seed % 3) * 3);

  void _paintRoof(Canvas canvas, _Tower b, Rect rect, double done, Paint fill, Paint edge) {
    switch (b.roof) {
      case 1: // antenna (its warning light is drawn by _paintBeacons)
        final tip = _antennaTip(b, rect.top);
        canvas.drawLine(
          Offset(tip.dx, rect.top),
          tip,
          Paint()
            ..color = palette.line.withValues(alpha: 0.4 * done)
            ..strokeWidth = 1,
        );
      case 2: // water tank on legs
        final x = rect.left + rect.width * 0.22;
        final legs = Paint()
          ..color = palette.line.withValues(alpha: 0.3 * done)
          ..strokeWidth = 1;
        canvas.drawLine(Offset(x + 1, rect.top), Offset(x + 1, rect.top - 4), legs);
        canvas.drawLine(Offset(x + 8, rect.top), Offset(x + 8, rect.top - 4), legs);
        final tank = Rect.fromLTWH(x - 0.5, rect.top - 10, 10, 6);
        canvas.drawRect(tank, Paint()..color = palette.towerFront.first.withValues(alpha: done));
        canvas.drawRect(tank, edge);
      case 3: // stepped top
        final top = Rect.fromLTWH(
          rect.left + rect.width * 0.2,
          rect.top - 7 * done,
          rect.width * 0.6,
          7 * done,
        );
        canvas.drawRect(top, fill);
        canvas.drawPath(
          Path()
            ..moveTo(top.left, rect.top)
            ..lineTo(top.left, top.top)
            ..lineTo(top.right, top.top)
            ..lineTo(top.right, rect.top),
          edge,
        );
    }
  }

  void _paintWindows(Canvas canvas, _Tower b, Rect rect, double t, double done, bool front) {
    const ww = 3.0, wh = 4.0, gx = 9.0, gy = 12.0;
    final cols = ((rect.width - 8) / gx).floor();
    final rows = ((rect.height - 10) / gy).floor();
    if (cols <= 0 || rows <= 0) return;
    final x0 = rect.left + (rect.width - (cols - 1) * gx - ww) / 2;
    final off = Paint()..color = palette.windowOff.withValues(alpha: (front ? 0.12 : 0.07) * done);
    final warm = Paint()..color = palette.windowWarm.withValues(alpha: (front ? 0.85 : 0.4) * done);
    final cool = Paint()..color = palette.windowCool.withValues(alpha: (front ? 0.7 : 0.35) * done);
    final litShare = front ? 0.42 : 0.2;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final base = _hash(b.seed, r, c) < litShare;
        // Each window occasionally flips for one of its own slow cycles.
        final period = 7 + _hash(b.seed + 5, r, c) * 11;
        final cycle = ((t + _hash(b.seed + 9, r, c) * period) / period).floor();
        final lit = base != (_hash(b.seed * 7 + r, c, cycle) > 0.82);
        final paint = !lit
            ? off
            : _hash(b.seed + 3, r, c) > 0.72
            ? cool
            : warm;
        canvas.drawRect(Rect.fromLTWH(x0 + c * gx, rect.top + 7 + r * gy, ww, wh), paint);
      }
    }
  }

  // The building under construction: finished lower floors, an open frame
  // above, scaffolding on one side and welding sparks on the top floor.
  void _paintSite(Canvas canvas, _Tower s, double ground, double t) {
    final p = _rise(t, s.delay, 1.2);
    if (p <= 0) return;
    const floor = 12.0;
    final h = s.height * p;
    final top = ground - h;
    final floors = (h / floor).floor();
    final closed = floors ~/ 2;

    final body = Rect.fromLTRB(s.left, ground - closed * floor, s.right, ground);
    canvas.drawRect(
      body,
      Paint()..shader = ui.Gradient.linear(body.topCenter, body.bottomCenter, palette.towerFront),
    );
    final warm = Paint()..color = palette.windowWarm.withValues(alpha: 0.7);
    for (var f = 0; f < closed; f++) {
      for (var c = 0; c < 4; c++) {
        if (_hash(s.seed, f, c) < 0.45) {
          canvas.drawRect(Rect.fromLTWH(s.left + 7 + c * 10, ground - (f + 1) * floor + 5, 3, 4), warm);
        }
      }
    }

    final frame = Paint()
      ..color = palette.lineLight.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    for (final x in [s.left, s.left + s.width / 2, s.right]) {
      canvas.drawLine(Offset(x, ground), Offset(x, top), frame);
    }
    final slab = Paint()
      ..color = palette.lineLight.withValues(alpha: 0.7)
      ..strokeWidth = 1.6;
    for (var f = 1; f <= floors; f++) {
      canvas.drawLine(Offset(s.left - 2, ground - f * floor), Offset(s.right + 2, ground - f * floor), slab);
    }

    // Scaffolding with orange cross-braces on the left side.
    final pole = Paint()
      ..color = palette.line.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    final brace = Paint()
      ..color = _orange.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    final sx = s.left - 7;
    canvas.drawLine(Offset(sx, ground), Offset(sx, top + 4), pole);
    for (var f = 0; f < floors; f++) {
      final y = ground - f * floor;
      canvas.drawLine(Offset(sx, y), Offset(s.left, y - floor), brace);
      canvas.drawLine(Offset(sx, y - floor), Offset(s.left, y - floor), pole);
    }
  }

  /// Blinking red warning lights on the antennas.
  void _paintBeacons(Canvas canvas, List<_Tower> towers, double ground, double t) {
    for (final b in towers) {
      if (b.roof != 1) continue;
      final p = _rise(t, b.delay);
      if (p < 0.85) continue;
      final done = _unit((p - 0.85) / 0.15);
      final tip = _antennaTip(b, ground - b.height * p);
      final on = still || (t + b.seed * 0.37) % 2.4 < 0.35;
      if (on) {
        canvas.drawCircle(tip, 4, Paint()..color = const Color(0xFFEF4444).withValues(alpha: 0.3 * done));
      }
      canvas.drawCircle(
        tip,
        1.4,
        Paint()..color = const Color(0xFFEF4444).withValues(alpha: (on ? 1 : 0.35) * done),
      );
    }
  }

  /// Welding on the top floor of the site once it has risen.
  void _paintSiteSparks(Canvas canvas, _Tower s, double ground, double t) {
    if (still || _rise(t, s.delay, 1.2) < 1) return;
    final floors = (s.height / 12).floor();
    _paintSparks(canvas, Offset(s.left + s.width * 0.72, ground - floors * 12), t);
  }

  void _paintSparks(Canvas canvas, Offset at, double t) {
    const period = 1.3, life = 0.75;
    final n = (t / period).floor();
    if (_hash(n, 77) < 0.3) return; // the welder pauses now and then
    final phase = t - n * period;
    if (phase < 0.18) {
      final a = 1 - phase / 0.18;
      canvas.drawCircle(
        at,
        5 + 3 * a,
        Paint()
          ..color = const Color(0xFFFDE68A).withValues(alpha: 0.35 * a)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
      canvas.drawCircle(at, 1.6, Paint()..color = Colors.white.withValues(alpha: a));
    }
    if (phase > life) return;
    final k = phase / life;
    final spark = Paint()..color = Color.lerp(const Color(0xFFFFF7D6), _orange, k)!.withValues(alpha: 1 - k);
    for (var i = 0; i < 7; i++) {
      final vx = (_hash(n, i, 1) - 0.5) * 50;
      final vy = -10 - _hash(n, i, 2) * 30;
      canvas.drawCircle(Offset(at.dx + vx * phase, at.dy + vy * phase + 60 * phase * phase), 0.9, spark);
    }
  }

  void _paintCrane(Canvas canvas, double x, double ground, double height, _Tower site, double t) {
    final g = _rise(t, 0.5, 1.3);
    if (g <= 0) return;
    const mw = 7.0;
    final top = ground - height * g;
    final steel = Paint()
      ..color = _orange.withValues(alpha: 0.9)
      ..strokeWidth = 1.3;
    final lattice = Paint()
      ..color = _orange.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;

    // Mast, growing out of the ground.
    canvas.drawLine(Offset(x - mw / 2, ground), Offset(x - mw / 2, top), steel);
    canvas.drawLine(Offset(x + mw / 2, ground), Offset(x + mw / 2, top), steel);
    var k = 0;
    for (var y = ground; y - mw >= top; y -= mw, k++) {
      final l = k.isEven;
      canvas.drawLine(
        Offset(l ? x - mw / 2 : x + mw / 2, y),
        Offset(l ? x + mw / 2 : x - mw / 2, y - mw),
        lattice,
      );
    }

    final e = _rise(t, 1.8, 0.9);
    if (e <= 0) return;
    // Slewing: seen from the side, the jib turning around the mast shows
    // as a change in its length.
    final slew = math.cos(0.95 * math.sin(t * 0.21));
    final jibLength = (x - site.left + 10) * slew * e;
    final counterLength = 30 * slew * e;
    final tip = x - jibLength;
    final tail = x + counterLength;
    final jibY = top;

    // Jib: tapering truss.
    canvas.drawLine(Offset(x + mw / 2, jibY), Offset(tip, jibY), steel);
    canvas.drawLine(Offset(x, jibY - 6), Offset(tip, jibY - 1.5), steel);
    final bays = math.max(1, (jibLength / 7).floor());
    for (var i = 0; i < bays; i++) {
      final xa = x - jibLength * i / bays;
      final xb = x - jibLength * (i + 1) / bays;
      final ya = jibY - 6 + 4.5 * i / bays;
      canvas.drawLine(
        Offset(xa, i.isEven ? jibY : ya),
        Offset(xb, i.isEven ? jibY - 6 + 4.5 * (i + 1) / bays : jibY),
        lattice,
      );
    }
    // Counter-jib and counterweight.
    canvas.drawLine(Offset(x - mw / 2, jibY), Offset(tail, jibY), steel);
    canvas.drawLine(Offset(x, jibY - 6), Offset(tail - 6, jibY - 2), lattice);
    final weight = Rect.fromLTWH(tail - 9, jibY + 0.5, 9, 8);
    canvas.drawRect(weight, Paint()..color = const Color(0xFF334155));
    canvas.drawRect(
      weight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = _orange.withValues(alpha: 0.6),
    );
    // Apex and pendant cables.
    final apex = Offset(x, jibY - 20);
    canvas.drawLine(Offset(x - mw / 2, jibY - 6), apex, steel);
    canvas.drawLine(Offset(x + mw / 2, jibY - 6), apex, steel);
    final pendant = Paint()
      ..color = _amber.withValues(alpha: 0.6)
      ..strokeWidth = 0.7;
    canvas.drawLine(apex, Offset(x - jibLength * 0.62, jibY - 3.5), pendant);
    canvas.drawLine(apex, Offset(tail - 4, jibY - 2), pendant);
    // Operator's cab.
    final cab = Rect.fromLTWH(x + mw / 2, jibY + 2, 8, 7);
    canvas.drawRect(cab, Paint()..color = const Color(0xFF1E293B));
    canvas.drawRect(Rect.fromLTWH(cab.left + 4.5, cab.top + 1.5, 2.5, 3), Paint()..color = _skyLight);
    // Aviation light on the apex.
    final blink = still || t % 1.6 < 0.35;
    if (blink) {
      canvas.drawCircle(
        apex,
        6,
        Paint()
          ..color = const Color(0xFFEF4444).withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }
    canvas.drawCircle(apex, 1.8, Paint()..color = const Color(0xFFEF4444).withValues(alpha: blink ? 1 : 0.4));

    // Trolley, hoist cable and a swaying steel beam.
    final u = 0.28 + 0.6 * (0.5 - 0.5 * math.cos(t * 0.33));
    final trolleyX = x - jibLength * u;
    canvas.drawRect(
      Rect.fromCenter(center: Offset(trolleyX, jibY + 1.5), width: 6, height: 3),
      Paint()..color = _amber,
    );
    final maxDrop = math.max(14.0, ground - jibY - 26);
    final drop = (12 + (maxDrop - 12) * (0.5 - 0.5 * math.cos(t * 0.27 + 1.1))) * e;
    final sway = 0.07 * math.sin(t * 1.7);
    final hook = Offset(trolleyX + math.sin(sway) * drop, jibY + 3 + math.cos(sway) * drop);
    canvas.drawLine(
      Offset(trolleyX, jibY + 3),
      hook,
      Paint()
        ..color = palette.cable.withValues(alpha: 0.7)
        ..strokeWidth = 0.7,
    );
    canvas.drawCircle(hook, 1.6, Paint()..color = _amber);
    canvas.save();
    canvas.translate(hook.dx, hook.dy);
    canvas.rotate(-sway * 0.8);
    final sling = Paint()
      ..color = palette.cable.withValues(alpha: 0.6)
      ..strokeWidth = 0.6;
    canvas.drawLine(Offset.zero, const Offset(-9, 7), sling);
    canvas.drawLine(Offset.zero, const Offset(9, 7), sling);
    canvas.drawRect(const Rect.fromLTWH(-12, 7, 24, 3.5), Paint()..color = const Color(0xFFEA580C));
    canvas.drawLine(
      const Offset(-12, 7),
      const Offset(12, 7),
      Paint()
        ..color = _amber
        ..strokeWidth = 0.8,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.time != time ||
      old.padding != padding ||
      old.scene != scene ||
      old.still != still ||
      old.palette != palette;
}

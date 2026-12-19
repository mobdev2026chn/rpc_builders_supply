import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Looping background motion: the app bar's live dot and window lights.
/// Turned off in widget tests, which wait for every animation to finish.
abstract final class AmbientMotion {
  static bool enabled = true;
}

/// [ms] milliseconds, or no time at all when the platform asks for reduced
/// motion.
Duration motionDuration(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// Fades its child in and slides it up into place once, when it first
/// appears. Tiles in a grid pass their [index] so they arrive one after
/// another, like materials being stacked; the stagger stops growing after
/// the eighth tile so long lists never wait.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.index = 0, this.offset = 16});

  final Widget child;

  /// Position in a group: each step waits a little longer.
  final int index;

  /// How far below its place the child starts, in pixels.
  final double offset;

  static const _step = Duration(milliseconds: 60);
  static const _run = Duration(milliseconds: 420);

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final Duration _delay = Reveal._step * math.min(widget.index, 8);
  late final AnimationController _controller = AnimationController(vsync: this, duration: _delay + Reveal._run);
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(_delay.inMicroseconds / (_delay + Reveal._run).inMicroseconds, 1, curve: Curves.easeOutCubic),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating || _controller.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, child) => Opacity(
        opacity: _progress.value,
        child: Transform.translate(offset: Offset(0, widget.offset * (1 - _progress.value)), child: child),
      ),
      child: widget.child,
    );
  }
}

/// How [ChartReveal] uncovers a chart.
enum ChartRevealStyle {
  /// Clockwise from 12 o'clock, like a pie being filled.
  sweep,

  /// Clockwise from 9 o'clock around the bottom centre: half-circle gauges.
  arc,

  /// Left to right: trend lines and horizontal bars.
  wipe,

  /// Bottom to top: vertical bars.
  rise,
}

/// Draws a chart in once when it first appears: pies fill clockwise, lines
/// and bars grow out from their axis. The chart itself is untouched; only
/// what is shown of it grows, so taps work as before once it is drawn.
///
/// [child], like a [CustomPaint]'s child, sits on top of the [chart]
/// without being uncovered with it: the total in the middle of a donut is
/// readable from the start. It sets the size, and the chart fills it.
class ChartReveal extends StatelessWidget {
  const ChartReveal({super.key, required this.chart, this.style = ChartRevealStyle.sweep, this.ms = 900, this.child});

  final Widget chart;
  final ChartRevealStyle style;
  final int ms;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final drawn = TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionDuration(context, ms),
      curve: Curves.easeOutCubic,
      child: chart,
      builder: (context, t, chart) => ClipPath(
        clipper: _RevealClipper(style, t),
        clipBehavior: t >= 1 ? Clip.none : Clip.antiAlias,
        child: chart,
      ),
    );
    if (child == null) return drawn;
    return Stack(
      alignment: Alignment.center,
      children: [Positioned.fill(child: drawn), child!],
    );
  }
}

class _RevealClipper extends CustomClipper<Path> {
  _RevealClipper(this.style, this.t);

  final ChartRevealStyle style;
  final double t;

  @override
  Path getClip(Size size) {
    final all = Offset.zero & size;
    if (t >= 1) return Path()..addRect(all);
    switch (style) {
      case ChartRevealStyle.wipe:
        return Path()..addRect(Rect.fromLTWH(0, 0, size.width * t, size.height));
      case ChartRevealStyle.rise:
        return Path()..addRect(Rect.fromLTRB(0, size.height * (1 - t), size.width, size.height));
      case ChartRevealStyle.sweep:
      case ChartRevealStyle.arc:
        final arc = style == ChartRevealStyle.arc;
        final centre = arc ? all.bottomCenter : all.center;
        final reach = size.longestSide * 1.5;
        if (t <= 0) return Path();
        return Path()
          ..moveTo(centre.dx, centre.dy)
          ..arcTo(
            Rect.fromCircle(center: centre, radius: reach),
            arc ? math.pi : -math.pi / 2,
            (arc ? math.pi : 2 * math.pi) * t,
            false,
          )
          ..close();
    }
  }

  @override
  bool shouldReclip(_RevealClipper oldClipper) => oldClipper.t != t || oldClipper.style != style;
}

/// A bar that grows to [width] when it first appears, and slides to a new
/// width when the figure changes.
class GrowingBar extends StatelessWidget {
  const GrowingBar({super.key, required this.width, required this.height, required this.decoration});

  final double width;
  final double height;
  final Decoration decoration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: width),
      duration: motionDuration(context, 800),
      curve: Curves.easeOutCubic,
      builder: (context, w, _) => Container(width: w, height: height, decoration: decoration),
    );
  }
}

/// The app's loading animation: a brick delivery truck with an orange cab
/// drives across the road from left to right, fading in at one end and out
/// at the other, then comes round again. Its wheels turn with the distance,
/// it rocks on its springs, and it leaves exhaust puffs and road dust behind
/// it. With reduced motion it falls back to the plain spinner, which the
/// platform keeps readable.
class TruckLoader extends StatefulWidget {
  const TruckLoader({super.key, this.width = 176, this.onDark});

  final double width;

  /// Draws for a dark backdrop (light road, lit rims). Follows the theme
  /// when left out.
  final bool? onDark;

  @override
  State<TruckLoader> createState() => _TruckLoaderState();
}

class _TruckLoaderState extends State<TruckLoader> with SingleTickerProviderStateMixin {
  /// One trip across. It starts with the truck already coming in.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
    value: 0.2,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6));
    }
    final dark = widget.onDark ?? Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: 'Loading',
      child: SizedBox(
        width: widget.width,
        height: widget.width * _TruckPainter.aspect,
        child: CustomPaint(painter: _TruckPainter(_controller, dark: dark)),
      ),
    );
  }
}

class _TruckPainter extends CustomPainter {
  _TruckPainter(this.time, {required this.dark}) : super(repaint: time);

  /// Height over width of the drawing.
  static const aspect = _height / _width;

  /// Size the drawing is made at; it is scaled to the widget.
  static const _width = 180.0;
  static const _height = 54.0;

  /// The truck from tail light to bumper.
  static const _length = 64.0;

  static const _ground = 44.0;

  static const _orange = Color(0xFFF97316);
  static const _orangeDeep = Color(0xFFC2410C);

  final Animation<double> time;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    final scale = size.width / _width;
    final area = Offset.zero & size;
    // Drawn on a layer so both ends of the road can fade away.
    canvas.saveLayer(area, Paint());
    canvas.save();
    canvas.scale(scale);
    _road(canvas);

    // The rear of the truck runs from just off the left edge to just past
    // the right one, at a steady speed.
    const travel = _width + _length + 8;
    final distance = travel * t;
    final rear = -_length - 4 + distance;
    _dust(canvas, rear, t);

    canvas.save();
    canvas.translate(rear, _ground);
    // A soft shadow keeps it on the road.
    canvas.drawOval(
      const Rect.fromLTRB(2, -1.4, 62, 1.6),
      Paint()..color = Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
    );
    _speedLines(canvas, t);
    // The body rocks gently on its springs; the wheels stay on the road.
    final bounce = -0.8 * math.sin(t * 2 * math.pi * 9).abs();
    canvas.save();
    canvas.translate(0, bounce);
    _body(canvas, t);
    canvas.restore();
    final turn = distance / 4.2;
    for (final x in const [10.0, 18.5, 52.0]) {
      _wheel(canvas, Offset(x, -4.2), turn);
    }
    canvas.restore();
    canvas.restore();

    canvas.drawRect(
      area,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          area.centerLeft,
          area.centerRight,
          const [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
          const [0, 0.16, 0.84, 1],
        ),
    );
    canvas.restore();
  }

  void _road(Canvas canvas) {
    final line = Paint()
      ..color = (dark ? const Color(0xFFCBD5E1) : const Color(0xFF94A3B8)).withValues(alpha: 0.6)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(0, _ground), const Offset(_width, _ground), line);
    final dash = Paint()
      ..color = const Color(0xFFFDBA74).withValues(alpha: dark ? 0.8 : 1)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (double x = 4; x < _width; x += 16) {
      canvas.drawLine(Offset(x, _ground + 5), Offset(x + 8, _ground + 5), dash);
    }
  }

  /// Puffs of road dust kicked up behind the rear wheels, settling as the
  /// truck pulls away.
  void _dust(Canvas canvas, double rear, double t) {
    final paint = Paint();
    for (var k = 0; k < 4; k++) {
      final age = (t * 6 + k / 4) % 1.0;
      paint.color = (dark ? const Color(0xFFCBD5E1) : const Color(0xFFA8A29E)).withValues(alpha: 0.4 * (1 - age));
      canvas.drawCircle(Offset(rear + 4 - 16 * age, _ground - 1.5 - 3 * age), 1 + 2.2 * age, paint);
    }
  }

  /// Short streaks trailing behind the tail board.
  void _speedLines(Canvas canvas, double t) {
    final paint = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    const rows = [-19.0, -13.0];
    for (var k = 0; k < rows.length; k++) {
      final age = (t * 5 + k / rows.length) % 1.0;
      final x = -4 - 10 * age;
      paint.color = (dark ? Colors.white : const Color(0xFF64748B)).withValues(alpha: 0.45 * (1 - age));
      canvas.drawLine(Offset(x - 7 + 3 * age, rows[k]), Offset(x, rows[k]), paint);
    }
  }

  void _body(Canvas canvas, double t) {
    canvas.drawRect(
      const Rect.fromLTRB(2, -8, 60, -4.5),
      Paint()..color = dark ? const Color(0xFF64748B) : const Color(0xFF1E293B),
    );
    canvas.drawRect(
      const Rect.fromLTRB(1, -10, 42, -8),
      Paint()..color = dark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
    );
    canvas.drawRect(const Rect.fromLTRB(41.5, -21, 43, -10), Paint()..color = const Color(0xFF64748B));

    // Three staggered courses of bricks, strapped down.
    const bw = 5.6, bh = 2.8, gap = 0.6;
    final brickA = Paint()..color = _orangeDeep;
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
      ..color = const Color(0xFFE2E8F0).withValues(alpha: 0.7)
      ..strokeWidth = 0.8;
    for (final x in const [13.0, 31.0]) {
      canvas.drawLine(Offset(x, top), Offset(x, -8), strap);
    }

    _cab(canvas, 44);
    _exhaust(canvas, const Offset(44.5, -22), t);
    canvas.drawRect(const Rect.fromLTWH(0.6, -9, 1.8, 2.6), Paint()..color = const Color(0xFFEF4444));
  }

  /// A cab from [x] to x + 16 with a sloped windscreen, bumper and headlight.
  void _cab(Canvas canvas, double x) {
    final cab = Path()
      ..moveTo(x, -7)
      ..lineTo(x, -21)
      ..lineTo(x + 9, -21)
      ..lineTo(x + 15, -13)
      ..lineTo(x + 16, -7)
      ..close();
    canvas.drawPath(
      cab,
      Paint()..shader = ui.Gradient.linear(const Offset(0, -21), const Offset(0, -7), const [_orange, _orangeDeep]),
    );
    final window = Path()
      ..moveTo(x + 3, -19)
      ..lineTo(x + 8.5, -19)
      ..lineTo(x + 13, -13.5)
      ..lineTo(x + 3, -13.5)
      ..close();
    canvas.drawPath(window, Paint()..color = const Color(0xFFBAE6FD));
    canvas.drawRect(Rect.fromLTWH(x + 14.5, -7.5, 3, 2.5), Paint()..color = const Color(0xFF94A3B8));
    canvas.drawCircle(Offset(x + 15.4, -10), 1.1, Paint()..color = const Color(0xFFFEF3C7));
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
    for (var k = 0; k < 3; k++) {
      final age = (t * 2 + k / 3) % 1.0;
      canvas.drawCircle(
        pipe + Offset(-16 * age, -8 * age),
        1.2 + 2.6 * age,
        Paint()..color = const Color(0xFF94A3B8).withValues(alpha: 0.45 * (1 - age)),
      );
    }
  }

  /// A tyre with three spokes turned by [turn] radians.
  void _wheel(Canvas canvas, Offset c, double turn) {
    const r = 4.2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0B1120));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = dark ? const Color(0xFF94A3B8) : const Color(0xFF334155),
    );
    final spoke = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = 0.9;
    for (var k = 0; k < 3; k++) {
      final a = turn + k * 2 * math.pi / 3;
      canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * (r - 0.8), spoke);
    }
    canvas.drawCircle(c, 1.5, Paint()..color = _orange);
  }

  @override
  bool shouldRepaint(_TruckPainter oldDelegate) => oldDelegate.dark != dark || oldDelegate.time != time;
}

/// One clock for the app bar's looping background motion (the live dot and
/// the skyline's window lights). They change slowly, so it ticks 20 times a second rather than
/// with every screen refresh, and every app bar on screen redraws on the
/// same tick. It runs only while something is listening, and skips ticks
/// while the app is in the background.
class _AmbientClock extends ValueNotifier<double> {
  _AmbientClock._() : super(_seconds);

  static final instance = _AmbientClock._();
  static final _watch = Stopwatch()..start();
  static const _tick = Duration(milliseconds: 50);

  static double get _seconds => _watch.elapsedMicroseconds / 1e6;

  Timer? _timer;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(_tick, (_) {
      if (SchedulerBinding.instance.framesEnabled) value = _seconds;
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }
}

/// The shared clock, or nothing when background motion is off (reduced
/// motion, widget tests): then the drawing stays at its first frame.
_AmbientClock? _ambientClock(BuildContext context) =>
    AmbientMotion.enabled && !MediaQuery.disableAnimationsOf(context) ? _AmbientClock.instance : null;

/// The small "live" dot before a screen title: it gently blinks while a
/// ring pings out from it, like a status light on site equipment. With
/// reduced motion it stays lit and still.
class LiveDot extends StatelessWidget {
  const LiveDot({super.key, this.color, this.size = 8});

  /// Defaults to the theme's primary colour.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _LiveDotPainter(_ambientClock(context), color ?? Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

class _LiveDotPainter extends CustomPainter {
  _LiveDotPainter(this.clock, this.color) : super(repaint: clock);

  final _AmbientClock? clock;
  final Color color;

  /// Seconds per blink.
  static const _beat = 1.6;

  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final c = clock;
    final t = c == null ? 0.0 : (c.value % _beat) / _beat;
    final centre = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    // The ring spreads out over the first two thirds of each beat.
    if (t > 0 && t < 0.66) {
      final ping = Curves.easeOut.transform(t / 0.66);
      _paint.color = color.withValues(alpha: 0.35 * (1 - ping));
      canvas.drawCircle(centre, r + r * 1.4 * ping, _paint);
    }
    // Fully lit, then a soft dip and back: a blink rather than a flash.
    _paint.color = color.withValues(alpha: 0.4 + 0.6 * (0.5 + 0.5 * math.cos(2 * math.pi * t)));
    canvas.drawCircle(centre, r, _paint);
  }

  @override
  bool shouldRepaint(_LiveDotPainter oldDelegate) => oldDelegate.color != color || oldDelegate.clock != clock;
}

/// An app bar title with the blinking [LiveDot] in front of it.
class LiveTitle extends StatelessWidget {
  const LiveTitle(this.title, {super.key});

  final Widget title;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const LiveDot(),
        const SizedBox(width: 9),
        Flexible(child: title),
      ],
    );
  }
}

/// The staff app bar's backdrop: a faint, still skyline of two rows of
/// buildings and a tower crane over a warm glow, where a few window lights
/// switch softly off and on. It fills the toolbar's band only (not the
/// status bar or a tab bar) and stays well behind the title and icons.
///
/// The skyline is drawn once; only the window lights redraw, on the shared
/// 20-a-second clock. With reduced motion the lights stay as they are.
class AppBarSkyline extends StatelessWidget {
  const AppBarSkyline({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final toolbar = theme.appBarTheme.toolbarHeight ?? kToolbarHeight;
    final dark = theme.brightness == Brightness.dark;
    return IgnorePointer(
      child: Padding(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: toolbar,
            width: double.infinity,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: CustomPaint(painter: _SkylinePainter(dark: dark))),
                  RepaintBoundary(
                    child: CustomPaint(painter: _WindowLightsPainter(_ambientClock(context), dark: dark)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The skyline's layout, shared by the still scene and the window lights.
abstract final class _Skyline {
  /// The pattern repeats every [tile] pixels across the bar.
  static const tile = 400.0;

  /// The toolbar height the buildings are drawn for; a slimmer bar scales
  /// them down.
  static const designHeight = 56.0;

  /// (left, width, height) of each building in one tile.
  static const far = [
    (0.0, 22.0, 26.0), (26.0, 16.0, 36.0), (46.0, 24.0, 22.0), (74.0, 14.0, 40.0), (92.0, 28.0, 30.0),
    (124.0, 18.0, 44.0), (146.0, 26.0, 24.0), (176.0, 16.0, 34.0), (196.0, 30.0, 28.0), (230.0, 20.0, 42.0),
    (254.0, 24.0, 26.0), (282.0, 14.0, 38.0), (300.0, 28.0, 32.0), (332.0, 18.0, 46.0), (354.0, 24.0, 24.0),
    (382.0, 18.0, 34.0),
  ];
  static const near = [
    (8.0, 18.0, 18.0), (30.0, 24.0, 26.0), (60.0, 16.0, 14.0), (84.0, 22.0, 22.0), (120.0, 26.0, 16.0),
    (152.0, 18.0, 28.0), (176.0, 24.0, 18.0), (214.0, 20.0, 24.0), (240.0, 28.0, 14.0), (276.0, 18.0, 30.0),
    (300.0, 22.0, 20.0), (336.0, 26.0, 16.0), (366.0, 20.0, 24.0),
  ];

  /// (left, height above the ground, phase in seconds) of each window light.
  static const windows = [
    (36.0, 18.0, 0.0), (44.0, 10.0, 1.3), (90.0, 14.0, 2.1), (158.0, 20.0, 0.6), (164.0, 12.0, 2.8),
    (220.0, 16.0, 1.7), (282.0, 22.0, 0.9), (288.0, 12.0, 3.2), (306.0, 10.0, 2.4), (372.0, 14.0, 1.1),
  ];

  /// Where the crane stands in each tile.
  static const craneAt = 96.0;

  static const orange = Color(0xFFEA580C);

  /// How strongly the whole backdrop shows: every colour of the scene and
  /// the window lights is scaled by it. Lower it to fade the skyline further.
  static const fade = 0.75;

  static Color ink(bool dark) => dark ? const Color(0xFFCBD5E1) : const Color(0xFF0B1E3F);

  static double scale(Size size) => math.min(1.0, size.height / designHeight);
}

/// The still part: glow, both rows of buildings and the crane.
class _SkylinePainter extends CustomPainter {
  _SkylinePainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final ground = size.height;
    final k = _Skyline.scale(size);
    final glow = Rect.fromLTWH(0, ground - 30 * k, size.width, 30 * k);
    canvas.drawRect(
      glow,
      Paint()
        ..shader = ui.Gradient.linear(glow.bottomCenter, glow.topCenter, [
          _Skyline.orange.withValues(alpha: (dark ? 0.16 : 0.10) * _Skyline.fade),
          _Skyline.orange.withValues(alpha: 0),
        ]),
    );
    final ink = _Skyline.ink(dark);
    final far = Paint()..color = ink.withValues(alpha: (dark ? 0.05 : 0.045) * _Skyline.fade);
    final near = Paint()..color = ink.withValues(alpha: (dark ? 0.09 : 0.08) * _Skyline.fade);
    for (var x0 = 0.0; x0 < size.width; x0 += _Skyline.tile) {
      for (final (left, w, h) in _Skyline.far) {
        canvas.drawRect(Rect.fromLTWH(x0 + left, ground - h * k, w, h * k), far);
      }
      for (final (left, w, h) in _Skyline.near) {
        canvas.drawRect(Rect.fromLTWH(x0 + left, ground - h * k, w, h * k), near);
      }
      _crane(canvas, x0 + _Skyline.craneAt, ground, k, ink);
    }
  }

  /// A tower crane 70 x 52 standing on the ground at [x], scaled by [k],
  /// its hook hanging part way along the jib.
  void _crane(Canvas canvas, double x, double ground, double k, Color ink) {
    canvas.save();
    canvas.translate(x, ground - 52 * k);
    canvas.scale(k);
    final steel = Paint()..color = _Skyline.orange.withValues(alpha: (dark ? 0.45 : 0.32) * _Skyline.fade);
    canvas.drawRect(const Rect.fromLTWH(44, 6, 2.6, 46), steel);
    canvas.drawRect(const Rect.fromLTWH(6, 6, 58, 2.2), steel);
    canvas.drawRect(const Rect.fromLTWH(56, 8, 7, 4), steel);
    canvas.drawRect(const Rect.fromLTWH(23, 8, 5, 2.4), steel);
    canvas.drawRect(const Rect.fromLTWH(20, 26, 11, 3), steel);
    final cable = Paint()..color = ink.withValues(alpha: (dark ? 0.45 : 0.32) * _Skyline.fade);
    canvas.drawRect(const Rect.fromLTWH(25, 10, 0.8, 16), cable);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SkylinePainter oldDelegate) => oldDelegate.dark != dark;
}

/// The window lights: each stays on for a while, fades off, stays dark and
/// fades back on, every 4 s, out of step with the others.
class _WindowLightsPainter extends CustomPainter {
  _WindowLightsPainter(this.clock, {required this.dark}) : super(repaint: clock);

  final _AmbientClock? clock;
  final bool dark;

  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock?.value ?? 0.0;
    final ground = size.height;
    final k = _Skyline.scale(size);
    final color = dark ? const Color(0xFFFBBF24) : _Skyline.orange;
    final strength = (dark ? 0.7 : 0.45) * _Skyline.fade;
    for (final (left, up, phase) in _Skyline.windows) {
      // A clipped wave: fully on and fully off for about a third of the beat
      // each, with soft switches in between.
      final lit = (0.5 + 0.9 * math.sin(2 * math.pi * (t + phase) / 4)).clamp(0.0, 1.0);
      if (lit <= 0) continue;
      _paint.color = color.withValues(alpha: strength * lit);
      for (var x0 = 0.0; x0 < size.width; x0 += _Skyline.tile) {
        canvas.drawRect(Rect.fromLTWH(x0 + left, ground - (up + 3) * k, 3, 3), _paint);
      }
    }
  }

  @override
  bool shouldRepaint(_WindowLightsPainter oldDelegate) => oldDelegate.dark != dark || oldDelegate.clock != clock;
}

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../state/theme_controller.dart';
import '../../widgets/motion.dart';

/// Shown while the saved session is being restored: a daytime scene in light
/// mode and a night scene in dark mode, following the app's theme.
///
/// On opening a city skyline rises from the road behind the logo: the far row
/// of buildings, then a tower crane, then the near row, each growing up out of
/// the ground with its windows. The logo tile, the name and the tagline rise
/// into place above it. After that the crane's steel beam sways on its cable,
/// its warning light blinks and a brick delivery truck drives along the road
/// while the session loads.
///
/// With reduced motion the finished scene is shown, still.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  /// How long the opening runs.
  static const intro = Duration(milliseconds: 1750);

  /// Completes once the opening has played on screen (at once with reduced
  /// motion). main.dart keeps the splash up until then, counted from the
  /// splash's own first frame, which a cold start can delay by a second or more.
  static Future<void> get played => _played.future;
  static final _played = Completer<void>();

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  static final _end = SplashScreen.intro.inMicroseconds / 1e6;

  /// Space kept free at the bottom for the skyline, above the road.
  static const _skylineSpace = 250.0;

  late final Ticker _ticker = createTicker(_tick);

  /// Seconds since the splash opened: drives the motion that keeps going.
  final _clock = ValueNotifier<double>(0);

  /// The same, held at the end of the opening: drives what rises into place,
  /// which then stops redrawing.
  final _opening = ValueNotifier<double>(0);

  /// Clock time when the ticker last started.
  double _base = 0;
  bool _still = false;

  void _tick(Duration elapsed) {
    final t = _base + elapsed.inMicroseconds / 1e6;
    _clock.value = t;
    _opening.value = math.min(t, _end);
    if (t < _end) return;
    _markPlayed();
    // Widget tests turn looping motion off: stop once the opening is done.
    if (!AmbientMotion.enabled) _ticker.stop();
  }

  void _markPlayed() {
    if (!SplashScreen._played.isCompleted) SplashScreen._played.complete();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      if (_ticker.isActive) _ticker.stop();
      _opening.value = _end;
      _markPlayed();
    } else if (!_ticker.isActive && (AmbientMotion.enabled || _opening.value < _end)) {
      _base = _clock.value;
      _ticker.start();
    }
  }

  @override
  void dispose() {
    // Nothing should keep waiting on a splash that is gone.
    _markPlayed();
    _ticker.dispose();
    _clock.dispose();
    _opening.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = context.watch<ThemeController>().isDark;
    final look = dark ? _Look.night : _Look.day;
    final padding = MediaQuery.paddingOf(context);
    final ground = _Look.groundHeight + padding.bottom;
    return Scaffold(
      backgroundColor: look.base,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: CustomPaint(painter: _BackdropPainter(look))),
            RepaintBoundary(child: CustomPaint(painter: _CityPainter(_opening, look, ground: ground))),
            RepaintBoundary(
              child: CustomPaint(painter: _TrafficPainter(_clock, look, ground: ground, still: _still)),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: padding.top,
              bottom: _skylineSpace + padding.bottom,
              child: Center(
                child: AnimatedBuilder(animation: _opening, builder: (context, _) => _brand(look)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Logo tile, name and tagline, each rising into place in turn.
  Widget _brand(_Look look) {
    final t = _opening.value;
    double part(double from, double to) => Curves.easeOut.transform(((t - from) / (to - from)).clamp(0.0, 1.0));
    Widget rise(double p, Widget child) => Opacity(
      opacity: p,
      child: Transform.translate(offset: Offset(0, 10 * (1 - p)), child: child),
    );
    final logo = part(0.65, 1.3);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: logo,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - logo)),
            child: Transform.scale(scale: 0.9 + 0.1 * logo, child: _LogoTile(look)),
          ),
        ),
        const SizedBox(height: 22),
        rise(
          part(0.97, 1.51),
          Text(
            'RPC Builders Supply',
            style: AppFonts.panel(size: 24, weight: FontWeight.w800, color: look.ink),
          ),
        ),
        const SizedBox(height: 6),
        rise(
          part(1.19, 1.73),
          Text(
            'BUILDING MATERIALS • ERP',
            style: AppFonts.panel(size: 11, weight: FontWeight.w600, letterSpacing: 2, color: look.tagline),
          ),
        ),
      ],
    );
  }
}

/// The logo on a light tile in both themes: its letters are cut out of the
/// cube, so on a dark tile they would disappear.
class _LogoTile extends StatelessWidget {
  const _LogoTile(this.look);

  final _Look look;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 76,
      height: 76,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: look.tile,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: look.tileBorder),
        boxShadow: [BoxShadow(color: look.tileShadow, blurRadius: 28, offset: const Offset(0, 10))],
      ),
      child: Image.asset('assets/images/logo.png', fit: BoxFit.contain, semanticLabel: 'RPC logo'),
    );
  }
}

// ── Look ───────────────────────────────────────────────────────────────────

const _orange = Color(0xFFF97316);
const _amber = Color(0xFFFDBA74);

/// The colours of the daytime (light theme) and night (dark theme) scenes.
class _Look {
  const _Look({
    required this.sky,
    required this.skyStops,
    required this.skyFrom,
    required this.skyTo,
    required this.grid,
    required this.gridDot,
    required this.glowBlue,
    required this.glowWarm,
    required this.ink,
    required this.tagline,
    required this.tile,
    required this.tileBorder,
    required this.tileShadow,
    required this.far,
    required this.near,
    required this.farWindow,
    required this.nearWindow,
    required this.edge,
    required this.ground,
    required this.road,
    required this.roadLine,
    required this.cable,
  });

  /// Height of the ground strip with the road, above the safe area.
  static const groundHeight = 44.0;

  final List<Color> sky;
  final List<double> skyStops;
  final Alignment skyFrom;
  final Alignment skyTo;
  final Color grid;
  final Color gridDot;
  final Color glowBlue;
  final Color glowWarm;
  final Color ink;
  final Color tagline;
  final Color tile;
  final Color tileBorder;
  final Color tileShadow;

  /// Top-to-bottom fill of the far and near rows of buildings.
  final List<Color> far;
  final List<Color> near;
  final Color farWindow;
  final Color nearWindow;

  /// Outline of each building.
  final Color edge;
  final Color ground;
  final Color road;
  final Color roadLine;

  /// The crane's hoist cable and slings.
  final Color cable;

  Color get base => sky.first;

  static const day = _Look(
    sky: [Color(0xFFE0F2FE), Color(0xFFF1F5F9), Color(0xFFFFF7ED)],
    skyStops: [0, 0.5, 1],
    skyFrom: Alignment(-0.18, -1),
    skyTo: Alignment(0.18, 1),
    grid: Color(0x0F2563EB),
    gridDot: Color(0x262563EB),
    glowBlue: Color(0x1A2563EB),
    glowWarm: Color(0x24F97316),
    ink: Color(0xFF0F172A),
    tagline: Color(0xFFC2410C),
    tile: Color(0xFFFFFFFF),
    tileBorder: Color(0xFFE2E8F0),
    tileShadow: Color(0x240F172A),
    far: [Color(0xFFD5DEEA), Color(0xFFC3CEDD)],
    near: [Color(0xFFA9B7CA), Color(0xFF93A3BA)],
    farWindow: Color(0x8CFFFFFF),
    nearWindow: Color(0xD9FFFFFF),
    edge: Color(0x2E2563EB),
    ground: Color(0xFFCBD5E1),
    road: Color(0xFFE2E8F0),
    roadLine: Color(0x402563EB),
    cable: Color(0xFF475569),
  );

  static const night = _Look(
    sky: [Color(0xFF050A16), Color(0xFF091124), Color(0xFF0E172E), Color(0xFF060C18)],
    skyStops: [0, 0.45, 0.85, 1],
    skyFrom: Alignment.topLeft,
    skyTo: Alignment.bottomRight,
    grid: Color(0x1438BDF8),
    gridDot: Color(0x3338BDF8),
    glowBlue: Color(0x422563EB),
    glowWarm: Color(0x1FF97316),
    ink: Color(0xFFFFFFFF),
    tagline: Color(0xFFFDBA74),
    tile: Color(0xFFF1F5F9),
    tileBorder: Color(0x24FFFFFF),
    tileShadow: Color(0x73000000),
    far: [Color(0xFF111D37), Color(0xFF0C1529)],
    near: [Color(0xFF172745), Color(0xFF0E1830)],
    farWindow: Color(0x3893C5FD),
    nearWindow: Color(0xD9FDBA74),
    edge: Color(0x4038BDF8),
    ground: Color(0xFF0A1226),
    road: Color(0xFF0D1730),
    roadLine: Color(0x4D38BDF8),
    cable: Color(0xFFE2E8F0),
  );
}

// ── Backdrop ───────────────────────────────────────────────────────────────

/// The sky: gradient, a blue and a warm glow, and the blueprint grid.
class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.look);

  final _Look look;

  static const _step = 44.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = Offset.zero & size;
    canvas.drawRect(
      box,
      Paint()
        ..shader = LinearGradient(
          begin: look.skyFrom,
          end: look.skyTo,
          colors: look.sky,
          stops: look.skyStops,
        ).createShader(box),
    );

    // A glow at [at] (fractions of the screen) that fades out [reach] of the
    // way to the farthest corner.
    void glow(Offset at, double reach, Color color) {
      final centre = Offset(at.dx * size.width, at.dy * size.height);
      final corners = [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight];
      final radius = corners.map((c) => (c - centre).distance).reduce(math.max);
      canvas.drawRect(
        box,
        Paint()..shader = ui.Gradient.radial(centre, radius, [color, color.withValues(alpha: 0)], [0, reach]),
      );
    }

    glow(const Offset(0.12, 0.1), 0.55, look.glowBlue);
    glow(const Offset(0.8, 0.22), 0.45, look.glowWarm);

    final line = Paint()
      ..color = look.grid
      ..strokeWidth = 1;
    for (double x = 0; x <= size.width; x += _step) {
      canvas.drawLine(Offset(x + 0.5, 0), Offset(x + 0.5, size.height), line);
    }
    for (double y = 0; y <= size.height; y += _step) {
      canvas.drawLine(Offset(0, y + 0.5), Offset(size.width, y + 0.5), line);
    }
    canvas.drawPoints(
      ui.PointMode.points,
      [
        for (double x = 0; x <= size.width; x += _step)
          for (double y = 0; y <= size.height; y += _step) Offset(x, y),
      ],
      Paint()
        ..color = look.gridDot
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.look != look;
}

// ── Skyline ────────────────────────────────────────────────────────────────

/// The skyline is laid out for a screen this wide and stretched across
/// others; heights stay as they are.
const _designWidth = 390.0;

/// One building: left edge, width and height in pixels, and how many seconds
/// into the opening it starts to rise.
class _Building {
  const _Building(this.left, this.width, this.height, this.delay);

  final double left;
  final double width;
  final double height;
  final double delay;
}

const _farRow = [
  _Building(0, 40, 150, 0),
  _Building(44, 30, 118, 0.07),
  _Building(78, 46, 172, 0.14),
  _Building(128, 34, 134, 0.22),
  _Building(166, 52, 160, 0.11),
  _Building(222, 30, 110, 0.27),
  _Building(256, 40, 140, 0.18),
  _Building(342, 50, 158, 0.25),
];

const _nearRow = [
  _Building(-6, 50, 80, 0.38),
  _Building(50, 38, 104, 0.43),
  _Building(94, 56, 68, 0.49),
  _Building(156, 40, 96, 0.54),
  _Building(202, 54, 60, 0.59),
  _Building(262, 40, 52, 0.65),
  _Building(336, 60, 92, 0.7),
];

/// The crane is drawn in a 160 x 214 box standing on the ground at this x.
const _craneLeft = 196.0;
const _craneHeight = 214.0;
const _craneDelay = 0.32;

/// Height of the road along the top of the ground strip.
const _roadHeight = 18.0;

const _riseTime = 0.76;
const _riseCurve = Cubic(0.2, 0.7, 0.3, 1);

/// How far something that starts rising at [delay] has risen at [t].
double _rise(double t, double delay) => _riseCurve.transform(((t - delay) / _riseTime).clamp(0.0, 1.0));

/// Stretches [canvas] upwards from the ground line [base] by [p], the way the
/// buildings and the crane grow out of the ground.
void _growFrom(Canvas canvas, double base, double p) {
  canvas.translate(0, base);
  canvas.scale(1, p);
  canvas.translate(0, -base);
}

/// What rises in the opening and then stays still: both rows of buildings,
/// the crane's frame between them, and the ground with the road.
class _CityPainter extends CustomPainter {
  _CityPainter(this.time, this.look, {required this.ground}) : super(repaint: time);

  final ValueListenable<double> time;
  final _Look look;

  /// Height of the ground strip, safe area included.
  final double ground;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    final base = size.height - ground;
    final kx = size.width / _designWidth;
    for (final b in _farRow) {
      _building(canvas, b, base, kx, t, front: false);
    }
    _crane(canvas, _craneLeft * kx, base, _rise(t, _craneDelay));
    for (final b in _nearRow) {
      _building(canvas, b, base, kx, t, front: true);
    }
    _road(canvas, size, base);
  }

  void _building(Canvas canvas, _Building b, double base, double kx, double t, {required bool front}) {
    final p = _rise(t, b.delay);
    if (p <= 0) return;
    final rect = Rect.fromLTWH(b.left * kx, base - b.height, b.width * kx, b.height);
    canvas.save();
    _growFrom(canvas, base, p);
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, front ? look.near : look.far),
    );
    // Windows on a 9 x 12 grid.
    final window = Paint()..color = front ? look.nearWindow : look.farWindow;
    final r = front ? 1.5 : 1.4;
    for (var y = rect.top + 7; y < rect.bottom; y += 12) {
      for (var x = rect.left + 5.5; x < rect.right - 1; x += 9) {
        canvas.drawCircle(Offset(x, y), r, window);
      }
    }
    canvas.drawPath(
      Path()
        ..moveTo(rect.left + 0.5, base)
        ..lineTo(rect.left + 0.5, rect.top + 0.5)
        ..lineTo(rect.right - 0.5, rect.top + 0.5)
        ..lineTo(rect.right - 0.5, base),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = look.edge,
    );
    canvas.restore();
  }

  /// The tower crane's mast, jib, counterweight, cab and trolley; its hook
  /// and beam are drawn by [_TrafficPainter].
  void _crane(Canvas canvas, double left, double base, double p) {
    if (p <= 0) return;
    canvas.save();
    _growFrom(canvas, base, p);
    canvas.translate(left, base - _craneHeight);
    final steel = Paint()
      ..color = _orange
      ..strokeWidth = 1.3;
    canvas.drawLine(const Offset(116, 214), const Offset(116, 34), steel);
    canvas.drawLine(const Offset(123, 214), const Offset(123, 34), steel);
    final lattice = Path()..moveTo(116, 214);
    var right = true;
    for (double y = 207; y >= 39; y -= 7, right = !right) {
      lattice.lineTo(right ? 123 : 116, y);
    }
    canvas.drawPath(
      lattice,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = _orange.withValues(alpha: 0.55),
    );
    canvas.drawLine(const Offset(8, 34), const Offset(154, 34), steel);
    canvas.drawLine(const Offset(119.5, 28), const Offset(10, 32.5), steel);
    canvas.drawLine(const Offset(116, 28), const Offset(119.5, 14), steel);
    canvas.drawLine(const Offset(123, 28), const Offset(119.5, 14), steel);
    final pendant = Paint()
      ..color = _amber.withValues(alpha: 0.7)
      ..strokeWidth = 0.7;
    canvas.drawLine(const Offset(119.5, 14), const Offset(40, 30.5), pendant);
    canvas.drawLine(const Offset(119.5, 14), const Offset(150, 32), pendant);
    const weight = Rect.fromLTWH(142, 35, 12, 9);
    canvas.drawRect(weight, Paint()..color = const Color(0xFF334155));
    canvas.drawRect(
      weight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = _orange.withValues(alpha: 0.6),
    );
    canvas.drawRect(const Rect.fromLTWH(123, 36, 9, 8), Paint()..color = const Color(0xFF1E293B));
    canvas.drawRect(const Rect.fromLTWH(128, 37.5, 3, 3.5), Paint()..color = const Color(0xFF7DD3FC));
    canvas.drawRect(const Rect.fromLTWH(44, 33, 8, 4), Paint()..color = _amber);
    canvas.restore();
  }

  /// The ground strip with the road along its top and a dashed centre line.
  void _road(Canvas canvas, Size size, double base) {
    canvas.drawRect(Rect.fromLTRB(0, base, size.width, size.height), Paint()..color = look.ground);
    canvas.drawRect(Rect.fromLTWH(0, base + 1, size.width, _roadHeight), Paint()..color = look.road);
    final line = Paint()
      ..color = look.roadLine
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, base + 0.5), Offset(size.width, base + 0.5), line);
    canvas.drawLine(Offset(0, base + _roadHeight + 0.5), Offset(size.width, base + _roadHeight + 0.5), line);
    final dash = Paint()..color = _orange.withValues(alpha: 0.45);
    for (double x = 0; x < size.width; x += 18) {
      canvas.drawRect(Rect.fromLTWH(x, base + 10, 9, 1), dash);
    }
  }

  @override
  bool shouldRepaint(_CityPainter old) => old.time != time || old.look != look || old.ground != ground;
}

// ── Moving parts ───────────────────────────────────────────────────────────

/// What keeps moving: the crane's warning light and swaying beam, and the
/// brick truck driving along the road.
class _TrafficPainter extends CustomPainter {
  _TrafficPainter(this.time, this.look, {required this.ground, required this.still}) : super(repaint: time);

  final ValueListenable<double> time;
  final _Look look;
  final double ground;
  final bool still;

  /// Seconds for the truck to cross the screen.
  static const _crossing = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    final base = size.height - ground;
    final kx = size.width / _designWidth;
    _hook(canvas, _craneLeft * kx, base, t);
    // From just off the left edge to just past the right one, round again.
    final x = still ? size.width * 0.3 : -80 + (size.width + 90) * (t % _crossing) / _crossing;
    canvas.save();
    canvas.translate(x, base + _roadHeight);
    _truck(canvas);
    canvas.restore();
  }

  void _hook(Canvas canvas, double left, double base, double t) {
    final p = still ? 1.0 : _rise(t, _craneDelay);
    if (p <= 0) return;
    canvas.save();
    _growFrom(canvas, base, p);
    canvas.translate(left, base - _craneHeight);

    // Warning light on the apex, blinking every 1.6 s.
    final on = still || t % 1.6 < 0.35;
    canvas.drawCircle(
      const Offset(119.5, 14),
      2,
      Paint()..color = const Color(0xFFEF4444).withValues(alpha: on ? 1 : 0.25),
    );

    // The beam sways gently on its cable below the trolley.
    final sway = still ? 0.0 : -5 * math.pi / 180 * math.cos(2 * math.pi * t / 3);
    canvas.translate(48, 37);
    canvas.rotate(sway);
    canvas.translate(-48, -37);
    canvas.drawLine(
      const Offset(48, 37),
      const Offset(48, 96),
      Paint()
        ..color = look.cable.withValues(alpha: 0.8)
        ..strokeWidth = 0.8,
    );
    final sling = Paint()
      ..color = look.cable.withValues(alpha: 0.7)
      ..strokeWidth = 0.7;
    canvas.drawLine(const Offset(48, 96), const Offset(37, 104), sling);
    canvas.drawLine(const Offset(48, 96), const Offset(59, 104), sling);
    canvas.drawRect(const Rect.fromLTWH(32, 104, 32, 4.5), Paint()..color = const Color(0xFFEA580C));
    canvas.restore();
  }

  /// A brick truck facing right, from its tail at x 0 to its bumper at x 60,
  /// with its wheels on y 0.
  void _truck(Canvas canvas) {
    canvas.drawRect(const Rect.fromLTWH(2, -8, 58, 3.5), Paint()..color = const Color(0xFF64748B));
    canvas.drawRect(const Rect.fromLTWH(1, -10, 41, 2), Paint()..color = const Color(0xFF94A3B8));
    canvas.drawRect(const Rect.fromLTWH(41.5, -21, 1.5, 11), Paint()..color = const Color(0xFF64748B));

    // Three staggered courses of bricks.
    void course(double y, double from, Color color) {
      final paint = Paint()..color = color;
      for (var x = from; x < 40.5; x += 6.2) {
        canvas.drawRect(Rect.fromLTRB(x, y - 1.4, math.min(x + 5.6, 40.5), y + 1.4), paint);
      }
    }

    course(-11.6, 3, const Color(0xFFC2410C));
    course(-15, 5.8, const Color(0xFFEA580C));
    course(-18.4, 3, const Color(0xFFC2410C));

    final cab = Path()
      ..moveTo(44, -7)
      ..lineTo(44, -21)
      ..lineTo(53, -21)
      ..lineTo(59, -13)
      ..lineTo(60, -7)
      ..close();
    canvas.drawPath(cab, Paint()..color = _orange);
    final window = Path()
      ..moveTo(47, -19)
      ..lineTo(52.5, -19)
      ..lineTo(57, -13.5)
      ..lineTo(47, -13.5)
      ..close();
    canvas.drawPath(window, Paint()..color = const Color(0xFFBAE6FD));
    canvas.drawCircle(const Offset(59.4, -10), 1.1, Paint()..color = const Color(0xFFFEF3C7));

    final tyre = Paint()..color = const Color(0xFF0B1120);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF94A3B8);
    final hub = Paint()..color = _orange;
    for (final x in const [10.0, 18.5, 52.0]) {
      final c = Offset(x, -4.2);
      canvas.drawCircle(c, 4.2, tyre);
      canvas.drawCircle(c, 4.2, rim);
      canvas.drawCircle(c, 1.5, hub);
    }
  }

  @override
  bool shouldRepaint(_TrafficPainter old) =>
      old.time != time || old.look != look || old.ground != ground || old.still != still;
}

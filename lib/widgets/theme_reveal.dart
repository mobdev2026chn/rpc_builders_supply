import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Wraps the app so a theme change is revealed as a circle that grows out of
/// the control that made it, uncovering the new look over a snapshot of the
/// old one.
///
/// Place it in `MaterialApp.builder`, then change the theme through
/// [ThemeReveal.change].
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  final Widget child;

  /// Runs [change] (which switches the theme) and reveals the result from
  /// [anchor] within the widget of [context], e.g. the button that was
  /// tapped. Taps made while a reveal is still running are ignored. Without a
  /// [ThemeReveal] above, or with reduced motion, the theme simply changes.
  static void change(BuildContext context, VoidCallback change, {Alignment anchor = Alignment.center}) {
    final state = context.findAncestorStateOfType<_ThemeRevealState>();
    final box = context.findRenderObject();
    if (state == null || box is! RenderBox || !box.hasSize) {
      change();
      return;
    }
    state._reveal(box.localToGlobal(anchor.alongSize(box.size)), change);
  }

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal> with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _controller;
  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  }

  Future<void> _reveal(Offset globalOrigin, VoidCallback change) async {
    if (_busy) return;
    final boundary = _boundary.currentContext?.findRenderObject();
    if (MediaQuery.disableAnimationsOf(context) || boundary is! RenderRepaintBoundary) {
      change();
      return;
    }
    _busy = true;
    try {
      final ui.Image image;
      try {
        image = await boundary.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      } catch (_) {
        change();
        return;
      }
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _snapshot = image;
        _origin = boundary.globalToLocal(globalOrigin);
      });
      change();
      await _controller.forward(from: 0).orCancel;
    } on TickerCanceled {
      // Disposed mid-reveal.
    } finally {
      _busy = false;
      final old = _snapshot;
      if (mounted) setState(() => _snapshot = null);
      // Drop the image after the frame that stops drawing it.
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (snapshot != null)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _RevealPainter(
                  snapshot: snapshot,
                  origin: _origin,
                  progress: Curves.easeInOutCubic.transform(_controller.value),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Paints the old look everywhere outside a circle that grows from [origin]
/// until it covers the screen, with a soft glowing rim.
class _RevealPainter extends CustomPainter {
  _RevealPainter({required this.snapshot, required this.origin, required this.progress});

  final ui.Image snapshot;
  final Offset origin;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final corners = [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ];
    final maxRadius = corners.map((c) => (c - origin).distance).reduce(math.max);
    final radius = maxRadius * progress;

    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addOval(Rect.fromCircle(center: origin, radius: radius)),
    );
    canvas.drawImageRect(
      snapshot,
      Rect.fromLTWH(0, 0, snapshot.width.toDouble(), snapshot.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    if (radius > 0) {
      canvas.drawCircle(
        origin,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..color = const Color(0xFFF97316).withValues(alpha: 0.22 * (1 - progress))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      old.progress != progress || old.snapshot != snapshot || old.origin != origin;
}

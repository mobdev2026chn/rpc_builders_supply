import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

// EktaHR's widgets/face_guide_overlay.dart: a glowing oval with corner brackets
// and a scan line sweeping across the face; a green tick once the photo is
// taken. The caller picks the colour.

class FaceGuideOverlay extends StatefulWidget {
  const FaceGuideOverlay({super.key, required this.color, this.showSuccessTick = false});
  final Color color;
  final bool showSuccessTick;

  @override
  State<FaceGuideOverlay> createState() => _FaceGuideOverlayState();
}

class _FaceGuideOverlayState extends State<FaceGuideOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width * 0.86, 360.0);
    final size = Size(w, w * 1.3);
    return SizedBox.fromSize(
      size: size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: size,
                painter: _FaceGuidePainter(
                  color: widget.color,
                  sweep: t,
                  glow: 0.55 + 0.45 * t,
                  showScanLine: !widget.showSuccessTick,
                ),
              ),
              if (widget.showSuccessTick) const _SuccessBadge(),
            ],
          );
        },
      ),
    );
  }
}

class _FaceGuidePainter extends CustomPainter {
  _FaceGuidePainter({required this.color, required this.sweep, required this.glow, required this.showScanLine});
  final Color color;
  final double sweep;
  final double glow;
  final bool showScanLine;

  @override
  void paint(Canvas canvas, Size size) {
    final oval = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: size.width * 0.78,
      height: size.height * 0.90,
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = color.withValues(alpha: 0.30 * glow)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    _corners(canvas, oval.inflate(12));
    if (!showScanLine) return;
    canvas.save();
    canvas.clipPath(Path()..addOval(oval));
    final y = oval.top + oval.height * sweep;
    final band = Rect.fromLTWH(oval.left, y - 15, oval.width, 30);
    canvas.drawRect(
      band,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, band.top),
          Offset(0, band.bottom),
          [color.withValues(alpha: 0), color.withValues(alpha: 0.32), color.withValues(alpha: 0)],
          const [0, 0.5, 1],
        ),
    );
    canvas.drawLine(
      Offset(oval.left, y),
      Offset(oval.right, y),
      Paint()
        ..color = color.withValues(alpha: 0.9)
        ..strokeWidth = 2,
    );
    canvas.restore();
  }

  void _corners(Canvas canvas, Rect r) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    const len = 24.0;
    for (final (corner, dx, dy) in [
      (r.topLeft, len, len),
      (r.topRight, -len, len),
      (r.bottomLeft, len, -len),
      (r.bottomRight, -len, -len),
    ]) {
      canvas.drawLine(corner, corner + Offset(dx, 0), p);
      canvas.drawLine(corner, corner + Offset(0, dy), p);
    }
  }

  @override
  bool shouldRepaint(_FaceGuidePainter old) =>
      old.sweep != sweep || old.glow != glow || old.color != color || old.showScanLine != showScanLine;
}

class _SuccessBadge extends StatelessWidget {
  const _SuccessBadge();

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF10B981);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.4, end: 1),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        width: 92,
        height: 92,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: green,
          boxShadow: [BoxShadow(color: green.withValues(alpha: 0.5), blurRadius: 24, spreadRadius: 2)],
        ),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 50),
      ),
    );
  }
}

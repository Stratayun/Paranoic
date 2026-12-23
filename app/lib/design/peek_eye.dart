import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The password eye in the icon style: closed with lashes while the password is hidden; when shown, the lid
/// lifts and the pupil glances in from the side before it looks straight, as if peeking.
class PeekEye extends StatelessWidget {
  const PeekEye({super.key, required this.open, required this.color, this.size = 30});
  final bool open;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: open ? 1 : 0), duration: const Duration(milliseconds: 760), curve: Curves.easeOutBack,
        builder: (context, t, _) => CustomPaint(size: Size.square(size), painter: _EyePainter(t, color)));
}

class _EyePainter extends CustomPainter {
  _EyePainter(this.t, this.color);
  final double t;
  final Color color;

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  /// The quadratic curve from (2.5, 12) to (21.5, 12) through [c]: its height at [x].
  static double _y(double c, double x) {
    final u = (x - 2.5) / 19;
    return (1 - u) * (1 - u) * 12 + 2 * u * (1 - u) * c + u * u * 12;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final o = t.clamp(0.0, 1.0);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Lids: closed, both follow a soft downward arc; open, the upper one lifts and the lower one drops.
    final up = _lerp(15.5, 3.5, t), down = _lerp(15.5, 20.5, o);
    final eye = Path()
      ..moveTo(2.5, 12)
      ..quadraticBezierTo(12, up, 21.5, 12)
      ..quadraticBezierTo(12, down, 2.5, 12)
      ..close();
    // The pupil, clipped to the opening: it glances in from the right, then settles in the middle.
    if (o > .05) {
      canvas.save();
      canvas.clipPath(eye);
      canvas.saveLayer(const Rect.fromLTWH(0, 0, 24, 24), Paint());
      final x = 12 + 4.2 * math.sin(o * math.pi) * (1 - o * .35);
      canvas.drawCircle(Offset(x, 12.3), 3.6, Paint()..color = color.withValues(alpha: .9));
      canvas.drawCircle(Offset(x + 1.2, 11), .9, Paint()..color = const Color(0xFF000000).withValues(alpha: .55)
        ..blendMode = ui.BlendMode.dstOut);
      canvas.restore();
      canvas.restore();
    }
    canvas.drawPath(Path()..moveTo(2.5, 12)..quadraticBezierTo(12, up, 21.5, 12), stroke);
    if (o > .02) canvas.drawPath(Path()..moveTo(2.5, 12)..quadraticBezierTo(12, down, 21.5, 12), stroke..color = color.withValues(alpha: o.clamp(0, 1)));
    // Lashes on the closed lid, fading as it opens.
    final lashes = (1 - o * 2.2).clamp(0.0, 1.0);
    if (lashes > 0) {
      final p = Paint()
        ..color = color.withValues(alpha: lashes)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final (x, dx) in const [(6.5, -1.4), (12.0, 0.0), (17.5, 1.4)]) {
        final y = _y(up, x);
        canvas.drawLine(Offset(x, y + .6), Offset(x + dx, y + 3.4), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EyePainter old) => old.t != t || old.color != color;
}

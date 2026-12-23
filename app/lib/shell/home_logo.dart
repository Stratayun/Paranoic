import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/protection/app_lock.dart' show appLocked;

/// True from the moment the start mark begins to melt: before that nobody sees the first screen.
final firstScreenShown = ValueNotifier<bool>(false);

/// The mark in Home's header. Every time the owner comes to Home, the faces of the letter fly in and close into the
/// cube, then light runs over it; the rest of the time it is the plain picture and costs nothing.
class HomeLogo extends StatefulWidget {
  const HomeLogo({super.key, required this.active, required this.size});
  /// Home is the open tab.
  final bool active;
  final double size;

  @override
  State<HomeLogo> createState() => _HomeLogoState();
}

class _HomeLogoState extends State<HomeLogo> with SingleTickerProviderStateMixin {
  late final _play = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700), value: 1);
  late final AppLifecycleListener _app;
  bool _seen = false;

  @override
  void initState() {
    super.initState();
    firstScreenShown.addListener(_look);
    appLocked.addListener(_look);
    _app = AppLifecycleListener(onHide: () => _look(hidden: true), onShow: _look);
    _look();
  }

  @override
  void didUpdateWidget(covariant HomeLogo old) {
    super.didUpdateWidget(old);
    _look();
  }

  void _look({bool hidden = false}) {
    final seen = !hidden && widget.active && firstScreenShown.value && !appLocked.value;
    if (seen == _seen) return;
    _seen = seen;
    if (seen && UiPrefs.motion.value) {
      unawaited(_play.forward(from: 0));
    } else {
      _play.value = 1;
    }
  }

  @override
  void dispose() {
    firstScreenShown.removeListener(_look);
    appLocked.removeListener(_look);
    _app.dispose();
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mark = RefIcon('logo', size: widget.size, color: Palette.text);
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _play,
          builder: (context, _) {
            final at = _play.value;
            if (at >= 1) return mark;
            // The drawn cube hands over to the picture once the faces have closed.
            final picture = ((at - .72) / .1).clamp(0.0, 1.0);
            return Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
              CustomPaint(painter: _CubePainter(at)),
              if (picture > 0) Opacity(opacity: picture, child: mark),
              if (picture > 0) CustomPaint(painter: _GleamPainter(((at - .74) / .26).clamp(0.0, 1.0))),
            ]);
          },
        ),
      ),
    );
  }
}

/// The geometry of docs/assets/paranoic-logo.svg around its centre, in the units of the system splash (splash_logo.xml).
const _outline = [(0.0, -32.8), (28.4, -16.4), (28.4, 16.4), (0.0, 32.8), (-28.4, 16.4), (-28.4, -16.4)];
const _hole = [(0.0, -10.9), (9.44, -5.45), (9.44, 5.45), (0.0, 10.9), (-9.44, 5.45), (-9.44, -5.45)];
const _walls = [Color(0xFF33312F), Color(0xFF211F1E), Color(0xFF2A2724), Color(0xFF1A1917), Color(0xFF2B2A28), Color(0xFF494642)];

/// A face, its colour and the side it flies in from.
const _faces = [
  ([(-17.79, -10.27), (-9.44, -5.45), (-9.44, 22.73), (-17.79, 17.9)], Color(0xFFD2CABD), (-1.0, 0.0)),
  ([(-17.79, -10.27), (0.0, -20.55), (0.0, -10.9), (-9.44, -5.45)], Color(0xFFFBF6EC), (-.5, -.87)),
  ([(0.0, -20.55), (17.79, -10.27), (9.44, -5.45), (0.0, -10.9)], Color(0xFFE9E2D6), (.5, -.87)),
  ([(17.79, -10.27), (17.79, 10.27), (9.44, 5.45), (9.44, -5.45)], Color(0xFFB9D3BD), (1.0, 0.0)),
  ([(17.79, 10.27), (0.0, 20.55), (0.0, 10.9), (9.44, 5.45)], Color(0xFFD9C9AD), (.5, .87)),
  ([(0.0, 20.55), (-6.48, 16.81), (-6.48, 7.16), (0.0, 10.9)], Color(0xFFA99C88), (-.5, .87)),
];

Path _shape(List<(double, double)> points) => Path()..addPolygon([for (final (x, y) in points) Offset(x, y)], true);

/// Centres the canvas on the mark, one unit as large as in the picture (512 px, 7.53 px per unit).
void _toUnits(Canvas canvas, Size size) => canvas
  ..translate(size.width / 2, size.height / 2)
  ..scale(size.width / 512 * 7.53);

class _CubePainter extends CustomPainter {
  const _CubePainter(this.at);
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    _toUnits(canvas, size);
    for (var i = 0; i < 6; i++) {
      canvas.drawPath(_shape([_outline[i], _outline[(i + 1) % 6], (0, 0)]), Paint()..color = _walls[i]);
    }
    canvas.drawPath(_shape(_outline), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0x66FFFAF0));
    canvas.drawPath(_shape(_hole), Paint()..color = const Color(0xFF0F0E0D));
    for (final (i, (points, color, (dx, dy))) in _faces.indexed) {
      final t = ((at - .075 * i) / .34).clamp(0.0, 1.0);
      if (t == 0) continue;
      final away = 1 - Curves.easeOutCubic.transform(t);
      canvas
        ..save()
        ..translate(dx * 34 * away, dy * 34 * away)
        ..rotate(away * .9 * (i.isEven ? 1 : -1))
        ..scale(1 + .35 * away);
      canvas.drawPath(_shape(points), Paint()..color = color.withValues(alpha: math.min(1, t * 2.2)));
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CubePainter old) => old.at != at;
}

/// A soft band of light that crosses the closed cube once.
class _GleamPainter extends CustomPainter {
  const _GleamPainter(this.at);
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    if (at <= 0 || at >= 1) return;
    canvas.save();
    _toUnits(canvas, size);
    canvas.clipPath(_shape(_outline));
    final x = -46 + 92 * Curves.easeInOut.transform(at);
    canvas.drawRect(const Rect.fromLTRB(-34, -34, 34, 34), Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.linear(Offset(x - 12, -6), Offset(x + 12, 6),
          const [Color(0x00FFFAF0), Color(0x66FFFAF0), Color(0x00FFFAF0)], const [0, .5, 1]));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GleamPainter old) => old.at != at;
}

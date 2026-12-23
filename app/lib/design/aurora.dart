import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/theme.dart';

/// Holds a downscaled, pre-blurred copy of the current aurora backdrop so glass panels can
/// paint frosted glass in a single texture blit (0 ms per-frame GPU blur).
class BakedBackdrop {
  const BakedBackdrop({required this.image, required this.screenSize});
  final ui.Image image;
  final Size screenSize;
}

/// Current baked blurred backdrop texture, regenerated only when theme, blur level or screen size changes.
final bakedBackdrop = ValueNotifier<BakedBackdrop?>(null);

/// Completes once the glass has its frosted backdrop; at once in the solid look, which needs none.
Future<void> backdropBaked() {
  if (UiPrefs.solid.value || bakedBackdrop.value != null) return Future.value();
  final done = Completer<void>();
  void check() {
    if (bakedBackdrop.value == null) return;
    bakedBackdrop.removeListener(check);
    done.complete();
  }
  bakedBackdrop.addListener(check);
  return done.future;
}

/// Static smoked-aurora backdrop cached inside a [RepaintBoundary].
/// Avoids 60/120 Hz per-frame repaints underneath glass layers while keeping the exact visual identity.
class AuroraBackdrop extends StatefulWidget {
  const AuroraBackdrop({super.key});

  @override
  State<AuroraBackdrop> createState() => _AuroraBackdropState();
}

class _AuroraBackdropState extends State<AuroraBackdrop> {
  static final _appearance = Listenable.merge([appTheme, UiPrefs.solid, UiPrefs.blur]);
  String? _bakeKey;
  int _bakeGeneration = 0;

  void _scheduleBake(Size screenSize, AppTheme theme, bool solid, double blurScale) {
    if (solid || screenSize.isEmpty) {
      if (_bakeKey != null) {
        _bakeKey = null;
        final old = bakedBackdrop.value;
        bakedBackdrop.value = null;
        old?.image.dispose();
      }
      return;
    }
    final w = screenSize.width.round();
    final h = screenSize.height.round();
    final b = (blurScale * 10).round();
    final key = '${theme.id}:$w:$h:$b';
    if (_bakeKey == key) return;
    _bakeKey = key;
    final gen = ++_bakeGeneration;
    unawaited(_bake(screenSize, theme, blurScale, gen));
  }

  Future<void> _bake(Size screenSize, AppTheme theme, double blurScale, int gen) async {
    // 1/4 linear resolution (1/16 pixel count) is plenty for sigma-18 frosted glass and takes ~3 ms once.
    const downscale = 0.25;
    final pw = (screenSize.width * downscale).round().clamp(32, 480);
    final ph = (screenSize.height * downscale).round().clamp(32, 480);
    final sigma = (18.0 * blurScale * downscale).clamp(0.5, 12.0);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()));
    final size = Size(pw.toDouble(), ph.toDouble());
    if (sigma > 0.5) {
      canvas.saveLayer(Offset.zero & size, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
      _paintAurora(canvas, size, .2, theme, solid: false);
      canvas.restore();
    } else {
      _paintAurora(canvas, size, .2, theme, solid: false);
    }
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(pw, ph);
      if (gen != _bakeGeneration || !mounted) {
        image.dispose();
        return;
      }
      final prev = bakedBackdrop.value;
      bakedBackdrop.value = BakedBackdrop(image: image, screenSize: screenSize);
      // Dispose the previous texture on the next frame so active paints finish cleanly.
      if (prev != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => prev.image.dispose());
      }
    } catch (_) {
      // Baking failed (e.g. headless test surface): Glass2 falls back to translucent fill.
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: ListenableBuilder(
          listenable: _appearance,
          builder: (context, _) {
            final theme = appTheme.value;
            final solid = UiPrefs.solid.value;
            final blur = UiPrefs.blur.value;
            final screen = MediaQuery.sizeOf(context);
            _scheduleBake(screen, theme, solid, blur);
            return CustomPaint(painter: _AuroraPainter(.2, theme, solid: solid), size: Size.infinite);
          },
        ),
      );
}

/// Where the five lights of a theme sit; their colours come from the theme.
const _places = [(.18, .10, .62, 1.0, 0.0), (.86, .24, .55, -1.0, 1.7), (.55, .62, .70, 1.0, 3.1), (.12, .86, .50, -1.0, 4.4), (.92, .92, .48, 1.0, 5.6)];

void _paintAurora(Canvas canvas, Size size, double t, AppTheme theme, {bool solid = false}) {
  final rect = Offset.zero & size;
  canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, theme.ground, const [0, .55, 1]));
  final span = math.max(size.width, size.height);
  // The solid look keeps a plain ground: no glowing lights.
  final lights = solid ? 0 : _places.length;
  for (var i = 0; i < lights; i++) {
    final (x, y, radius, speed, phase) = _places[i];
    final color = theme.lights[i % theme.lights.length];
    final a = t * 2 * math.pi * speed + phase;
    final c = Offset((x + .06 * math.sin(a)) * size.width, (y + .05 * math.cos(a * .8)) * size.height);
    final r = radius * span;
    canvas.drawCircle(c, r, Paint()
      ..blendMode = BlendMode.screen
      ..shader = ui.Gradient.radial(c, r, [color.withValues(alpha: theme.lightStrength), color.withValues(alpha: theme.lightStrength * .3),
          color.withValues(alpha: 0)], const [0, .45, 1]));
  }
  // A soft vignette keeps the edges deep and the centre lit.
  canvas.drawRect(rect, Paint()..shader = ui.Gradient.radial(rect.center, span * .75,
      const [Color(0x00000000), Color(0x66000000)], const [.55, 1]));
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.t, this.theme, {this.solid = false});
  final double t;
  final AppTheme theme;
  final bool solid;

  @override
  void paint(Canvas canvas, Size size) => _paintAurora(canvas, size, t, theme, solid: solid);

  @override
  bool shouldRepaint(covariant _AuroraPainter old) => old.t != t || old.theme != theme || old.solid != solid;
}

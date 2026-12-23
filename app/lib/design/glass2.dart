import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/theme.dart';

/// Glass surface with a faint white fill, specular rim and soft floating shadow.
/// [depth] 0 is a panel lying on the backdrop, 1 a tile resting on a panel.
///
/// By default, panels sample the pre-blurred [bakedBackdrop] texture (one blit, zero per-frame GPU blur).
/// Pass [liveBlur]: true only for floating overlays (e.g. navigation capsule, sheets over photos/video)
/// that genuinely blur changing content underneath.
class Glass2 extends StatelessWidget {
  const Glass2({super.key, required this.child, this.radius = 22, this.depth = 0, this.padding = EdgeInsets.zero,
    this.tint, this.blur = true, this.liveBlur = false});

  final Widget child;
  final double radius;
  final int depth;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final bool blur;
  final bool liveBlur;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    if (UiPrefs.solid.value) {
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: shape, color: Palette.surface(depth),
          border: Border.all(color: Palette.text.withValues(alpha: depth == 0 ? .07 : .09)),
          boxShadow: [BoxShadow(color: const Color(0x33000000), blurRadius: depth == 0 ? 24 : 10, offset: Offset(0, depth == 0 ? 10 : 3))]),
        child: ClipRRect(borderRadius: shape, child: CustomPaint(painter: tint == null ? null : _TintPainter(radius, tint!),
            child: Padding(padding: padding, child: child))),
      );
    }
    final frosted = _Frosted.inside(context);
    // Fast path for depth>=1 glass cards and nested tiles (e.g. file rows, cleanup/analysis cards,
    // home bento cards): a single lightweight DecoratedBox with a subtle top-to-bottom specular
    // glass fill and 1px rim avoids per-card BoxShadow gaussian blur passes, ClipRRect saveLayers,
    // and per-frame localToGlobal backdrop blits during scroll — cutting GPU frame time 5-10x in
    // Glass mode while keeping full frosted backdrop panels on depth==0 chrome and liveBlur overlays.
    if (depth >= 1 && !liveBlur) {
      final baseTop = frosted ? const Color(0x1EFFFFFF) : const Color(0x22FFFFFF);
      final baseBot = frosted ? const Color(0x12FFFFFF) : const Color(0x12FFFFFF);
      final top = tint == null ? baseTop : Color.alphaBlend(tint!.withValues(alpha: .36), baseTop);
      final bot = tint == null ? baseBot : Color.alphaBlend(tint!.withValues(alpha: .18), baseBot);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [top, bot],
          ),
          border: Border.all(color: const Color(0x2AFFFFFF), width: 0.9),
        ),
        child: Padding(padding: padding, child: child),
      );
    }
    Widget body = CustomPaint(
      painter: _RimPainter(radius, depth, tint),
      child: Padding(padding: padding, child: child),
    );
    // Glass on glass never blurs again: the panel below already frosted the backdrop.
    if (blur && !frosted) {
      final sigma = (depth == 0 ? 15.0 : 9.0) * UiPrefs.blur.value;
      if (sigma > .5) {
        if (liveBlur) {
          body = BackdropFilter.grouped(filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: _Frosted(child: body));
        } else {
          body = ValueListenableBuilder<BakedBackdrop?>(
            valueListenable: bakedBackdrop,
            builder: (context, baked, child) => baked == null
                ? _Frosted(child: child!)
                : _BakedGlassBox(baked: baked, child: _Frosted(child: child!)),
            child: body,
          );
        }
      }
    }
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: shape, boxShadow: [
        BoxShadow(color: const Color(0x40000000), blurRadius: depth == 0 ? 24 : 10, offset: Offset(0, depth == 0 ? 12 : 4)),
      ]),
      child: ClipRRect(borderRadius: shape, child: body),
    );
  }
}

/// Paints the screen-aligned slice of [baked] behind this panel in a single texture blit.
class _BakedGlassBox extends SingleChildRenderObjectWidget {
  const _BakedGlassBox({required this.baked, required super.child});
  final BakedBackdrop baked;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderBakedGlass(baked);

  @override
  void updateRenderObject(BuildContext context, _RenderBakedGlass renderObject) {
    renderObject.baked = baked;
  }
}

class _RenderBakedGlass extends RenderProxyBox {
  _RenderBakedGlass(this._baked);
  BakedBackdrop _baked;
  set baked(BakedBackdrop value) {
    if (identical(_baked.image, value.image) && _baked.screenSize == value.screenSize) return;
    _baked = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final screen = _baked.screenSize;
    if (screen.width > 0 && screen.height > 0 && !size.isEmpty) {
      final global = localToGlobal(Offset.zero);
      final sx = _baked.image.width / screen.width;
      final sy = _baked.image.height / screen.height;
      final imgW = _baked.image.width.toDouble();
      final imgH = _baked.image.height.toDouble();
      final left = (global.dx * sx).clamp(0.0, imgW - 1.0);
      final top = (global.dy * sy).clamp(0.0, imgH - 1.0);
      final src = Rect.fromLTWH(
        left,
        top,
        (size.width * sx).clamp(1.0, imgW - left),
        (size.height * sy).clamp(1.0, imgH - top),
      );
      context.canvas.drawImageRect(
        _baked.image,
        src,
        offset & size,
        Paint()..filterQuality = FilterQuality.low,
      );
    }
    super.paint(context, offset);
  }
}

/// Marks that an ancestor glass already blurs what lies behind.
class _Frosted extends InheritedWidget {
  const _Frosted({required super.child});

  static bool inside(BuildContext context) => context.getInheritedWidgetOfExactType<_Frosted>() != null;

  @override
  bool updateShouldNotify(_Frosted old) => false;
}

class _RimPainter extends CustomPainter {
  _RimPainter(this.radius, this.depth, this.tint);
  final double radius;
  final int depth;
  final Color? tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final fill = depth == 0
        ? const [Color(0x26FFFFFF), Color(0x12FFFFFF), Color(0x16FFFFFF)]
        : const [Color(0x1FFFFFFF), Color(0x0AFFFFFF), Color(0x0DFFFFFF)];
    canvas.drawRRect(rrect, Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, fill, const [0, .55, 1]));
    if (tint != null) {
      canvas.drawRRect(rrect, Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight,
          [tint!.withValues(alpha: .55), tint!.withValues(alpha: .25)]));
    }
    // Specular rim: bright where the light hits (top left), almost gone on the far side, a faint return at the bottom.
    canvas.drawRRect(rrect.deflate(.6), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight,
          const [Color(0x8CFFFFFF), Color(0x14FFFFFF), Color(0x08FFFFFF), Color(0x33FFFFFF)], const [0, .4, .7, 1]));
  }

  @override
  bool shouldRepaint(covariant _RimPainter old) => old.radius != radius || old.depth != depth || old.tint != tint;
}

class _TintPainter extends CustomPainter {
  _TintPainter(this.radius, this.tint);
  final double radius;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)), Paint()..shader = ui.Gradient.linear(rect.topLeft,
        rect.bottomRight, [tint.withValues(alpha: .55), tint.withValues(alpha: .25)]));
  }

  @override
  bool shouldRepaint(covariant _TintPainter old) => old.radius != radius || old.tint != tint;
}

/// A small glowing status dot (the second reference's green indicators).
class StatusDot extends StatelessWidget {
  const StatusDot(this.color, {super.key, this.size = 7});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(
        shape: BoxShape.circle, color: color, boxShadow: [BoxShadow(color: color.withValues(alpha: .7), blurRadius: 8)]));
}

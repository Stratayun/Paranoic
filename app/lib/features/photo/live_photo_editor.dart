import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/image_header.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/viewers/live_viewers.dart' show PlaceFile;
import 'package:paranoic/services/media_tools.dart';

/// Photo editor: pinch-to-zoom preview, crop to ratio, rotate, mirror, brightness,
/// downscale/JPEG quality resize, metadata strip/keep toggle, and choice to save as copy or replace original.
class LivePhotoEditor extends StatefulWidget {
  const LivePhotoEditor({super.key, required this.file, this.preview});
  final PlaceFile file;
  final Uint8List? preview;

  @override
  State<LivePhotoEditor> createState() => _LivePhotoEditorState();
}

class _LivePhotoEditorState extends State<LivePhotoEditor> {
  final _zoomCtrl = TransformationController();
  Uint8List? _bytes;
  double _aspect = 4 / 3;
  Object _ratio = 0.0;
  int _turns = 0;
  bool _mirror = false;
  double _light = 0;
  Object _maxSide = 0;
  Object _quality = 92;
  Object _stripMetadata = true;
  bool _saving = false;

  bool get _changed =>
      _ratio != 0.0 ||
      _turns % 4 != 0 ||
      _mirror ||
      _light != 0 ||
      _maxSide != 0 ||
      _quality != 92 ||
      _stripMetadata != true;

  @override
  void initState() {
    super.initState();
    _bytes = widget.preview;
    _updateAspect(widget.preview);
    if (_bytes == null) {
      unawaited(widget.file.imagePng(1200).then((b) {
        if (!mounted) return;
        setState(() {
          _bytes = b;
          _updateAspect(b);
        });
      }, onError: (_) {}));
    }
  }

  @override
  void dispose() {
    _zoomCtrl.dispose();
    super.dispose();
  }

  void _updateAspect(Uint8List? bytes) {
    if (bytes == null) return;
    final sz = imageSize(bytes);
    if (sz != null && sz.$2 > 0) _aspect = sz.$1 / sz.$2;
  }

  void _reset() => setState(() {
        _zoomCtrl.value = Matrix4.identity();
        _ratio = 0.0;
        _turns = 0;
        _mirror = false;
        _light = 0;
        _maxSide = 0;
        _quality = 92;
        _stripMetadata = true;
      });

  Future<void> _chooseSaveMode() async {
    if (_saving) return;
    if (!MediaTools.supported) {
      notify(t.photoEditorAndroidOnly);
      return;
    }
    final mode = await showGlassSheet<String>(
      context,
      title: t.photoEditorSaveTitle,
      subtitle: widget.file.name,
      body: (sheet) => GlassList(children: [
        GlassRow(
          icon: 'copy',
          tint: Palette.accent,
          title: t.photoEditorSaveAsCopy,
          subtitle: t.photoEditorSaveAsCopySub,
          onTap: () => Navigator.of(sheet).pop('copy'),
        ),
        GlassRow(
          icon: 'edit',
          tint: Palette.sand,
          title: t.photoEditorReplaceOriginal,
          subtitle: t.photoEditorReplaceOriginalSub,
          onTap: () => Navigator.of(sheet).pop('replace'),
        ),
      ]),
    );
    if (mode == null || !mounted) return;
    if (mode == 'replace') {
      final confirmed = await showGlassSheet<bool>(
        context,
        title: t.photoEditorReplaceConfirmTitle,
        subtitle: widget.file.name,
        body: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.photoEditorReplaceConfirmBody(widget.file.name), style: ts(13, color: Palette.faint)),
            const SizedBox(height: 14),
            AccentButton(label: t.photoEditorReplaceOriginal, icon: 'check', onTap: () => Navigator.of(sheet).pop(true)),
            const SizedBox(height: 8),
            GhostButton(label: t.commonCancel, icon: 'x', onTap: () => Navigator.of(sheet).pop(false)),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      await _commitSave(replaceOriginal: true);
    } else {
      await _commitSave(replaceOriginal: false);
    }
  }

  Future<void> _commitSave({required bool replaceOriginal}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final savedName = await MediaTools.editPhoto(
        widget.file.services,
        widget.file.placeId,
        widget.file.path,
        aspectRatio: _ratio as double,
        quarterTurns: _turns % 4,
        mirror: _mirror,
        brightness: _light,
        maxSide: _maxSide as int,
        quality: _quality as int,
        stripMetadata: _stripMetadata as bool,
        replaceOriginal: replaceOriginal,
      );
      Haptics.success();
      LiveCore.active?.invalidateListings();
      unawaited(LiveCore.active?.refreshMedia());
      notify(replaceOriginal ? t.photoEditorReplacedDone(savedName) : t.photoEditorSavedCopy(savedName));
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      Haptics.error();
      notify(t.commonSaveCopyFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = _turns.isOdd ? 1 / _aspect : _aspect;
    final r = _ratio == 0.0 ? base : _ratio as double;
    final b = _light * 90;
    final bytes = _bytes;
    final maxSide = _maxSide as int;
    return ToolScaffold(
      title: t.commonEdit,
      subtitle: t.photoEditorSubtitle(widget.file.name),
      maxWidth: 760,
      bottom: ActionBar(items: [
        ('undo', t.commonReset, _reset),
        ('rotate', t.photoEditorRotate, () => setState(() => _turns++)),
        ('transfer', t.photoEditorFlip, () => setState(() => _mirror = !_mirror)),
        ('download', _saving ? t.commonSaving : t.photoEditorSaveAction, _chooseSaveMode),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: AspectRatio(
              aspectRatio: r.clamp(0.25, 4.0),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Ease.page,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 26)],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Stack(fit: StackFit.expand, children: [
                    if (bytes != null)
                      InteractiveViewer(
                        transformationController: _zoomCtrl,
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: ColorFiltered(
                          colorFilter: ColorFilter.matrix([1, 0, 0, 0, b, 0, 1, 0, 0, b, 0, 0, 1, 0, b, 0, 0, 0, 1, 0]),
                          child: RotatedBox(
                            quarterTurns: _turns % 4,
                            child: Transform.flip(
                              flipX: _mirror,
                              child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                            ),
                          ),
                        ),
                      )
                    else
                      const Center(child: CircularProgressIndicator()),
                    const IgnorePointer(child: CustomPaint(painter: _Thirds())),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: const Color(0x8A000000),
                          ),
                          child: Text(
                            maxSide > 0 ? '≤ $maxSide px · ${t.photoEditorZoomHint}' : t.photoEditorZoomHint,
                            style: ts(10.5, color: const Color(0xEEFFFFFF)),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Glass2(
          depth: 1,
          radius: 20,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.photoEditorCrop, style: ts(13, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            Segmented(
              options: [(0.0, t.photoEditorOriginal), (1.0, '1:1'), (4 / 3, '4:3'), (16 / 9, '16:9')],
              value: _ratio,
              onChanged: (v) => setState(() => _ratio = v),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text(t.photoEditorResizeTitle, style: ts(13, weight: FontWeight.w600))),
              Text(maxSide == 0 ? t.photoEditorOriginal : '≤ $maxSide px', style: ts(11.5, color: Palette.faint)),
            ]),
            const SizedBox(height: 8),
            Segmented(
              options: [(0, t.photoEditorOriginal), (2048, '2048'), (1280, '1280'), (800, '800')],
              value: _maxSide,
              onChanged: (v) => setState(() => _maxSide = v),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text(t.photoEditorQualityTitle, style: ts(13, weight: FontWeight.w600))),
              Text('${_quality as int}%', style: ts(11.5, color: Palette.faint)),
            ]),
            const SizedBox(height: 8),
            Segmented(
              options: [(92, t.photoEditorQualityHigh), (78, t.photoEditorQualityMedium), (62, t.photoEditorQualityLight)],
              value: _quality,
              onChanged: (v) => setState(() => _quality = v),
            ),
            const SizedBox(height: 12),
            Text(t.photoEditorMetadataTitle, style: ts(13, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            Segmented(
              options: [(true, t.photoEditorStripMeta), (false, t.photoEditorKeepMeta)],
              value: _stripMetadata,
              onChanged: (v) => setState(() => _stripMetadata = v),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text(t.photoEditorBrightness, style: ts(13, weight: FontWeight.w600))),
              Text(
                _light == 0 ? '0' : '${_light > 0 ? '+' : ''}${(_light * 100).round()}',
                style: ts(12, color: Palette.faint),
              ),
            ]),
            GlassSlider(value: _light, min: -.5, max: .5, divisions: 20, onChanged: (v) => setState(() => _light = v)),
            if (!_changed) ...[
              const SizedBox(height: 4),
              Text(t.photoEditorStripMeta, textAlign: TextAlign.center, style: ts(11, color: Palette.faint)),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _Thirds extends CustomPainter {
  const _Thirds();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x55FFFFFF)
      ..strokeWidth = 1;
    for (final f in const [1 / 3, 2 / 3]) {
      canvas.drawLine(Offset(size.width * f, 0), Offset(size.width * f, size.height), p);
      canvas.drawLine(Offset(0, size.height * f), Offset(size.width, size.height * f), p);
    }
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = const Color(0xCCFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _Thirds old) => false;
}

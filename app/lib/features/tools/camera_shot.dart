import 'dart:io' show File;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';

/// The camera, only while taking a picture: the shot is read into memory and the plugin's temporary file in the
/// app's private cache is deleted at once; nothing goes to the gallery.
///
/// Without [onShot] the first picture closes the screen and is its result. With it the camera stays open for more:
/// every picture goes to [onShot], which owns the bytes and returns what went wrong, or null.
class CameraShot extends StatefulWidget {
  const CameraShot({super.key, required this.hint, this.preset = ResolutionPreset.veryHigh, this.onShot});
  final String hint;
  final ResolutionPreset preset;
  final Future<String?> Function(Uint8List photo)? onShot;

  @override
  State<CameraShot> createState() => _CameraShotState();
}

class _CameraShotState extends State<CameraShot> {
  CameraController? controller;
  String? error;
  bool busy = false;
  int taken = 0;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final cameras = await availableCameras();
        final back = cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cameras.first);
        final c = CameraController(back, widget.preset, enableAudio: false);
        await c.initialize();
        if (!mounted) { await c.dispose(); return; }
        setState(() => controller = c);
      } catch (_) {
        if (mounted) setState(() => error = t.cameraUnavailableNote);
      }
    }();
  }

  @override
  void dispose() { controller?.dispose(); super.dispose(); }

  Future<Uint8List> _take(CameraController c) async {
    final shot = await c.takePicture();
    try {
      return await shot.readAsBytes();
    } finally {
      try { await File(shot.path).delete(); } catch (_) {}
    }
  }

  Future<void> _shoot() async {
    final c = controller;
    if (c == null || busy) return;
    setState(() { busy = true; error = null; });
    try {
      final photo = await _take(c);
      if (!mounted) { photo.fillRange(0, photo.length, 0); return; }
      final keep = widget.onShot;
      if (keep == null) { Navigator.of(context).pop(photo); return; }
      final failed = await keep(photo);
      if (mounted) setState(() { busy = false; error = failed; if (failed == null) taken++; });
    } catch (_) {
      if (mounted) setState(() { busy = false; error = t.scannerCaptureRetry; });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.black, body: Stack(children: [
        if (controller case final c? when c.value.isInitialized) Center(child: CameraPreview(c)),
        if (error case final e?) Center(child: Container(margin: const EdgeInsets.all(24), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
            child: Text(e, textAlign: TextAlign.center, style: ts(14, color: Colors.white)))),
        SafeArea(child: Padding(padding: const EdgeInsets.all(10), child: Row(children: [
          ToolButton(icon: 'back', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 10),
          Expanded(child: Text(taken == 0 ? widget.hint : t.vaultPhotosTaken(taken),
              maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(14, weight: FontWeight.w600, color: Colors.white))),
        ]))),
        Positioned(left: 0, right: 0, bottom: 40, child: SafeArea(child: Center(child: GestureDetector(onTap: _shoot, child: Container(
            width: 76, height: 76, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
            child: Padding(padding: const EdgeInsets.all(6), child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle,
                color: busy ? Colors.white54 : Colors.white)))))))),
      ]));
}

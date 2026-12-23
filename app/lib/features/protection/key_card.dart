import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:camera/camera.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/platform/secure_models.dart';
import 'package:paranoic/services/app_start.dart' show runWithoutHideLock, secretsLocked, withSensitiveScreen;
import 'package:paranoic/services/core_services.dart';

/// Renders a dark-on-white QR code matrix (`size` × `size`, row-major).
class QrMatrixView extends StatelessWidget {
  const QrMatrixView({super.key, required this.size, required this.modules, this.dimension = 216});
  final int size;
  final List<bool> modules;
  final double dimension;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: SizedBox.square(
          dimension: dimension,
          child: CustomPaint(painter: _QrMatrixPainter(size, modules)),
        ),
      );
}

class _QrMatrixPainter extends CustomPainter {
  const _QrMatrixPainter(this.size, this.modules);
  final int size;
  final List<bool> modules;

  @override
  void paint(Canvas canvas, Size box) {
    if (size <= 0 || modules.length < size * size) return;
    final cell = box.width / size;
    final paint = Paint()..color = Colors.black;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (modules[y * size + x]) {
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + .45, cell + .45), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrMatrixPainter old) => old.size != size || old.modules != modules;
}

/// Shows a newly generated 256-bit key card (QR + `PRNKEY1:...` text + `.key` file export).
/// Returns `true` only after the owner saved the `.key` file or explicitly confirmed keeping it.
Future<bool> showKeyCardSheet(
  BuildContext context,
  AndroidGeneratedKey generated, {
  String suggestedFileName = 'paranoic-key.key',
  ValueChanged<String>? onNotice,
}) =>
    withSensitiveScreen(() async {
      var saved = false;
      final lockEpoch = secretsLocked.value;
      BuildContext? sheetContext;
      void onLock() {
        if (secretsLocked.value != lockEpoch && sheetContext != null && sheetContext!.mounted) {
          Navigator.of(sheetContext!).pop(false);
        }
      }
      secretsLocked.addListener(onLock);
      try {
        final confirmed = await showGlassSheet<bool>(
          context,
          title: t.keyCardTitle,
          subtitle: t.keyCardSub,
          body: (sheet) {
            sheetContext = sheet;
            return StatefulBuilder(
              builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: QrMatrixView(size: generated.size, modules: generated.modules)),
                const SizedBox(height: 10),
                Glass2(
                  depth: 1,
                  radius: 14,
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    generated.text,
                    textAlign: TextAlign.center,
                    style: ts(12.5, weight: FontWeight.w600).copyWith(fontFamily: 'monospace', height: 1.5),
                  ),
                ),
                const SizedBox(height: 8),
                Text(t.encModeKeyAndPasswordWarn, style: ts(11.5, color: Palette.sand, height: 1.4)),
                const SizedBox(height: 12),
                GhostButton(
                  label: saved ? t.keyCardSavedNotice : t.keyCardSaveFile,
                  icon: saved ? 'check' : 'documentCat',
                  onTap: () async {
                    final core = LiveCore.active;
                    if (core != null) {
                      final picked = await pickFolder(
                        sheet,
                        core,
                        title: t.keyCardSaveFile,
                        action: t.commonSave,
                      );
                      if (picked == null || !sheet.mounted) return;
                      final (placeId, folderPath) = picked;
                      try {
                        await _saveKeyFileToCore(core, placeId, folderPath, suggestedFileName, '${generated.text}\n');
                        core.invalidateListings();
                        Haptics.success();
                        if (sheet.mounted) set(() => saved = true);
                        onNotice?.call(t.keyCardSavedNotice);
                      } catch (_) {
                        Haptics.error();
                        onNotice?.call(t.commonOperationFailed);
                      }
                      return;
                    }
                    if (Platform.isAndroid) {
                      Haptics.error();
                      onNotice?.call(t.commonOperationFailed);
                      return;
                    }
                    try {
                      final loc = await runWithoutHideLock(
                        () => getSaveLocation(suggestedName: suggestedFileName, confirmButtonText: t.keyCardSaveFile),
                      );
                      if (loc == null) return;
                      final bytes = utf8.encode('${generated.text}\n');
                      try {
                        await File(loc.path).writeAsBytes(bytes, flush: true);
                        Haptics.success();
                        if (sheet.mounted) set(() => saved = true);
                        onNotice?.call(t.keyCardSavedNotice);
                      } finally {
                        bytes.fillRange(0, bytes.length, 0);
                      }
                    } catch (_) {
                      Haptics.error();
                      onNotice?.call(t.commonOperationFailed);
                    }
                  },
                ),
                const SizedBox(height: 8),
                AccentButton(
                  label: t.keyCardConfirmSaved,
                  icon: 'check',
                  onTap: () => Navigator.of(sheet).pop(true),
                ),
              ]),
            );
          },
        );
        return confirmed == true;
      } finally {
        secretsLocked.removeListener(onLock);
      }
    });

Future<void> _saveKeyFileToCore(
  LiveCore core,
  String placeId,
  String folderPath,
  String suggestedFileName,
  String content,
) async {
  final dot = suggestedFileName.lastIndexOf('.');
  final stem = dot > 0 ? suggestedFileName.substring(0, dot) : suggestedFileName;
  final ext = dot > 0 ? suggestedFileName.substring(dot) : '.key';
  for (var i = 0; i < 100; i++) {
    final name = i == 0 ? '$stem$ext' : '$stem (${i + 1})$ext';
    try {
      await core.services.textSaveAs(placeId, folderPath, name, content);
      return;
    } on FileNameTaken {
      continue;
    }
  }
  throw const FileNameTaken();
}

/// Picks a `.key` file via the system picker and returns its trimmed UTF-8 text (or null if cancelled).
Future<String?> pickKeyFileText() async {
  final file = await runWithoutHideLock(() => openFile());
  if (file == null) return null;
  if (await file.length() > 4096) return '';
  final bytes = await file.readAsBytes();
  try {
    return utf8.decode(bytes, allowMalformed: false).trim();
  } catch (_) {
    return '';
  } finally {
    bytes.fillRange(0, bytes.length, 0);
  }
}

/// Scans a `PRNKEY1:` QR card using the device camera; luminance frames go straight to the Rust decoder.
Future<String?> scanKeyQr(BuildContext context, CoreServices services) => Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _KeyQrScanner(services: services)),
    );

class _KeyQrScanner extends StatefulWidget {
  const _KeyQrScanner({required this.services});
  final CoreServices services;

  @override
  State<_KeyQrScanner> createState() => _KeyQrScannerState();
}

class _KeyQrScannerState extends State<_KeyQrScanner> {
  CameraController? _controller;
  bool _busy = false;
  bool _done = false;
  String? _error;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      final back = cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cameras.first);
      final c = CameraController(back, ResolutionPreset.medium, enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _controller = c);
      await c.startImageStream(_frame);
    } catch (_) {
      if (mounted) setState(() => _error = t.cameraUnavailableNote);
    }
  }

  Future<void> _frame(CameraImage image) async {
    if (_busy || _done || DateTime.now().difference(_last) < const Duration(milliseconds: 300)) return;
    _busy = true;
    _last = DateTime.now();
    try {
      final plane = image.planes.first;
      final w = image.width, h = image.height, stride = plane.bytesPerRow;
      final gray = stride == w ? Uint8List.fromList(plane.bytes) : Uint8List(w * h);
      if (stride != w) {
        for (var y = 0; y < h; y++) {
          gray.setRange(y * w, y * w + w, plane.bytes, y * stride);
        }
      }
      final code = await widget.services.qrDecodeKey(gray, w, h);
      if (code != null && mounted && !_done) {
        _done = true;
        Haptics.success();
        await _controller?.stopImageStream();
        if (mounted) Navigator.of(context).pop(code);
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          if (_controller case final c? when c.value.isInitialized) Center(child: CameraPreview(c)),
          if (_error case final e?)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(e, textAlign: TextAlign.center, style: ts(14, color: Colors.white)),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                ToolButton(icon: 'back', onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 10),
                Expanded(child: Text(t.keyCardPointAtQr, style: ts(14, weight: FontWeight.w600, color: Colors.white))),
              ]),
            ),
          ),
        ]),
      );
}

/// Reusable key input row for unlocking or creating key+password vaults/files:
/// pick a `.key` file, scan a QR card, or paste `PRNKEY1:...`.
class KeySourcePicker extends StatefulWidget {
  const KeySourcePicker({
    super.key,
    required this.controller,
    required this.enabled,
    required this.hasValidKey,
    required this.onPickFile,
    this.onScanQr,
    this.onGenerateNew,
    this.onChanged,
  });

  final TextEditingController controller;
  final bool enabled;
  final bool hasValidKey;
  final VoidCallback onPickFile;
  final VoidCallback? onScanQr;
  final VoidCallback? onGenerateNew;
  final ValueChanged<String>? onChanged;

  @override
  State<KeySourcePicker> createState() => _KeySourcePickerState();
}

class _KeySourcePickerState extends State<KeySourcePicker> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.hasValidKey)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Glass2(
              depth: 1,
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                RefIcon('key', size: 16, color: Palette.green),
                const SizedBox(width: 8),
                Expanded(child: Text(t.keyCardLoaded, style: ts(13, weight: FontWeight.w600, color: Palette.green))),
              ]),
            ),
          ),
        Row(children: [
          if (widget.onGenerateNew != null) ...[
            Expanded(child: GhostButton(label: t.keyCardGenerateNew, icon: 'key', onTap: widget.enabled ? widget.onGenerateNew! : () {})),
            const SizedBox(width: 8),
          ],
          Expanded(child: GhostButton(label: t.keyCardPickFile, icon: 'documentCat', onTap: widget.enabled ? widget.onPickFile : () {})),
          if (widget.onScanQr != null) ...[
            const SizedBox(width: 8),
            ToolButton(icon: 'qr', size: 42, onTap: widget.enabled ? widget.onScanQr! : () {}),
          ],
        ]),
        const SizedBox(height: 8),
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.only(left: 14, right: 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: widget.controller,
                enabled: widget.enabled,
                obscureText: !_shown,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                onChanged: widget.onChanged,
                style: ts(13.5),
                cursorColor: Palette.accent,
                decoration: InputDecoration(border: InputBorder.none, hintText: t.keyCardPasteHint),
              ),
            ),
            Pressable(
              onTap: () => setState(() => _shown = !_shown),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: PeekEye(open: _shown, color: Palette.faint, size: 22),
              ),
            ),
          ]),
        ),
      ]);
}

import 'dart:async';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart' show notifyError;
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/share_sheet.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/tools/camera_shot.dart';
import 'package:paranoic/features/tools/live_transfer.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show ExternalOperation, runWithoutHideLock, secretsLocked, withSensitiveScreen;
import 'package:paranoic/design/l10n.dart';

/// Displays recognized OCR text with copy support and optional extra action (e.g. saving a searchable PDF copy).
/// When [protected] is true (vault PDF), enforces `FLAG_SECURE`, closes on Quick Lock, and uses sensitive clipboard.
Future<void> showOcrTextSheet(
  BuildContext context, {
  required String title,
  required String text,
  required ValueChanged<String> notice,
  bool protected = false,
  String? extraActionLabel,
  String extraActionIcon = 'documentCat',
  VoidCallback? onExtraAction,
}) {
  Future<void> show() async {
    final lockEpoch = secretsLocked.value;
    BuildContext? sheetContext;
    void onLock() {
      if (protected && secretsLocked.value != lockEpoch && sheetContext != null && sheetContext!.mounted) {
        Navigator.of(sheetContext!).pop();
      }
    }
    if (protected) secretsLocked.addListener(onLock);
    try {
      await showGlassSheet<void>(
        context,
        title: title,
        subtitle: t.viewerOcrTitle,
        body: (sheet) {
          sheetContext = sheet;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (text.trim().isEmpty)
                Text(t.viewerOcrEmpty, style: ts(13.5, color: Palette.faint))
              else
                Glass2(
                  depth: 1,
                  radius: 14,
                  padding: const EdgeInsets.all(14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: SingleChildScrollView(
                      child: SelectableText(text, style: ts(13.5, height: 1.45)),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (text.trim().isNotEmpty) ...[
                AccentButton(
                  label: t.commonCopyAction,
                  icon: 'copy',
                  onTap: () {
                    if (protected) {
                      unawaited(Device.current.copySensitive(text));
                    } else {
                      unawaited(Clipboard.setData(ClipboardData(text: text)));
                    }
                    Haptics.success();
                    notice(t.commonCopied);
                  },
                ),
                const SizedBox(height: 8),
              ],
              if (extraActionLabel != null && onExtraAction != null) ...[
                GhostButton(
                  label: extraActionLabel,
                  icon: extraActionIcon,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    onExtraAction();
                  },
                ),
                const SizedBox(height: 8),
              ],
              GhostButton(label: t.commonClose, icon: 'x', onTap: () => Navigator.of(sheet).pop()),
            ],
          );
        },
      );
    } finally {
      if (protected) secretsLocked.removeListener(onLock);
    }
  }

  return protected ? withSensitiveScreen(show) : show();
}

/// One page: the photo stays in memory only; the corners come from the core; the preview is the straightened page.
class _Page {
  _Page(this.photo);
  final Uint8List photo;
  List<(double, double)>? corners;
  int rotation = 0;
  Uint8List? preview;
  String ocrText = '';
  bool failed = false;
}

/// The document scanner on the real core: photos (camera on a phone, files anywhere) → edges found in the worker →
/// straightened pages → optional offline OCR text layer → one searchable PDF in internal memory («Сканы») by default.
class LiveScanner extends StatefulWidget {
  const LiveScanner({super.key, required this.core, required this.notice});
  final LiveCore core;
  final void Function(String) notice;

  @override
  State<LiveScanner> createState() => _LiveScannerState();
}

class _LiveScannerState extends State<LiveScanner> {
  final pages = <_Page>[];
  int filter = 1;
  bool saving = false;
  late bool _saveInternal = widget.core.appPlaceId != null;
  late bool _ocrEnabled = Device.current.ocr != null;
  String _ocrLang = 'rus+eng';
  String? _statusNote;

  /// A camera on this device; without one, pages come from files or from a phone over QR.
  final camera = Device.current.hasCamera;

  bool get _hasOtherOpenFolder {
    final appId = widget.core.appPlaceId;
    if (appId == null) return false;
    final (openPlace, openParent) = widget.core.here;
    return openPlace != appId || (openParent.isNotEmpty && openParent != LiveCore.scansFolder);
  }

  String get _destinationLabel => _saveInternal && widget.core.appPlaceId != null
      ? t.scannerSaveInternal
      : widget.core.openTitle;

  Future<void> _add(Uint8List photo) async {
    final page = _Page(photo);
    setState(() => pages.add(page));
    try {
      page.corners = await widget.core.services.scanDetect(photo);
      await _render(page);
    } catch (e, st) {
      notifyError(layer: 'scanner', code: 'SCAN_DETECT_FAIL', summary: t.scannerProcessPhotoFailed, error: e, stack: st);
      if (mounted) setState(() => page.failed = true);
    }
  }

  Future<void> _render(_Page page) async {
    final corners = page.corners;
    if (corners == null) return;
    try {
      final png = await widget.core.services.scanPreview(page.photo, corners, page.rotation, filter);
      if (mounted) setState(() => page.preview = png);
    } catch (e, st) {
      notifyError(layer: 'scanner', code: 'SCAN_PREVIEW_FAIL', summary: t.scannerPreviewFailed, error: e, stack: st);
      if (mounted) setState(() => page.failed = true);
    }
  }

  Future<void> _fromFiles() async {
    final files = await runWithoutHideLock(
      () => openFiles(acceptedTypeGroups: [XTypeGroup(label: t.categoryPhoto, extensions: ['jpg', 'jpeg', 'png', 'webp'])]),
      operation: ExternalOperation.filePicker,
    );
    for (final f in files) {
      if (!mounted) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      await _add(bytes);
    }
  }

  Future<void> _fromCamera() async {
    final photo = await Navigator.of(context).push<Uint8List>(MaterialPageRoute(builder: (_) => CameraShot(hint: t.scannerPointAtDoc)));
    if (photo != null && mounted) await _add(photo);
  }

  void _addMenu() => showGlassSheet<void>(context, title: t.scannerAddPageTitle, body: (sheet) => GlassList(children: [
        if (camera)
          GlassRow(icon: 'scan', title: t.viewerMetaCamera, subtitle: t.scannerTakePhotoSub, onTap: () { Navigator.of(sheet).pop(); _fromCamera(); }),
        GlassRow(icon: 'images', title: t.scannerFromFilesTitle, subtitle: t.scannerFromFilesSub, onTap: () { Navigator.of(sheet).pop(); _fromFiles(); }),
        if (!camera)
          GlassRow(icon: 'transfer', title: t.scannerFromPhoneTitle, subtitle: t.scannerFromPhoneSub, onTap: () {
            Navigator.of(sheet).pop();
            pushTool(context, LiveTransfer(core: widget.core, notice: widget.notice));
          }),
      ]));

  void _pickDestination() {
    if (!_hasOtherOpenFolder) return;
    showGlassSheet<void>(
      context,
      title: t.scannerSaveWhere,
      body: (sheet) => GlassList(children: [
        GlassRow(
          icon: 'lock',
          title: t.scannerSaveInternal,
          tint: Palette.green,
          trailing: _saveInternal ? RefIcon('check', size: 18, color: Palette.green) : const SizedBox(),
          onTap: () {
            Navigator.of(sheet).pop();
            setState(() => _saveInternal = true);
          },
        ),
        GlassRow(
          icon: 'folder',
          title: t.scannerSaveOpenFolder(widget.core.openTitle),
          trailing: !_saveInternal ? RefIcon('check', size: 18, color: Palette.accent) : const SizedBox(),
          onTap: () {
            Navigator.of(sheet).pop();
            setState(() => _saveInternal = false);
          },
        ),
      ]),
    );
  }

  Future<void> _save() async {
    if (saving) return;
    if (pages.isEmpty) {
      widget.notice(t.scannerNeedPage);
      return;
    }
    if (pages.any((p) => p.failed)) {
      widget.notice(t.scannerRemoveFailedPages);
      return;
    }
    if (pages.any((p) => p.corners == null)) {
      widget.notice(t.scannerWaitProcessing);
      return;
    }
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final name = t.scannerFilenameTemplate(now.year, two(now.month), two(now.day), two(now.hour), two(now.minute), two(now.second));
    setState(() {
      saving = true;
      _statusNote = null;
    });
    try {
      // Scans default to internal memory («В приложении · Сканы»).
      final dest = _saveInternal ? (await widget.core.scansHome() ?? widget.core.here) : widget.core.here;
      final (place, parent) = dest;
      final destTitle = _saveInternal && place == widget.core.appPlaceId ? t.scannerSaveInternal : widget.core.openTitle;

      var recognizedPages = 0;
      var ocrEngineReturnedAny = false;
      final ocr = _ocrEnabled ? Device.current.ocr : null;
      final allTexts = <String>[];
      if (ocr != null) {
        for (var i = 0; i < pages.length; i++) {
          if (mounted) setState(() => _statusNote = t.scannerOcrRunning(i + 1, pages.length));
          final input = pages[i].preview ?? pages[i].photo;
          final recognized = await ocr.recognizeImage(input, languages: _ocrLang);
          if (recognized != null) {
            ocrEngineReturnedAny = true;
            pages[i].ocrText = recognized.trim();
            if (pages[i].ocrText.isNotEmpty) {
              recognizedPages++;
              allTexts.add(pages[i].ocrText);
            }
          } else {
            pages[i].ocrText = '';
          }
        }
      } else {
        for (final p in pages) {
          p.ocrText = '';
        }
      }

      if (mounted) setState(() => _statusNote = t.commonSaving);
      await widget.core.services.scanSave(
        place,
        parent,
        name,
        [for (final p in pages) (p.photo, p.corners!, p.rotation, filter, p.ocrText)],
      );
      widget.core.afterTransfer();
      if (!mounted) return;
      final entry = FileEntry(parent.isEmpty ? name : '$parent/$name', name, 'PDF');
      final combinedText = allTexts.join('\n\n---\n\n');
      final ocrRemark = !_ocrEnabled
          ? null
          : recognizedPages > 0
              ? t.scannerOcrSummary(recognizedPages)
              : (ocrEngineReturnedAny ? t.scannerOcrEmpty : t.scannerOcrUnavailable);
      setState(() => pages.clear());
      showGlassSheet<void>(
        context,
        title: t.commonSaved,
        subtitle: '$name · $destTitle',
        body: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ocrRemark != null) ...[
              Text(ocrRemark, style: ts(13, color: recognizedPages > 0 ? Palette.green : Palette.faint)),
              const SizedBox(height: 10),
            ],
            if (combinedText.isNotEmpty) ...[
              GhostButton(
                label: t.scannerViewText,
                icon: 'documentCat',
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(showOcrTextSheet(context, title: name, text: combinedText, notice: widget.notice));
                },
              ),
              const SizedBox(height: 8),
            ],
            AccentButton(
              label: t.fileShare,
              icon: 'share',
              onTap: () {
                Navigator.of(sheet).pop();
                showShareSheet(context, widget.core, widget.notice, [(place, entry.id)]);
              },
            ),
            const SizedBox(height: 8),
            GhostButton(
              label: t.toEncryptedFolder,
              icon: 'vaultfolder',
              onTap: () {
                Navigator.of(sheet).pop();
                unawaited(addToEncryptedFolder(context, widget.core, widget.notice, [(place, entry.id)]));
              },
            ),
            const SizedBox(height: 8),
            GhostButton(label: t.commonDone, icon: 'check', onTap: () => Navigator.of(sheet).pop()),
          ],
        ),
      );
    } catch (e, st) {
      notifyError(
        layer: 'scanner',
        code: 'SCAN_SAVE_FAIL',
        summary: t.scannerSavePdfFailed,
        error: e,
        stack: st,
        hint: t.scannerNeedDeviceFolder,
      );
    } finally {
      if (mounted) {
        setState(() {
          saving = false;
          _statusNote = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ToolScaffold(
        title: t.toolScannerTitle,
        subtitle: _statusNote ?? t.scannerSubtitle(pages.length, _destinationLabel),
        bottom: ActionBar(items: [
          ('plus', camera ? t.scannerShotAction : t.commonAdd, _addMenu),
          ('rotate', t.photoEditorRotate, () {
            if (pages.isEmpty) return;
            final last = pages.last;
            setState(() {
              last.rotation = (last.rotation + 1) % 4;
              last.preview = null;
            });
            _render(last);
          }),
          ('download', saving ? t.commonSaving : t.commonSave, _save),
        ]),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Segmented(options: [(0, t.scannerFilterColor), (1, t.scannerFilterGray), (2, t.scannerFilterBw)], value: filter, onChanged: (v) {
            setState(() {
              filter = v as int;
              for (final p in pages) {
                p.preview = null;
              }
            });
            for (final p in pages) {
              _render(p);
            }
          }),
          const SizedBox(height: 10),
          GlassList(children: [
            GlassRow(
              icon: _saveInternal ? 'lock' : 'folder',
              title: t.scannerSaveWhere,
              subtitle: _destinationLabel,
              tint: _saveInternal ? Palette.green : Palette.accent,
              trailing: _hasOtherOpenFolder ? null : const SizedBox(),
              onTap: _hasOtherOpenFolder ? _pickDestination : null,
            ),
            if (Device.current.ocr != null)
              GlassRow(
                icon: 'documentCat',
                title: t.scannerOcrToggle,
                subtitle: t.scannerOcrSub,
                trailing: GlassSwitch(value: _ocrEnabled, onChanged: (v) => setState(() => _ocrEnabled = v)),
                onTap: () => setState(() => _ocrEnabled = !_ocrEnabled),
              ),
          ]),
          if (_ocrEnabled && Device.current.ocr != null) ...[
            const SizedBox(height: 8),
            Segmented(
              options: [
                ('rus+eng', t.scannerOcrLangAuto),
                ('rus', t.scannerOcrLangRu),
                ('eng', t.scannerOcrLangEn),
              ],
              value: _ocrLang,
              onChanged: (v) => setState(() => _ocrLang = v as String),
            ),
          ],
          const SizedBox(height: 12),
          if (pages.isEmpty)
            EmptyState(
              icon: 'scan',
              title: t.scannerEmptyTitle,
              remark: camera ? t.scannerEmptyCameraSub : t.scannerEmptyNoCameraSub,
            )
          else
            LayoutBuilder(builder: (context, box) => GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: box.maxWidth >= 600 ? 4 : 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: .72,
              padding: EdgeInsets.zero,
              children: [
                for (var i = 0; i < pages.length; i++)
                  Stack(children: [
                    Positioned.fill(child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F3EE),
                        borderRadius: BorderRadius.circular(8),
                        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 16, offset: Offset(0, 6))],
                      ),
                      child: pages[i].failed
                          ? Center(child: Text(t.scannerPageFailed, textAlign: TextAlign.center, style: ts(12, color: const Color(0xFF555555))))
                          : pages[i].preview == null
                              ? const Center(child: CircularProgressIndicator())
                              : ClipRRect(borderRadius: BorderRadius.circular(4), child: Image.memory(pages[i].preview!, fit: BoxFit.contain)),
                    )),
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: Glass2(
                        radius: 10,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text('${i + 1}', style: ts(11, weight: FontWeight.w600)),
                      ),
                    ),
                    Positioned(right: 4, top: 4, child: ToolButton(icon: 'x', size: 32, onTap: () => setState(() => pages.removeAt(i)))),
                  ]),
              ],
            )),
          const SizedBox(height: 10),
          Text(t.scannerPrivacyNote, textAlign: TextAlign.center, style: ts(11.5, color: Palette.faint)),
        ]),
      );
}

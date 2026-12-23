import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/features/tasks/tasks_sheet.dart' show LongWork;
import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

/// Transfer between the owner's devices over the local network by QR code: one device shows a code, the other
/// scans it (camera on a phone, pasted text on a computer). Files go straight between them, encrypted; received
/// files are screened by the unified incoming security filter and saved into the chosen destination folder
/// (default: internal memory).
class LiveTransfer extends StatefulWidget {
  const LiveTransfer({
    super.key,
    required this.core,
    required this.notice,
    this.files = const [],
    this.placeId,
    this.pickDestination,
  });
  final LiveCore core;
  final void Function(String) notice;
  /// Files chosen to send; empty to receive.
  final List<FileEntry> files;
  /// Source place ID for [files] (defaults to `core.here.$1`).
  final String? placeId;
  /// Optional destination picker override for widget tests.
  final Future<(String, String)?> Function(BuildContext context, LiveCore core, String? placeId, String path)? pickDestination;

  @override
  State<LiveTransfer> createState() => _LiveTransferState();
}

class _LiveTransferState extends State<LiveTransfer> {
  CoreServices get services => widget.core.services;
  (String, String, int, List<bool>)? offer;
  String? session;
  TransferInfo? status;
  List<TransferManifestItem> _manifestPreview = const [];
  String _loadedManifestDigest = '';
  bool _decidingWarning = false;
  Timer? _poll;
  Timer? _copiedReset;
  bool _copied = false;
  String? error;
  late String _targetPlaceId = widget.core.appPlaceId ?? widget.core.here.$1;
  late String _targetPath = widget.core.appPlaceId != null ? '' : widget.core.here.$2;

  List<(String, String)> get _files {
    final sourcePlace = widget.placeId ?? widget.core.here.$1;
    return [for (final f in widget.files) (sourcePlace, f.id)];
  }
  (String, String) get _receiveTarget => (_targetPlaceId, _targetPath);

  String get _receiveTargetLabel {
    final placeTitle = widget.core.placeTitleById(_targetPlaceId) ?? widget.core.openTitle;
    return _targetPath.isEmpty ? placeTitle : '$placeTitle / $_targetPath';
  }

  Future<void> _chooseDestination() async {
    final picked = widget.pickDestination != null
        ? await widget.pickDestination!(context, widget.core, _targetPlaceId, _targetPath)
        : await pickFolder(
            context,
            widget.core,
            title: t.transferPickFolderTitle,
            placeId: _targetPlaceId,
            path: _targetPath,
          );
    if (picked == null || !mounted) return;
    setState(() {
      _targetPlaceId = picked.$1;
      _targetPath = picked.$2;
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _work?.end();
    _copiedReset?.cancel();
    final id = session;
    final phase = status?.phase ?? 1;
    if (id != null && (phase < 3 || phase == 6 || phase == 7)) unawaited(services.transferCancel(id));
    super.dispose();
  }

  Future<void> _copyPayload(String payload) async {
    await Device.current.copySensitive(payload);
    Haptics.tap();
    widget.notice(t.transferKeyCopiedSensitive);
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedReset?.cancel();
    _copiedReset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  Future<void> _loadManifestPreview(String id, String digest) async {
    if (digest.isNotEmpty && digest == _loadedManifestDigest && _manifestPreview.isNotEmpty) return;
    try {
      final page = await services.transferManifestPage(id, offset: 0, limit: 12);
      if (!mounted || session != id) return;
      setState(() {
        _manifestPreview = page.items;
        _loadedManifestDigest = page.digest;
      });
    } catch (_) {}
  }

  /// Files are moving: kept going while the app is hidden, with a stop in the shade.
  LongWork? _work;

  void _showWork(String id, TransferInfo s) {
    if (s.phase == 2) {
      (_work ??= LongWork.begin('upload', t.workTransfer, () => services.transferCancel(id)))
          .advance(s.bytesTotal == 0 ? null : s.bytesDone / s.bytesTotal);
    } else if (s.phase >= 3 && s.phase <= 5) {
      _work?.end();
      _work = null;
    }
  }

  void _follow(String id) {
    session = id;
    _manifestPreview = const [];
    _loadedManifestDigest = '';
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      try {
        final s = await services.transferStatus(id);
        if (!mounted) return;
        _showWork(id, s);
        final wasWarning = status?.phase == 7;
        setState(() {
          status = s;
          if (wasWarning && s.phase != 7) _decidingWarning = false;
        });
        if (s.phase == 6) {
          unawaited(_loadManifestPreview(id, s.manifestDigest));
        }
        if (s.phase >= 3 && s.phase <= 5) {
          _poll?.cancel();
          if (s.stored.isNotEmpty) widget.core.afterTransfer();
        }
      } catch (_) {}
    });
  }

  static String _fmtBytes(int bytes) => bytes < 1024
      ? t.sizeBytes(bytes)
      : bytes < 1 << 20
          ? t.sizeKb((bytes / 1024).toStringAsFixed(0))
          : bytes < 1 << 30
              ? t.sizeMb((bytes / (1 << 20)).toStringAsFixed(1).replaceAll('.', ','))
              : t.sizeGb((bytes / (1 << 30)).toStringAsFixed(2).replaceAll('.', ','));

  bool _isLimitError(Object e) {
    final text = e.toString().toLowerCase();
    return text.contains('limit');
  }

  Future<void> _show() async {
    try {
      final o = await services.transferOffer(
        send: widget.files.isNotEmpty,
        files: _files,
        target: widget.files.isEmpty ? _receiveTarget : null,
      );
      if (!mounted) return;
      setState(() { offer = o; error = null; _copied = false; });
      _follow(o.$1);
    } catch (e) {
      if (!mounted) return;
      setState(() => error = _isLimitError(e) ? t.transferManifestTooLarge : t.transferNoLan);
    }
  }

  Future<void> _join(String payload) async {
    try {
      final weReceive = await services.transferCode(payload);
      if (!weReceive && widget.files.isEmpty) {
        setState(() => error = t.transferCodeExpectsFiles);
        return;
      }
      if (weReceive && widget.files.isNotEmpty) {
        setState(() => error = t.transferBothSending);
        return;
      }
      final id = await services.transferJoin(
        payload,
        files: weReceive ? const [] : _files,
        target: weReceive ? _receiveTarget : null,
      );
      if (mounted) setState(() => error = null);
      _follow(id);
    } catch (e) {
      if (!mounted) return;
      setState(() => error = _isLimitError(e) ? t.transferManifestTooLarge : t.transferBadCode);
    }
  }

  Future<void> _scan() async {
    final payload = Device.current.hasCamera
        ? await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => _Scanner(services: services)))
        : await _paste();
    if (payload != null && payload.isNotEmpty) await _join(payload.trim());
  }

  Future<String?> _paste() async {
    final c = TextEditingController();
    try {
      return await showGlassSheet<String>(context, title: t.transferOtherCodeTitle, subtitle: t.transferPasteCodeSub, avoidKeyboard: true,
          body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(controller: c, autofocus: true,
                    autocorrect: false, enableSuggestions: false, enableIMEPersonalizedLearning: false,
                    style: ts(13), cursorColor: Palette.accent, decoration: const InputDecoration(border: InputBorder.none, hintText: 'paranoic:…'))),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: GhostButton(label: t.commonFromClipboard, icon: 'copy', onTap: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = clip?.text?.trim() ?? '';
                    if (text.isNotEmpty) {
                      c.text = text;
                      Haptics.tap();
                    }
                  })),
                  const SizedBox(width: 8),
                  Expanded(child: AccentButton(label: t.transferConnectAction, icon: 'check', onTap: () => Navigator.of(sheet).pop(c.text))),
                ]),
              ]));
    } finally {
      c.clear();
      c.dispose();
    }
  }

  Future<void> _showAllManifestFiles(String id, int total) => showGlassSheet<void>(
        context,
        title: t.transferAllFilesTitle,
        subtitle: '$total',
        body: (_) => _ManifestPager(services: services, id: id, total: total, fmtBytes: _fmtBytes),
      );

  Future<void> _showSavedFiles(List<String> saved) => showGlassSheet<void>(
        context,
        title: t.transferSavedFilesTitle,
        subtitle: '${saved.length}',
        body: (_) => ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: saved.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, i) => Text(t.commonSavedItem(saved[i]), style: ts(12.5, color: Palette.faint)),
          ),
        ),
      );

  Future<void> _decideWarning(bool allow) async {
    final id = session;
    if (id == null || _decidingWarning) return;
    setState(() => _decidingWarning = true);
    try {
      await services.transferDecideWarning(id, allow: allow);
    } catch (_) {
      if (mounted) setState(() => _decidingWarning = false);
    }
  }

  String _issueText(String code) => switch (code) {
        'bidi_spoof' => t.shareIssueBidiSpoof,
        'path_traversal_name' => t.shareIssuePathName,
        'extension_mismatch' => t.shareIssueExtMismatch,
        'executable_payload' => t.shareIssueExecutable,
        'zip_bomb' => t.shareIssueZipBomb,
        'archive_path_traversal' => t.shareIssueArchiveTraversal,
        'archive_corrupt' => t.shareIssueArchiveCorrupt,
        'encrypted_archive' => t.shareIssueEncryptedArchive,
        'size_limit' => t.shareIssueSizeLimit,
        'empty_file' => t.shareIssueEmpty,
        _ => code,
      };

  bool _isPartial(TransferInfo s) =>
      s.outcome == TransferOutcome.partial || ((s.phase == 4 || s.phase == 5) && s.stored.isNotEmpty);

  String _phase(TransferInfo s) {
    if (_isPartial(s)) return t.transferPartialTitle;
    return switch (s.phase) {
      1 => t.transferWaitingPeer,
      2 => s.current.isEmpty ? t.transferSending : t.transferSendingFile(s.current),
      3 => s.stored.isEmpty ? t.commonDone : t.transferDoneCount(s.stored.length),
      5 => t.jobCancelled,
      6 => t.transferAcceptPrompt(s.filesTotal, _fmtBytes(s.bytesTotal)),
      7 => t.transferWarningTitle,
      _ => switch (s.error) {
          1 => t.transferAuthFailed,
          2 => t.transferTimeout,
          3 => t.transferPeerDeclined,
          4 => t.transferFileCorrupt,
          5 => t.transferNoNetwork,
          6 => t.transferStorageError,
          7 => t.transferTooLarge,
          8 => t.transferInvalidCode,
          _ => t.commonFailedShort,
        },
    };
  }

  @override
  Widget build(BuildContext context) {
    final sending = widget.files.isNotEmpty;
    final s = status;
    final partial = s != null && _isPartial(s);
    final warn = s?.pendingWarning;
    return ToolScaffold(title: t.fileTransfer, subtitle: sending ? t.transferSendCount(widget.files.length) : t.transferReceiveInto(_receiveTargetLabel),
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!sending && session == null) ...[
            GlassList(children: [
              GlassRow(
                icon: 'folder',
                tint: Palette.accent,
                title: t.transferTargetLabel,
                subtitle: _receiveTargetLabel,
                trailing: Text(t.transferTargetChange, style: ts(12, weight: FontWeight.w600, color: Palette.accent)),
                onTap: _chooseDestination,
              ),
            ]),
            const SizedBox(height: 12),
          ],
          if (offer case (_, final payload, final size, final modules)) ...[
            Center(child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: SizedBox.square(dimension: 240, child: CustomPaint(painter: _Qr(size, modules))))),
            const SizedBox(height: 10),
            Text(sending ? t.transferScanOnReceiver : t.transferScanOnSender,
                textAlign: TextAlign.center, style: ts(13, color: Palette.faint)),
            const SizedBox(height: 10),
            Glass2(
              depth: 1,
              radius: 16,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(payload, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(11, color: Palette.faint)),
                const SizedBox(height: 8),
                GhostButton(
                  label: _copied ? t.transferKeyCopied : t.transferCopyKey,
                  icon: _copied ? 'check' : 'copy',
                  onTap: () => _copyPayload(payload),
                ),
              ]),
            ),
          ] else if (session == null) ...[
            Text(sending ? t.transferHintSender : t.transferHintReceiver,
                style: ts(13.5, color: Palette.faint, height: 20)),
            const SizedBox(height: 12),
            AccentButton(label: t.transferShowCode, icon: 'qr', onTap: _show),
            const SizedBox(height: 8),
            GhostButton(label: Device.current.hasCamera ? t.transferScanCode : t.transferPasteCode, icon: 'scan', onTap: _scan),
            if (Device.current.hasCamera) ...[
              const SizedBox(height: 8),
              GhostButton(label: t.transferPasteKeyText, icon: 'copy', onTap: () async {
                final payload = await _paste();
                if (payload != null && payload.trim().isNotEmpty) await _join(payload.trim());
              }),
            ],
          ],
          if (s != null) ...[
            const SizedBox(height: 14),
            Glass2(depth: 1, radius: 18, padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_phase(s), style: ts(14, weight: FontWeight.w600, color: (s.phase == 4 || s.phase == 7 || partial) ? Palette.sand : null)),
              if (s.phase == 6 && session != null) ...[
                const SizedBox(height: 8),
                for (final item in _manifestPreview)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text('${item.name} · ${_fmtBytes(item.size)}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, color: Palette.faint)),
                  ),
                if (s.filesTotal > _manifestPreview.length) ...[
                  const SizedBox(height: 6),
                  GhostButton(
                    label: t.transferShowAllFiles(s.filesTotal),
                    icon: 'list',
                    onTap: () => unawaited(_showAllManifestFiles(session!, s.filesTotal)),
                  ),
                ],
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: AccentButton(
                      label: t.commonAccept,
                      icon: 'check',
                      onTap: () => unawaited(services.transferAccept(session!, manifestDigest: s.manifestDigest)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: GhostButton(label: t.commonDecline, icon: 'x', onTap: () => unawaited(services.transferCancel(session!)))),
                ]),
              ],
              if (s.phase == 7 && warn != null && session != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  RefIcon('alert', size: 17, color: Palette.sand),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      warn.isUninspectable ? t.shareVerdictUninspectable : t.shareVerdictWarning,
                      style: ts(12, weight: FontWeight.w600, color: Palette.sand),
                    ),
                  ),
                ]),
                const SizedBox(height: 6),
                Text(t.transferWarningPrompt(warn.fileName), style: ts(12.5, height: 1.4)),
                for (final code in warn.issues)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text('• ${_issueText(code)}', style: ts(11.5, color: Palette.faint)),
                  ),
                const SizedBox(height: 10),
                Opacity(
                  opacity: _decidingWarning ? .5 : 1,
                  child: Row(children: [
                    Expanded(child: AccentButton(label: t.transferAllowFile, icon: 'check', onTap: () => unawaited(_decideWarning(true)))),
                    const SizedBox(width: 8),
                    Expanded(child: GhostButton(label: t.transferSkipFile, icon: 'x', onTap: () => unawaited(_decideWarning(false)))),
                  ]),
                ),
              ],
              if (s.phase == 2 && s.bytesTotal > 0) ...[
                const SizedBox(height: 8),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: s.bytesDone / s.bytesTotal, minHeight: 4,
                    backgroundColor: Palette.text.withValues(alpha: .12), color: Palette.accent)),
                const SizedBox(height: 4),
                Text(t.transferFilesProgress(s.filesDone, s.filesTotal), style: ts(11.5, color: Palette.faint)),
              ],
              if (partial) ...[
                const SizedBox(height: 6),
                Text(
                  t.transferPartialSummary(
                    s.stored.length,
                    s.filesTotal > 0 ? s.filesTotal : s.stored.length,
                    (s.filesTotal - s.stored.length).clamp(0, s.filesTotal),
                  ),
                  style: ts(12.5, color: Palette.faint, height: 1.4),
                ),
                const SizedBox(height: 8),
                GhostButton(
                  label: t.transferShowSaved(s.stored.length),
                  icon: 'list',
                  onTap: () => unawaited(_showSavedFiles(s.stored)),
                ),
              ] else if (s.phase != 6 && s.stored.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final name in s.stored.take(12)) Text(t.commonSavedItem(name), style: ts(12, color: Palette.faint)),
                if (s.stored.length > 12) ...[
                  const SizedBox(height: 6),
                  GhostButton(
                    label: t.transferShowSaved(s.stored.length),
                    icon: 'list',
                    onTap: () => unawaited(_showSavedFiles(s.stored)),
                  ),
                ],
              ],
            ])),
          ],
          if (error case final e?) Padding(padding: const EdgeInsets.only(top: 10), child: Text(e, style: ts(12.5, color: Palette.sand))),
          const SizedBox(height: 12),
          Text(t.transferFilterNote,
              textAlign: TextAlign.center, style: ts(11.5, color: Palette.faint)),
        ]));
  }
}

/// Paginated full manifest viewer reading normalized entries from Rust (up to 1,000 files).
class _ManifestPager extends StatefulWidget {
  const _ManifestPager({required this.services, required this.id, required this.total, required this.fmtBytes});
  final CoreServices services;
  final String id;
  final int total;
  final String Function(int) fmtBytes;

  @override
  State<_ManifestPager> createState() => _ManifestPagerState();
}

class _ManifestPagerState extends State<_ManifestPager> {
  static const _pageSize = 50;
  final _items = <TransferManifestItem>[];
  var _loading = false;
  var _total = 0;

  @override
  void initState() {
    super.initState();
    _total = widget.total;
    unawaited(_loadMore());
  }

  Future<void> _loadMore() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final page = await widget.services.transferManifestPage(widget.id, offset: _items.length, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items.addAll(page.items);
        _total = page.total;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final remaining = (_total - _items.length).clamp(0, _total);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: _items.isEmpty && _loading
            ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
            : ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, i) {
                  final item = _items[i];
                  return Text(
                    '${i + 1}. ${item.name} · ${widget.fmtBytes(item.size)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(12.5, color: Palette.faint),
                  );
                },
              ),
      ),
      if (remaining > 0) ...[
        const SizedBox(height: 10),
        GhostButton(
          label: t.trashLoadMore(remaining),
          icon: 'list',
          onTap: () => unawaited(_loadMore()),
        ),
      ],
    ]);
  }
}

class _Qr extends CustomPainter {
  _Qr(this.size, this.modules);
  final int size;
  final List<bool> modules;

  @override
  void paint(Canvas canvas, Size box) {
    final cell = box.width / size;
    final paint = Paint()..color = Colors.black;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (modules[y * size + x]) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + .5, cell + .5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Qr old) => old.modules != modules;
}

/// The camera, only while scanning: luminance frames go to the core's decoder a few times a second; none is kept.
class _Scanner extends StatefulWidget {
  const _Scanner({required this.services});
  final CoreServices services;

  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  CameraController? controller;
  bool busy = false, done = false;
  String? error;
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
      CameraController? c;
      for (final preset in const [ResolutionPreset.high, ResolutionPreset.medium]) {
        final candidate = CameraController(back, preset, enableAudio: false, imageFormatGroup: ImageFormatGroup.yuv420);
        try {
          await candidate.initialize();
          c = candidate;
          break;
        } catch (_) {
          await candidate.dispose();
        }
      }
      if (c == null) {
        if (mounted) setState(() => error = t.cameraUnavailableNote);
        return;
      }
      if (!mounted) { await c.dispose(); return; }
      try { await c.setFocusMode(FocusMode.auto); } catch (_) {}
      setState(() => controller = c);
      await c.startImageStream(_frame);
    } catch (_) {
      if (mounted) setState(() => error = t.cameraUnavailableNote);
    }
  }

  Future<void> _frame(CameraImage image) async {
    if (busy || done || DateTime.now().difference(_last) < const Duration(milliseconds: 250)) return;
    busy = true;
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
      final code = await widget.services.qrDecode(gray, w, h);
      if (code != null && mounted && !done) {
        done = true;
        await controller?.stopImageStream();
        if (mounted) Navigator.of(context).pop(code);
      }
    } catch (_) {
    } finally {
      busy = false;
    }
  }

  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.black, body: Stack(children: [
        if (controller case final c? when c.value.isInitialized) Center(child: CameraPreview(c)),
        if (controller != null && error == null) const IgnorePointer(child: Center(child: _QrViewfinder())),
        if (error case final e?) Center(child: Padding(padding: const EdgeInsets.all(24),
            child: Text(e, textAlign: TextAlign.center, style: ts(14, color: Colors.white)))),
        SafeArea(child: Padding(padding: const EdgeInsets.all(10), child: Row(children: [
          ToolButton(icon: 'back', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 10),
          Text(t.transferPointAtQr, style: ts(14, weight: FontWeight.w600, color: Colors.white)),
        ]))),
      ]));
}

/// Subtle corner-bracket framing reticle guiding the user where to aim the QR code.
class _QrViewfinder extends StatelessWidget {
  const _QrViewfinder();

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 248,
        child: CustomPaint(painter: _ReticlePainter(Palette.accent)),
      );
}

class _ReticlePainter extends CustomPainter {
  const _ReticlePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    const arm = 30.0;
    const r = 16.0;
    final w = size.width;
    final h = size.height;

    // Top-left
    canvas.drawPath(Path()..moveTo(0, arm)..lineTo(0, r)..quadraticBezierTo(0, 0, r, 0)..lineTo(arm, 0), paint);
    // Top-right
    canvas.drawPath(Path()..moveTo(w - arm, 0)..lineTo(w - r, 0)..quadraticBezierTo(w, 0, w, r)..lineTo(w, arm), paint);
    // Bottom-right
    canvas.drawPath(Path()..moveTo(w, h - arm)..lineTo(w, h - r)..quadraticBezierTo(w, h, w - r, h)..lineTo(w - arm, h), paint);
    // Bottom-left
    canvas.drawPath(Path()..moveTo(arm, h)..lineTo(r, h)..quadraticBezierTo(0, h, 0, h - r)..lineTo(0, h - arm), paint);
  }

  @override
  bool shouldRepaint(covariant _ReticlePainter old) => old.color != color;
}

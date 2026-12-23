import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart' show notifyError;
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/share_sheet.dart';
import 'package:paranoic/features/files/folder_picker.dart' show pickFolder;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart' show IncomingFileVerdict;

const _danger = Color(0xFFFFB4A8);

/// Presents the security-checked «Share» import sheet for files received from other apps.
/// Always discards any unimported staged copies on completion or dismissal.
Future<void> showIncomingShareSheet(
  BuildContext context,
  LiveCore core,
  List<IncomingShareItem> items,
  void Function(String) onNotice,
) async {
  if (items.isEmpty) return;
  final importedPaths = <String>{};
  var toVault = const <SharedFile>[];
  try {
    await showGlassSheet<void>(
      context,
      title: t.shareIncomingTitle,
      subtitle: t.shareIncomingCount(items.length),
      body: (sheet) => _IncomingShareBody(
        core: core,
        items: items,
        onImported: importedPaths.add,
        onDone: (savedCount, forVault) {
          Navigator.of(sheet).pop();
          toVault = forVault;
          if (savedCount > 0) {
            core.invalidateListings();
            onNotice(t.shareIncomingSaved(savedCount));
          }
        },
      ),
    );
  } finally {
    final leftover = [for (final i in items) if (!importedPaths.contains(i.stagedPath)) i.stagedPath];
    if (leftover.isNotEmpty) {
      unawaited(Device.current.incomingShare?.discard(leftover));
    }
  }
  if (toVault.isNotEmpty && context.mounted) await addToEncryptedFolder(context, core, onNotice, toVault);
}

class _CheckedShare {
  const _CheckedShare({required this.item, required this.verdict});
  final IncomingShareItem item;
  final IncomingFileVerdict verdict;
}

class _IncomingShareBody extends StatefulWidget {
  const _IncomingShareBody({
    required this.core,
    required this.items,
    required this.onImported,
    required this.onDone,
  });

  final LiveCore core;
  final List<IncomingShareItem> items;
  final ValueChanged<String> onImported;
  /// How many files were saved, and those to encrypt next.
  final void Function(int saved, List<SharedFile> toVault) onDone;

  @override
  State<_IncomingShareBody> createState() => _IncomingShareBodyState();
}

class _IncomingShareBodyState extends State<_IncomingShareBody> {
  List<_CheckedShare>? _checked;
  final _selected = <int>{};
  bool _saving = false;
  late String _targetPlaceId;
  String _targetPath = '';

  @override
  void initState() {
    super.initState();
    final own = widget.core.targets.where((p) => !p.removable).firstOrNull ?? widget.core.targets.firstOrNull;
    _targetPlaceId = own?.id ?? widget.core.here.$1;
    unawaited(_inspectAll());
  }

  Future<void> _inspectAll() async {
    final out = <_CheckedShare>[];
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      IncomingFileVerdict verdict;
      try {
        verdict = await widget.core.services.inspectIncomingFile(item.stagedPath, item.name);
      } catch (_) {
        verdict = IncomingFileVerdict(
          safeName: item.name,
          bytes: item.bytes,
          detectedKind: 'unknown',
          detectedMime: 'application/octet-stream',
          verdict: 'blocked',
          issues: const ['archive_corrupt'],
        );
      }
      out.add(_CheckedShare(item: item, verdict: verdict));
      if (verdict.isOk) _selected.add(i);
    }
    if (mounted) setState(() => _checked = out);
  }

  Future<void> _chooseFolder() async {
    final picked = await pickFolder(
      context,
      widget.core,
      title: t.shareIncomingDestination,
      action: t.shareIncomingChooseHere,
      placeId: _targetPlaceId,
      path: _targetPath,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _targetPlaceId = picked.$1;
      _targetPath = picked.$2;
    });
  }

  Future<void> _save({bool toVault = false}) async {
    final list = _checked;
    if (_saving || list == null || _selected.isEmpty) return;
    setState(() => _saving = true);
    var saved = 0;
    final imported = <SharedFile>[];
    try {
      for (final idx in _selected.toList()..sort()) {
        final entry = list[idx];
        if (entry.verdict.isBlocked) continue;
        try {
          final path = await widget.core.services.importIncomingFile(
            entry.item.stagedPath,
            _targetPlaceId,
            _targetPath,
            entry.item.name,
          );
          widget.onImported(entry.item.stagedPath);
          imported.add((_targetPlaceId, path));
          saved++;
        } catch (e, st) {
          notifyError(
            layer: 'share',
            code: 'SHARE_IMPORT_FAIL',
            summary: t.shareIncomingImportFailed,
            error: e,
            stack: st,
          );
        }
      }
      if (saved > 0) {
        widget.core.invalidateListings();
        unawaited(widget.core.refreshHome());
        unawaited(widget.core.syncMediaSilent());
      }
      if (mounted) widget.onDone(saved, toVault ? imported : const []);
    } finally {
      if (mounted) setState(() => _saving = false);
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

  String _kindLabel(String kind, String mime) => switch (kind) {
        'image' => t.filesKindImage,
        'video' => t.categoryVideo,
        'audio' => t.categoryAudio,
        'pdf' => 'PDF',
        'zip' => 'ZIP',
        '7z' => '7z',
        'office' => t.categoryDocuments,
        'text' => t.shareKindText,
        'paranoic' => 'Paranoic',
        'executable' => t.shareKindExecutable,
        'html' => 'HTML / SVG',
        _ => mime,
      };

  @override
  Widget build(BuildContext context) {
    final checked = _checked;
    if (checked == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 12),
          Text(t.shareIncomingChecking, style: ts(13, color: Palette.faint)),
        ]),
      );
    }

    final placeTitle = widget.core.placeTitleById(_targetPlaceId) ?? t.placeAppFolder;
    final destText = _targetPath.isEmpty ? placeTitle : '$placeTitle / $_targetPath';
    final selectableCount = _selected.where((i) => !checked[i].verdict.isBlocked).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: checked.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final c = checked[i];
              final v = c.verdict;
              final on = _selected.contains(i) && !v.isBlocked;
              final accent = v.isBlocked
                  ? _danger
                  : v.needsReview
                      ? Palette.sand
                      : Palette.green;
              final statusIcon = v.isBlocked
                  ? 'shield'
                  : v.needsReview
                      ? 'alert'
                      : 'check';
              final statusText = v.isBlocked
                  ? t.shareVerdictBlocked
                  : v.isUninspectable
                      ? t.shareVerdictUninspectable
                      : v.isWarning
                          ? t.shareVerdictWarning
                          : t.shareVerdictOk;
              return Pressable(
                onTap: () {
                  if (v.isBlocked || _saving) return;
                  setState(() {
                    if (!_selected.remove(i)) _selected.add(i);
                  });
                },
                child: Glass2(
                  depth: 1,
                  radius: 16,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        RefIcon(statusIcon, size: 17, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(v.safeName, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w600)),
                            Text(
                              '$statusText · ${_kindLabel(v.detectedKind, v.detectedMime)} · ${LiveCore.size(v.bytes)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ts(11.5, color: accent),
                            ),
                          ]),
                        ),
                        if (!v.isBlocked) ...[
                          const SizedBox(width: 8),
                          RoundCheck(on: on),
                        ],
                      ]),
                      if (v.issues.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        for (final code in v.issues)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text('• ${_issueText(code)}', style: ts(11.5, color: v.isBlocked ? _danger : Palette.faint)),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            RefIcon('folder', size: 17, color: Palette.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.shareIncomingDestination, style: ts(11, color: Palette.faint)),
                Text(destText, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600)),
              ]),
            ),
            Pressable(
              onTap: () {
                if (!_saving) unawaited(_chooseFolder());
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(t.commonChange, style: ts(12.5, weight: FontWeight.w600, color: Palette.accent)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Opacity(
          opacity: selectableCount == 0 || _saving ? .45 : 1,
          child: AccentButton(
            label: _saving ? t.shareIncomingSaving : t.shareIncomingSaveCount(selectableCount),
            icon: 'check',
            onTap: _save,
          ),
        ),
        const SizedBox(height: 8),
        Opacity(
          opacity: selectableCount == 0 || _saving ? .45 : 1,
          child: GhostButton(label: t.shareIncomingToVault, icon: 'vaultfolder', onTap: () => _save(toVault: true)),
        ),
      ],
    );
  }
}

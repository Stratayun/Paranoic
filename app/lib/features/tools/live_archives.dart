import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:paranoic/features/tasks/tasks_sheet.dart' show LongWork;
import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart' show notifyError;
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart' show pushTool;
import 'package:paranoic/features/files/folder_picker.dart' show pickFolder;
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/features/viewers/live_viewers.dart' show LiveArchiveViewer, PlaceFile;
import 'package:paranoic/features/viewers/open_file.dart' show archiveExtensions;
import 'package:paranoic/services/core_services.dart' show FileNameTaken, NoSpaceError, PasswordNeeded, WorkStopped;

/// Opens the archive creation sheet for [sources] in [placeId]/[parentPath] (defaults to `core.here`).
Future<bool> showArchiveCreate(
  BuildContext context,
  LiveCore core,
  ValueChanged<String> notice,
  List<String> sources, {
  String? placeId,
  String? parentPath,
}) async {
  if (sources.isEmpty) return false;
  final (defPlace, defParent) = core.here;
  final place = placeId ?? defPlace;
  final parent = parentPath ?? defParent;
  final placeTitle = core.placeTitleById(place) ?? core.openTitle;
  final subtitle = parent.isEmpty ? placeTitle : '$placeTitle / $parent';
  final created = await showGlassSheet<String>(
    context,
    title: t.archivesCreateTitle,
    subtitle: subtitle,
    avoidKeyboard: true,
    body: (_) => _ArchiveForm(core: core, place: place, parent: parent, sources: sources),
  );
  if (created == null) return false;
  core.invalidateListings();
  if (context.mounted) notice(t.archivesCreatedNamed(created));
  return true;
}

/// Lets the user pick items inside the currently open folder and pack them into a ZIP / 7z archive
/// without needing a separate Archives section.
Future<bool> showArchiveCreateInFolder(
  BuildContext context,
  LiveCore core,
  ValueChanged<String> notice, {
  required String placeId,
  required String parentPath,
  required List<FileEntry> entries,
}) async {
  if (entries.isEmpty) {
    notice(t.commonFolderEmpty);
    return false;
  }
  final picked = await showGlassSheet<List<String>>(
    context,
    title: t.archivesWhatToPack,
    subtitle: parentPath.isEmpty ? (core.placeTitleById(placeId) ?? t.commonFolder) : parentPath,
    body: (sheet) => _FolderPackPicker(entries: entries, onConfirm: (ids) => Navigator.of(sheet).pop(ids)),
  );
  if (picked == null || picked.isEmpty || !context.mounted) return false;
  return showArchiveCreate(context, core, notice, picked, placeId: placeId, parentPath: parentPath);
}

/// Extracts a ZIP / 7z archive right from the Files menu; falls back to the viewer if password-protected.
Future<void> extractArchiveInPlace(
  BuildContext context,
  LiveCore core,
  String placeId,
  FileEntry entry,
  ValueChanged<String> notice,
) async {
  final slash = entry.id.lastIndexOf('/');
  final defaultParent = slash >= 0 ? entry.id.substring(0, slash) : '';
  final picked = await pickFolder(
    context,
    core,
    title: t.archivesExtractWhereTitle,
    action: t.archivesExtractHere,
    placeId: placeId,
    path: defaultParent,
  );
  if (picked == null || !context.mounted) return;
  final (targetPlaceId, targetFolder) = picked;
  final baseName = entry.name.contains('.') ? entry.name.substring(0, entry.name.lastIndexOf('.')) : entry.name;
  try {
    await LongWork.run(core.services, 'archive', t.workUnpacking,
        () => core.services.archiveExtract(placeId, entry.id, Uint8List(0), targetFolder, baseName, targetPlaceId: targetPlaceId));
    core.invalidateListings();
    if (context.mounted) notice(t.archivesExtractedNamed(baseName));
  } on WorkStopped {
    notice(t.workStopped);
  } on PasswordNeeded {
    if (context.mounted) {
      notice(t.archivesPasswordProtectedHint);
      pushTool(
        context,
        LiveArchiveViewer(
          file: PlaceFile(core.services, placeId, entry.id, entry.name),
          onNotice: notice,
        ),
      );
    }
  } catch (e, st) {
    if (context.mounted) {
      notifyError(
        layer: 'archive',
        code: 'ARCHIVE_EXTRACT_FAIL',
        summary: t.archivesExtractFailed,
        error: e,
        stack: st,
      );
    }
  }
}

class _FolderPackPicker extends StatefulWidget {
  const _FolderPackPicker({required this.entries, required this.onConfirm});
  final List<FileEntry> entries;
  final ValueChanged<List<String>> onConfirm;

  @override
  State<_FolderPackPicker> createState() => _FolderPackPickerState();
}

class _FolderPackPickerState extends State<_FolderPackPicker> {
  final _selected = <String>{};

  void _toggleAll() {
    setState(() {
      if (_selected.length == widget.entries.length) {
        _selected.clear();
      } else {
        _selected.addAll(widget.entries.map((e) => e.id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final allPicked = _selected.length == widget.entries.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          Text(t.commonSelectedColon(_selected.length), style: ts(12.5, color: Palette.faint)),
          const Spacer(),
          Pressable(
            onTap: _toggleAll,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                allPicked ? t.commonReset : t.filesMenuSelectAll,
                style: ts(12.5, weight: FontWeight.w600, color: Palette.accent),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: Glass2(
            depth: 1,
            radius: 16,
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: widget.entries.length,
              separatorBuilder: (_, _) => Container(height: 1, margin: const EdgeInsets.only(left: 52), color: Palette.text.withValues(alpha: .08)),
              itemBuilder: (context, i) {
                final e = widget.entries[i];
                final on = _selected.contains(e.id);
                return GlassRow(
                  icon: e.folder ? 'folder' : fileCategoryIconName(e.name),
                  tint: e.folder ? Palette.sand : null,
                  title: e.name,
                  subtitle: e.detail,
                  trailing: RoundCheck(on: on),
                  onTap: () => setState(() {
                    if (!_selected.remove(e.id)) _selected.add(e.id);
                  }),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        Opacity(
          opacity: _selected.isEmpty ? .45 : 1,
          child: AccentButton(
            label: t.archivesCreateTitle,
            icon: 'archive',
            onTap: () {
              if (_selected.isNotEmpty) widget.onConfirm(_selected.toList());
            },
          ),
        ),
      ],
    );
  }
}

class _ArchiveForm extends StatefulWidget {
  const _ArchiveForm({required this.core, required this.place, required this.parent, required this.sources});
  final LiveCore core;
  final String place, parent;
  final List<String> sources;

  @override
  State<_ArchiveForm> createState() => _ArchiveFormState();
}

class _ArchiveFormState extends State<_ArchiveForm> {
  final _name = TextEditingController(text: t.labelArchive);
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String _format = 'zip';
  String? _error;
  bool _busy = false;
  bool _shown = false;

  @override
  void dispose() {
    _name.dispose();
    _password.clear();
    _confirm.clear();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty || _password.text != _confirm.text) {
      setState(() => _error = _name.text.trim().isEmpty ? t.archivesEnterName : t.vaultPasswordsDiffer);
      return;
    }
    final base = _name.text.trim();
    final knownExtension = archiveExtensions.contains(base.split('.').last.toLowerCase());
    final name = '${knownExtension && base.contains('.') ? base.substring(0, base.lastIndexOf('.')) : base}.$_format';
    final password = utf8.encode(_password.text);
    _password.clear();
    _confirm.clear();
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await LongWork.run(widget.core.services, 'archive', t.workPacking,
          () => widget.core.services.archiveCreate(widget.place, widget.parent, name, widget.sources, password));
      if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop(name);
    } on WorkStopped {
      if (mounted) setState(() => _error = t.workStopped);
    } catch (error, st) {
      notifyError(
        layer: 'archive',
        code: 'ARCHIVE_CREATE_FAIL',
        summary: error is NoSpaceError ? t.errNoSpace : t.archivesCreateFailedShort,
        error: error,
        stack: st,
      );
      if (mounted) {
        setState(() => _error = switch (error) {
          FileNameTaken() => t.archivesNameTaken,
          FormatException() => t.archivesWeakPassword,
          NoSpaceError() => t.errNoSpace,
          _ => t.archivesCreateFailedDetail,
        });
      }
    } finally {
      password.fillRange(0, password.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Segmented(options: const [('zip', 'ZIP'), ('7z', '7z')], value: _format,
        onChanged: (value) { if (!_busy) setState(() => _format = value as String); }),
    const SizedBox(height: 8),
    _field(_name, t.archivesNameHint),
    _field(_password, t.archivesOptionalPassword, secret: true),
    _field(_confirm, t.secRepeatPassword, secret: true),
    if (_error case final error?) Text(error, style: ts(12, color: Palette.sand)),
    const SizedBox(height: 8),
    AccentButton(label: _busy ? t.commonCreating : t.commonCreate, icon: 'archive', onTap: _create),
  ]);

  Widget _field(TextEditingController controller, String hint, {bool secret = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Glass2(
          depth: 1,
          radius: 14,
          padding: EdgeInsets.only(left: 14, right: secret ? 6 : 14),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: !_busy,
                obscureText: secret && !_shown,
                autocorrect: !secret,
                enableSuggestions: !secret,
                enableIMEPersonalizedLearning: !secret,
                decoration: InputDecoration(hintText: hint, border: InputBorder.none),
              ),
            ),
            if (secret)
              Pressable(
                onTap: () => setState(() => _shown = !_shown),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: PeekEye(open: _shown, color: Palette.faint, size: 22),
                ),
              ),
          ]),
        ),
      );
}

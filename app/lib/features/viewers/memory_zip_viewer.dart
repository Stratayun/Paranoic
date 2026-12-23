import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/services/app_start.dart' show closeAtLock, secretsLocked;
import 'package:paranoic/services/core_services.dart' show ArchiveEntryInfo;
import 'package:paranoic/design/l10n.dart';

/// Read-only archive directory viewer for decrypted Safe/Vault archives.
/// Listing runs strictly inside the isolated Rust archive worker — Dart UI
/// never parses untrusted archive bytes and clears entries immediately on Quick Lock.
class MemoryZipViewer extends StatefulWidget {
  const MemoryZipViewer({super.key, required this.name, required this.load});
  final String name;
  final Future<List<ArchiveEntryInfo>> Function() load;

  @override
  State<MemoryZipViewer> createState() => _MemoryZipViewerState();
}

class _MemoryZipViewerState extends State<MemoryZipViewer> {
  List<ArchiveEntryInfo>? _entries;
  String? _error;
  final _path = <String>[];
  final int _lockEpoch = secretsLocked.value;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    secretsLocked.addListener(_onLocked);
    _load();
  }

  @override
  void dispose() {
    secretsLocked.removeListener(_onLocked);
    super.dispose();
  }

  void _onLocked() {
    if (secretsLocked.value == _lockEpoch || _locked || !mounted) return;
    setState(() {
      _locked = true;
      _entries = null;
      _path.clear();
    });
    closeAtLock(context);
  }

  Future<void> _load() async {
    try {
      final parsed = await widget.load();
      if (_locked || secretsLocked.value != _lockEpoch || !mounted) return;
      setState(() => _entries = parsed);
    } catch (_) {
      if (!_locked && mounted) setState(() => _error = t.zipReadFailed);
    }
  }

  List<(String, bool, int)> _children() {
    final prefix = _path.isEmpty ? '' : '${_path.join('/')}/';
    final folders = <String>{};
    final files = <String, int>{};
    for (final e in _entries ?? const <ArchiveEntryInfo>[]) {
      if (!e.path.startsWith(prefix) || e.path == prefix) continue;
      final rest = e.path.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash >= 0) {
        folders.add(rest.substring(0, slash));
      } else if (e.folder) {
        folders.add(rest);
      } else {
        files[rest] = e.size;
      }
    }
    return [
      for (final f in folders.toList()..sort()) (f, true, 0),
      for (final f in files.keys.toList()..sort()) (f, false, files[f]!),
    ];
  }

  static String _size(int bytes) => bytes < 1024
      ? t.sizeBytes(bytes)
      : bytes < 1 << 20
          ? t.sizeKb((bytes / 1024).toStringAsFixed(0))
          : t.sizeMb((bytes / (1 << 20)).toStringAsFixed(1).replaceAll('.', ','));

  @override
  Widget build(BuildContext context) {
    final list = _entries;
    final fileCount = list?.where((e) => !e.folder).length ?? 0;
    return ToolScaffold(
      title: widget.name,
      subtitle: list == null ? t.zipInMemory : t.zipSummary(fileCount),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error case final err?)
          Padding(padding: const EdgeInsets.all(24), child: Text(err, textAlign: TextAlign.center, style: ts(13, color: Palette.faint)))
        else if (list == null)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
        else ...[
          Row(children: [
            Pressable(
              onTap: () => setState(_path.clear),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(widget.name, style: ts(13, weight: FontWeight.w600, color: _path.isEmpty ? Palette.text : Palette.faint)),
              ),
            ),
            for (var i = 0; i < _path.length; i++) ...[
              RefIcon('chev', size: 13, color: Palette.faint),
              Pressable(
                onTap: () => setState(() => _path.removeRange(i + 1, _path.length)),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(_path[i], style: ts(13, weight: FontWeight.w600, color: i == _path.length - 1 ? Palette.text : Palette.faint)),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 6),
          GlassList(children: [
            for (final (name, folder, size) in _children())
              GlassRow(
                icon: folder ? 'folder' : fileCategoryIconName(name),
                title: name,
                subtitle: folder ? t.commonFolder : _size(size),
                tint: folder ? Palette.accent : null,
                trailing: folder ? null : const SizedBox(),
                onTap: folder ? () => setState(() => _path.add(name)) : null,
              ),
          ]),
          const SizedBox(height: 10),
          Text(t.zipMemoryNote, textAlign: TextAlign.center, style: ts(11.5, color: Palette.faint)),
        ],
      ]),
    );
  }
}

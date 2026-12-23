import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/platform/device.dart';

/// Formats Paranoic shows itself, by kind. Android keeps the choice for each of them apart.
const defaultFormats = [
  ('documents', ['pdf', 'docx', 'xlsx', 'odt', 'ods', 'txt', 'md', 'csv']),
  ('books', ['epub', 'fb2']),
  ('photo', ['jpg', 'png', 'webp', 'gif']),
  ('video', ['mp4', 'mkv', 'webm']),
  ('audio', ['mp3', 'm4a', 'flac', 'ogg']),
  ('archives', ['zip', '7z']),
];

/// «Открывать в Paranoic»: who opens each format now; a tap brings up the system's own choice.
class DefaultAppsCard extends StatefulWidget {
  const DefaultAppsCard({super.key, required this.apps, required this.notice});
  final DefaultApps apps;
  final ValueChanged<String> notice;
  @override
  State<DefaultAppsCard> createState() => _DefaultAppsCardState();
}

class _DefaultAppsCardState extends State<DefaultAppsCard> {
  Map<String, DefaultOwner>? _owners;
  // The choice is made outside the app: look again on every return.
  late final _life = AppLifecycleListener(onResume: _load);

  @override
  void initState() {
    super.initState();
    _life;
    unawaited(_load());
  }

  @override
  void dispose() { _life.dispose(); super.dispose(); }

  Future<void> _load() async {
    final now = await widget.apps.defaultOwners([for (final (_, formats) in defaultFormats) ...formats])
        .catchError((Object _) => const <String, DefaultOwner>{});
    if (mounted) setState(() => _owners = now);
  }

  Future<void> _tap(String format) async {
    final owner = _owners?[format];
    if (owner == null) return;
    if (owner.own) return widget.notice(t.defaultsAlready(format.toUpperCase()));
    final other = owner.other;
    if (other == null) {
      if (!await widget.apps.chooseDefault(format).catchError((Object _) => false)) widget.notice(t.defaultsNoDialog);
      return _load();
    }
    final go = await showGlassSheet<bool>(context, title: t.defaultsOtherTitle(format.toUpperCase(), other),
        body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t.defaultsOtherHow, style: ts(13, color: Palette.faint, height: 19)),
              const SizedBox(height: 14),
              AccentButton(label: t.defaultsOpenPage(other), icon: 'settings', onTap: () => Navigator.of(sheet).pop(true)),
            ]));
    if (go == true) await widget.apps.openDefaultOwnerSettings(format);
  }

  Future<void> _clear() async {
    await widget.apps.clearOwnDefaults();
    await _load();
    if (mounted) widget.notice(_anyOwn ? t.defaultsNotCleared : t.defaultsCleared);
  }

  bool get _anyOwn => _owners?.values.any((o) => o.own) ?? false;

  static String _title(String kind) => switch (kind) {
        'documents' => t.categoryDocuments,
        'books' => t.defaultsBooks,
        'photo' => t.categoryPhoto,
        'video' => t.categoryVideo,
        'audio' => t.categoryAudio,
        _ => t.categoryArchives,
      };

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(t.defaultsHow, style: ts(12.5, color: Palette.faint, height: 18))),
        for (final (kind, formats) in defaultFormats) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
              child: Text(_title(kind).toUpperCase(), style: ts(11, weight: FontWeight.w600, color: Palette.faint))),
          GlassList(children: [for (final f in formats) _row(f)]),
        ],
        if (_anyOwn) ...[
          const SizedBox(height: 16),
          GhostButton(label: t.defaultsClear, icon: 'undo', onTap: _clear),
        ],
      ]);

  Widget _row(String format) {
    final owner = _owners?[format];
    return Pressable(
      onTap: () => _tap(format),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9), child: Row(children: [
        FileFormatBadge(extension: format, size: 30),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(format.toUpperCase(), style: ts(14, weight: FontWeight.w500)),
          Text(owner == null ? t.commonChecking : owner.own ? t.defaultsOwn : owner.other ?? t.defaultsAsk,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint)),
        ])),
        const SizedBox(width: 8),
        owner?.own == true ? RefIcon('check', size: 17, color: Palette.green) : RefIcon('chev', size: 15, color: Palette.faint),
      ])),
    );
  }
}

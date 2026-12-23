part of 'android_vaults.dart';

/// Everything found by name in an open encrypted folder: names live in memory only and go with the search.
typedef _Found = ({List<String> path, AndroidVaultEntry entry});

/// The open screen without the password step, for tests of what happens inside.
@visibleForTesting
Widget vaultScreenForTest(Vaults platform, {required ValueChanged<String> onNotice}) => _AndroidVaultScreen(
      platform: platform, name: 'Личное', token: 1, initialPath: const [], onNotice: onNotice, where: 'Paranoic', recovery: true,
      paranoic: true, requiresKey: false, deviceBound: false, bioKey: '', sourcePlaceId: null, sourcePath: '');

String _extensionOf(String name) => name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';

/// Folders first, then by the chosen order ('vault.sort'). Cryptomator keeps no dates: there they stay by name.
List<AndroidVaultEntry> sortVaultEntries(List<AndroidVaultEntry> entries, String sort) {
  int byName(AndroidVaultEntry a, AndroidVaultEntry b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  return [...entries]..sort((a, b) {
      if (a.folder != b.folder) return a.folder ? -1 : 1;
      final order = switch (sort) {
        'size' => b.size.compareTo(a.size),
        'type' => _extensionOf(a.name).compareTo(_extensionOf(b.name)),
        'date' => b.modifiedMs.compareTo(a.modifiedMs),
        _ => 0,
      };
      return order != 0 ? order : byName(a, b);
    });
}

Future<void> _vaultSortMenu(BuildContext context) => showGlassSheet<void>(context, title: t.filesSortTitle,
    body: (sheet) => GlassList(children: [
          for (final (v, label) in [('name', t.filesSortByName), ('date', t.filesSortByDate), ('size', t.filesSortBySize), ('type', t.filesSortByType)])
            GlassRow(
              icon: Prefs.get<String>('vault.sort') == v ? 'check' : 'sort',
              title: label,
              tint: Prefs.get<String>('vault.sort') == v ? Palette.accent : null,
              trailing: const SizedBox(),
              onTap: () {
                Navigator.of(sheet).pop();
                Prefs.set('vault.sort', v);
              },
            ),
        ]));

/// How many entries are chosen and what can be done with them.
class _VaultSelectionBar extends StatelessWidget {
  const _VaultSelectionBar({required this.count, required this.all, required this.onAll, required this.onClear, this.onMove, this.onExport, this.onDelete});
  final int count;
  final bool all;
  final VoidCallback onAll, onClear;
  final VoidCallback? onMove, onExport, onDelete;

  @override
  Widget build(BuildContext context) => Glass2(depth: 1, radius: 18, tint: Palette.accentWash, padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(children: [
        ToolButton(icon: 'x', onTap: onClear),
        Expanded(child: Text(t.filesSelectedCount(count), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600))),
        ToolButton(icon: 'check', active: all, onTap: onAll),
        if (onMove case final move?) ToolButton(icon: 'move', onTap: move),
        if (onExport case final export?) ToolButton(icon: 'documentCat', onTap: export),
        if (onDelete case final delete?) ToolButton(icon: 'trash', onTap: delete),
      ]));
}

/// Chooses a folder inside the open encrypted folder. The folders being moved are not offered.
class _VaultFolderChooser extends StatefulWidget {
  const _VaultFolderChooser({required this.root, required this.from, required this.moving, required this.list, required this.onPick});
  final String root;
  final List<String> from;
  final Set<String> moving;
  final Future<AndroidVaultListing> Function(List<String> path) list;
  final ValueChanged<List<String>> onPick;

  @override
  State<_VaultFolderChooser> createState() => _VaultFolderChooserState();
}

class _VaultFolderChooserState extends State<_VaultFolderChooser> {
  List<String> _path = const [];
  late Future<List<String>> _folders = _load();

  bool get _atSource => listEquals(_path, widget.from);

  Future<List<String>> _load() async => [
        for (final e in sortVaultEntries((await widget.list(_path)).entries, 'name'))
          if (e.folder && !(_atSource && widget.moving.contains(e.name))) e.name,
      ];

  void _go(List<String> path) => setState(() {
        _path = path;
        _folders = _load();
      });

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text([widget.root, ..._path].join(' / '), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, color: Palette.faint)),
        const SizedBox(height: 8),
        if (_path.isNotEmpty) ...[
          GhostButton(label: t.vaultUpLevel, icon: 'back', onTap: () => _go(_path.sublist(0, _path.length - 1))),
          const SizedBox(height: 8),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 300),
          child: FutureBuilder<List<String>>(
            future: _folders,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
              }
              if (snap.hasError) return Text(t.commonOperationFailed, style: ts(13, color: Palette.sand));
              final folders = snap.data ?? const <String>[];
              if (folders.isEmpty) return Padding(padding: const EdgeInsets.all(12), child: Text(t.vaultNoSubfolders, style: ts(13, color: Palette.faint)));
              return ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
                GlassList(children: [
                  for (final name in folders)
                    GlassRow(icon: 'folder', tint: Palette.accent, title: name, onTap: () => _go([..._path, name])),
                ]),
              ]);
            },
          ),
        ),
        const SizedBox(height: 10),
        Opacity(
          opacity: _atSource ? .45 : 1,
          child: AccentButton(label: _atSource ? t.vaultAlreadyHere : t.filesMoveHere, icon: 'move', onTap: () {
            if (!_atSource) widget.onPick(_path);
          }),
        ),
      ]);
}

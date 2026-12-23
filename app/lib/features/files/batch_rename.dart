import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart' show FileEntry;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart' show notifyError;
import 'package:paranoic/design/theme.dart';

/// «Отпуск 001.jpg, Отпуск 002.png…»: one name for all, numbered in the order of the list, extensions kept.
List<String> numberedNames(String base, List<FileEntry> items) {
  final width = items.length.toString().length.clamp(3, 9);
  return [
    for (final (i, e) in items.indexed)
      '$base ${(i + 1).toString().padLeft(width, '0')}${!e.folder && e.name.lastIndexOf('.') > 0 ? e.name.substring(e.name.lastIndexOf('.')) : ''}',
  ];
}

/// Renames [items] of one folder. [others]: the names there that are not being renamed; nothing is ever replaced.
void showBatchRename(BuildContext context, LiveCore core, String placeId, List<FileEntry> items, Set<String> others,
    ValueChanged<String> notice, {VoidCallback? onCompleted}) {
  final name = TextEditingController();
  showGlassSheet<void>(context, title: t.batchRenameTitle, subtitle: t.filesItemsCount(items.length), avoidKeyboard: true,
      body: (sheet) => StatefulBuilder(builder: (context, set) {
            final base = name.text.trim();
            final next = numberedNames(base, items);
            final clash = base.isNotEmpty && next.any((n) => others.contains(n.toLowerCase()));
            final ready = base.isNotEmpty && !base.contains('/') && !base.startsWith('.') && !clash;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(
                controller: name, autofocus: true, maxLength: 120, onChanged: (_) => set(() {}), style: ts(15), cursorColor: Palette.accent,
                decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: t.batchRenameHint, hintStyle: ts(14, color: Palette.faint)),
              )),
              const SizedBox(height: 10),
              if (base.isNotEmpty)
                for (final (i, e) in items.take(3).indexed)
                  Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 2), child: Text('${e.name} → ${next[i]}',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(12.5, color: Palette.faint))),
              if (base.isNotEmpty && items.length > 3)
                Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 2), child: Text('… ${next.last}', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: ts(12.5, color: Palette.faint))),
              if (clash) Padding(padding: const EdgeInsets.all(4), child: Text(t.batchRenameClash, style: ts(12.5, color: Palette.sand))),
              const SizedBox(height: 10),
              Opacity(opacity: ready ? 1 : .45, child: AccentButton(label: t.fileRename, icon: 'edit', onTap: () async {
                if (!ready) return;
                Navigator.of(sheet).pop();
                try {
                  await core.renameMany(placeId, items, next);
                  notice(t.batchRenamed(items.length));
                } catch (e, st) {
                  notifyError(layer: 'files', code: 'FILE_BATCH_RENAME_FAIL', summary: t.batchRenamePartly, error: e, stack: st);
                }
                onCompleted?.call();
              })),
            ]);
          })).whenComplete(name.dispose);
}

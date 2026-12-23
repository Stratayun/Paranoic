import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/features/tools/diagnostics_screen.dart';
import 'package:paranoic/features/tools/live_backup.dart';
import 'package:paranoic/features/tools/live_cleanup.dart';
import 'package:paranoic/features/tools/live_documents.dart';
import 'package:paranoic/features/tools/live_markdown.dart';
import 'package:paranoic/features/tools/live_recent.dart';
import 'package:paranoic/features/tools/live_scanner.dart';
import 'package:paranoic/features/tools/live_servers.dart';
import 'package:paranoic/features/tools/trash_screen.dart';
import 'package:paranoic/shell/navigation.dart';
import 'package:paranoic/features/tools/live_transfer.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/viewers/live_viewers.dart' show photoExtensions, videoExtensions, audioExtensions, officeExtensions;
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/design/l10n.dart';

typedef Notice = void Function(String);

/// Opens the tool behind a Modules tile, or the storage and search screens of Home.
void openTool(BuildContext context, String id, LiveCore core, Notice notice) {
  if (id == 'markdown') {
    showGlassSheet<void>(context, title: t.commonCreate, subtitle: t.toolsCreateInOpenFolder(core.openTitle), body: (sheet) => GlassList(children: [
      for (final (ext, title, _) in newTextFormats)
        GlassRow(icon: ext == 'md' ? 'edit' : 'documentCat', title: title, subtitle: '.$ext', onTap: () {
          Navigator.of(sheet).pop();
          openNewText(context, core, notice, extension: ext);
        }),
    ]));
    return;
  }
  pushTool(context, switch (id) {
      'documents' => LiveDocuments(core: core, notice: notice),
      'recent' => LiveRecent(core: core, notice: notice),
      'scanner' => LiveScanner(core: core, notice: notice),
      'cleanup' => LiveCleanup(core: core, notice: notice),
      'backup' => LiveBackup(core: core, notice: notice),
      'trash' => TrashScreen(core: core, notice: notice),
      'transfer' => LiveTransfer(core: core, notice: notice),
      'servers' => LiveServers(core: core, notice: notice),
      'diagnostics' => ProDiagnosticsScreen(core: core, notice: notice),
      'formats' => const _Formats(),
      'storage' => _Storage(core: core, notice: notice),
      _ => _Search(core: core, notice: notice),
    });
}

Widget _section(String title, {String? action, VoidCallback? onAction}) => SectionTitle(title, action: action, onAction: onAction);

class _Formats extends StatelessWidget {
  const _Formats();

  @override
  Widget build(BuildContext context) => ToolScaffold(title: t.toolFormatsTitle, subtitle: t.toolsFormatsSub, body: GlassList(children: [
        for (final (icon, title, formats, how) in [
          ('images', t.toolsFormatsImages, photoExtensions, t.toolsFormatsImagesSub),
          ('videoCat', t.categoryVideo, videoExtensions, t.toolsFormatsPlayback),
          ('audioCat', t.categoryAudio, audioExtensions, t.toolsFormatsPlayback),
          ('documentCat', 'PDF', {'pdf'}, t.toolsFormatsPdfSub),
          ('documentCat', t.toolsFormatsOfficeBooks, officeExtensions, t.toolsFormatsOfficeSub),
          ('edit', t.toolsFormatsTextMd, textExtensions, t.toolsFormatsTextMdSub),
          ('archive', t.categoryArchives, archiveExtensions, t.toolsFormatsArchivesSub),
        ])
          GlassRow(icon: icon, title: title, subtitle: '${formats.map((ext) => '.$ext').join(', ')}\n$how',
              subtitleLines: null, trailing: const SizedBox()),
      ]));
}

class _Storage extends StatefulWidget {
  const _Storage({required this.core, required this.notice});
  final LiveCore core;
  final Notice notice;

  @override
  State<_Storage> createState() => _StorageState();
}

class _StorageState extends State<_Storage> {
  Animation<double>? _opening;

  @override
  void initState() {
    super.initState();
    // In its first frame a new route pretends to have opened already (for the flying pictures): ask after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final opening = ModalRoute.of(context)?.animation;
      if (opening == null || opening.isCompleted) {
        unawaited(widget.core.refreshHome());
      } else {
        _opening = opening..addStatusListener(_opened);
      }
    });
  }

  /// The recount waits until the screen has opened: together they made the opening stutter.
  void _opened(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _opening!.removeStatusListener(_opened);
    unawaited(widget.core.refreshHome());
  }

  @override
  void dispose() {
    _opening?.removeStatusListener(_opened);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.core.changes, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final s = widget.core.deviceStorage;
    final files = [for (final u in widget.core.usage) if (u.color != systemShareColor) u];
    final system = [for (final u in widget.core.usage) if (u.color == systemShareColor) u];
    final top = files.fold(0.0, (m, u) => math.max(m, u.gb));
    final live = widget.core;

    return ToolScaffold(
      title: t.toolsStorageAnalysisTitle,
      subtitle: t.toolsStorageUsedTotal(s.usedGb.toStringAsFixed(1).replaceAll('.', ','), s.totalGb.round()),
      actions: [
        ToolButton(icon: 'refresh', onTap: () => unawaited(live.refreshHome())),
      ],
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Glass2(depth: 1, radius: 22, padding: const EdgeInsets.all(16), child: Column(children: [
          for (final (i, u) in files.indexed)
            Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 12), child: _UsageRow(u, part: top <= 0 ? 0 : u.gb / top)),
          // The system is many times larger than the files: next to their bars its own would lie.
          for (final u in system) ...[
            if (files.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Container(height: 1, color: Palette.text.withValues(alpha: .08))),
            _UsageRow(u),
          ],
        ])),
        const SizedBox(height: 10),
        AccentButton(label: t.toolsFindDuplicatesAction, icon: 'broom', onTap: () => openTool(context, 'cleanup', widget.core, widget.notice)),
        ...[
          _section(t.toolsLargeFoldersTitle),
          if (live.folderSummary case (:final folders, :final partial)) ...[
            if (folders.isEmpty)
              EmptyState(icon: 'folder', title: t.toolsNoFolderDataTitle, remark: t.toolsNoFolderDataSub)
            else
              GlassList(children: [
                for (final (place, folder, bytes) in folders)
                  GlassRow(icon: 'folder', title: folder.isEmpty ? live.placeTitleById(place) ?? '' : folder.split('/').last,
                      subtitle: '${LiveCore.size(bytes)} · ${live.placeTitleById(place) ?? ''}${folder.contains('/') ? ' / ${folder.substring(0, folder.lastIndexOf('/'))}' : ''}',
                      onTap: () => showInFiles(context, place, folder)),
              ]),
            if (partial) Text(t.toolsPartialFolderSummary, style: ts(12, color: Palette.faint)),
          ] else
            const Center(child: CircularProgressIndicator()),
        ],
      ]),
    );
  }
}

/// One kind of files: its name, its share of the largest kind ([part], none for the system) and its size.
/// The bar stands still: growing bars redrew the whole screen for every frame.
class _UsageRow extends StatelessWidget {
  const _UsageRow(this.usage, {this.part});
  final UsageShare usage;
  final double? part;

  @override
  Widget build(BuildContext context) => Row(children: [
        if (part case final part?) ...[
          SizedBox(width: 112, child: _title(2)),
          const SizedBox(width: 6),
          Expanded(child: Container(height: 9, alignment: Alignment.centerLeft,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), color: Palette.text.withValues(alpha: .08)),
              child: usage.gb <= 0 ? null : FractionallySizedBox(widthFactor: part.clamp(.03, 1), heightFactor: 1,
                  child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), color: Color(usage.color)))))),
        ] else
          Expanded(child: _title(1)),
        SizedBox(width: 70, child: Text(LiveCore.size((usage.gb * (1 << 30)).round()), textAlign: TextAlign.right, style: ts(12.5, weight: FontWeight.w600))),
      ]);

  Widget _title(int lines) => Text(usage.title, maxLines: lines, overflow: TextOverflow.ellipsis, style: ts(12.5, height: 1.2));
}

class _Search extends StatefulWidget {
  const _Search({required this.core, required this.notice});
  final LiveCore core;
  final Notice notice;

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  final q = TextEditingController();
  Object kind = 'all';
  /// Real core: results by place, asked a moment after typing stops. No search history is kept.
  List<(String, FileEntry)>? found;
  bool cut = false;
  Timer? _wait;
  int _asked = 0;

  void _ask() {
    final live = widget.core;
    _wait?.cancel();
    final text = q.text.trim();
    if (text.isEmpty) { setState(() => found = null); return; }
    final id = ++_asked;
    _wait = Timer(const Duration(milliseconds: 300), () async {
      final result = await live.search(text);
      if (mounted && id == _asked) setState(() { found = result.hits; cut = result.cut; });
    });
  }

  @override
  void dispose() { _wait?.cancel(); q.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    bool fits(FileEntry e) => switch (kind) {
          'media' => _isMedia(e),
          'docs' => _documentExtensions.contains(e.extension),
          _ => true,
        };
    final text = q.text.trim().toLowerCase();
    final hits = text.isEmpty ? <FileEntry>[] : [for (final (_, e) in found ?? const <(String, FileEntry)>[]) if (fits(e)) e];
    final placeOf = {for (final (p, e) in found ?? const <(String, FileEntry)>[]) e: p};
    return ToolScaffold(title: t.commonSearch, subtitle: t.toolsSearchSub, body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass2(depth: 1, radius: 16, padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
        RefIcon('search', size: 18, color: Palette.faint),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: q, autofocus: true, onChanged: (_) { setState(() {}); _ask(); }, style: ts(15), cursorColor: Palette.accent,
            decoration: InputDecoration(border: InputBorder.none, hintText: t.toolsSearchInputHint, hintStyle: ts(14, color: Palette.faint)))),
      ])),
      const SizedBox(height: 10),
      Segmented(options: [('all', t.commonAll), ('media', t.tabMedia), ('docs', t.categoryDocuments)], value: kind, onChanged: (v) => setState(() => kind = v)),
      if (text.isEmpty)
        EmptyState(icon: 'search', title: t.toolsSearchEmptyTitle, remark: t.toolsSearchEmptySub)
      else if (found == null)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))))
      else if (hits.isEmpty)
        EmptyState(icon: 'search', title: t.commonNothingFound, remark: t.toolsSearchNoHitsSub)
      else ...[
        _section(t.toolsSearchFoundCount(hits.length)),
        GlassList(children: [
          for (final e in hits)
            GlassRow(icon: e.folder ? 'folder' : videoExtensions.contains(e.extension) ? 'videoCat' : _isMedia(e) ? 'images' : 'documentCat', title: e.name,
                subtitle: '${widget.core.placeTitleById(placeOf[e] ?? '') ?? ''} · ${e.folder ? e.id : e.detail}',
                onTap: () {
                  final core = widget.core;
                  final place = core.placeById(placeOf[e]);
                  if (place == null) return;
                  if (e.folder) {
                    showInFiles(context, place.id, e.id);
                  } else {
                    openFile(context, e, widget.notice, core: core, placeId: place.id);
                  }
                }),
        ]),
        if (cut) Padding(padding: const EdgeInsets.only(top: 10), child: Text(t.toolsSearchCut, textAlign: TextAlign.center, style: ts(12, color: Palette.faint))),
      ],
    ]));
  }
}

/// The same list as the core's document index (`DOCUMENT_EXTENSIONS` in documents.rs).
const _documentExtensions = {'pdf', 'docx', 'odt', 'xlsx', 'ods', 'epub', 'fb2', 'txt', 'md', 'markdown'};

/// Photos, videos and audio, by extension (as the Files filters decide).
bool _isMedia(FileEntry e) => photoExtensions.contains(e.extension) || const {'heic', 'heif', 'avif'}.contains(e.extension)
    || videoExtensions.contains(e.extension) || audioExtensions.contains(e.extension);

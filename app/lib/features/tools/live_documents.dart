import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/space_switch.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/file_actions.dart' show showPlaceFileMenu;
import 'package:paranoic/features/tools/live_markdown.dart';
import 'package:paranoic/features/tools/live_scanner.dart';
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/design/l10n.dart';

class LiveDocuments extends StatefulWidget {
  const LiveDocuments({super.key, required this.core, required this.notice});
  final LiveCore core;
  final ValueChanged<String> notice;

  @override
  State<LiveDocuments> createState() => _LiveDocumentsState();
}

class _LiveDocumentsState extends State<LiveDocuments> {
  late var _catalog = widget.core.documents();
  final _queryCtrl = TextEditingController();
  String _query = '';
  bool _searchingPdfs = false;
  int _searchedPdfs = 0;
  int _totalPdfs = 0;
  int _searchEpoch = 0;
  String _pdfSearchQuery = '';
  final Map<String, List<int>> _pdfMatches = {};
  bool _autoSwitchedSpace = false;

  @override
  void initState() {
    super.initState();
    widget.core.storageNeeded.addListener(_onStorageAccessChanged);
  }

  void _onStorageAccessChanged() {
    if (mounted) _refresh();
  }

  @override
  void dispose() {
    widget.core.storageNeeded.removeListener(_onStorageAccessChanged);
    _queryCtrl.dispose();
    super.dispose();
  }

  void _refresh() {
    _searchEpoch++;
    setState(() {
      _catalog = widget.core.documents();
      _searchingPdfs = false;
      _pdfMatches.clear();
      _pdfSearchQuery = '';
    });
  }

  Future<void> _newText() async {
    if (spaceOf('spaces.documents') == 'app') {
      final home = await widget.core.notesHome().catchError((Object _) => null);
      if (!mounted) return;
      if (home == null) return widget.notice(t.appFolderUnavailable);
      await openNewText(context, widget.core, widget.notice, at: home);
    } else {
      await openNewText(context, widget.core, widget.notice);
    }
    if (mounted) _refresh();
  }

  Future<void> _openScanner() async {
    await pushTool(context, LiveScanner(core: widget.core, notice: widget.notice));
    if (mounted) _refresh();
  }

  Future<void> _searchInsidePdfs(List<(String, FileEntry)> spaceEntries) async {
    final q = _query.trim();
    if (q.length < 2) return;
    final pdfs = [for (final item in spaceEntries) if (item.$2.extension.toUpperCase() == 'PDF') item];
    final epoch = ++_searchEpoch;
    setState(() {
      _searchingPdfs = true;
      _searchedPdfs = 0;
      _totalPdfs = pdfs.length;
      _pdfSearchQuery = q;
      _pdfMatches.clear();
    });
    for (var i = 0; i < pdfs.length; i++) {
      if (!mounted || epoch != _searchEpoch) return;
      final (place, entry) = pdfs[i];
      try {
        final (pages, _) = await widget.core.services.pdfSearch(place, entry.id, q, 0);
        if (!mounted || epoch != _searchEpoch) return;
        if (pages.isNotEmpty) {
          _pdfMatches['$place::${entry.id}'] = pages;
        }
      } catch (_) {}
      if (mounted && epoch == _searchEpoch) {
        setState(() => _searchedPdfs = i + 1);
      }
    }
    if (mounted && epoch == _searchEpoch) {
      setState(() => _searchingPdfs = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(valueListenable: Prefs.values, builder: (context, _, _) => ToolScaffold(
        title: t.categoryDocuments,
        subtitle: t.documentsSubtitle,
        scroll: false,
        actions: [ToolButton(icon: 'refresh', onTap: _refresh)],
        body: FutureBuilder(
          future: _catalog,
          builder: (context, snapshot) {
            final ready = snapshot.connectionState == ConnectionState.done;
            final catalog = ready ? snapshot.data : null;
            int? deviceCount;
            int? appCount;
            if (catalog != null) {
              var dev = 0, app = 0;
              for (final e in catalog.entries) {
                if (widget.core.inSpace(e.$1, 'app')) {
                  app++;
                } else {
                  dev++;
                }
              }
              deviceCount = dev;
              appCount = app;
            }
            Widget content;
            if (!ready) {
              content = const Center(child: CircularProgressIndicator());
            } else if (catalog == null) {
              content = EmptyState(
                icon: 'documentCat',
                title: t.documentsUnavailable,
                remark: t.commonRefreshList,
              );
            } else {
              final space = spaceOf('spaces.documents');
              final spaceEntries = [for (final e in catalog.entries) if (widget.core.inSpace(e.$1, space)) e];
              if (!_autoSwitchedSpace && space == 'device') {
                if (spaceEntries.isEmpty && (appCount ?? 0) > 0) {
                  _autoSwitchedSpace = true;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && spaceOf('spaces.documents') == 'device') {
                      Prefs.set('spaces.documents', 'app');
                    }
                  });
                } else if (spaceEntries.isNotEmpty) {
                  _autoSwitchedSpace = true;
                }
              }
              final q = _query.trim().toLowerCase();
              final entries = q.isEmpty
                  ? spaceEntries
                  : [
                      for (final item in spaceEntries)
                        if (item.$2.name.toLowerCase().contains(q) ||
                            (_pdfSearchQuery.toLowerCase() == q && _pdfMatches.containsKey('${item.$1}::${item.$2.id}')))
                          item,
                    ];
              final hasPdfs = spaceEntries.any((e) => e.$2.extension.toUpperCase() == 'PDF');
              content = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Glass2(
                        depth: 1,
                        radius: 14,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(children: [
                          RefIcon('search', size: 16, color: Palette.faint),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _queryCtrl,
                              style: ts(14),
                              cursorColor: Palette.accent,
                              textInputAction: TextInputAction.search,
                              onChanged: (v) {
                                setState(() {
                                  _query = v;
                                  if (v.trim().toLowerCase() != _pdfSearchQuery.toLowerCase()) {
                                    _pdfMatches.clear();
                                  }
                                });
                              },
                              onSubmitted: (_) {
                                if (hasPdfs && _query.trim().length >= 2) {
                                  _searchInsidePdfs(spaceEntries);
                                }
                              },
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: t.documentsSearchHint,
                                hintStyle: ts(13.5, color: Palette.faint),
                              ),
                            ),
                          ),
                          if (_query.isNotEmpty)
                            Pressable(
                              onTap: () {
                                _queryCtrl.clear();
                                _searchEpoch++;
                                setState(() {
                                  _query = '';
                                  _searchingPdfs = false;
                                  _pdfMatches.clear();
                                  _pdfSearchQuery = '';
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: RefIcon('x', size: 15, color: Palette.faint),
                              ),
                            ),
                        ]),
                      ),
                      if (hasPdfs && _query.trim().length >= 2) ...[
                        const SizedBox(height: 8),
                        if (_searchingPdfs)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(t.documentsSearchingPdfs(_searchedPdfs, _totalPdfs), style: ts(12, color: Palette.accent)),
                          )
                        else
                          GhostButton(
                            label: t.documentsSearchContentAction,
                            icon: 'search',
                            onTap: () => _searchInsidePdfs(spaceEntries),
                          ),
                      ],
                      const SizedBox(height: 10),
                      if (catalog.partial)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(t.documentsPartial, style: ts(12, color: Palette.faint)),
                        ),
                      if (entries.isEmpty)
                        EmptyState(
                          icon: 'documentCat',
                          title: q.isEmpty ? t.documentsNotFound : t.commonNothingFound,
                          remark: q.isNotEmpty
                              ? (hasPdfs ? t.documentsSearchContentAction : t.commonRefreshList)
                              : (space == 'app' ? t.documentsNoteRemark : t.documentsFromPlaces),
                        )
                      else
                        Expanded(
                          child: Glass2(
                            depth: 1,
                            radius: 20,
                            child: ListView.separated(
                              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                              itemCount: entries.length,
                              separatorBuilder: (_, _) => Container(
                                height: 1,
                                margin: const EdgeInsets.only(left: 60),
                                color: Palette.text.withValues(alpha: .08),
                              ),
                              itemBuilder: (context, i) {
                                final (place, entry) = entries[i];
                                final slash = entry.id.lastIndexOf('/');
                                final title = widget.core.placeTitleById(place);
                                final location = [?title, if (slash >= 0) entry.id.substring(0, slash)].join(' / ');
                                final hits = _pdfSearchQuery.toLowerCase() == q ? _pdfMatches['$place::${entry.id}'] : null;
                                final pagesText = hits != null && hits.isNotEmpty
                                    ? t.documentsMatchPages(hits.take(6).map((p) => '${p + 1}').join(', '))
                                    : null;
                                final sub = pagesText ?? (location.isEmpty ? entry.detail : location);
                                return GlassRow(
                                  icon: textExtensions.contains(entry.extension) ? 'edit' : 'documentCat',
                                  title: entry.name,
                                  subtitle: sub,
                                  tint: pagesText != null ? Palette.green : null,
                                  trailing: Pressable(
                                    onTap: () => showPlaceFileMenu(
                                      context,
                                      widget.core,
                                      place,
                                      entry,
                                      widget.notice,
                                      onChanged: _refresh,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: RefIcon('more', size: 18, color: Palette.faint),
                                    ),
                                  ),
                                  onTap: () => openFile(context, entry, widget.notice, core: widget.core, placeId: place),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SpaceSwitch(prefKey: 'spaces.documents', deviceCount: deviceCount, appCount: appCount),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: GhostButton(label: spaceOf('spaces.documents') == 'app' ? t.notesNew : t.textNew, icon: 'edit', onTap: _newText)),
                  const SizedBox(width: 8),
                  Expanded(child: GhostButton(label: t.documentsScanAction, icon: 'scan', onTap: _openScanner)),
                ]),
                const SizedBox(height: 10),
                Expanded(child: content),
              ],
            );
          },
        ),
      ));
}

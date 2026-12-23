import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/viewers/open_file.dart';
import 'package:paranoic/design/l10n.dart';

class LiveRecent extends StatefulWidget {
  const LiveRecent({super.key, required this.core, required this.notice});
  final LiveCore core;
  final ValueChanged<String> notice;

  @override
  State<LiveRecent> createState() => _LiveRecentState();
}

class _LiveRecentState extends State<LiveRecent> {
  late Future<List<(String, FileEntry)>> _files = widget.core.recentFiles();

  @override
  Widget build(BuildContext context) => ToolScaffold(title: t.recentTitle, body: ValueListenableBuilder(
    valueListenable: Prefs.values, builder: (context, _, _) {
      if (!Prefs.get<bool>('home.history')) {
        return EmptyState(icon: 'clock', title: t.recentOff, remark: t.recentOffRemark);
      }
      return FutureBuilder<List<(String, FileEntry)>>(future: _files, builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError) return EmptyState(icon: 'clock', title: t.recentUnavailable, remark: t.recentReopen);
        final files = snapshot.data ?? const <(String, FileEntry)>[];
        if (files.isEmpty) return EmptyState(icon: 'clock', title: t.recentEmpty, remark: t.recentEmptyRemark);
        return GlassList(children: [
          for (final (place, entry) in files)
            GlassRow(icon: fileCategoryIconName(entry.name), title: entry.name, subtitle: '${widget.core.placeTitleById(place) ?? ''} · ${entry.id}',
              onTap: () {
                openFile(context, entry, widget.notice, core: widget.core, placeId: place);
                setState(() => _files = widget.core.recentFiles());
              }),
        ]);
      });
    }));
}

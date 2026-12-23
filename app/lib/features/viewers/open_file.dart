import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/protection/encrypted_file.dart';
import 'package:paranoic/features/viewers/live_viewers.dart';
import 'package:paranoic/features/viewers/text_editor.dart';
import 'package:paranoic/design/l10n.dart';

/// Whether [openFile] shows such a file here, without another app.
bool opensInside(String ext) => ext == 'paranoic' || ext == 'pdf' || textExtensions.contains(ext) || photoExtensions.contains(ext) ||
    archiveExtensions.contains(ext) || videoExtensions.contains(ext) || audioExtensions.contains(ext) || officeExtensions.contains(ext);

/// The one place that decides how a file opens: photos fly into the photo viewer, everything else gets its own viewer.
/// Completes when the viewer closes.
Future<void> openFile(BuildContext context, FileEntry e, void Function(String) onNotice, {List<FileEntry> siblings = const [], required LiveCore core, String? placeId}) async {
  final place = placeId ?? core.where(e).$1;
  final ext = e.extension;
  if (ext == 'paranoic') {
    return openEncryptedFile(context, core, place, e.id, e.name, onNotice);
  }
  void remember() => core.rememberFile(place, e.id);
  if (textExtensions.contains(ext)) {
    final TextSource source;
    try {
      source = await core.openText(e, placeId: place);
    } catch (_) {
      return onNotice(t.openAsTextFailed(e.name));
    }
    if (!context.mounted) return;
    remember();
    return pushTool<void>(context, TextEditor(name: e.name, onNotice: onNotice, source: source));
  }
  if (photoExtensions.contains(ext)) {
    final photos = [for (final x in siblings.isEmpty ? [e] : siblings) if (!x.folder && photoExtensions.contains(x.extension)) x];
    remember();
    return Navigator.of(context).push<void>(PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) =>
        LivePhotoViewer(files: [for (final p in photos) core.fileOf(p, placeId: place)], start: photos.indexWhere((p) => p.id == e.id).clamp(0, photos.length - 1)),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child)));
  }
  if (ext == 'pdf') { remember(); return pushTool<void>(context, LivePdfViewer(file: core.fileOf(e, placeId: place))); }
  if (archiveExtensions.contains(ext)) { remember(); return pushTool<void>(context, LiveArchiveViewer(file: core.fileOf(e, placeId: place), onNotice: onNotice)); }
  if (videoExtensions.contains(ext)) {
    remember();
    final file = core.fileOf(e, placeId: place);
    return pushTool<void>(context, LiveMediaPlayer(name: e.name, video: true, open: file.openMedia, bytes: e.bytes, spot: file.readingSpot));
  }
  if (audioExtensions.contains(ext)) {
    remember();
    final file = core.fileOf(e, placeId: place);
    return openLiveAudio(context, name: e.name, open: file.openMedia, bytes: e.bytes, spot: file.readingSpot);
  }
  if (officeExtensions.contains(ext)) { remember(); return pushTool<void>(context, LiveOfficeViewer(file: core.fileOf(e, placeId: place))); }
  final ok = await core.openWith(e, placeId: place);
  onNotice(ok ? t.openingElsewhere : t.noAppForExtension(ext));
}

const archiveExtensions = {'zip', '7z'};

/// Files the text editor opens: plain text, Markdown, data and source code.
const textExtensions = {'txt', 'md', 'markdown', 'csv', 'tsv', 'json', 'log', 'xml', 'yaml', 'yml', 'ini', 'conf', 'cfg', 'toml',
  'kt', 'rs', 'dart', 'py', 'js', 'ts', 'html', 'css', 'sh', 'c', 'h', 'cpp', 'java', 'go', 'sql'};

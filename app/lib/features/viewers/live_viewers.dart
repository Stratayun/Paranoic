import 'package:paranoic/features/tasks/tasks_sheet.dart' show LongWork;
import 'package:paranoic/features/files/delete_flow.dart';
import 'package:paranoic/features/files/file_actions.dart' show toggleFavourites;
import 'package:paranoic/features/files/share_sheet.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:paranoic/core/image_header.dart';
import 'package:paranoic/core/core.dart' show TextSource;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/core/reading_places.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/photo/live_photo_editor.dart';
import 'package:paranoic/features/photo/photo_viewer.dart' show photoFlightShuttle;
import 'package:paranoic/features/tools/doc_metadata.dart';
import 'package:paranoic/features/tools/live_scanner.dart' show showOcrTextSheet;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/features/viewers/sheet_editor.dart';
import 'package:paranoic/features/viewers/text_editor.dart';
import 'package:paranoic/features/viewers/zoom_bar.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show closeAtLock, evictProtectedImage, mediaPlaying, registerProtectedImage, secretsLocked;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/local_image.dart';
import 'package:paranoic/services/media_tools.dart';
import 'package:paranoic/design/l10n.dart';

part 'photo_viewer.dart';
part 'pdf_viewer.dart';
part 'archive_view_screen.dart';
part 'office_viewer.dart';
part 'media_player.dart';

/// A file the viewers read through the core: decoding happens only in the isolated document worker, and
/// the viewers get PNG pages, entries and text. A file of a place ([PlaceFile]) or of an open vault.
abstract class LiveFile {
  const LiveFile();
  String get name;
  /// Unique among open files: the photo flight and caches key on it.
  String get id;
  /// Where reading stopped may be kept only for ordinary files; null for anything decrypted, so it leaves no trace.
  ReadingSpot? get readingSpot => null;
  /// The file's size and first bytes, for a picture's real dimensions; null when not readable this way.
  Future<(int, Uint8List)?> head(int len) async => null;
  Future<Uint8List> imagePng(int side);
  Future<(int, Uint8List)> pdfPage(int page, int width);
  Future<List<int>> pdfSearch(String query);
  Future<void> pdfClose();
  Future<OfficeDoc> officeOpen();
  Future<MediaSource> openMedia();
}

class PlaceFile extends LiveFile {
  const PlaceFile(this.services, this.placeId, this.path, this.name);
  final CoreServices services;
  final String placeId, path;
  @override
  final String name;
  String get parent => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
  @override
  String get id => '$placeId/$path';
  @override
  ReadingSpot? get readingSpot => OpenedFiles.isOpenedCopy(path) ? null : (placeId, path);
  @override
  Future<(int, Uint8List)?> head(int len) => services.readHead(placeId, path, len);

  @override
  Future<Uint8List> imagePng(int side) => services.imagePng(placeId, path, side);
  @override
  Future<(int, Uint8List)> pdfPage(int page, int width) => services.pdfPage(placeId, path, page, width);
  @override
  Future<List<int>> pdfSearch(String query) async => (await services.pdfSearch(placeId, path, query, 0)).$1;
  @override
  Future<void> pdfClose() => services.pdfClose();
  @override
  Future<OfficeDoc> officeOpen() => services.officeOpen(placeId, path);
  @override
  Future<MediaSource> openMedia() => services.openMedia(placeId, path);
}

/// A photo, video or audio file found for the Media screen.
class MediaFile {
  const MediaFile(this.file, {required this.place, required this.bytes, required this.modifiedMs});
  final PlaceFile file;
  final String place;
  final int bytes, modifiedMs;
  String get extension => file.name.contains('.') ? file.name.substring(file.name.lastIndexOf('.') + 1).toLowerCase() : '';
  bool get photo => hasPhotoPreview || const {'heic', 'heif', 'avif'}.contains(extension);
  bool get hasPhotoPreview => photoExtensions.contains(extension);
  bool get video => videoExtensions.contains(extension);
  bool get audio => audioExtensions.contains(extension);
  /// The folder it is in, for albums.
  String get folder => file.parent.isEmpty ? place : file.parent.split('/').last;
}

const photoExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'};
const officeExtensions = {'docx', 'odt', 'xlsx', 'ods', 'epub', 'fb2'};

String _size(int bytes) => bytes < 1024 ? t.sizeBytes(bytes) : bytes < 1 << 20 ? t.sizeKb((bytes / 1024).toStringAsFixed(0))
    : bytes < 1 << 30 ? t.sizeMb((bytes / (1 << 20)).toStringAsFixed(1).replaceAll('.', ','))
    : t.sizeGb((bytes / (1 << 30)).toStringAsFixed(1).replaceAll('.', ','));

Widget _failure(String text) => Padding(padding: const EdgeInsets.all(24),
    child: Text(text, textAlign: TextAlign.center, style: ts(13, color: Palette.faint)));

String get _unavailable => t.viewerOpenDocFailed;

// ------------------------------------------------------------------ photos

/// What a viewer can do with a file of a place: open with another app, favourite, clean copy,
/// encrypt with a password (age), move to the trash. All through the core; nothing leaves the device unasked.
void placeFileActions(BuildContext context, PlaceFile f, {VoidCallback? onDeleted}) => showGlassSheet<void>(context, title: f.name, body: (sheet) {
      void close() => Navigator.of(sheet).pop();
      final ext = f.name.contains('.') ? f.name.substring(f.name.lastIndexOf('.') + 1).toLowerCase() : '';
      final isPhoto = photoExtensions.contains(ext);
      final isVideo = videoExtensions.contains(ext);
      return GlassList(children: [
        if (LiveCore.active case final core?) ...[
          GlassRow(icon: 'share', title: t.fileShare, onTap: () {
            close();
            showShareSheet(context, core, notify, [(f.placeId, f.path)]);
          }),
          GlassRow(icon: 'vaultfolder', title: t.toEncryptedFolder, tint: Palette.green, onTap: () {
            close();
            unawaited(addToEncryptedFolder(context, core, notify, [(f.placeId, f.path)]));
          }),
          GlassRow(
            icon: 'star',
            title: core.isFavourite(f.placeId, f.path) ? t.filesRemoveFromFavorites : t.viewerAddToFavorites,
            tint: core.isFavourite(f.placeId, f.path) ? Palette.sand : null,
            onTap: () {
              close();
              unawaited(toggleFavourites(core, [(f.placeId, f.path)], notify));
            },
          ),
        ],
        GlassRow(icon: 'expand', title: t.fileOpenWith, subtitle: t.viewerOtherAppSub, onTap: () {
          close();
          f.services.openWith(f.placeId, f.path).then((ok) => notify(ok ? t.openingElsewhere : t.filesNoAppForFile));
        }),
        if (MediaTools.supported && (isPhoto || isVideo))
          GlassRow(
            icon: 'shield',
            title: t.viewerCleanCopyTitle,
            subtitle: t.viewerCleanCopySub,
            onTap: () async {
              close();
              notify(t.viewerCreatingCleanCopy);
              try {
                final saved = isPhoto
                    ? await MediaTools.stripPhotoMetadata(f.services, f.placeId, f.path)
                    : await MediaTools.stripVideoMetadata(f.services, f.placeId, f.path);
                Haptics.success();
                unawaited(LiveCore.active?.refreshMedia());
                notify(t.viewerCleanCopySaved(saved));
              } catch (e, st) {
                Haptics.error();
                notifyError(layer: 'media', code: 'EXIF_STRIP_FAIL', summary: t.viewerStripMetaFailed, error: e, stack: st);
              }
            },
          ),
        GlassRow(icon: 'trash', title: t.commonDelete, tint: Palette.red, onTap: () async {
          close();
          final core = LiveCore.active;
          if (core == null) return;
          try {
            if (await deleteItems(context, core, [(place: f.placeId, path: f.path, folder: false)])) {
              onDeleted?.call();
              notify(t.filesDeletedItem(f.name));
            }
          } catch (e, st) {
            notifyError(layer: 'media', code: 'PHOTO_DELETE_FAIL', summary: t.filesDeleteIncomplete, error: e, stack: st);
          }
        }),
      ]);
    });

// ------------------------------------------------------------------ PDF

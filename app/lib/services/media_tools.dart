
import 'dart:typed_data';

import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

/// Platform-backed non-destructive media transformations for ordinary shared-storage files:
/// stripping metadata, photo crop/rotate/mirror/brightness copies, lossless video trim, and
/// exporting annotated PDF copies from isolated-worker page PNGs.
class MediaTools {
  static MediaEditor? get _editor => Device.current.mediaEditor;

  static bool get supported => _editor != null;

  static Future<String?> resolvePath(CoreServices services, String placeId, String relPath) async {
    final root = await services.placeRoot(placeId);
    if (root == null || root.isEmpty) return null;
    final cleanRoot = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    final cleanRel = relPath.startsWith('/') ? relPath.substring(1) : relPath;
    return cleanRel.isEmpty ? cleanRoot : '$cleanRoot/$cleanRel';
  }

  /// Creates a metadata-free copy (`<name>_clean.<ext>`) next to an ordinary photo.
  static Future<String> stripPhotoMetadata(CoreServices services, String placeId, String relPath) async {
    final editor = _editor ?? (throw UnsupportedError('unavailable'));
    final abs = await resolvePath(services, placeId, relPath);
    if (abs == null) throw StateError('unavailable');
    return editor.stripPhotoMetadata(abs);
  }

  /// Reads EXIF tags (camera, date, author, description, gps) of an ordinary photo.
  static Future<Map<String, String>> readPhotoMetadata(CoreServices services, String placeId, String relPath) async {
    final editor = _editor;
    if (editor == null) return const {};
    final abs = await resolvePath(services, placeId, relPath);
    if (abs == null) return const {};
    return editor.readPhotoMetadata(abs);
  }

  /// Creates a clean JPEG copy with custom EXIF metadata (author, description, date, place) and no original GPS/camera fingerprint.
  static Future<String> writePhotoMetadata(
    CoreServices services,
    String placeId,
    String relPath, {
    required String author,
    required String description,
    required String dateTime,
    String place = '',
  }) async {
    final editor = _editor ?? (throw UnsupportedError('unavailable'));
    final abs = await resolvePath(services, placeId, relPath);
    if (abs == null) throw StateError('unavailable');
    return editor.writePhotoMetadata(abs, author: author, description: description, dateTime: dateTime, place: place);
  }

  /// Creates an edited photo copy (or atomically replaces the original when [replaceOriginal] is true).
  static Future<String> editPhoto(
    CoreServices services,
    String placeId,
    String relPath, {
    required double aspectRatio,
    required int quarterTurns,
    required bool mirror,
    required double brightness,
    int maxSide = 0,
    int quality = 92,
    bool stripMetadata = true,
    bool replaceOriginal = false,
  }) async {
    final editor = _editor ?? (throw UnsupportedError('unavailable'));
    final abs = await resolvePath(services, placeId, relPath);
    if (abs == null) throw StateError('unavailable');
    return editor.editPhoto(
      abs,
      aspectRatio: aspectRatio,
      quarterTurns: quarterTurns,
      mirror: mirror,
      brightness: brightness,
      maxSide: maxSide,
      quality: quality,
      stripMetadata: stripMetadata,
      replaceOriginal: replaceOriginal,
    );
  }

  /// Losslessly trims a video (or strips GPS/container metadata when [endMs] < 0) into a sibling MP4.
  static Future<String> trimOrCleanVideo(
    String absPath, {
    int startMs = 0,
    int endMs = -1,
    required String suffix,
  }) async {
    final editor = _editor ?? (throw UnsupportedError('unavailable'));
    return editor.trimVideo(absPath, startMs: startMs, endMs: endMs, suffix: suffix);
  }

  /// Convenience wrapper resolving a [placeId]/[relPath] video for metadata-clean remux.
  static Future<String> stripVideoMetadata(CoreServices services, String placeId, String relPath) async {
    final abs = await resolvePath(services, placeId, relPath);
    if (abs == null) throw StateError('unavailable');
    return trimOrCleanVideo(abs, startMs: 0, endMs: -1, suffix: 'clean');
  }

  /// Exports an annotated/reordered PDF copy (`<name>_правка.pdf`) next to the original PDF.
  /// Page PNGs come strictly from the isolated PDFium worker.
  static Future<String> exportAnnotatedPdf(
    CoreServices services,
    String placeId,
    String relPath,
    List<PdfExportPage> pages,
  ) async {
    final editor = _editor ?? (throw UnsupportedError('unavailable'));
    final abs = await resolvePath(services, placeId, relPath);
    if (abs == null) throw StateError('unavailable');
    final payload = <Map<String, Object?>>[
      for (final p in pages)
        {
          'png': p.png,
          'strokes': [
            for (final s in p.strokes) {'tool': s.tool, 'points': s.points},
          ],
          'notes': [
            for (final n in p.notes) {'x': n.x, 'y': n.y, 'text': n.text},
          ],
        },
    ];
    return editor.exportAnnotatedPdf(abs, payload);
  }
}

class PdfExportStroke {
  const PdfExportStroke(this.tool, this.points);
  final String tool;
  /// Flat [x0, y0, x1, y1, ...] normalized to [0..1] page coordinates.
  final List<double> points;
}

class PdfExportNote {
  const PdfExportNote(this.x, this.y, this.text);
  final double x, y;
  final String text;
}

class PdfExportPage {
  const PdfExportPage({required this.png, required this.strokes, required this.notes});
  final Uint8List png;
  final List<PdfExportStroke> strokes;
  final List<PdfExportNote> notes;
}

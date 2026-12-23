import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';

enum FileCategory {
  audio,
  video,
  image,
  archive,
  apk,
  package,
  encrypted,
  pdf,
  doc,
  sheet,
  slide,
  book,
  markdown,
  code,
  text,
  other,
}

const _audioExt = {'mp3', 'wav', 'flac', 'ogg', 'opus', 'm4a', 'aac', 'wma', 'amr', 'aiff', 'mid', 'midi', 'oga', 'mka'};
const _videoExt = {'mp4', 'mkv', 'webm', 'mov', 'avi', '3gp', 'm4v', 'flv', 'wmv', 'ts', 'mts', 'mpeg', 'mpg'};
const _imageExt = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'avif', 'bmp', 'svg', 'ico', 'tiff', 'tif', 'dng', 'raw', 'jxl'};
const _archiveExt = {'zip', '7z', 'rar', 'tar', 'gz', 'tgz', 'bz2', 'xz', 'zst', 'iso', 'cab', 'lz4', 'jar'};
const _apkExt = {'apk', 'apks', 'xapk', 'aab'};
const _pkgExt = {'deb', 'rpm', 'exe', 'msi', 'dmg', 'pkg', 'appimage', 'bin', 'so', 'dll', 'wasm'};
const _encExt = {'age', 'gpg', 'pgp', 'asc', 'enc', 'kdbx', 'pem', 'crt', 'cer', 'key', 'p12', 'pfx', 'paranoic', 'cryptomator'};
const _docExt = {'doc', 'docx', 'odt', 'rtf', 'pages'};
const _sheetExt = {'xls', 'xlsx', 'ods', 'csv', 'tsv'};
const _slideExt = {'ppt', 'pptx', 'odp'};
const _bookExt = {'epub', 'fb2', 'mobi', 'azw3', 'djvu', 'cbz', 'cbr'};
const _mdExt = {'md', 'markdown', 'mdx', 'rst'};
const _codeExt = {
  'dart', 'rs', 'kt', 'kts', 'java', 'py', 'js', 'mjs', 'cjs', 'ts', 'tsx', 'jsx',
  'c', 'cc', 'cpp', 'h', 'hpp', 'cs', 'go', 'swift', 'rb', 'php', 'lua', 'r',
  'sh', 'bash', 'zsh', 'fish', 'ps1', 'bat', 'cmd',
  'json', 'jsonc', 'yaml', 'yml', 'toml', 'xml', 'html', 'htm', 'css', 'scss', 'sass', 'less',
  'sql', 'ini', 'cfg', 'conf', 'gradle', 'properties', 'env', 'lock', 'makefile',
};
const _textExt = {'txt', 'log', 'nfo', 'srt', 'vtt', 'sub', 'ass', 'tex'};

String fileExtensionOf(String name) {
  final slash = name.lastIndexOf('/');
  final base = slash >= 0 ? name.substring(slash + 1) : name;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return '';
  return base.substring(dot + 1).toLowerCase();
}

FileCategory fileCategoryForExt(String ext) {
  final e = ext.toLowerCase();
  if (e.isEmpty) return FileCategory.other;
  if (_audioExt.contains(e)) return FileCategory.audio;
  if (_videoExt.contains(e)) return FileCategory.video;
  if (_imageExt.contains(e)) return FileCategory.image;
  if (_archiveExt.contains(e)) return FileCategory.archive;
  if (_apkExt.contains(e)) return FileCategory.apk;
  if (_pkgExt.contains(e)) return FileCategory.package;
  if (_encExt.contains(e)) return FileCategory.encrypted;
  if (e == 'pdf') return FileCategory.pdf;
  if (_docExt.contains(e)) return FileCategory.doc;
  if (_sheetExt.contains(e)) return FileCategory.sheet;
  if (_slideExt.contains(e)) return FileCategory.slide;
  if (_bookExt.contains(e)) return FileCategory.book;
  if (_mdExt.contains(e)) return FileCategory.markdown;
  if (_codeExt.contains(e)) return FileCategory.code;
  if (_textExt.contains(e)) return FileCategory.text;
  return FileCategory.other;
}

Color fileCategoryColor(FileCategory cat) => switch (cat) {
      FileCategory.audio => const Color(0xFFD5B9A4),
      FileCategory.video => const Color(0xFFA1C2D6),
      FileCategory.image => const Color(0xFFA4C4AE),
      FileCategory.archive => const Color(0xFFD1B78D),
      FileCategory.apk => const Color(0xFF9CD4A8),
      FileCategory.package => const Color(0xFFB5B9D6),
      FileCategory.encrypted => const Color(0xFFA7C6E8),
      FileCategory.pdf => const Color(0xFFD3A2A0),
      FileCategory.doc => const Color(0xFFA1C2D6),
      FileCategory.sheet => const Color(0xFF9CC9AE),
      FileCategory.slide => const Color(0xFFDCA68E),
      FileCategory.book => const Color(0xFFBFB0DF),
      FileCategory.markdown => const Color(0xFFB4C5D4),
      FileCategory.code => const Color(0xFFB3C2D6),
      FileCategory.text => const Color(0xFFB9BEC8),
      FileCategory.other => const Color(0xFFB9BEC8),
    };

/// Matching RefIcon name for compact rows (Safe, Vaults, Archives, Picker, Recent).
String fileCategoryIconName(String name) => switch (fileCategoryForExt(fileExtensionOf(name))) {
      FileCategory.audio => 'audioCat',
      FileCategory.video => 'videoCat',
      FileCategory.image => 'images',
      FileCategory.archive => 'archiveCat',
      FileCategory.apk => 'downloadCat',
      FileCategory.package => 'archive',
      FileCategory.encrypted => 'lock',
      FileCategory.code => 'codeeditor',
      FileCategory.markdown => 'edit',
      FileCategory.book => 'bookmark',
      _ => 'documentCat',
    };

/// Crisp vector file-type icon matching the 30×36 page-with-badge style for ANY extension.
class FileFormatBadge extends StatelessWidget {
  const FileFormatBadge({super.key, required this.extension, this.size = 42, this.colored});
  final String extension;
  final double size;
  final bool? colored;

  @override
  Widget build(BuildContext context) {
    final ext = extension.trim().toLowerCase();
    final cat = fileCategoryForExt(ext);
    final useColor = colored ?? Prefs.get<bool>('look.formatColor');
    final color = useColor ? fileCategoryColor(cat) : Palette.text;
    final raw = ext.isEmpty ? 'FILE' : ext.toUpperCase();
    final label = raw.length <= 4 ? raw : raw.substring(0, 4);
    return SizedBox(
      width: size,
      height: size * 1.2,
      child: CustomPaint(
        painter: _FileFormatPainter(category: cat, label: label, color: color),
      ),
    );
  }
}

class _FileFormatPainter extends CustomPainter {
  const _FileFormatPainter({required this.category, required this.label, required this.color});
  final FileCategory category;
  final String label;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 30.0;
    final sy = size.height / 36.0;
    final s = math.min(sx, sy);
    final ox = (size.width - 30.0 * s) / 2;
    final oy = (size.height - 36.0 * s) / 2;

    canvas.save();
    canvas.translate(ox, oy);
    canvas.scale(s, s);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPage = Paint()
      ..color = color.withValues(alpha: .10)
      ..style = PaintingStyle.fill;

    // Folded document outline (2..28 horizontally, 2..28 vertically).
    final page = Path()
      ..moveTo(6.2, 2.6)
      ..lineTo(18.6, 2.6)
      ..lineTo(24.2, 8.2)
      ..lineTo(24.2, 26.2)
      ..lineTo(6.2, 26.2)
      ..close();
    canvas.drawPath(page, fillPage);
    canvas.drawPath(page, stroke);

    // Fold corner.
    final fold = Path()
      ..moveTo(18.6, 2.6)
      ..lineTo(18.6, 8.2)
      ..lineTo(24.2, 8.2);
    canvas.drawPath(fold, stroke);

    // Category inner glyph centered around (15.2, 15.8).
    _drawGlyph(canvas, stroke, color);

    // Bottom extension pill.
    final pill = RRect.fromRectAndRadius(const Rect.fromLTWH(2.0, 25.0, 26.0, 9.2), const Radius.circular(3.0));
    canvas.drawRRect(pill, Paint()..color = color.withValues(alpha: .20));

    final fontSize = label.length <= 3 ? 5.3 : 4.55;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: label.length >= 4 ? -0.15 : 0.2,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 25.0);
    tp.paint(canvas, Offset(15.0 - tp.width / 2, 29.6 - tp.height / 2));

    canvas.restore();
  }

  void _drawGlyph(Canvas canvas, Paint stroke, Color color) {
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final thin = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (category) {
      case FileCategory.audio:
        // Beamed music note.
        final p = Path()
          ..moveTo(13.2, 19.4)
          ..lineTo(13.2, 12.6)
          ..lineTo(19.6, 11.4)
          ..lineTo(19.6, 18.2)
          ..moveTo(13.2, 15.4)
          ..lineTo(19.6, 14.2);
        canvas.drawPath(p, thin);
        canvas.drawOval(const Rect.fromLTWH(9.6, 18.0, 3.8, 2.8), thin);
        canvas.drawOval(const Rect.fromLTWH(16.0, 16.8, 3.8, 2.8), thin);

      case FileCategory.video:
        // Crisp play triangle.
        final tri = Path()
          ..moveTo(12.2, 11.4)
          ..lineTo(19.6, 15.7)
          ..lineTo(12.2, 20.0)
          ..close();
        canvas.drawPath(tri, Paint()..color = color.withValues(alpha: .22));
        canvas.drawPath(tri, thin);

      case FileCategory.image:
        // Sun + mountain silhouette.
        canvas.drawCircle(const Offset(11.6, 12.4), 1.6, thin);
        final mt = Path()
          ..moveTo(9.2, 20.2)
          ..lineTo(13.0, 15.6)
          ..lineTo(15.6, 18.2)
          ..lineTo(18.0, 14.8)
          ..lineTo(21.2, 20.2);
        canvas.drawPath(mt, thin);

      case FileCategory.archive:
        // Zipper teeth + puller.
        for (final y in const [9.4, 11.6, 13.8]) {
          canvas.drawLine(Offset(13.9, y), Offset(16.5, y), thin);
        }
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(13.1, 16.0, 4.2, 4.4), const Radius.circular(1.0)), thin);

      case FileCategory.apk:
        // Friendly Android dome head + antennae + eyes.
        final head = Path()
          ..moveTo(10.0, 19.2)
          ..arcToPoint(const Offset(20.4, 19.2), radius: const Radius.circular(5.2))
          ..close();
        canvas.drawPath(head, Paint()..color = color.withValues(alpha: .16));
        canvas.drawPath(head, thin);
        canvas.drawLine(const Offset(12.6, 14.4), const Offset(11.1, 11.8), thin);
        canvas.drawLine(const Offset(17.8, 14.4), const Offset(19.3, 11.8), thin);
        canvas.drawCircle(const Offset(13.4, 16.8), 0.85, fill);
        canvas.drawCircle(const Offset(17.0, 16.8), 0.85, fill);

      case FileCategory.package:
        // 3D cube.
        final hex = Path()
          ..moveTo(15.2, 10.6)
          ..lineTo(20.0, 13.2)
          ..lineTo(20.0, 18.4)
          ..lineTo(15.2, 21.0)
          ..lineTo(10.4, 18.4)
          ..lineTo(10.4, 13.2)
          ..close();
        canvas.drawPath(hex, thin);
        canvas.drawLine(const Offset(10.4, 13.2), const Offset(15.2, 15.8), thin);
        canvas.drawLine(const Offset(20.0, 13.2), const Offset(15.2, 15.8), thin);
        canvas.drawLine(const Offset(15.2, 15.8), const Offset(15.2, 21.0), thin);

      case FileCategory.encrypted:
        // Padlock body + shackle.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(11.0, 14.8, 8.4, 5.8), const Radius.circular(1.4)), thin);
        final shackle = Path()
          ..moveTo(12.8, 14.8)
          ..lineTo(12.8, 13.0)
          ..arcToPoint(const Offset(17.6, 13.0), radius: const Radius.circular(2.4))
          ..lineTo(17.6, 14.8);
        canvas.drawPath(shackle, thin);
        canvas.drawCircle(const Offset(15.2, 17.6), 0.9, fill);

      case FileCategory.pdf:
        // Classic PDF clover/ribbon strokes.
        final p = Path()
          ..moveTo(10.4, 19.6)
          ..cubicTo(12.4, 16.2, 14.0, 12.2, 15.0, 11.4)
          ..cubicTo(16.0, 12.2, 16.4, 16.4, 19.8, 18.2)
          ..moveTo(11.0, 17.4)
          ..quadraticBezierTo(15.4, 15.6, 19.8, 16.8);
        canvas.drawPath(p, thin);

      case FileCategory.doc:
        // Document text lines.
        canvas.drawLine(const Offset(9.8, 12.2), const Offset(17.2, 12.2), thin);
        canvas.drawLine(const Offset(9.8, 15.4), const Offset(20.4, 15.4), thin);
        canvas.drawLine(const Offset(9.8, 18.6), const Offset(18.6, 18.6), thin);

      case FileCategory.sheet:
        // 2×2 spreadsheet grid.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(10.0, 11.4, 10.4, 8.8), const Radius.circular(1.2)), thin);
        canvas.drawLine(const Offset(10.0, 15.8), const Offset(20.4, 15.8), thin);
        canvas.drawLine(const Offset(15.2, 11.4), const Offset(15.2, 20.2), thin);

      case FileCategory.slide:
        // Presentation screen + stand.
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(9.8, 11.6, 10.8, 6.8), const Radius.circular(1.2)), thin);
        canvas.drawLine(const Offset(15.2, 18.4), const Offset(15.2, 20.6), thin);
        canvas.drawLine(const Offset(12.6, 20.6), const Offset(17.8, 20.6), thin);

      case FileCategory.book:
        // Open book pages.
        final b = Path()
          ..moveTo(15.2, 12.6)
          ..quadraticBezierTo(12.4, 11.2, 9.6, 12.4)
          ..lineTo(9.6, 19.6)
          ..quadraticBezierTo(12.4, 18.4, 15.2, 19.8)
          ..quadraticBezierTo(18.0, 18.4, 20.8, 19.6)
          ..lineTo(20.8, 12.4)
          ..quadraticBezierTo(18.0, 11.2, 15.2, 12.6)
          ..lineTo(15.2, 19.8);
        canvas.drawPath(b, thin);

      case FileCategory.markdown:
        // Bold M + down arrow hint.
        final m = Path()
          ..moveTo(9.8, 19.6)
          ..lineTo(9.8, 12.4)
          ..lineTo(13.2, 16.0)
          ..lineTo(16.6, 12.4)
          ..lineTo(16.6, 19.6);
        canvas.drawPath(m, thin);
        canvas.drawLine(const Offset(19.6, 12.6), const Offset(19.6, 19.2), thin);
        final arr = Path()
          ..moveTo(18.0, 17.6)
          ..lineTo(19.6, 19.4)
          ..lineTo(21.2, 17.6);
        canvas.drawPath(arr, thin);

      case FileCategory.code:
        // </> brackets.
        final c = Path()
          ..moveTo(12.0, 12.8)
          ..lineTo(9.2, 15.8)
          ..lineTo(12.0, 18.8)
          ..moveTo(18.4, 12.8)
          ..lineTo(21.2, 15.8)
          ..lineTo(18.4, 18.8)
          ..moveTo(16.2, 11.8)
          ..lineTo(14.2, 19.8);
        canvas.drawPath(c, thin);

      case FileCategory.text:
        // Clean plain text lines (short + long + medium).
        canvas.drawLine(const Offset(10.0, 12.6), const Offset(16.4, 12.6), thin);
        canvas.drawLine(const Offset(10.0, 15.8), const Offset(20.2, 15.8), thin);
        canvas.drawLine(const Offset(10.0, 19.0), const Offset(17.8, 19.0), thin);

      case FileCategory.other:
        // Minimal neutral file emblem.
        canvas.drawLine(const Offset(10.4, 14.4), const Offset(19.8, 14.4), thin);
        canvas.drawLine(const Offset(10.4, 17.8), const Offset(16.6, 17.8), thin);
        canvas.drawCircle(const Offset(19.2, 17.8), 0.9, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _FileFormatPainter oldDelegate) =>
      oldDelegate.category != category || oldDelegate.label != label || oldDelegate.color != color;
}

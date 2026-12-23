import 'dart:typed_data';

/// Width and height of a picture read from its first bytes (JPEG, PNG, GIF, WebP, BMP), as it is shown: a JPEG
/// turned by its EXIF orientation reports the turned size. Null when the header is not understood.
(int, int)? imageSize(Uint8List b) {
  int be16(int i) => (b[i] << 8) | b[i + 1];
  int le16(int i) => b[i] | (b[i + 1] << 8);
  int be32(int i) => (be16(i) << 16) | be16(i + 2);
  int le32(int i) => le16(i) | (le16(i + 2) << 16);
  try {
    if (b.length >= 24 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return (be32(16), be32(20));
    if (b.length >= 10 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return (le16(6), le16(8));
    if (b.length >= 26 && b[0] == 0x42 && b[1] == 0x4D) {
      final h = le32(22).toSigned(32);
      return (le32(18).toSigned(32).abs(), h.abs());
    }
    if (b.length >= 30 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45) {
      final chunk = String.fromCharCodes(b.sublist(12, 16));
      if (chunk == 'VP8 ') return (le16(26) & 0x3FFF, le16(28) & 0x3FFF);
      if (chunk == 'VP8L') {
        final bits = le32(21);
        return ((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1);
      }
      if (chunk == 'VP8X') return ((b[24] | (b[25] << 8) | (b[26] << 16)) + 1, (b[27] | (b[28] << 8) | (b[29] << 16)) + 1);
      return null;
    }
    if (b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
      var i = 2, turned = false;
      while (i + 9 < b.length) {
        if (b[i] != 0xFF) { i++; continue; }
        final marker = b[i + 1];
        if (marker == 0xFF) { i++; continue; }
        if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) { i += 2; continue; }
        final length = be16(i + 2);
        if (marker == 0xE1 && i + 10 < b.length && String.fromCharCodes(b.sublist(i + 4, i + 8)) == 'Exif') {
          turned = _exifTurned(b, i + 10, i + 2 + length);
        }
        if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
          final h = be16(i + 5), w = be16(i + 7);
          return turned ? (h, w) : (w, h);
        }
        i += 2 + length;
      }
    }
  } catch (_) {}
  return null;
}

/// True when the EXIF orientation (5–8) puts the picture on its side.
bool _exifTurned(Uint8List b, int tiff, int end) {
  if (tiff + 8 > b.length) return false;
  final little = b[tiff] == 0x49;
  int u16(int i) => little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1];
  int u32(int i) => little ? u16(i) | (u16(i + 2) << 16) : (u16(i) << 16) | u16(i + 2);
  final ifd = tiff + u32(tiff + 4);
  if (ifd + 2 > b.length) return false;
  final count = u16(ifd);
  for (var k = 0; k < count; k++) {
    final e = ifd + 2 + k * 12;
    if (e + 10 > b.length || e + 10 > end) return false;
    if (u16(e) == 0x0112) return u16(e + 8) >= 5 && u16(e + 8) <= 8;
  }
  return false;
}

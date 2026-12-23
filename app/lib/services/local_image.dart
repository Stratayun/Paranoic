import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// The largest picture file that is read into memory, as in the core (`ImageLimits`). A damaged, renamed or planted
/// file of several gigabytes gets the format's icon; without a limit it took all memory and closed the app.
const localImageMaxBytes = 128 << 20;

/// Why a picture is not shown; named as the core's errors, so that screens find the words by the name.
enum LocalImageError implements Exception { limit }

/// Hardware-accelerated image provider for an ordinary local file on device (never vaults).
/// Caps the decoded GPU texture to [maxSide] while preserving aspect ratio.
ImageProvider? localFileImageProvider(String path, {int? maxSide}) {
  if (path.isEmpty) return null;
  final base = LimitedFileImage(File(path));
  if (maxSide == null || maxSide <= 0) return base;
  return ResizeImage(base, width: maxSide, height: maxSide, policy: ResizeImagePolicy.fit);
}

/// A [FileImage] that looks at the file's size before reading it.
class LimitedFileImage extends FileImage {
  const LimitedFileImage(super.file);

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) => MultiFrameImageStreamCompleter(
        codec: _open(key, decode),
        scale: key.scale,
        debugLabel: key.file.path,
      );

  Future<ui.Codec> _open(FileImage key, ImageDecoderCallback decode) async {
    if (await key.file.length() > localImageMaxBytes) throw LocalImageError.limit;
    return decode(await ui.ImmutableBuffer.fromFilePath(key.file.path));
  }
}

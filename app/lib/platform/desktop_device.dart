import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'package:paranoic/platform/device.dart';

/// Linux and Windows. Files open in the system's own app; the phone-only capabilities are absent here,
/// and the screens say so instead of pretending.
class DesktopDevice extends Device implements TextRecognizer, RemovableDriveControl {
  DesktopDevice({required this.windows});

  final bool windows;

  @override
  String get name => windows ? 'windows' : 'linux';

  @override
  bool get hasCamera => false;

  @override
  StorageAccess? get storageAccess => null;
  @override
  MediaLibrary? get mediaLibrary => null;
  @override
  MediaEditor? get mediaEditor => null;
  @override
  Fingerprint? get fingerprint => null;
  @override
  ScreenGuard? get screenGuard => null;
  @override
  SystemInsights? get insights => null;
  @override
  ShadeNotice? get shadeNotice => null;
  @override
  TextRecognizer get ocr => this;
  @override
  RemovableDriveControl get removableDrives => this;

  @override
  Future<RemovableDriveSession?> inspectDrive(String rootPath) async {
    final normalized = rootPath.replaceAll('\\', '/');
    final looksRemovable = windows
        ? RegExp(r'^[D-Z]:/?$', caseSensitive: false).hasMatch(normalized)
        : normalized.startsWith('/media/') || normalized.startsWith('/run/media/') || normalized.startsWith('/mnt/');
    if (!looksRemovable) return null;
    final dir = Directory(rootPath);
    if (!await dir.exists()) return null;
    final stat = await dir.stat();
    return RemovableDriveSession(
      rootPath: rootPath,
      sessionId: 'desktop|$normalized|${stat.modified.millisecondsSinceEpoch}',
    );
  }

  @override
  Future<bool> syncDrive(String rootPath) async {
    if (windows) return true;
    try {
      final res = await Process.run('sync', [rootPath]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<EjectOutcome> ejectDrive(String rootPath) async {
    final synced = await syncDrive(rootPath);
    if (!synced) return EjectOutcome.failed;
    if (windows) return EjectOutcome.needsSystemConfirm;
    try {
      final find = await Process.run('findmnt', ['-n', '-o', 'SOURCE', '--target', rootPath]);
      final dev = (find.stdout as String).trim();
      if (find.exitCode == 0 && dev.startsWith('/dev/')) {
        final unmount = await Process.run('udisksctl', ['unmount', '-b', dev]);
        if (unmount.exitCode == 0) {
          await Process.run('udisksctl', ['power-off', '-b', dev]);
          return EjectOutcome.ejected;
        }
      }
      final gio = await Process.run('gio', ['mount', '-u', rootPath]);
      if (gio.exitCode == 0) return EjectOutcome.ejected;
      return EjectOutcome.failed;
    } catch (_) {
      return EjectOutcome.failed;
    }
  }

  @override
  Future<bool> openSystemFormat(String rootPath) async {
    if (windows) return false;
    try {
      final proc = await Process.start('gnome-disks', const []);
      return proc.pid > 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> recognizeImage(Uint8List imageBytes, {String languages = 'rus+eng'}) async {
    const allowed = {'rus+eng', 'rus', 'eng'};
    final lang = allowed.contains(languages) ? languages : 'rus+eng';
    try {
      final proc = await Process.start(windows ? 'tesseract.exe' : 'tesseract', ['stdin', 'stdout', '-l', lang, '--oem', '1']);
      proc.stdin.add(imageBytes);
      await proc.stdin.close();
      final outFuture = proc.stdout.transform(utf8.decoder).join();
      final errFuture = proc.stderr.drain<void>();
      final code = await proc.exitCode;
      final out = await outFuture;
      await errFuture;
      if (code != 0) return null;
      return out.trim();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String> nativeLibraryDir() async {
    final exe = File(Platform.resolvedExecutable).parent.path;
    return windows ? exe : '$exe${Platform.pathSeparator}lib';
  }

  @override
  Future<bool> openWith(String localPath) async {
    try {
      // The path goes as one argument, never through a shell.
      final process = await Process.start(windows ? 'explorer.exe' : 'xdg-open', [localPath]);
      return process.pid > 0;
    } catch (_) {
      return false;
    }
  }

  Timer? _clipTimer;
  String? _lastSensitiveText;

  @override
  Future<bool> copySensitive(String text, {Duration ttl = const Duration(seconds: 60)}) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _lastSensitiveText = text;
      _clipTimer?.cancel();
      _clipTimer = Timer(ttl, () => unawaited(clearSensitiveClipboard()));
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> clearSensitiveClipboard() async {
    _clipTimer?.cancel();
    _clipTimer = null;
    final expected = _lastSensitiveText;
    _lastSensitiveText = null;
    if (expected == null) return;
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text == expected) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {}
  }

  @override
  void onExternalLock(Future<bool> Function() lock) {}
}

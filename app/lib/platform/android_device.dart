import 'package:flutter/services.dart';

import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/services/app_start.dart' show ExternalOperation, runWithoutHideLock;

/// Android: every call to Kotlin goes through this one channel and this one file.
class AndroidDevice extends Device
    implements
        StorageAccess,
        MediaLibrary,
        MediaEditor,
        Fingerprint,
        ScreenGuard,
        SystemInsights,
        ShadeNotice,
        TextRecognizer,
        IncomingShareReceiver,
        DefaultApps,
        RemovableDriveControl,
        VaultBiometricUnlock {
  static const _channel = MethodChannel('paranoic/platform');
  Future<bool> Function()? _lockCallback;
  void Function()? _shareCallback;
  void Function()? _shortcutCallback;
  void Function()? _mediaChangedCallback;
  bool _handlerInstalled = false;

  void Function()? _stopCallback;

  void _ensureChannelHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'quickLock':
          return await _lockCallback?.call() ?? false;
        case 'stopWork':
          _stopCallback?.call();
        case 'incomingShare':
          _shareCallback?.call();
        case 'shortcut':
          _shortcutCallback?.call();
        case 'mediaChanged':
          _mediaChangedCallback?.call();
      }
      return null;
    });
  }

  @override
  String get name => 'android';

  @override
  bool get hasCamera => true;

  @override
  StorageAccess get storageAccess => this;
  @override
  MediaLibrary get mediaLibrary => this;
  @override
  MediaEditor get mediaEditor => this;
  @override
  Fingerprint get fingerprint => this;
  @override
  ScreenGuard get screenGuard => this;
  @override
  SystemInsights get insights => this;
  @override
  ShadeNotice get shadeNotice => this;
  @override
  TextRecognizer get ocr => this;
  @override
  IncomingShareReceiver get incomingShare => this;
  @override
  RemovableDriveControl get removableDrives => this;
  @override
  VaultBiometricUnlock get vaultBiometrics => this;

  @override
  Future<String> nativeLibraryDir() async => await _channel.invokeMethod<String>('nativeLibraryDir') ?? '';

  @override
  Future<bool> openWith(String localPath) => runWithoutHideLock(
        () async => await _channel.invokeMethod<bool>('openWith', {'path': localPath}) ?? false,
        operation: ExternalOperation.openWith,
      );

  @override
  bool get canShareFiles => true;

  @override
  Future<bool> shareFiles(List<String> localPaths) => runWithoutHideLock(
        () async => await _channel.invokeMethod<bool>('shareFiles', {'paths': localPaths}) ?? false,
        operation: ExternalOperation.shareSheet,
      );

  @override
  Future<void> revokeOpenWith() async {
    try {
      await _channel.invokeMethod<void>('revokeOpenWith');
    } catch (_) {}
  }

  @override
  Future<bool> copySensitive(String text, {Duration ttl = const Duration(seconds: 60)}) async {
    try {
      return await _channel.invokeMethod<bool>('copySensitive', {
            'text': text,
            'ttlMs': ttl.inMilliseconds,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> clearSensitiveClipboard() async {
    try {
      await _channel.invokeMethod<void>('clearSensitiveClipboard');
    } catch (_) {}
  }

  @override
  void onExternalLock(Future<bool> Function() lock) {
    _lockCallback = lock;
    _ensureChannelHandler();
  }

  // ---------------------------------------------------------------- removable drives (USB / SD)

  @override
  Future<RemovableDriveSession?> inspectDrive(String rootPath) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('inspectRemovableDrive', {'path': rootPath});
      if (raw == null) return null;
      final sid = (raw['sessionId'] as String?) ?? '';
      final rp = (raw['rootPath'] as String?) ?? rootPath;
      if (sid.isEmpty) return null;
      return RemovableDriveSession(
        rootPath: rp,
        sessionId: sid,
        volumeUuid: (raw['volumeUuid'] as String?) ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> syncDrive(String rootPath) async {
    try {
      return await _channel.invokeMethod<bool>('syncDrive', {'path': rootPath}) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<EjectOutcome> ejectDrive(String rootPath) async {
    final synced = await syncDrive(rootPath);
    if (!synced) return EjectOutcome.failed;
    final opened = await openSystemFormat(rootPath);
    return opened ? EjectOutcome.needsSystemConfirm : EjectOutcome.failed;
  }

  @override
  Future<bool> openSystemFormat(String rootPath) async {
    try {
      return await _channel.invokeMethod<bool>('openStorageSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------- incoming share

  @override
  void onShareArrived(void Function() listener) {
    _shareCallback = listener;
    _ensureChannelHandler();
  }

  @override
  Future<List<IncomingShareItem>> takePending() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('takeIncomingShare');
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map && item['stagedPath'] is String && (item['view'] == true || (item['stagedPath'] as String).isNotEmpty))
            IncomingShareItem(
              stagedPath: item['stagedPath'] as String,
              name: (item['name'] as String?) ?? 'shared_file',
              mime: (item['mime'] as String?) ?? 'application/octet-stream',
              bytes: (item['bytes'] as num?)?.toInt() ?? 0,
              view: item['view'] == true,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> setShortcuts(List<(String, String)> shortcuts) async {
    try {
      await _channel.invokeMethod<void>('setShortcuts', {'ids': [for (final s in shortcuts) s.$1], 'labels': [for (final s in shortcuts) s.$2]});
    } catch (_) {}
  }

  @override
  Future<String?> takeShortcut() async {
    try {
      return await _channel.invokeMethod<String>('takeShortcut');
    } catch (_) {
      return null;
    }
  }

  @override
  void onShortcut(void Function() listener) {
    _shortcutCallback = listener;
    _ensureChannelHandler();
  }

  @override
  DefaultApps get defaultApps => this;

  @override
  Future<Map<String, DefaultOwner>> defaultOwners(List<String> formats) async {
    final raw = await _channel.invokeMapMethod<String, String>('defaultOwners', {'formats': formats}) ?? const {};
    return {for (final MapEntry(:key, :value) in raw.entries) key: (own: value == 'own', other: value.startsWith(':') ? value.substring(1) : null)};
  }

  @override
  Future<bool> chooseDefault(String format) => runWithoutHideLock(
        () async => await _channel.invokeMethod<bool>('defaultChoose', {'format': format}) ?? false,
        operation: ExternalOperation.openWith,
      );

  @override
  Future<void> openDefaultOwnerSettings(String format) =>
      _channel.invokeMethod('defaultOwnerSettings', {'format': format}).catchError((_) => null);

  @override
  Future<void> clearOwnDefaults() => _channel.invokeMethod('defaultClearOwn').catchError((_) => null);

  @override
  Future<void> returnToCaller() async {
    try {
      await _channel.invokeMethod<void>('returnToCaller');
    } catch (_) {}
  }

  @override
  Future<void> discard(List<String> stagedPaths) async {
    if (stagedPaths.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('discardIncomingShare', {'paths': stagedPaths});
    } catch (_) {}
  }

  // ---------------------------------------------------------------- storage access

  @override
  Future<bool> granted() async => await _channel.invokeMethod<bool>('storageGranted') ?? false;

  @override
  Future<void> request() => _channel.invokeMethod('requestStorage').catchError((_) => null);

  @override
  Future<List<({String path, String label, bool removable})>> volumes() async {
    final list = await _channel.invokeListMethod<Map<Object?, Object?>>('volumes') ?? const [];
    return [
      for (final v in list)
        if (v['path'] is String && v['label'] is String)
          (path: v['path']! as String, label: v['label']! as String, removable: v['removable'] == true),
    ];
  }

  @override
  Future<({String uri, String label})?> pickSafFolder() => runWithoutHideLock(
        () async {
          try {
            final raw = await _channel.invokeMapMethod<String, Object?>('pickSafFolder');
            if (raw == null) return null;
            final uri = raw['uri'];
            final label = raw['label'];
            if (uri is String && uri.isNotEmpty) {
              return (uri: uri, label: label is String && label.isNotEmpty ? label : t.safFolderUnnamed);
            }
            return null;
          } catch (_) {
            return null;
          }
        },
        operation: ExternalOperation.folderPicker,
      );

  @override
  Future<void> releaseSafFolder(String uri) async {
    if (uri.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('releaseSafFolder', {'uri': uri});
    } catch (_) {}
  }

  // ---------------------------------------------------------------- media library

  @override
  Future<List<(String, int, int, int)>> index() async {
    final list = await _channel.invokeListMethod<Map<Object?, Object?>>('mediaIndex') ?? const [];
    return [
      for (final m in list)
        if (m['path'] is String) (m['path'] as String, (m['size'] as num?)?.toInt() ?? 0, (m['modified'] as num?)?.toInt() ?? 0,
            (m['duration'] as num?)?.toInt() ?? 0),
    ];
  }

  @override
  Future<Uint8List?> videoFrame(String localPath, int side) =>
      _channel.invokeMethod<Uint8List>('videoFrame', {'path': localPath, 'side': side});

  @override
  Future<void> removed(List<String> localPaths) async {
    if (localPaths.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('mediaPathsRemoved', {'paths': localPaths});
    } catch (_) {}
  }

  @override
  Future<void> added(List<String> localPaths) async {
    if (localPaths.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('mediaPathsAdded', {'paths': localPaths});
    } catch (_) {}
  }

  @override
  void onChanged(void Function() listener) {
    _mediaChangedCallback = listener;
    _ensureChannelHandler();
  }

  @override
  Future<HygieneReport?> hygieneScan(String root, {bool deep = false}) async {
    if (root.isEmpty) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('hygieneScan', {'root': root, 'deep': deep});
      if (raw == null || raw['ok'] != true) return null;
      HygieneFileItem? parseItem(Object? item) {
        if (item is! Map) return null;
        final path = item['path'] as String?;
        final name = item['name'] as String?;
        if (path == null || name == null) return null;
        final sha256 = (item['sha256'] as String?) ?? '';
        return HygieneFileItem(
          path: path,
          name: name,
          bytes: (item['bytes'] as num?)?.toInt() ?? 0,
          modifiedMs: (item['modifiedMs'] as num?)?.toInt() ?? 0,
          extra: (item['camera'] as String?) ?? '',
          hash: sha256,
          hashKind: sha256.isNotEmpty ? 'sha256' : '',
        );
      }

      List<HygieneFileItem> parseList(Object? rawList) => [
            for (final e in (rawList as List?) ?? const []) ?parseItem(e),
          ];

      final rawDups = (raw['duplicates'] as List?) ?? const [];
      final dups = <List<HygieneFileItem>>[
        for (final g in rawDups)
          if (g is List)
            if (parseList(g) case final list when list.length >= 2) list,
      ];

      return HygieneReport(
        scanMs: (raw['scanMs'] as num?)?.toInt() ?? 0,
        scannedCount: (raw['scannedCount'] as num?)?.toInt() ?? 0,
        reclaimableBytes: (raw['reclaimableBytes'] as num?)?.toInt() ?? 0,
        duplicates: dups,
        largeFiles: parseList(raw['largeFiles']),
        apks: parseList(raw['apks']),
        screenshots: parseList(raw['screenshots']),
        oldDownloads: parseList(raw['oldDownloads']),
        junkFiles: parseList(raw['junkFiles']),
        gpsPhotos: parseList(raw['gpsPhotos']),
        partial: raw['partial'] == true,
        deep: raw['deep'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> hygieneScanCancel() async {
    try {
      await _channel.invokeMethod<void>('hygieneScanCancel');
    } catch (_) {}
  }

  @override
  Future<List<HygieneFileItem>?> recentPhotos(String root, {int limit = 4}) async {
    if (root.isEmpty) return null;
    try {
      final raw = await _channel.invokeListMethod<dynamic>('recentPhotos', {'root': root, 'limit': limit});
      if (raw == null) return null;
      return [
        for (final item in raw)
          if (item is Map && item['path'] is String && item['name'] is String)
            HygieneFileItem(
              path: item['path'] as String,
              name: item['name'] as String,
              bytes: (item['bytes'] as num?)?.toInt() ?? 0,
              modifiedMs: (item['modifiedMs'] as num?)?.toInt() ?? 0,
            ),
      ];
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- media editor

  Future<String> _newFile(String method, Map<String, Object?> args) async {
    final out = await _channel.invokeMethod<String>(method, args);
    if (out == null || out.isEmpty) throw StateError('failed');
    return out;
  }

  @override
  Future<String> stripPhotoMetadata(String localPath) => _newFile('stripPhotoMetadata', {'path': localPath});

  @override
  Future<Map<String, String>> readPhotoMetadata(String localPath) async {
    final raw = await _channel.invokeMapMethod<String, Object?>('readPhotoMetadata', {'path': localPath});
    if (raw == null) return const {};
    return {for (final e in raw.entries) if (e.value is String) e.key: e.value! as String};
  }

  @override
  Future<String> writePhotoMetadata(String localPath, {required String author, required String description, required String dateTime, String place = ''}) =>
      _newFile('writePhotoMetadata', {'path': localPath, 'author': author, 'description': description, 'dateTime': dateTime, 'place': place});

  @override
  Future<String> editPhoto(
    String localPath, {
    required double aspectRatio,
    required int quarterTurns,
    required bool mirror,
    required double brightness,
    int maxSide = 0,
    int quality = 92,
    bool stripMetadata = true,
    bool replaceOriginal = false,
  }) =>
      _newFile('editPhoto', {
        'path': localPath,
        'aspectRatio': aspectRatio,
        'quarterTurns': quarterTurns,
        'mirror': mirror,
        'brightness': brightness,
        'maxSide': maxSide,
        'quality': quality,
        'stripMetadata': stripMetadata,
        'replaceOriginal': replaceOriginal,
      });

  @override
  Future<String> trimVideo(String localPath, {required int startMs, required int endMs, required String suffix}) =>
      _newFile('trimVideo', {'path': localPath, 'startMs': startMs, 'endMs': endMs, 'suffix': suffix});

  @override
  Future<String> exportAnnotatedPdf(String localPath, List<Map<String, Object?>> pages) =>
      _newFile('exportAnnotatedPdf', {'path': localPath, 'pages': pages});

  // ---------------------------------------------------------------- fingerprint

  @override
  Future<FingerprintStatus> status() async {
    try {
      return switch (await _channel.invokeMethod<String>('biometricStatus')) {
        'available' => FingerprintStatus.available,
        'not_enrolled' => FingerprintStatus.notEnrolled,
        'temporarily_unavailable' => FingerprintStatus.temporarilyUnavailable,
        _ => FingerprintStatus.unsupported,
      };
    } on PlatformException {
      return FingerprintStatus.unsupported;
    }
  }

  @override
  Future<bool> confirm({required bool enabling}) async {
    try {
      return await runWithoutHideLock<bool?>(
            () => _channel.invokeMethod<bool>('authorizeQuick', {
              'enabling': enabling,
              'title': enabling ? t.bioEnableTitle : t.bioSignInTitle,
              'negative': enabling ? t.commonCancel : t.bioUsePassword,
            }),
            operation: ExternalOperation.biometricPrompt,
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<String?> confirmUnlock() async {
    try {
      final token = await runWithoutHideLock(
        () => _channel.invokeMethod<String>('authorizeQuickUnlock', {
          'title': t.bioSignInTitle,
          'negative': t.bioUsePassword,
        }),
        operation: ExternalOperation.biometricPrompt,
      );
      return token != null && token.isNotEmpty ? token : null;
    } on PlatformException {
      return null;
    }
  }

  // ---------------------------------------------------------------- screen guard

  @override
  Future<void> apply({required bool screenshots, required bool hideInRecents}) => _channel
      .invokeMethod('secureWindow', {'screenshots': screenshots, 'hideInRecents': hideInRecents}).catchError((_) => null);

  // ---------------------------------------------------------------- shade notice

  bool _askedNotifications = false;

  @override
  void onStop(void Function() stop) {
    _stopCallback = stop;
    _ensureChannelHandler();
  }

  @override
  Future<void> show({required int open, ShadeWork? work, required int color}) async {
    try {
      // The system asks for the notification permission once, when there is something to show for the first time.
      if ((open > 0 || work != null) && !_askedNotifications) {
        _askedNotifications = true;
        await _channel.invokeMethod<void>('requestNotifications');
      }
      final progress = work?.progress;
      await _channel.invokeMethod<void>('shade', {
        'open': open,
        'working': work != null,
        'progress': progress == null ? -1 : (progress * 100).floor(),
        'color': color,
        'title': work?.title ?? '',
        'text': work?.text ?? '',
        'openTitle': open == 1 ? t.noticeOneOpen : t.noticeManyOpen(open),
        'openText': t.noticeTapToOpen,
        'stop': t.workStop,
        'lock': t.noticeLock,
        'channelName': t.noticeChannelName,
        'channelDesc': t.noticeChannelDesc,
      });
    } catch (_) {}
  }

  // ---------------------------------------------------------------- system insights

  @override
  Future<NativeDeviceDiagnostics?> diagnostics() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('deviceDiagnostics');
      if (raw == null) return null;
      final evRaw = (raw['events'] as List?) ?? const [];
      final events = [
        for (final item in evRaw)
          if (item is Map)
            (
              atMs: (item['atMs'] as num?)?.toInt() ?? 0,
              severity: (item['severity'] as String?) ?? 'error',
              layer: (item['layer'] as String?) ?? 'android',
              code: (item['code'] as String?) ?? 'ANDROID_ERR',
              detail: (item['detail'] as String?) ?? '',
            ),
      ];
      return NativeDeviceDiagnostics(
        sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
        release: (raw['release'] as String?) ?? '',
        manufacturer: (raw['manufacturer'] as String?) ?? '',
        model: (raw['model'] as String?) ?? '',
        abis: (raw['abis'] as String?) ?? '',
        heapUsedMb: (raw['heapUsedMb'] as num?)?.toInt() ?? 0,
        heapMaxMb: (raw['heapMaxMb'] as num?)?.toInt() ?? 0,
        nativeHeapMb: (raw['nativeHeapMb'] as num?)?.toInt() ?? 0,
        storageFreeMb: (raw['storageFreeMb'] as num?)?.toInt() ?? 0,
        storageTotalMb: (raw['storageTotalMb'] as num?)?.toInt() ?? 0,
        safReadSessions: (raw['safReadSessions'] as num?)?.toInt() ?? 0,
        safWriteSessions: (raw['safWriteSessions'] as num?)?.toInt() ?? 0,
        storageGranted: raw['storageGranted'] == true,
        events: events,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> clearDiagnostics() async {
    try {
      await _channel.invokeMethod<void>('clearNativeDiagnostics');
    } catch (_) {}
  }

  @override
  Future<SecurityProbeSnapshot?> securityProbe() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('securityProbe');
      if (raw == null) return null;
      final hw = (raw['hardwareKey'] as Map?) ?? const {};
      final rawA11y = (raw['suspiciousAccessibility'] as List?) ?? const [];
      final suspicious = <SuspiciousAccessibilityService>[
        for (final item in rawA11y)
          if (item is Map)
            SuspiciousAccessibilityService(
              label: (item['label'] as String?) ?? '',
              packageName: (item['packageName'] as String?) ?? '',
              canReadScreen: item['canReadScreen'] == true,
              canTakeScreenshot: item['canTakeScreenshot'] == true,
              canKeyEvents: item['canKeyEvents'] == true,
              canGestures: item['canGestures'] == true,
              declaredTool: item['declaredTool'] == true,
            ),
      ];
      final rawPerKey = (hw['keyProtections'] as Map?) ?? const {};
      final keyProtections = <String, String>{
        for (final entry in rawPerKey.entries)
          if (entry.key is String && entry.value is String) entry.key as String: entry.value as String,
      };
      return SecurityProbeSnapshot(
        level: (raw['level'] as String?) ?? 'clean',
        apkSignature: (raw['apkSignature'] as String?) ?? '',
        signatureOfficial: raw['signatureOfficial'] == true,
        debugger: raw['debugger'] == true,
        hooks: raw['hooks'] == true,
        rooted: raw['rooted'] == true,
        signals: [for (final s in (raw['signals'] as List?) ?? const []) if (s is String) s],
        hwExists: hw['exists'] == true,
        hwLevel: (hw['level'] as String?) ?? 'none',
        hwLabel: (hw['label'] as String?) ?? t.securityKeyNotCreated,
        hwStrongBox: hw['strongbox'] == true,
        hwBacked: hw['hardwareBacked'] == true,
        hwChipVendor: (hw['chipVendor'] as String?) ?? '',
        hwBiometricStrong: hw['biometricStrong'] == true,
        deviceModel: (hw['deviceModel'] as String?) ?? '',
        overlayProtected: raw['overlayProtected'] == true,
        accessibilityProtected: raw['accessibilityProtected'] == true,
        suspiciousAccessibility: suspicious,
        hwKeyProtections: keyProtections,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> openAppSettings() => _channel.invokeMethod('appSettings').catchError((_) => null);

  @override
  Future<void> openAccessibilitySettings() => _channel.invokeMethod('openAccessibilitySettings').catchError((_) => null);

  @override
  Future<int> revokeRuntimePermissions() async {
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('revokePermissions') ?? const {};
      return (r['held'] as int?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  // ---------------------------------------------------------------- OCR

  @override
  Future<String?> recognizeImage(Uint8List imageBytes, {String languages = 'rus+eng'}) async {
    try {
      return await _channel.invokeMethod<String>('ocrImage', {'bytes': imageBytes, 'languages': languages});
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------- per-vault biometric quick unlock

  @override
  Future<bool> hasEnrollment(String vaultKey) async {
    if (vaultKey.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('vaultBioHas', {'vaultKey': vaultKey}) == true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String> enable(
    String vaultKey,
    String token, {
    required String title,
    required String negative,
  }) =>
      runWithoutHideLock(
        () async {
          try {
            return await _channel.invokeMethod<String>('vaultBioEnable', {
                  'vaultKey': vaultKey,
                  'token': token,
                  'title': title,
                  'negative': negative,
                }) ??
                'failed';
          } catch (_) {
            return 'unavailable';
          }
        },
        operation: ExternalOperation.biometricPrompt,
      );

  @override
  Future<VaultBioUnlockResult> unlock(
    String vaultKey, {
    required String title,
    required String negative,
  }) =>
      runWithoutHideLock(
        () async {
          try {
            final raw = await _channel.invokeMapMethod<String, Object?>('vaultBioUnlock', {
              'vaultKey': vaultKey,
              'title': title,
              'negative': negative,
            });
            if (raw == null) return const VaultBioUnlockResult(status: 'failed');
            return VaultBioUnlockResult(
              status: (raw['status'] as String?) ?? 'failed',
              token: raw['token'] as String?,
            );
          } catch (_) {
            return const VaultBioUnlockResult(status: 'unavailable');
          }
        },
        operation: ExternalOperation.biometricPrompt,
      );

  @override
  Future<void> disable(String vaultKey) async {
    if (vaultKey.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('vaultBioDisable', {'vaultKey': vaultKey});
    } catch (_) {}
  }

  @override
  Future<void> clearAll() async {
    try {
      await _channel.invokeMethod<void>('vaultBioClearAll');
    } catch (_) {}
  }
}

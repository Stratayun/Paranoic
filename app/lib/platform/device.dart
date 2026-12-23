import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:paranoic/platform/android_device.dart';
import 'package:paranoic/platform/desktop_device.dart';

/// What the system under the app can do.
///
/// Screens ask for a capability (`Device.current.fingerprint`), never which system they run on. A
/// capability the system lacks is null, and the screen says honestly that it is unavailable. Android,
/// Linux and Windows each have their own implementation; nothing else in the app talks to the platform.
abstract class Device {
  static Device? _current;

  static Device get current {
    final existing = _current;
    if (existing != null) return existing;
    final Device created = Platform.isAndroid ? AndroidDevice() : DesktopDevice(windows: Platform.isWindows);
    _current = created;
    return created;
  }

  /// Tests put their own device here.
  static set current(Device device) => _current = device;

  /// android, linux or windows — shown in diagnostics only.
  String get name;

  /// Where the app's native libraries are installed: the document worker and PDFium live there.
  Future<String> nativeLibraryDir();

  /// Opens a file in another app of the system. False when nothing took it.
  Future<bool> openWith(String localPath);

  /// Whether the system has a share sheet; without it [shareFiles] is not offered.
  bool get canShareFiles => false;

  /// Hands files to an app the owner picks in the system share sheet. False when nothing took them.
  Future<bool> shareFiles(List<String> localPaths) async => false;

  /// A camera for scanning documents and QR codes.
  bool get hasCamera;

  /// A system permission for the whole shared storage, and the drives it opens.
  StorageAccess? get storageAccess;

  /// The system media index: fast lists, video frames, and telling it about changes.
  MediaLibrary? get mediaLibrary;

  /// Metadata cleaning and simple photo, video and PDF edits, always into a new file.
  MediaEditor? get mediaEditor;

  /// A fingerprint prompt over a key in the secure hardware.
  Fingerprint? get fingerprint;

  /// Screenshots and the picture in the recent-apps list.
  ScreenGuard? get screenGuard;

  /// Device facts, installed apps, the security probe and the system settings pages.
  SystemInsights? get insights;

  /// A notice in the system shade while encrypted folders are open; tapping it closes them.
  ShadeNotice? get shadeNotice;

  /// Offline on-device OCR (Tesseract, zero network).
  TextRecognizer? get ocr => null;

  /// Actions on a long press of the app's icon: (id, label), in this order. Labels follow the app's language.
  Future<void> setShortcuts(List<(String id, String label)> shortcuts) async {}

  /// The shortcut the app was started or called with, once; [onShortcut] says that one arrived.
  Future<String?> takeShortcut() async => null;
  void onShortcut(void Function() listener) {}

  /// Leaves the screen to the app that opened a file here.
  Future<void> returnToCaller() async {}

  /// Receives files shared from other apps via «Share».
  IncomingShareReceiver? get incomingShare => null;

  /// Which app the system opens each format with; null where the system has no such choice.
  DefaultApps? get defaultApps => null;

  /// Safe eject and system format handoff.
  RemovableDriveControl? get removableDrives => null;

  /// Optional per-vault biometric quick unlock backed by hardware keystore.
  VaultBiometricUnlock? get vaultBiometrics => null;

  /// A lock requested from outside the app (the system shade); returns true only after Rust confirms.
  void onExternalLock(Future<bool> Function() lock);

  /// Revokes any active «Open with» read grants on platforms that issue content-provider grants.
  Future<void> revokeOpenWith() async {}

  /// Copies a secret (recovery key, QR transfer key) with OS-level sensitivity flag (`EXTRA_IS_SENSITIVE`
  /// on Android 14) and schedules automatic clipboard clearing after [ttl].
  Future<bool> copySensitive(String text, {Duration ttl = const Duration(seconds: 60)}) async => false;

  /// Immediately clears the system clipboard if it still holds a secret copied by [copySensitive].
  Future<void> clearSensitiveClipboard() async {}
}

enum EjectOutcome {
  /// Drive was unmounted/powered off directly by the OS (Desktop).
  ejected,
  /// Buffers flushed and app released handles; OS Storage settings opened for final unmount (Android).
  needsSystemConfirm,
  /// Failed to sync or open system settings.
  failed,
}

class RemovableDriveSession {
  const RemovableDriveSession({
    required this.rootPath,
    required this.sessionId,
    this.volumeUuid = '',
  });
  final String rootPath;
  final String sessionId;
  final String volumeUuid;
}

abstract class RemovableDriveControl {
  /// Returns the verified mount session identity for a currently attached removable volume, or null if absent.
  Future<RemovableDriveSession?> inspectDrive(String rootPath);

  /// Flushes OS buffers for a mounted removable volume.
  Future<bool> syncDrive(String rootPath);

  /// Safely ejects a removable drive (direct unmount on desktop; fsync + system Storage screen on Android).
  Future<EjectOutcome> ejectDrive(String rootPath);

  /// Opens the OS Storage settings page where filesystem formatting (exFAT/FAT32) is available.
  Future<bool> openSystemFormat(String rootPath);
}

class IncomingShareItem {
  const IncomingShareItem({required this.stagedPath, required this.name, required this.mime, required this.bytes, this.view = false});
  /// «Открыть с помощью»: shown at once instead of asking where to save. Without [stagedPath] it could not be read.
  final bool view;
  final String stagedPath;
  final String name;
  final String mime;
  final int bytes;
}

/// Who opens a format: Paranoic, another app by name, or nobody yet (the system asks each time).
typedef DefaultOwner = ({bool own, String? other});

/// Only the owner can choose the default app, in the system's own dialog; the app may bring it up and read the answer.
abstract class DefaultApps {
  Future<Map<String, DefaultOwner>> defaultOwners(List<String> formats);

  /// Shows the system dialog for [format]; false when it did not appear.
  Future<bool> chooseDefault(String format);

  /// The system page of the app that opens [format] now, where its choice is taken back.
  Future<void> openDefaultOwnerSettings(String format);

  /// Gives back every format chosen for Paranoic.
  Future<void> clearOwnDefaults();
}

abstract class IncomingShareReceiver {
  /// Drains files queued by the OS Share intent (copies staged in app cache).
  Future<List<IncomingShareItem>> takePending();

  /// Deletes staged temporary files (e.g. on cancel or after blocked files are skipped).
  Future<void> discard(List<String> stagedPaths);

  /// Registers a callback fired when another app shares files while Paranoic is open.
  void onShareArrived(void Function() listener);
}

abstract class TextRecognizer {
  /// Recognizes text from PNG/JPEG bytes completely offline (`rus+eng`, `rus`, or `eng`).
  /// Returns null when the OCR engine or language models are unavailable on this device.
  Future<String?> recognizeImage(Uint8List imageBytes, {String languages = 'rus+eng'});
}

abstract class StorageAccess {
  Future<bool> granted();

  /// Opens the system page where the owner grants access.
  Future<void> request();

  /// Mounted drives: internal memory first, then SD cards and USB drives.
  Future<List<({String path, String label, bool removable})>> volumes();

  /// Opens Android's SAF folder picker (`ACTION_OPEN_DOCUMENT_TREE`) for "selected folders only" mode.
  Future<({String uri, String label})?> pickSafFolder() async => null;

  /// Releases a previously granted persistable SAF tree URI permission.
  Future<void> releaseSafFolder(String uri) async {}
}

abstract class MediaLibrary {
  /// Every indexed photo, video and audio file: (path, bytes, modified ms, duration ms).
  Future<List<(String, int, int, int)>> index();

  Future<Uint8List?> videoFrame(String localPath, int side);

  Future<void> removed(List<String> localPaths);

  Future<void> added(List<String> localPaths);

  /// Duplicates, large files, APKs, screenshots, old downloads, junk and photos with GPS under [root].
  Future<HygieneReport?> hygieneScan(String root, {bool deep = false});

  /// Cancels any in-flight native hygiene scan.
  Future<void> hygieneScanCancel() async {}

  /// Fast bounded query for the newest photos under [root] for Home startup.
  Future<List<HygieneFileItem>?> recentPhotos(String root, {int limit = 4}) async => null;

  /// Fires when the OS media library changes externally (e.g. a new screenshot or camera photo).
  void onChanged(void Function() listener) {}
}

abstract class MediaEditor {
  /// Each call writes a new file next to the original and returns its path.
  Future<String> stripPhotoMetadata(String localPath);
  Future<Map<String, String>> readPhotoMetadata(String localPath);
  Future<String> writePhotoMetadata(String localPath, {required String author, required String description, required String dateTime, String place = ''});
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
  });

  /// A lossless trim; with [endMs] < 0 only the metadata is stripped.
  Future<String> trimVideo(String localPath, {required int startMs, required int endMs, required String suffix});

  Future<String> exportAnnotatedPdf(String localPath, List<Map<String, Object?>> pages);
}

enum FingerprintStatus { available, unsupported, notEnrolled, temporarilyUnavailable }

abstract class Fingerprint {
  Future<FingerprintStatus> status();

  /// The system prompt over a key that needs a fresh fingerprint. `enabling` makes new keys; otherwise the
  /// existing keys must still be valid (a fingerprint added to the phone invalidates them).
  Future<bool> confirm({required bool enabling});

  /// Authorizes app-lock unlock via hardware-backed `CryptoObject` and returns a one-shot Rust JNI token
  /// (or null if canceled/failed) so Rust verifies native biometric approval before unlocking.
  Future<String?> confirmUnlock();
}

abstract class ScreenGuard {
  Future<void> apply({required bool screenshots, required bool hideInRecents});
}

/// Long work as the shade shows it: no file names, only what is being done and how far it is.
typedef ShadeWork = ({String title, String text, double? progress});

abstract class ShadeNotice {
  /// [open] folders are open now, [work] is running; neither removes the notice. [color] is the app's accent.
  Future<void> show({required int open, ShadeWork? work, required int color});
  /// «Stop» was pressed in the shade.
  void onStop(void Function() stop);
}

abstract class SystemInsights {
  Future<NativeDeviceDiagnostics?> diagnostics();
  Future<void> clearDiagnostics();
  Future<SecurityProbeSnapshot?> securityProbe();
  Future<void> openAppSettings();
  Future<void> openAccessibilitySettings();

  /// Gives back the runtime permissions (camera); returns how many were held.
  Future<int> revokeRuntimePermissions();
}

class SuspiciousAccessibilityService {
  const SuspiciousAccessibilityService({
    required this.label,
    required this.packageName,
    required this.canReadScreen,
    required this.canTakeScreenshot,
    required this.canKeyEvents,
    required this.canGestures,
    required this.declaredTool,
  });

  final String label;
  final String packageName;
  final bool canReadScreen;
  final bool canTakeScreenshot;
  final bool canKeyEvents;
  final bool canGestures;
  final bool declaredTool;
}

class SecurityProbeSnapshot {
  const SecurityProbeSnapshot({
    required this.level,
    required this.apkSignature,
    required this.signatureOfficial,
    required this.debugger,
    required this.hooks,
    required this.rooted,
    required this.signals,
    required this.hwExists,
    required this.hwLevel,
    required this.hwLabel,
    required this.hwStrongBox,
    required this.hwBacked,
    this.hwChipVendor = '',
    this.hwBiometricStrong = false,
    this.deviceModel = '',
    this.overlayProtected = false,
    this.accessibilityProtected = false,
    this.suspiciousAccessibility = const [],
    this.hwKeyProtections = const {},
  });

  final String level; // clean | warn | alert
  final String apkSignature;
  final bool signatureOfficial;
  final bool debugger;
  final bool hooks;
  final bool rooted;
  final List<String> signals;
  final bool hwExists;
  final String hwLevel; // strongbox | tee | software | none | unknown
  final String hwLabel;
  final bool hwStrongBox;
  final bool hwBacked;
  final String hwChipVendor;
  final bool hwBiometricStrong;
  final String deviceModel;
  final bool overlayProtected;
  final bool accessibilityProtected;
  final List<SuspiciousAccessibilityService> suspiciousAccessibility;
  final Map<String, String> hwKeyProtections;
}

class HygieneFileItem {
  const HygieneFileItem({
    required this.path,
    required this.name,
    required this.bytes,
    required this.modifiedMs,
    this.extra = '',
    this.hash = '',
    this.hashKind = '',
  });

  final String path;
  final String name;
  final int bytes;
  final int modifiedMs;
  final String extra;
  final String hash;
  final String hashKind;
}

class HygieneReport {
  const HygieneReport({
    required this.scanMs,
    required this.scannedCount,
    required this.reclaimableBytes,
    required this.duplicates,
    required this.largeFiles,
    required this.apks,
    required this.screenshots,
    required this.oldDownloads,
    required this.junkFiles,
    required this.gpsPhotos,
    this.partial = false,
    this.deep = false,
  });

  final int scanMs;
  final int scannedCount;
  final int reclaimableBytes;
  final List<List<HygieneFileItem>> duplicates;
  final List<HygieneFileItem> largeFiles;
  final List<HygieneFileItem> apks;
  final List<HygieneFileItem> screenshots;
  final List<HygieneFileItem> oldDownloads;
  final List<HygieneFileItem> junkFiles;
  final List<HygieneFileItem> gpsPhotos;
  final bool partial;
  final bool deep;
}

class NativeDeviceDiagnostics {
  const NativeDeviceDiagnostics({
    required this.sdkInt,
    required this.release,
    required this.manufacturer,
    required this.model,
    required this.abis,
    required this.heapUsedMb,
    required this.heapMaxMb,
    required this.storageGranted,
    required this.events,
    this.nativeHeapMb = 0,
    this.storageFreeMb = 0,
    this.storageTotalMb = 0,
    this.safReadSessions = 0,
    this.safWriteSessions = 0,
  });

  final int sdkInt;
  final String release;
  final String manufacturer;
  final String model;
  final String abis;
  final int heapUsedMb;
  final int heapMaxMb;
  final bool storageGranted;
  final List<({int atMs, String severity, String layer, String code, String detail})> events;
  final int nativeHeapMb;
  final int storageFreeMb;
  final int storageTotalMb;
  final int safReadSessions;
  final int safWriteSessions;
}

/// Result of attempting to unseal a Paranoic vault's biometric quick-unlock token.
/// Raw KEK bytes stay inside Kotlin/Rust JNI and never cross into Dart.
class VaultBioUnlockResult {
  const VaultBioUnlockResult({required this.status, this.token});
  /// One of: `ok`, `cancelled`, `invalidated`, `missing`, `unavailable`, `failed`.
  final String status;
  /// Opaque one-shot handoff token stashed directly into Rust via JNI when [status] == `'ok'`.
  final String? token;
}

/// Optional per-vault biometric quick unlock (OFF by default, hardware-backed CryptoObject).
/// Seals only the 32-byte Paranoic slot KEK directly via Rust↔Kotlin JNI — Dart only sees opaque tokens.
abstract class VaultBiometricUnlock {
  Future<bool> hasEnrollment(String vaultKey);
  Future<String> enable(
    String vaultKey,
    String token, {
    required String title,
    required String negative,
  });
  Future<VaultBioUnlockResult> unlock(
    String vaultKey, {
    required String title,
    required String negative,
  });
  Future<void> disable(String vaultKey);
  Future<void> clearAll();
}

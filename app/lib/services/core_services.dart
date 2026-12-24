import 'dart:typed_data';

/// What the interface asks of the Rust core, in its own types, so screens and tests do not depend on the bridge.
/// `native.dart` implements it over flutter_rust_bridge; tests use their own implementations.
abstract class CoreServices {
  Future<String> diagnosticsReportText();
  /// Self-check results: (group, id, status, count, subject place id). `network` adds the server checks.
  Future<List<(int, String, int, int, String)>> selfCheck({bool network = false});
  Future<DocumentCatalog> documentCatalog();
  Future<List<PlaceInfo>> places();
  Future<PlaceInfo> attachFolder(String path);
  Future<PlaceInfo> attachFolderNamed(String path, String name);
  Future<PlaceInfo> attachSafFolder(String treeUri, String label);
  Future<String?> placeSafUri(String placeId);
  /// Drives that left are withdrawn, saved ones that came back return; true when places changed.
  Future<bool> refreshPlaces();
  Future<List<EntryInfo>> list(String placeId, String path);
  /// Name search across a place.
  Future<List<EntryInfo>> search(String placeId, String query, {int limit = 200});
  /// Page corners in a photo as fractions (top-left clockwise), found in the worker.
  Future<List<(double, double)>> scanDetect(Uint8List photo);
  /// The straightened page as PNG; `filter` 0 colour, 1 grey, 2 black and white; `rotation` quarter turns.
  Future<Uint8List> scanPreview(Uint8List photo, List<(double, double)> corners, int rotation, int filter);
  /// Saves pages as one PDF (internal memory or a local folder, never replacing); 5th tuple element is optional OCR text.
  Future<void> scanSave(String placeId, String parent, String name, List<(Uint8List, List<(double, double)>, int, int, String)> pages);
  /// Jobs waiting for the owner's decision (interrupted by a crash, a backup left behind…).
  Future<List<AttentionInfo>> attention();
  Future<void> attentionReviewed(String id);
  Future<void> attentionRestore(String id);
  Future<void> attentionFinish(String id);
  Future<void> attentionDiscard(String id);
  Future<void> attentionAccept(String id);
  /// The owner's labels of a file (sealed in the core).
  Future<List<String>> fileLabels(String placeId, String path);
  Future<void> setFileLabels(String placeId, String path, List<String> labels);
  /// Files carrying [label]: (place id, entry).
  Future<List<(String, EntryInfo)>> labelledFiles(String label);
  /// Videos and audio of the system media index (Android; empty elsewhere): path, size, modified ms and play length
  /// ms (0 when unknown).
  Future<List<(String, int, int, int)>> mediaIndex();
  /// Where a place's root lies on this device, for mapping index paths to places.
  Future<String?> placeRoot(String placeId);
  /// A cover frame of a video (Android: the system's retriever; elsewhere null for now).
  Future<Uint8List?> videoFrame(String placeId, String path, int side);
  /// Hands a file of a place to another app (the system chooser / default app). Explicit owner action only.
  Future<bool> openWith(String placeId, String path);
  /// Sends files to another app through the system share sheet. Throws when a file has no path on the device.
  Future<bool> shareFiles(List<(String placeId, String path)> files);
  /// Probes an `https://` server's TLS certificate without sending HTTP bytes or credentials.
  Future<ServerCertInfo> probeServerCert(String url);
  /// Connects a WebDAV server with explicit password persistence and optional pinned leaf certificate SHA-256.
  Future<PlaceInfo> attachWebdavWithOptions(
    String url,
    String user,
    Uint8List secret, {
    required bool rememberPassword,
    String? certSha256,
  });
  /// All saved own/WebDAV servers (connected or not). No network, no secrets.
  Future<List<SavedServerInfo>> savedServers();
  /// Connects one saved server on explicit user action; throws [PasswordNeeded] or [CertMismatch].
  Future<PlaceInfo> connectServer(String placeId, {Uint8List? secret});
  /// Disconnects a connected server without forgetting it.
  Future<void> disconnectServer(String placeId);
  Future<List<PlaceInfo>> servers();
  /// Forgets a saved server or place; nothing on it is touched.
  Future<void> forgetPlace(String placeId);
  /// Shows a transfer code: this device sends [files] (place, path) or receives into [target].
  /// Returns (session id, payload, size, modules row by row).
  Future<(String, String, int, List<bool>)> transferOffer({required bool send, required List<(String, String)> files, (String, String)? target});
  /// Whether a scanned code wants this device to receive (true) or send; throws on an invalid code.
  Future<bool> transferCode(String payload);
  Future<String> transferJoin(String payload, {required List<(String, String)> files, (String, String)? target});
  Future<TransferInfo> transferStatus(String id);
  Future<TransferManifestPage> transferManifestPage(String id, {int offset = 0, int limit = 50});
  Future<void> transferAccept(String id, {String manifestDigest = ''});
  Future<void> transferDecideWarning(String id, {required bool allow});
  Future<void> transferCancel(String id);
  /// A transfer code in a grayscale frame (one byte per pixel), if any.
  Future<String?> qrDecode(Uint8List gray, int width, int height);
  Future<String?> qrDecodeKey(Uint8List gray, int width, int height);
  /// One place at a glance for Home (bounded walk).
  Future<PlaceOverview> overview(String placeId);
  /// Photos and videos of a place for the gallery (bounded walk).
  Future<List<EntryInfo>> mediaScan(String placeId, {int limit = 100000});
  /// A file for a player: a local address served from the core range by range (never copied to disk).
  Future<MediaSource> openMedia(String placeId, String path);
  /// The file's size and its first [len] bytes (for a picture's dimensions), read through the core.
  Future<(int, Uint8List)> readHead(String placeId, String path, int len);
  Future<JobInfo> createFolder(String placeId, String parent, String name);
  Future<JobInfo> delete(String placeId, String path, {bool recursive = false});
  Future<JobInfo> rename(String placeId, String path, String newName);
  /// Copies (or moves) into `parent` of `toPlace`, keeping the name; a copy keeps both on a name clash.
  Future<JobInfo> transfer(String placeId, String path, String toPlace, String parent, String name, {required bool move});
  Future<CleanupReport> cleanupScan(String placeId, {bool deep = false});
  Future<VerifiedDuplicateDeleteInfo> cleanupDeleteVerifiedDuplicates(
    List<DuplicateDeleteCandidateInfo> candidates, {
    required bool permanent,
  }) =>
      throw UnimplementedError();
  Future<List<(String, EntryInfo)>> recentFiles();
  Future<void> rememberFile(String placeId, String path);
  Future<void> clearRecentFiles();
  Future<TrashSupportMode> trashSupport(String placeId);
  Future<TrashStatsInfo> trashStats();
  Future<TrashCatalogStateInfo> trashRetryOpen();
  Future<int> trashRecoverCorrupt();
  Future<TrashReportInfo> trashMove(List<({String place, String path, bool folder})> items);
  /// The same, once the owner agreed that these folders are too large to check for encrypted ones inside.
  Future<TrashReportInfo> trashMoveUnchecked(List<({String place, String path, bool folder})> items);
  /// An encrypted folder inside a folder about to be deleted: its path, or none; not `complete` when there were
  /// too many folders to check them all.
  Future<({String? path, bool complete})> nestedVault(String placeId, String path);
  /// Whether a connected server keeps deleted files in its own trash.
  Future<bool> serverKeepsTrash(String placeId);
  Future<List<TrashItemInfo>> trashListPage(int offset, int limit);
  Future<TrashReportInfo> trashRestore(List<String> ids);
  Future<({String placeId, String path})> trashRestoreTo(String id, String targetPlaceId, String targetParent, {String? fileName});
  Future<TrashReportInfo> trashPurge(List<String> ids);
  Future<TrashReportInfo> trashPurgeAllAvailable();
  Future<int> trashPurgeExpired(int days);
  Future<int> trashConfirmClockPurge(int days);
  Future<int> trashRebindVolume(String placeId);
  Future<int> trashCount();
  /// The real type by content: (kind, mime); kind is pdf, image, audio, video or unknown.
  Future<(String, String)> inspect(String placeId, String path);
  /// Inspects a staged file received via OS «Share» before saving.
  Future<IncomingFileVerdict> inspectIncomingFile(String stagedPath, String rawName);
  /// Streams a verified incoming staged file into [placeId]/[parentPath] without overwriting; returns the path it got.
  Future<String> importIncomingFile(String stagedPath, String placeId, String parentPath, String rawName);
  /// SHA-256 of the file, as lowercase hex.
  Future<String> fileHash(String placeId, String path);
  /// A text file and its version token, handed back on save.
  Future<(String, String)> textOpen(String placeId, String path);
  /// Saves only if the file is still `version`; throws [FileChanged] otherwise. Returns the new version.
  Future<String> textSave(String placeId, String path, String version, String text);
  /// A photo scaled to fit `side` pixels as PNG; decoded only in the isolated worker.
  Future<Uint8List> imagePng(String placeId, String path, int side);
  /// One PDF page as PNG, `width` pixels wide, and the page count.
  Future<(int, Uint8List)> pdfPage(String placeId, String path, int page, int width);
  /// Pages containing `query`, from `start`, and where to continue.
  Future<(List<int>, int?)> pdfSearch(String placeId, String path, String query, int start);
  Future<void> pdfClose();
  /// Entries of a ZIP or 7z; throws [PasswordNeeded] when the archive itself is encrypted.
  Future<List<ArchiveEntryInfo>> archiveList(String placeId, String path, Uint8List password);
  Future<void> archiveCreate(String placeId, String parent, String name, List<String> sources, Uint8List password);
  /// Stops packing, unpacking, a backup or encrypting one file: that call then throws [WorkStopped].
  Future<void> stopLongWork();
  /// Unpacks the whole archive (or only [entries] when provided) into a new folder `name` of `parent`
  /// (optionally on another writable place [targetPlaceId]).
  Future<void> archiveExtract(String placeId, String path, Uint8List password, String parent, String name, {List<String>? entries, String? targetPlaceId});
  /// The text and version of a DOCX, ODT or XLSX file made in the app; null for one made elsewhere.
  Future<(String, String)?> officeTextOpen(String placeId, String path);
  /// As [textSave] and [textSaveAs], for these documents.
  Future<String> officeTextSave(String placeId, String path, String version, String text);
  Future<String> officeTextSaveAs(String placeId, String parent, String name, String text);
  /// DOCX, ODT, XLSX, ODS, EPUB, FB2 to look at.
  Future<OfficeDoc> officeOpen(String placeId, String path);
  /// Reads metadata of a PDF or Office document (DOCX, XLSX, PPTX, ODT, ODS, ODP).
  Future<DocMetadataInfo> documentMetadataRead(String placeId, String path);
  /// Strips metadata from a PDF or Office document into a new sibling file (`_clean`).
  /// When [extended] is true, also strips reviewer names/initials/dates in Office comments & revisions.
  Future<String> documentMetadataStrip(String placeId, String path, {bool extended = false});
  /// Replaces metadata of a PDF or Office document into a new sibling file (`_meta`).
  Future<String> documentMetadataWrite(
    String placeId,
    String path, {
    required String author,
    required String description,
    required String date,
    required String place,
    bool extended = false,
  });
  /// A new file `name` in `parent`, never replacing one.
  Future<String> textSaveAs(String placeId, String parent, String name, String text);
  Future<JobInfo> cancel(String jobId);
  Future<List<JobInfo>> jobs();
  /// Job lists as they change; `null` items mark a change in places.
  Stream<List<JobInfo>?> events();
  Future<Map<String, Object?>> settings();
  Future<void> setSetting(String key, Object? value);
  /// Quick Lock: every open vault forgets its keys.
  Future<void> lockAll();

  /// The app lock (a password to enter the app): explicit fail-closed state + lockout wait.
  Future<AppLockStatusInfo> appLockStatus();
  /// Re-attempts opening `state/app-lock.bin` after a temporary `deviceKeyUnavailable` state.
  Future<AppLockStatusInfo> appLockRetryOpen();
  /// Marks the app lock session unlocked after host biometric confirmation using a one-shot JNI token.
  Future<void> appLockMarkBiometricUnlocked(String token);
  /// Throws on a wrong password or while waiting.
  Future<void> appLockVerify(Uint8List password);
  /// Sets a new password; [current] must match when one is set.
  Future<void> appLockSet(Uint8List current, Uint8List fresh);
  Future<void> appLockRemove(Uint8List current);
  int get appLockMinLength;

  /// Creates a single password-encrypted `.paranoic` backup of internal memory («В приложении»)
  /// into `(targetPlaceId, targetPath)` without overwriting existing files.
  Future<BackupSummary> createInternalBackup(String targetPlaceId, String targetPath, String fileName, Uint8List password);

  /// Decrypts a `.paranoic` internal-memory backup and restores files without overwriting.
  Future<RestoreSummary> restoreInternalBackup(String sourcePlaceId, String sourcePath, Uint8List password);
}

enum AppLockStateInfo {
  notConfigured,
  locked,
  unlocked,
  deviceKeyUnavailable,
  corrupt,
}

class AppLockStatusInfo {
  const AppLockStatusInfo({
    required this.state,
    required this.set,
    this.retryAfterMs = 0,
  });
  final AppLockStateInfo state;
  final bool set;
  final int retryAfterMs;
}

class PlaceInfo {
  const PlaceInfo(this.id, this.name, {required this.writable, required this.removable});
  final String id, name;
  final bool writable, removable;
}

class EntryInfo {
  const EntryInfo(this.path, this.name, {required this.folder, required this.bytes, this.modifiedMs, this.link = false});
  final String path, name;
  final bool folder;
  /// A symbolic link: never opened by its path here (it may point out of the place); only through the core.
  final bool link;
  final int bytes;
  final int? modifiedMs;
}

enum JobState { queued, running, done, failed, cancelled, attention }

class JobInfo {
  const JobInfo(this.id, this.kind, this.state, {required this.done, this.total, required this.canCancel, this.target, this.error});
  final String id;
  /// create, copy, move, delete, save, recovery, rename.
  final String kind;
  final JobState state;
  final int done;
  final int? total;
  final bool canCancel;
  /// Relative path of the target, for the title.
  final String? target;
  final int? error;
}

/// The file changed since it was opened: nothing was written.
/// A new file cannot take the name of an existing item.
class FileNameTaken implements Exception {
  const FileNameTaken();
}

class FileChanged implements Exception {
  const FileChanged();
}

/// An archive or server needs a password (or the given one is wrong).
class PasswordNeeded implements Exception {
  const PasswordNeeded();
}

/// Pinned server TLS certificate changed (possible MitM / interception).
class CertMismatch implements Exception {
  const CertMismatch();
}

/// The owner stopped the work: nothing unfinished was left behind.
class WorkStopped implements Exception {
  const WorkStopped();
}

/// Destination storage ran out of free space (ENOSPC / StorageFull).
class NoSpaceError implements Exception {
  const NoSpaceError();
}

/// Too much for the destination or the format: a file larger than the drive can hold (FAT32: 4 GB), too many files.
class LimitError implements Exception {
  const LimitError();
}

class ServerCertInfo {
  const ServerCertInfo({
    required this.host,
    required this.port,
    required this.sha256Hex,
    required this.sha256Colon,
    required this.trustedByCa,
  });
  final String host;
  final int port;
  final String sha256Hex;
  final String sha256Colon;
  final bool trustedByCa;
}

class SavedServerInfo {
  const SavedServerInfo({
    required this.id,
    required this.label,
    required this.url,
    required this.user,
    required this.connected,
    required this.rememberPassword,
    this.pinnedCert,
  });
  final String id;
  final String label;
  final String url;
  final String user;
  final bool connected;
  final bool rememberPassword;
  final String? pinnedCert;
}

class DocMetadataInfo {
  const DocMetadataInfo({
    required this.format,
    required this.author,
    required this.title,
    required this.description,
    required this.date,
    required this.place,
    required this.software,
    required this.hasExtra,
    this.hasCommentsOrRevisions = false,
    this.hasAttachments = false,
    this.hasSignatures = false,
    this.hasIncrementalRevisions = false,
  });
  final String format;
  final String author;
  final String title;
  final String description;
  final String date;
  final String place;
  final String software;
  final bool hasExtra;
  final bool hasCommentsOrRevisions;
  final bool hasAttachments;
  final bool hasSignatures;
  final bool hasIncrementalRevisions;

  bool get isEmpty =>
      author.isEmpty &&
      title.isEmpty &&
      description.isEmpty &&
      date.isEmpty &&
      place.isEmpty &&
      software.isEmpty &&
      !hasExtra &&
      !hasCommentsOrRevisions &&
      !hasAttachments &&
      !hasSignatures &&
      !hasIncrementalRevisions;
}

class ArchiveEntryInfo {
  const ArchiveEntryInfo(this.path, {required this.folder, required this.size, required this.encrypted, required this.weak});
  final String path;
  final bool folder, encrypted, weak;
  final int size;
}

/// A run of text with its style.
typedef DocRun = ({String text, bool bold, bool italic, bool underline});

/// `kind` 1 paragraph (`heading` 0 title, 1–9 heading), 2 table, 3 image.
class DocBlock {
  const DocBlock(this.kind, {this.heading, this.list = false, this.runs = const [], this.rows = const [], this.image, this.description});
  final int kind;
  final int? heading;
  final bool list;
  final List<DocRun> runs;
  final List<List<String>> rows;
  final Uint8List? image;
  final String? description;
}

class OfficeDoc {
  const OfficeDoc({required this.workbook, required this.blocks, required this.sheets, required this.truncated});
  final bool workbook, truncated;
  final List<DocBlock> blocks;
  final List<({String name, List<List<String>> rows})> sheets;
}

/// A file a player reads through a loopback address; [close] ends the stream and forgets the address.
class MediaSource {
  const MediaSource(this.uri, this.close, {this.protected = false});
  final Uri uri;
  final Future<void> Function() close;
  final bool protected;
}

/// Disk space, sizes and counts by kind (photos, videos, audio, documents, archives, other), files changed per day.
class PlaceOverview {
  const PlaceOverview({required this.total, required this.free, required this.kindBytes, required this.kindCounts,
      required this.downloads, required this.week, required this.partial, this.folders = const []});
  final int total, free, downloads;
  final List<int> kindBytes, kindCounts, week;
  final List<(String, int)> folders;
  final bool partial;
}

class DocumentCatalog {
  const DocumentCatalog(this.entries, {required this.partial});
  final List<(String, EntryInfo)> entries;
  final bool partial;
}

class CleanupReport {
  const CleanupReport(
    this.duplicates,
    this.largeFiles, {
    required this.partial,
    this.duplicateHashes = const [],
    this.deep = false,
    this.scannedFiles = 0,
    this.reclaimableBytes = 0,
  });
  final List<List<EntryInfo>> duplicates;
  final List<String> duplicateHashes;
  final List<EntryInfo> largeFiles;
  final bool partial;
  final bool deep;
  final int scannedFiles;
  final int reclaimableBytes;
}

class DuplicateDeleteCandidateInfo {
  const DuplicateDeleteCandidateInfo({
    required this.placeId,
    required this.targetPath,
    required this.keeperPath,
    required this.expectedSize,
    required this.expectedHash,
    required this.hashKind,
  });
  final String placeId;
  final String targetPath;
  final String keeperPath;
  final int expectedSize;
  final String expectedHash;
  final String hashKind;
}

class VerifiedDuplicateDeleteInfo {
  const VerifiedDuplicateDeleteInfo({
    required this.trashedPaths,
    required this.deletedPermanentlyPaths,
    required this.skippedChangedPaths,
    required this.failedPaths,
    required this.trashedBytes,
    required this.freedBytes,
  });
  final List<String> trashedPaths;
  final List<String> deletedPermanentlyPaths;
  final List<String> skippedChangedPaths;
  final List<String> failedPaths;
  final int trashedBytes;
  final int freedBytes;
}

/// Outcome of a QR transfer session, distinguishing partial saves from complete failure.
enum TransferOutcome { inProgress, completed, partial, cancelled, failed }

/// One normalized entry of an incoming QR transfer manifest.
class TransferManifestItem {
  const TransferManifestItem({required this.name, required this.size});
  final String name;
  final int size;
}

/// Paginated slice of the full incoming QR transfer manifest held in Rust.
class TransferManifestPage {
  const TransferManifestPage({required this.items, required this.total, required this.offset, required this.digest});
  final List<TransferManifestItem> items;
  final int total, offset;
  final String digest;
}

/// Incoming QR file held in staging awaiting explicit owner confirmation (`warning` or `uninspectable`).
class TransferFileWarning {
  const TransferFileWarning({required this.fileName, required this.verdict, required this.issues});
  final String fileName;
  final String verdict;
  final List<String> issues;
  bool get isUninspectable => verdict == 'uninspectable';
}

/// `phase`: 1 waiting, 2 transferring, 3 done, 4 failed, 5 cancelled, 6 awaiting manifest confirmation,
/// 7 awaiting file security warning confirmation.
/// `error`: 0 none, 1 authentication, 2 timeout, 3 declined, 4 integrity, 5 network, 6 storage,
/// 7 limits, 8 invalid code.
class TransferInfo {
  const TransferInfo({
    required this.phase,
    this.outcome = TransferOutcome.inProgress,
    required this.filesDone,
    required this.filesTotal,
    required this.bytesDone,
    required this.bytesTotal,
    required this.current,
    required this.stored,
    required this.error,
    this.manifestDigest = '',
    this.pendingWarning,
  });
  final int phase, filesDone, filesTotal, bytesDone, bytesTotal, error;
  final TransferOutcome outcome;
  final String current;
  final List<String> stored;
  final String manifestDigest;
  final TransferFileWarning? pendingWarning;
}

/// `reason`: 1 interrupted while writing, 2 old version left in a hidden backup, 3 folder operation or transfer stopped
/// part-way, 4 prepared result (archive extraction, vault) interrupted, 5 Cryptomator reorganisation interrupted, 0 other.
class AttentionInfo {
  const AttentionInfo(this.job, {required this.reason, required this.canRestore, required this.canDiscard, required this.canFinish, required this.canAccept});
  final JobInfo job;
  final int reason;
  final bool canRestore, canDiscard, canFinish, canAccept;
}

/// Security verdict for an incoming file arriving via «Share» or QR transfer.
class IncomingFileVerdict {
  const IncomingFileVerdict({
    required this.safeName,
    required this.bytes,
    required this.detectedKind,
    required this.detectedMime,
    required this.verdict,
    required this.issues,
  });

  final String safeName;
  final int bytes;
  final String detectedKind;
  final String detectedMime;
  /// `ok`, `warning`, `uninspectable`, or `blocked`.
  final String verdict;
  /// Stable issue codes: `bidi_spoof`, `path_traversal_name`, `extension_mismatch`,
  /// `executable_payload`, `zip_bomb`, `archive_path_traversal`, `archive_corrupt`,
  /// `encrypted_archive`, `size_limit`, `empty_file`.
  final List<String> issues;

  bool get isBlocked => verdict == 'blocked';
  bool get isWarning => verdict == 'warning';
  bool get isUninspectable => verdict == 'uninspectable';
  bool get needsReview => isWarning || isUninspectable;
  bool get isOk => verdict == 'ok';
}

/// Outcome of creating an encrypted internal-memory backup.
class BackupSummary {
  const BackupSummary({
    required this.outputName,
    required this.filesCount,
    required this.dirsCount,
    required this.bytes,
  });

  final String outputName;
  final int filesCount;
  final int dirsCount;
  final int bytes;
}

/// Outcome of restoring an encrypted internal-memory backup.
class RestoreSummary {
  const RestoreSummary({
    required this.restoredFiles,
    required this.restoredDirs,
    required this.skippedExisting,
  });

  final int restoredFiles;
  final int restoredDirs;
  final int skippedExisting;
}

enum TrashSupportMode { supported, unsupported, unavailable }

enum TrashCatalogStateInfo { ready, missing, locked, corrupt, recovering }

enum TrashEntryStateInfo { moving, ready, restoring, purging, needsAttention, orphaned }

/// O(1) summary stats for the Files hub & Trash screen header.
class TrashStatsInfo {
  const TrashStatsInfo({
    required this.readyCount,
    required this.totalBytes,
    required this.unavailableCount,
    required this.pendingCount,
    required this.orphanedCount,
    required this.catalogState,
    required this.clockJumpPaused,
  });

  final int readyCount;
  final int totalBytes;
  final int unavailableCount;
  final int pendingCount;
  final int orphanedCount;
  final TrashCatalogStateInfo catalogState;
  final bool clockJumpPaused;
}

/// One entry in the same-volume Trash v2 catalog.
class TrashItemInfo {
  const TrashItemInfo({
    required this.id,
    required this.placeId,
    required this.path,
    required this.name,
    required this.folder,
    required this.bytes,
    required this.approx,
    this.sizePending = false,
    required this.deletedMs,
    this.discoveredMs = 0,
    this.detectedKind,
    this.state = TrashEntryStateInfo.ready,
    required this.available,
  });

  final String id;
  final String placeId;
  final String path;
  final String name;
  final bool folder;
  final int bytes;
  /// True when a folder exceeded the 5 000-entry size walk cap (UI shows `≥`).
  final bool approx;
  /// True while background folder sizing is still running (UI shows «Размер уточняется»).
  final bool sizePending;
  final int deletedMs;
  final int discoveredMs;
  final String? detectedKind;
  final TrashEntryStateInfo state;
  /// True when the item's drive/place is currently connected and its volume identity matches.
  final bool available;
}

class TrashFailureInfo {
  const TrashFailureInfo({required this.placeId, required this.path, required this.error});
  final String placeId;
  final String path;
  final String error;
}

class TrashReportInfo {
  const TrashReportInfo({required this.items, this.succeededIds = const [], required this.failed});
  /// Moved spots (`trashMove`), actual restored spots (`trashRestore`), or purged spots (`trashPurge`).
  final List<({String placeId, String path})> items;
  /// Exact UUIDs of catalog entries that succeeded (for exact matching even with duplicate names).
  final List<String> succeededIds;
  final List<TrashFailureInfo> failed;
}

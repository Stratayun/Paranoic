import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/reading_places.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/home/storage_meter.dart' show triggerStorageBurn;
import 'package:paranoic/features/viewers/live_viewers.dart' show MediaFile, PlaceFile, photoExtensions;
import 'package:paranoic/services/app_start.dart' show ExternalOperation, runWithoutHideLock;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/thumb_queue.dart';
import 'package:paranoic/platform/core_vaults.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/design/l10n.dart';

part 'opened_files.dart';

/// The Rust core as the screens see it: places, listings, media and history come from the core.
///
/// Listings are asked for asynchronously: the first call returns what is cached (empty while loading) and
/// `changes` fires when the answer arrives, so the screens stay synchronous for now.
class LiveCore {
  LiveCore(this.services) { active = this; }
  final CoreServices services;

  /// The running core, for widgets that draw thumbnails of the folder open in Files.
  static LiveCore? active;

  /// Where reading and watching stopped, for ordinary files only.
  late final reading = ReadingPlaces(services);

  /// Strictly bounded LRU caches + LIFO cancellable queues for ordinary file thumbnails and video covers.
  final photoThumbs = ThumbQueue(maxConcurrent: 4, maxBytes: 18 << 20, maxEntries: 900);
  final videoCovers = ThumbQueue(maxConcurrent: 2, maxBytes: 6 << 20, maxEntries: 300);

  /// Cancellable thumbnail request for a file row/tile in Files.
  ThumbHandle? requestFileThumb(FileEntry e, {required void Function(Uint8List) onData, VoidCallback? onError}) {
    if (e.folder || !Prefs.get<bool>('files.thumbs') || !photoExtensions.contains(e.extension)) return null;
    final placeId = _open.id;
    final key = 'f:240:$placeId/${e.id}/${e.bytes}/${e.modifiedMs}';
    return photoThumbs.request(
      key,
      () => services.imagePng(placeId, e.id, 240).then<Uint8List?>((v) => v, onError: (_) => null),
      onData: onData,
      onError: onError,
    );
  }

  /// Resolves the local filesystem path for an entry in the currently open ordinary place, or null if remote.
  String? localPathForEntry(FileEntry e) => localPathSync(_open.id, e.id);

  /// One-shot photo thumbnail lookup for Files.
  Future<Uint8List?>? thumbnail(FileEntry e) {
    if (e.folder || !Prefs.get<bool>('files.thumbs') || !photoExtensions.contains(e.extension)) return null;
    final placeId = _open.id;
    final key = 'f:240:$placeId/${e.id}/${e.bytes}/${e.modifiedMs}';
    return photoThumbs.fetch(key, () => services.imagePng(placeId, e.id, 240).then<Uint8List?>((v) => v, onError: (_) => null));
  }

  final _changes = ValueNotifier<int>(0);
  final _listings = <String, List<FileEntry>>{};
  final _loading = <String, int>{};
  final _listingRetryAfter = <String, DateTime>{};
  int _listingGen = 0;
  List<PlaceInfo> _places = const [];
  List<SavedServerInfo> _savedServers = const [];
  final _finished = <String>{};

  Listenable get changes => _changes;

  /// All saved own/WebDAV servers (connected or not); refreshed whenever places reload.
  List<SavedServerInfo> get savedServers => _savedServers;

  /// Saved servers that are not currently connected (shown in Files so tapping connects on demand).
  List<SavedServerInfo> get disconnectedServers => [for (final s in _savedServers) if (!s.connected) s];

  /// True when [placeId] is a saved or connected remote WebDAV/Nextcloud server.
  bool isServerPlace(String placeId) => _savedServers.any((s) => s.id == placeId);

  /// Loads places and keeps listening for changes. Call once after start.
  Future<void> open() async {
    await reloadPlaces();
    unawaited(purgeExpiredTrash());
    unawaited(refreshHome());
    unawaited(refreshLabels());
    // The hidden-files setting changes what a listing shows: ask again.
    var hidden = Prefs.get<bool>('files.hidden');
    Prefs.values.addListener(() {
      if (Prefs.get<bool>('files.hidden') == hidden) return;
      hidden = Prefs.get<bool>('files.hidden');
      invalidateListings();
    });
    services.events().listen((jobs) {
      if (jobs == null) {
        unawaited(reloadPlaces().then((_) => refreshHome()));
      } else {
        for (final j in jobs) {
          _latestJobs[j.id] = j;
          final waiter = _jobWaiters[j.id];
          if (waiter != null && !waiter.isCompleted && j.state != JobState.queued && j.state != JobState.running) {
            waiter.complete(j);
          }
        }
        // A job that has just finished may have changed any open folder: ask again, once per job.
        final finished = [for (final j in jobs) if (j.state == JobState.done && _finished.add(j.id)) j];
        if (finished.isNotEmpty) {
          invalidateListings();
        }
      }
    });
  }

  final _latestJobs = <String, JobInfo>{};
  final _jobWaiters = <String, Completer<JobInfo>>{};
  final _placeRoots = <String, String>{};
  String _placeSignature = '';
  /// Symbolic links seen in listings (`placeId/path`): their path is never built here, so nothing decodes or plays
  /// them by path; they go through the core, which refuses links out of the place.
  final _links = <String>{};

  Future<void> reloadPlaces() async {
    // The device's own storage comes first; connected servers next; the app's private folder last.
    final all = await services.places();
    try {
      _savedServers = await services.savedServers();
    } catch (_) {
      _savedServers = const [];
    }
    int rank(PlaceInfo p) => !p.removable ? 3 : isServerPlace(p.id) ? 2 : p.name == internalMemoryName ? 0 : 1;
    _places = [...all]..sort((a, b) => rank(a).compareTo(rank(b)));
    await _cachePlaceRoots(_places);
    final sig = [for (final p in _places) p.id].join('\u0000');
    if (sig != _placeSignature) {
      _placeSignature = sig;
      _media = null;
      _mediaCache = null;
      _mediaEpoch++;
      _refreshGeneration++;
      if (_refreshing) _refreshPending = true;
      final activeIds = {for (final p in _places) p.id};
      _externalDrives = [for (final d in _externalDrives) if (activeIds.contains(d.placeId)) d];
      photoThumbs.clear();
      videoCovers.clear();
    }
    invalidateListings();
  }

  Future<void> _cachePlaceRoots(List<PlaceInfo> places) async {
    for (final p in places) {
      try {
        final root = await services.placeRoot(p.id);
        if (root != null && root.isNotEmpty) {
          _placeRoots[p.id] = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
        }
      } catch (_) {}
    }
  }

  /// Synchronous local filesystem path for an ordinary local place file, or null for remote/unmapped places.
  String? localPathSync(String placeId, String path) {
    final root = _placeRoots[placeId];
    if (root == null || root.isEmpty) return null;
    if (path.isEmpty) return root;
    if (path.startsWith('/') || path.contains('..') || path.contains('\\')) return null;
    if (_links.contains('$placeId/$path')) return null;
    return '$root/$path';
  }

  /// Android without "All files access": Files shows how to grant it.
  final storageNeeded = ValueNotifier<bool>(false);

  /// True while Files screen has active multi-selection (hides floating '+' button so selection bar is unobstructed).
  final filesSelecting = ValueNotifier<bool>(false);

  /// The folder open in Files, for actions that create something "here": the place's id and the path in it.
  String? openPlace;
  String openPath = '';

  /// Creates a folder in the folder open in Files; the job shows in the tasks panel.
  Future<void> createFolder(String name) async {
    final info = placeById(openPlace) ?? _places.firstOrNull;
    if (info == null) throw StateError('no place');
    await services.createFolder(info.id, openPath, name);
  }

  /// Lets the owner pick a folder on the device and connects it as a place; returns the place's id.
  Future<String?> attachFolder() async {
    final path = await runWithoutHideLock(
      () => getDirectoryPath(confirmButtonText: t.commonConnect),
      operation: ExternalOperation.filePicker,
    );
    if (path == null) return null;
    return attachFolderAt(path);
  }

  /// Connects a local filesystem path directly as a place (used by Paranoic's in-app folder picker
  /// so Android never pops up the restricted system SAF PickActivity).
  Future<String> attachFolderAt(String absolutePath) async {
    final place = await services.attachFolder(absolutePath);
    await reloadPlaces();
    return place.id;
  }

  final _safUris = <String, String>{};

  /// Connects an Android SAF folder (`ACTION_OPEN_DOCUMENT_TREE`) for "selected folders only" mode.
  Future<String> attachSafFolder(String treeUri, String label) async {
    final place = await services.attachSafFolder(treeUri, label);
    _safUris[place.id] = treeUri;
    await reloadPlaces();
    unawaited(refreshHome());
    return place.id;
  }

  /// True when [placeId] is an Android SAF document-tree folder (removable, not a WebDAV server,
  /// and has no local POSIX filesystem path).
  bool isSafPlace(String placeId) {
    if (_safUris.containsKey(placeId)) return true;
    final p = placeById(placeId);
    if (p == null || !p.removable || isServerPlace(placeId)) return false;
    return !_placeRoots.containsKey(placeId);
  }

  /// True when [placeId] is a user-connected folder (SAF or manually attached local folder),
  /// excluding the app's own folder, internal memory, removable USB/SD drives, and WebDAV servers.
  bool isConnectedFolder(String placeId) {
    final p = placeById(placeId);
    if (p == null || !p.removable) return false;
    return !isServerPlace(placeId) && !isInternalMemory(placeId) && !isRemovableVolume(placeId);
  }

  /// Disconnects a user-connected folder (SAF or local) without touching its files on disk.
  Future<void> disconnectFolder(String placeId) async {
    await services.forgetPlace(placeId);
    final uri = _safUris.remove(placeId);
    if (uri != null && uri.isNotEmpty) {
      await Device.current.storageAccess?.releaseSafFolder(uri);
    }
    _placeRoots.remove(placeId);
    await reloadPlaces();
    unawaited(refreshHome());
  }

  PlaceInfo get _open => placeById(openPlace) ?? _places.first;

  /// Opens a text file of the folder open in Files for editing through the core.
  Future<TextSource> openText(FileEntry e, {String? placeId}) async {
    final place = placeId ?? _open.id, path = e.id;
    final (text, version) = await services.textOpen(place, path);
    return _textSource(place, path, e.name, text, version);
  }

  /// Notes are Markdown files in this folder of the app's own place (Documents → «В приложении»).
  static const notesFolder = 'Заметки';

  /// Scanned PDFs default to this folder in the app's own place.
  static const scansFolder = 'Сканы';

  /// Copies of files opened from other apps while they are on the screen; never listed.
  static const openedFolder = '.pfm-opened';

  Future<(String, String)?> _appSubfolder(String folder) async {
    final id = appPlaceId;
    if (id == null) return null;
    final present = (await services.list(id, '')).any((e) => e.folder && e.path == folder);
    if (!present) await _waitJob(await services.createFolder(id, '', folder));
    invalidateListings();
    return (id, folder);
  }

  /// The place and folder new notes go to, created on first use; null without the app's own place.
  Future<(String, String)?> notesHome() => _appSubfolder(notesFolder);

  /// The place and folder new scans go to by default, created on first use; null without the app's own place.
  Future<(String, String)?> scansHome() => _appSubfolder(scansFolder);

  Future<void> _waitJob(
    JobInfo submitted, {
    String label = 'job',
    Duration stallTimeout = const Duration(seconds: 45),
    Duration maxTimeout = const Duration(minutes: 5),
  }) async {
    var current = _latestJobs[submitted.id] ?? submitted;
    if (current.state == JobState.queued || current.state == JobState.running) {
      final waiter = _jobWaiters.putIfAbsent(submitted.id, () => Completer<JobInfo>());
      final hardDeadline = DateTime.now().add(maxTimeout);
      var lastProgressAt = DateTime.now();
      var lastDone = current.done;
      var lastState = current.state;
      try {
        while (current.state == JobState.queued || current.state == JobState.running) {
          final now = DateTime.now();
          if (!now.isBefore(hardDeadline) || now.difference(lastProgressAt) >= stallTimeout) {
            break;
          }
          // Wake immediately when Rust pushes a terminal event; otherwise poll gently (250 ms)
          // so we never starve the SQLite/Keystore journal lock on Android.
          await Future.any<void>([
            waiter.future.then((_) {}),
            Future<void>.delayed(const Duration(milliseconds: 250)),
          ]);
          final pushed = _latestJobs[submitted.id];
          if (pushed != null && (pushed.state != current.state || pushed.done != current.done)) {
            current = pushed;
          } else {
            final list = await services.jobs();
            final match = list.where((j) => j.id == submitted.id).firstOrNull;
            if (match != null) {
              _latestJobs[match.id] = match;
              current = match;
            }
          }
          if (current.done != lastDone || current.state != lastState) {
            lastDone = current.done;
            lastState = current.state;
            lastProgressAt = DateTime.now();
          }
        }
      } finally {
        if (identical(_jobWaiters[submitted.id], waiter)) {
          _jobWaiters.remove(submitted.id);
        }
      }
    }
    if (current.state != JobState.done) {
      final errCode = current.error != null ? ' (code=${current.error})' : '';
      throw StateError('$label ${current.state.name}$errCode');
    }
  }

  /// Creates an empty text file and opens that exact version for editing.
  Future<TextSource> createText(String place, String parent, String name, {String text = ''}) async {
    final office = writableOffice(name);
    // A table starts empty; the comma template of a CSV means nothing in it.
    if (name.toLowerCase().endsWith('.xlsx')) text = '';
    final version = await (office ? services.officeTextSaveAs : services.textSaveAs)(place, parent, name, text);
    invalidateListings();
    final path = parent.isEmpty ? name : '$parent/$name';
    return _textSource(place, path, name, text, version, office: office);
  }

  /// Documents the core can write.
  static bool writableOffice(String name) => const ['.docx', '.odt', '.xlsx'].any(name.toLowerCase().endsWith);

  /// The editable text of a document made in the app; null for one made elsewhere, which is only shown.
  Future<TextSource?> openOfficeText(String place, String path, String name) async {
    if (!writableOffice(name)) return null;
    final opened = await services.officeTextOpen(place, path);
    return opened == null ? null : _textSource(place, path, name, opened.$1, opened.$2, office: true);
  }

  void invalidateListings() {
    _listingGen++;
    _listings.clear();
    _loading.clear();
    _listingRetryAfter.clear();
    _changes.value++;
  }

  TextSource _textSource(String place, String path, String name, String text, String version, {bool office = false}) {
    final parent = path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
    return TextSource(text, (content) async {
      version = await (office ? services.officeTextSave : services.textSave)(place, path, version, content);
      invalidateListings();
    }, (content) async {
      final dot = name.lastIndexOf('.');
      final copy = dot > 0 ? t.fileCopyNameWithExt(name.substring(0, dot), name.substring(dot)) : t.fileCopyName(name);
      await (office ? services.officeTextSaveAs : services.textSaveAs)(place, parent, copy, content);
      invalidateListings();
      return copy;
    });
  }

  /// A file of the folder open in Files, for the viewers that read it through the core.
  PlaceFile fileOf(FileEntry e, {String? placeId}) => PlaceFile(services, placeId ?? _open.id, e.id, e.name);

  Future<({List<(String, FileEntry)> entries, bool partial})> documents() async {
    final catalog = await services.documentCatalog();
    return (entries: [for (final (place, entry) in catalog.entries) (place, _entry(entry, place))], partial: catalog.partial);
  }

  /// Photos, videos and audio of every place for the Media screen; scanned once, again on [refresh].
  Future<List<MediaFile>>? _media;
  List<MediaFile>? _mediaCache;
  int _mediaEpoch = 0;
  List<MediaFile>? get mediaCache => _mediaCache;

  Future<List<MediaFile>> media({bool refresh = false}) {
    if (refresh) {
      _media = null;
      _mediaCache = null;
    }
    return _media ??= _loadMedia(++_mediaEpoch);
  }

  /// Synchronously removes deleted/trashed/moved items (and deleted folder subtrees) from the live
  /// media list so Media updates on the exact same frame (0 ms) without waiting for Android MediaStore.
  void evictMediaByIds(Set<String> fileIds, {Set<String> folderPrefixes = const {}}) {
    if (fileIds.isEmpty && folderPrefixes.isEmpty) return;
    final current = _mediaCache;
    if (current != null) {
      final next = [
        for (final m in current)
          if (!fileIds.contains(m.file.id) && !folderPrefixes.any((p) => m.file.id.startsWith(p))) m,
      ];
      if (next.length != current.length) {
        _mediaCache = next;
        _media = Future<List<MediaFile>>.value(next);
        recentPhotos = [for (final m in next) if (m.hasPhotoPreview) m].take(4).toList();
        _changes.value++;
      }
    }
  }

  Future<List<MediaFile>> _loadMedia(int epoch) async {
    // On Android, `services.mediaScan` uses AndroidMediaBridge (packed MediaStore over JNI,
    // skipping vaults, populating URI cache for instant loadThumbnail). Warm durations alongside.
    unawaited(_warmDurations());
    final list = await _scanMedia();
    if (epoch == _mediaEpoch) {
      _mediaCache = list;
      recentPhotos = [for (final m in list) if (m.hasPhotoPreview) m].take(4).toList();
      _changes.value++;
    }
    return list;
  }

  Future<List<MediaFile>> _scanMedia() async {
    final all = <MediaFile>[];
    for (final p in _places) {
      try {
        for (final e in await services.mediaScan(p.id)) {
          all.add(MediaFile(PlaceFile(services, p.id, e.path, e.name), place: _title(p), bytes: e.bytes, modifiedMs: e.modifiedMs ?? 0));
        }
      } catch (_) {
        // A place that cannot be listed adds nothing.
      }
    }
    all.sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
    return all;
  }

  /// Populates video/audio play lengths from the Android system index (read-only, non-blocking).
  Future<void> _warmDurations() async {
    try {
      final index = await services.mediaIndex();
      if (index.isEmpty) return;
      final roots = <(PlaceInfo, String)>[];
      for (final p in _places) {
        final root = await services.placeRoot(p.id);
        if (root != null && root.isNotEmpty) roots.add((p, root.endsWith('/') ? root : '$root/'));
      }
      roots.sort((a, b) => b.$2.length.compareTo(a.$2.length));
      var added = false;
      for (final (path, _, _, duration) in index) {
        if (duration <= 0) continue;
        final hit = roots.where((r) => path.startsWith(r.$2)).firstOrNull;
        if (hit == null) continue;
        final relative = path.substring(hit.$2.length);
        final key = '${hit.$1.id}/$relative';
        if (_durations[key] != duration) {
          _durations[key] = duration;
          added = true;
        }
      }
      if (added) _changes.value++;
    } catch (_) {
      // System index is optional (desktop / no permission).
    }
  }

  final _durations = <String, int>{};

  /// A video's or a track's length from the system index; null when unknown (desktop, a file the index skips).
  Duration? durationOf(MediaFile f) {
    final ms = _durations['${f.file.placeId}/${f.file.path}'];
    return ms == null ? null : Duration(milliseconds: ms);
  }

  String _mediaThumbKey(MediaFile f, [int side = 440]) => 'm:$side:${f.file.placeId}/${f.file.path}/${f.bytes}/${f.modifiedMs}';
  String _videoCoverKey(MediaFile f) => 'v:512:${f.file.placeId}/${f.file.path}/${f.modifiedMs}';

  /// Cancellable photo tile thumbnail request for Media (440 px crisp WebP, LIFO prioritized, bounded LRU).
  ThumbHandle requestMediaThumb(MediaFile f, {required void Function(Uint8List) onData, VoidCallback? onError}) =>
      photoThumbs.request(
        _mediaThumbKey(f),
        () => services.imagePng(f.file.placeId, f.file.path, 440).then<Uint8List?>((v) => v, onError: (_) => null),
        onData: onData,
        onError: onError,
      );

  /// Cancellable video cover request for Media (512 px crisp WebP, bounded 2-wide pool, bounded LRU).
  ThumbHandle requestVideoCover(MediaFile f, {required void Function(Uint8List) onData, VoidCallback? onError}) =>
      videoCovers.request(
        _videoCoverKey(f),
        () => services.videoFrame(f.file.placeId, f.file.path, 512).catchError((_) => null),
        onData: onData,
        onError: onError,
      );

  /// Synchronous LRU cache lookup (0 ms) for instant Hero preview when opening a photo.
  Uint8List? peekMediaThumb(MediaFile f, {int side = 440}) => photoThumbs.peek(_mediaThumbKey(f, side));

  /// Synchronous lookup of any cached thumbnail for a PlaceFile id (`placeId/path`).
  Uint8List? peekThumbByFileId(String fileId) =>
      photoThumbs.peekByPrefix('m:440:$fileId/') ?? photoThumbs.peekByPrefix('m:512:$fileId/');

  Future<List<MediaFile>> refreshMedia() {
    photoThumbs.clear();
    videoCovers.clear();
    final next = media(refresh: true);
    _changes.value++;
    return next;
  }

  bool _mediaSyncing = false;
  bool _mediaRescanQueued = false;

  static bool _mediaListsEqual(List<MediaFile> a, List<MediaFile> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x.file.id != y.file.id || x.bytes != y.bytes || x.modifiedMs != y.modifiedMs) return false;
    }
    return true;
  }

  /// Seamlessly re-scans media in the background (on MediaStore ContentObserver or app resume)
  /// without clearing cached thumbnails or flashing a loading spinner. Updates UI only if changed.
  Future<void> syncMediaSilent() async {
    if (_mediaSyncing) {
      _mediaRescanQueued = true;
      return;
    }
    _mediaSyncing = true;
    try {
      do {
        _mediaRescanQueued = false;
        final epoch = ++_mediaEpoch;
        unawaited(_warmDurations());
        final list = await _scanMedia();
        if (epoch != _mediaEpoch) continue;
        final prev = _mediaCache;
        if (prev == null || !_mediaListsEqual(prev, list)) {
          _mediaCache = list;
          _media = Future<List<MediaFile>>.value(list);
          recentPhotos = [for (final m in list) if (m.hasPhotoPreview) m].take(4).toList();
          invalidateListings();
        }
      } while (_mediaRescanQueued);
    } catch (_) {
      // Best-effort background refresh.
    } finally {
      _mediaSyncing = false;
    }
  }

  Future<List<String>> _resolveLocalPaths(Iterable<(String placeId, String path)> entries) async {
    final out = <String>[];
    final roots = <String, String?>{};
    for (final (placeId, path) in entries) {
      final fast = localPathSync(placeId, path);
      if (fast != null) {
        out.add(fast);
        continue;
      }
      final root = roots.containsKey(placeId) ? roots[placeId] : (roots[placeId] = await services.placeRoot(placeId));
      if (root != null && root.isNotEmpty) {
        final base = root.endsWith('/') ? root : '$root/';
        out.add(path.isEmpty ? root : '$base$path');
      }
    }
    return out;
  }

  /// Tells the system media index at once that these paths were deleted or moved.
  Future<void> notifyMediaRemoved(Iterable<(String placeId, String path)> entries) async {
    unawaited(reading.forget(entries).catchError((Object _) {}));
    final paths = await _resolveLocalPaths(entries);
    if (paths.isNotEmpty) await Device.current.mediaLibrary?.removed(paths);
  }

  /// Tells the system media index at once about added paths, so Media shows them.
  Future<void> notifyMediaAdded(Iterable<(String placeId, String path)> entries) async {
    final paths = await _resolveLocalPaths(entries);
    if (paths.isNotEmpty) await Device.current.mediaLibrary?.added(paths);
  }

  /// «Открыть с помощью»: the file goes to another app the owner picks.
  Future<bool> openWith(FileEntry e, {String? placeId}) async {
    final place = placeId ?? _open.id;
    final opened = await services.openWith(place, e.id).catchError((_) => false);
    if (opened) rememberFile(place, e.id);
    return opened;
  }

  Future<void> _historyWrites = Future.value();

  void rememberFile(String place, String path) {
    if (!Prefs.get<bool>('home.history') || OpenedFiles.isOpenedCopy(path)) return;
    _historyWrites = _historyWrites.then((_) => services.rememberFile(place, path)).catchError((Object _) {});
  }

  Future<void> clearRecentFiles() {
    final cleared = _historyWrites.then((_) => services.clearRecentFiles()).then((_) => reading.clear());
    _historyWrites = cleared.catchError((Object _) {});
    return cleared;
  }

  Future<List<(String, FileEntry)>> recentFiles() async {
    await _historyWrites;
    return [for (final (place, entry) in await services.recentFiles()) (place, _entry(entry, place))];
  }

  // ------------------------------------------------------------------ Home

  StorageUsage? _storage;
  List<UsageShare>? _usage;
  List<DriveStorageInfo> _externalDrives = const [];
  Set<String> _removablePaths = const {};
  List<CategoryCount>? _categories;
  /// Newest photos for Home's media tile; empty until scanned.
  List<MediaFile> recentPhotos = const [];
  /// Vaults in the app's catalog, for Home; null until known.
  int? vaultCount;
  bool _refreshing = false;
  bool _refreshPending = false;
  int _refreshGeneration = 0;

  static double _gb(int bytes) => bytes / (1 << 30);

  ({List<(String, String, int)> folders, bool partial})? folderSummary;

  /// True when Android is in partial-access ("selected folders only" / SAF) mode without "All files access".
  bool get partialStorageAccess => storageNeeded.value;

  /// Records mounted removable volume root paths (SD cards, USB drives) reported by Android StorageManager.
  void setRemovableVolumePaths(Iterable<String> paths) {
    _removablePaths = {for (final p in paths) if (p.isNotEmpty) p.endsWith('/') ? p.substring(0, p.length - 1) : p};
  }

  bool _isExternalRemovable(PlaceInfo p, String? root) {
    if (!p.removable || isServerPlace(p.id)) return false;
    if (root != null && root.isNotEmpty) {
      final norm = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
      if (_removablePaths.contains(norm)) return true;
      // Fallback heuristic for Android removable volumes mounted under /storage/<UUID> (never /storage/emulated/0).
      if (norm.startsWith('/storage/') && !norm.startsWith('/storage/emulated')) return true;
      if (norm.startsWith('/media/') || norm.startsWith('/run/media/')) return true;
    }
    final low = p.name.toLowerCase();
    return low.contains('usb') || low.contains('sd') || low.contains('съёмн') || low.contains('флеш');
  }

  /// True when [placeId] is an external USB drive or SD card (never internal storage or app folder).
  bool isRemovableVolume(String placeId) {
    final p = placeById(placeId);
    if (p == null) return false;
    return _isExternalRemovable(p, _placeRoots[placeId]);
  }

  /// Mount root path of an external USB/SD drive, or null if [placeId] is not a removable drive.
  Future<String?> removableVolumePath(String placeId) async {
    if (!isRemovableVolume(placeId)) return null;
    final cached = _placeRoots[placeId];
    if (cached != null && cached.isNotEmpty) return cached;
    final root = await services.placeRoot(placeId).catchError((_) => null);
    if (root != null && root.isNotEmpty) _placeRoots[placeId] = root;
    return root;
  }

  static bool _looksLikeUsb(String label) {
    final low = label.toLowerCase();
    return low.contains('usb') || low.contains('otg') || low.contains('флеш') || low.contains('flash');
  }

  /// Fast loader for Home's 4 newest photos without triggering a full gallery scan.
  Future<List<MediaFile>> _loadRecentPhotos(List<PlaceInfo> places, {int limit = 4}) async {
    final cached = _mediaCache;
    if (cached != null) {
      return [for (final m in cached) if (m.hasPhotoPreview) m].take(limit).toList();
    }
    final library = Device.current.mediaLibrary;
    final found = <MediaFile>[];
    if (library != null && !partialStorageAccess) {
      var usedNative = false;
      for (final p in places) {
        if (isServerPlace(p.id)) continue;
        final root = _placeRoots[p.id] ?? await services.placeRoot(p.id).catchError((_) => null);
        if (root == null || root.isEmpty) continue;
        final items = await library.recentPhotos(root, limit: limit);
        if (items != null) {
          usedNative = true;
          for (final item in items) {
            final mf = MediaFile(
              PlaceFile(services, p.id, item.path, item.name),
              place: _title(p),
              bytes: item.bytes,
              modifiedMs: item.modifiedMs,
            );
            if (mf.hasPhotoPreview) found.add(mf);
          }
        }
      }
      if (usedNative) {
        found.sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
        return found.take(limit).toList();
      }
    }
    // Bounded fallback for desktop / partial SAF (never triggers a 5,000-item full gallery scan).
    final perPlaceCap = (limit * 4).clamp(8, 32);
    for (final p in places) {
      if (isServerPlace(p.id)) continue;
      try {
        for (final e in await services.mediaScan(p.id, limit: perPlaceCap)) {
          final mf = MediaFile(
            PlaceFile(services, p.id, e.path, e.name),
            place: _title(p),
            bytes: e.bytes,
            modifiedMs: e.modifiedMs ?? 0,
          );
          if (mf.hasPhotoPreview) found.add(mf);
        }
      } catch (_) {}
    }
    found.sort((a, b) => b.modifiedMs.compareTo(a.modifiedMs));
    return found.take(limit).toList();
  }

  /// Recounts Home's numbers from the core: primary disk space, per-drive USB/SD storage snapshots,
  /// sizes and counts by kind (or total-only under partial access), the week's changes, and 4 newest photos.
  /// Coalesces overlapping refresh requests (`_refreshPending`) and drops stale passes
  /// if places changed mid-flight (`_refreshGeneration`).
  Future<void> refreshHome() async {
    if (_refreshing) {
      _refreshPending = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshPending = false;
        final gen = ++_refreshGeneration;
        final placeSnapshot = List<PlaceInfo>.of(_places);
        await _runRefreshHomePass(gen, placeSnapshot);
      } while (_refreshPending);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _runRefreshHomePass(int gen, List<PlaceInfo> placeSnapshot) async {
    final recentFuture = _loadRecentPhotos(placeSnapshot, limit: 4);
    final primaryViews = <PlaceOverview>[];
    final allViews = <PlaceOverview>[];
    final external = <DriveStorageInfo>[];
    final folders = <(String, String, int)>[];
    var partial = false;
    const ids = ['photo', 'video', 'audio', 'documents', 'archives', 'other'];
    const colors = [0xFF38BDF8, 0xFF818CF8, 0xFFFBBF24, 0xFFFB7185, 0xFFC084FC, 0xFF2DD4BF];

    for (final p in placeSnapshot) {
      if (gen != _refreshGeneration) return;
      try {
        final view = await services.overview(p.id);
        if (gen != _refreshGeneration) return;
        allViews.add(view);
        partial |= view.partial;
        for (final (path, bytes) in view.folders) {
          folders.add((p.id, path, bytes));
        }
        final root = _placeRoots[p.id] ?? await services.placeRoot(p.id);
        if (gen != _refreshGeneration) return;
        if (_isExternalRemovable(p, root)) {
          if (view.total > 0) {
            final totalGb = _gb(view.total);
            final usedGb = _gb((view.total - view.free).clamp(0, view.total));
            final dKinds = [for (var i = 0; i < 6; i++) UsageShare(ids[i], _gb(view.kindBytes[i]), colors[i])]
              ..sort((a, b) => b.gb.compareTo(a.gb));
            final seen = dKinds.fold<double>(0, (s, u) => s + u.gb);
            final rest = (usedGb - seen).clamp(0.0, usedGb);
            final driveUsage = [
              for (final k in dKinds) if (k.gb > 0.001) k,
              if (rest > 0.05) UsageShare('other', rest, 0xFF2DD4BF),
            ];
            final label = placeTitleById(p.id) ?? p.name;
            external.add(DriveStorageInfo(
              placeId: p.id,
              title: label,
              usedGb: usedGb,
              totalGb: totalGb,
              usage: driveUsage,
              isUsb: _looksLikeUsb(label),
            ));
          }
        } else {
          primaryViews.add(view);
        }
      } catch (_) {
        partial = true;
      }
    }
    if (gen != _refreshGeneration) return;

    final activeIds = {for (final p in _places) p.id};
    _externalDrives = [for (final d in external) if (activeIds.contains(d.placeId)) d];
    folders.sort((a, b) => b.$3.compareTo(a.$3));
    folderSummary = (folders: folders.take(20).toList(), partial: partial);
    final diskSource = primaryViews.isNotEmpty ? primaryViews : allViews;
    if (diskSource.isNotEmpty) {
      final disk = diskSource.reduce((a, b) => a.total >= b.total ? a : b);
      if (disk.total > 0) _storage = StorageUsage(_gb(disk.total - disk.free), _gb(disk.total));
      int sum(int i, bool bytes) => allViews.fold<int>(0, (s, v) => s + (bytes ? v.kindBytes[i] : v.kindCounts[i]));
      final used = _storage?.usedGb ?? 0;
      if (partialStorageAccess) {
        // Under partial access, show total used/free only (no incomplete category breakdown).
        _usage = used > 0 ? [UsageShare('other', used, 0xFF38BDF8)] : const [];
      } else {
        final kinds = [for (var i = 0; i < 6; i++) UsageShare(ids[i], _gb(sum(i, true)), colors[i])]
          ..sort((a, b) => b.gb.compareTo(a.gb));
        final seen = kinds.fold<double>(0, (s, u) => s + u.gb);
        final remaining = (used - seen).clamp(0.0, used);
        _usage = [
          ...kinds,
          if (remaining > .05) UsageShare('systemAndAppData', remaining, systemShareColor),
        ];
      }
      _categories = _categoryTiles([
        for (var i = 0; i < 4; i++) sum(i, false),
        allViews.fold<int>(0, (s, v) => s + v.downloads),
      ]);
      _saveHome();
    }
    // The numbers are shown at once; the rest follows.
    _changes.value++;
    final loadedRecent = await recentFuture.catchError((_) => const <MediaFile>[]);
    if (gen != _refreshGeneration) return;
    recentPhotos = loadedRecent;
    try { vaultCount = (await Vaults().listVaults()).length; } catch (_) {}
    await refreshTrashCount();
    if (gen == _refreshGeneration) {
      _changes.value++;
    }
  }

  /// Completes when Home has shown its own lists for the first time; the start mark waits for it a moment.
  Future<void> get homeSettled => _homeSettled.future;
  final _homeSettled = Completer<void>();
  void homeIsSettled() {
    if (!_homeSettled.isCompleted) _homeSettled.complete();
  }

  String? _savedHome;

  /// Home opens with the numbers of the last time (sizes and counts only, no names) instead of dashes.
  void restoreHome(Object? saved) {
    if (_storage != null || saved is! Map) return;
    try {
      final disk = (saved['disk'] as List).cast<num>();
      final usage = [
        for (final [id, gb, color] in (saved['usage'] as List).cast<List<Object?>>())
          UsageShare(id! as String, (gb! as num).toDouble(), color! as int),
      ];
      final counts = (saved['counts'] as List).cast<int>();
      if (disk.length != 2 || disk[1] <= 0 || counts.length != 5) return;
      _storage = StorageUsage(disk[0].toDouble(), disk[1].toDouble());
      _usage = usage;
      _categories = _categoryTiles(counts);
      _savedHome = jsonEncode(saved);
    } catch (_) {
      // Another version's record: Home counts from scratch.
    }
  }

  void _saveHome() {
    final disk = _storage, usage = _usage, tiles = _categories;
    if (disk == null || usage == null || tiles == null) return;
    double short(double gb) => (gb * 100).roundToDouble() / 100;
    final record = {
      'disk': [short(disk.usedGb), short(disk.totalGb)],
      'usage': [for (final u in usage) [u.id, short(u.gb), u.color]],
      'counts': [for (final c in tiles) if (c.id != vaultsTile.id) c.count ?? 0],
    };
    final text = jsonEncode(record);
    if (text == _savedHome) return;
    _savedHome = text;
    unawaited(Future.sync(() => services.setSetting('home', record)).catchError((_) {}));
  }

  static List<CategoryCount> _categoryTiles(List<int> counts) => [
        CategoryCount('photo', 'photoCat', counts[0], 1),
        CategoryCount('video', 'videoCat', counts[1], 2),
        CategoryCount('audio', 'audioCat', counts[2], 3),
        CategoryCount('documents', 'documentCat', counts[3], 2),
        CategoryCount('downloads', 'downloadCat', counts[4], 0),
        vaultsTile,
      ];

  StorageUsage get deviceStorage => _storage ?? const StorageUsage(0, 1);
  List<UsageShare> get usage => _usage ?? const [];
  List<DriveStorageInfo> get externalDrives => _externalDrives;
  List<CategoryCount> get categories => _categories ?? const [
        CategoryCount('photo', 'photoCat', null, 1), CategoryCount('video', 'videoCat', null, 2), CategoryCount('audio', 'audioCat', null, 3),
        CategoryCount('documents', 'documentCat', null, 2), CategoryCount('downloads', 'downloadCat', null, 0),
        vaultsTile,
      ];

  /// Favourites ("Избранное"), as "place\u0000path" — for the Files and Media filters.
  Set<String> favouriteKeys = const {};

  Future<void> refreshLabels() async {
    try {
      favouriteKeys = {for (final (place, e) in await services.labelledFiles(favoritesLabel)) '$place\u0000${e.path}'};
      _changes.value++;
    } catch (_) {}
  }

  bool isFavourite(String placeId, String path) => favouriteKeys.contains('$placeId\u0000$path');

  /// The star: removes it when every one of [files] has it, else gives it to all. Returns whether they have it now.
  Future<bool> toggleFavourite(List<(String placeId, String path)> files) async {
    final on = !files.every((f) => isFavourite(f.$1, f.$2));
    try {
      for (final (place, path) in files) {
        // The core keeps labels as a list; whatever else is there stays.
        final other = [for (final l in await services.fileLabels(place, path)) if (l != favoritesLabel) l];
        await services.setFileLabels(place, path, [...other, if (on) favoritesLabel]);
      }
    } finally {
      await refreshLabels();
    }
    return on;
  }

  /// Received files appeared in the folder open in Files: list it again.
  void afterTransfer() => invalidateListings();

  /// The place id and path of the folder open in Files.
  (String, String) get here => (_open.id, openPath);

  /// The format of an encrypted folder by its marker file: `false` Paranoic, `true` Cryptomator, null for a plain folder.
  static bool? vaultFormat(Iterable<FileEntry> entries) {
    final names = {for (final e in entries) if (!e.folder) e.name};
    if (names.contains('paranoic.vault')) return false;
    if (names.contains('vault.cryptomator') || names.contains('masterkey.cryptomator')) return true;
    return null;
  }

  /// True when [placeId]/[path] is an encrypted vault folder (Paranoic or Cryptomator),
  /// or resides inside the app's internal `Хранилища` folder.
  Future<bool> isVaultFolder(String placeId, String path) async {
    if (path.isEmpty) return false;
    if (placeId == appPlaceId && (path == vaultsFolder || path.startsWith('$vaultsFolder/'))) {
      return true;
    }
    try {
      final children = await services.list(placeId, path);
      for (final c in children) {
        if (!c.folder &&
            (c.name == 'paranoic.vault' || c.name == 'vault.cryptomator' || c.name == 'masterkey.cryptomator')) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  /// Places files can be copied or moved into (writable ones).
  List<PlaceInfo> get targets => [for (final p in _places) if (p.writable) p];
  /// Every connected place, writable or not (sources to read from).
  List<PlaceInfo> get readablePlaces => _places;
  String titleOf(PlaceInfo p) => _title(p);

  /// The app's own folder: the place behind the «В приложении» branch of Media, Documents and Archives.
  String? get appPlaceId => _places.where((p) => !p.removable).map((p) => p.id).firstOrNull;

  /// Whether a file of [placeId] belongs to the branch [space] ('app' or 'device').
  bool inSpace(String placeId, String space) => (placeId == appPlaceId) == (space == 'app');

  /// A place's title by id, if it is connected.
  String? placeTitleById(String id) => _places.where((p) => p.id == id).map(_title).firstOrNull;

  Future<void> rename(FileEntry e, String newName) => renameAt(_open.id, e, newName);

  Future<void> renameAt(String placeId, FileEntry e, String newName) async {
    await services.rename(placeId, e.id, newName);
    invalidateListings();
  }

  /// Renames [items] of one folder to [names], one by one, waiting for each. A name still held by another of the
  /// items waits for its turn; a full circle goes through a visible temporary name. Nothing is replaced.
  Future<void> renameMany(String placeId, List<FileEntry> items, List<String> names) async {
    final left = [for (final (i, e) in items.indexed) if (e.name != names[i]) (path: e.id, name: e.name, to: names[i])];
    Future<void> rename(String path, String to) async => _waitJob(await services.rename(placeId, path, to), label: 'rename');
    try {
      while (left.isNotEmpty) {
        final held = {for (final x in left) x.name.toLowerCase()};
        final free = left.indexWhere((x) => x.to.toLowerCase() == x.name.toLowerCase() || !held.contains(x.to.toLowerCase()));
        if (free >= 0) {
          final x = left.removeAt(free);
          await rename(x.path, x.to);
        } else {
          final x = left.removeAt(0);
          final waiting = '~${x.to}';
          await rename(x.path, waiting);
          final cut = x.path.lastIndexOf('/');
          left.add((path: cut < 0 ? waiting : '${x.path.substring(0, cut)}/$waiting', name: waiting, to: x.to));
        }
      }
    } finally {
      invalidateListings();
    }
  }

  /// Copies or moves [items] into [to]/[folder]. Encrypted vault folders are always closed first
  /// and copied in encrypted form (never auto-moved/deleted); returns `true` if a requested move
  /// was converted to a safe closed-form copy for at least one encrypted folder.
  Future<bool> transfer(List<FileEntry> items, PlaceInfo to, {required bool move, String folder = ''}) =>
      transferAt(_open.id, items, to, move: move, folder: folder);

  Future<bool> transferAt(String fromPlaceId, List<FileEntry> items, PlaceInfo to, {required bool move, String folder = ''}) async {
    final added = <(String, String)>[];
    final removed = <(String, String)>[];
    var vaultCopiedOnly = false;
    var lockedVaults = false;
    for (final e in items) {
      var itemMove = move;
      if (e.folder && await isVaultFolder(fromPlaceId, e.id)) {
        if (!lockedVaults) {
          await services.lockAll().catchError((_) {});
          CoreVaults.instance?.forgetAll();
          lockedVaults = true;
        }
        if (itemMove) {
          itemMove = false;
          vaultCopiedOnly = true;
        }
      }
      await services.transfer(fromPlaceId, e.id, to.id, folder, e.name, move: itemMove);
      final dest = folder.isEmpty ? e.name : '$folder/${e.name}';
      added.add((to.id, dest));
      if (itemMove) removed.add((fromPlaceId, e.id));
    }
    if (removed.isNotEmpty) {
      evictMediaByIds({for (final (p, path) in removed) '$p/$path'});
      await notifyMediaRemoved(removed);
    }
    if (added.isNotEmpty) await notifyMediaAdded(added);
    if (_media != null && added.isNotEmpty) unawaited(refreshMedia());
    invalidateListings();
    return vaultCopiedOnly;
  }

  static const _searchLimit = 100;

  /// Name search in every place; each hit with the id of its place. `cut`: a place had more matches than are shown.
  Future<({List<(String, FileEntry)> hits, bool cut})> search(String query) async {
    final hits = <(String, FileEntry)>[];
    var cut = false;
    for (final p in _places) {
      try {
        final found = await services.search(p.id, query, limit: _searchLimit + 1);
        if (found.length > _searchLimit) cut = true;
        for (final e in found.take(_searchLimit)) { hits.add((p.id, _entry(e, p.id))); }
      } catch (_) {
        // A place that cannot be read is skipped.
      }
    }
    return (hits: hits, cut: cut);
  }

  /// Subfolders of a folder of a place, for choosing where to copy or move.
  Future<List<String>> folders(PlaceInfo place, String path) async =>
      [for (final e in await services.list(place.id, path)) if (e.folder) e.name];

  /// The open place and an entry's path in it, for properties.
  (String, String) where(FileEntry e) => (_open.id, e.id);
  String get openTitle => _title(_open);

  Future<void> _deleteAndWait(String placeId, String path, {bool recursive = false}) async {
    final submitted = await services.delete(placeId, path, recursive: recursive);
    await _waitJob(
      submitted,
      label: 'delete job',
      stallTimeout: const Duration(seconds: 45),
      maxTimeout: const Duration(minutes: 5),
    );
  }

  /// Deletes a specific file or folder at [placeId]/[path], waits for the journal job to finish,
  /// and refreshes cached listings and trash count.
  Future<void> deleteAt(String placeId, String path, {bool recursive = false}) async {
    try {
      await _deleteAndWait(placeId, path, recursive: recursive);
      evictMediaByIds(
        {'$placeId/$path'},
        folderPrefixes: recursive ? {'$placeId/$path/'} : const {},
      );
      unawaited(notifyMediaRemoved([(placeId, path)]));
      triggerStorageBurn();
    } finally {
      invalidateListings();
    }
  }

  /// Deletes multiple files/folders permanently in bounded concurrent chunks and performs a single
  /// cache eviction, media notification, and UI refresh at the end (much faster for bulk delete).
  Future<({List<({String place, String path, bool folder})> succeeded, List<({String place, String path, bool folder, Object error})> failed})>
      deleteBatch(List<({String place, String path, bool folder})> items) async {
    if (items.isEmpty) return (succeeded: const <({String place, String path, bool folder})>[], failed: const <({String place, String path, bool folder, Object error})>[]);
    final succeeded = <({String place, String path, bool folder})>[];
    final failed = <({String place, String path, bool folder, Object error})>[];
    const chunk = 8;
    try {
      for (var start = 0; start < items.length; start += chunk) {
        final slice = items.sublist(start, (start + chunk).clamp(0, items.length));
        await Future.wait([
          for (final item in slice)
            _deleteAndWait(item.place, item.path, recursive: item.folder).then(
              (_) => succeeded.add(item),
              onError: (Object err) => failed.add((place: item.place, path: item.path, folder: item.folder, error: err)),
            ),
        ]);
      }
      if (succeeded.isNotEmpty) {
        evictMediaByIds(
          {for (final s in succeeded) '${s.place}/${s.path}'},
          folderPrefixes: {for (final s in succeeded) if (s.folder) '${s.place}/${s.path}/'},
        );
        unawaited(notifyMediaRemoved([for (final s in succeeded) (s.place, s.path)]));
        triggerStorageBurn();
      }
    } finally {
      invalidateListings();
    }
    return (succeeded: succeeded, failed: failed);
  }

  /// Number of items currently in the simple same-volume trash.
  int trashCount = 0;

  /// Updates [trashCount] and notifies badge listeners if the count changed.
  void setTrashCount(int count) {
    if (count != trashCount) {
      trashCount = count;
      _changes.value++;
    }
  }

  Future<void> refreshTrashCount() async {
    try {
      final stats = await services.trashStats();
      setTrashCount(stats.readyCount);
    } catch (_) {
      // Best-effort badge refresh (never throws when catalog is locked).
    }
  }

  Future<void> purgeExpiredTrash() async {
    try {
      final days = Prefs.get<int>('trash.days');
      await services.trashPurgeExpired(days);
      final stats = await services.trashStats();
      setTrashCount(stats.readyCount);
    } catch (_) {
      // Best-effort startup expiration sweep.
    }
  }

  /// A connected place by its id.
  PlaceInfo? placeById(String? id) => _places.where((p) => p.id == id).firstOrNull;

  /// The id of a place given by its id, or by the title older versions stored in workspace shortcuts
  /// (they saved titles, not ids, and the titles now follow the language).
  String? resolvePlace(String idOrTitle) =>
      placeById(idOrTitle)?.id ?? _places.where((p) => _legacyTitle(p) == idOrTitle).map((p) => p.id).firstOrNull;

  bool _nameIsUnique(PlaceInfo p) => _places.where((x) => x.removable && x.name == p.name).length == 1;

  String _legacyTitle(PlaceInfo p) =>
      !p.removable ? 'Папка приложения' : _nameIsUnique(p) ? p.name : '${p.name} · ${p.id.substring(0, 4)}';

  String _title(PlaceInfo p) {
    if (!p.removable) return t.placeAppFolder;
    final name = volumeTitle(p.name);
    return _nameIsUnique(p) ? name : '$name · ${p.id.substring(0, 4)}';
  }

  /// Whether a place is the phone's internal memory (its name comes from Android, see [internalMemoryName]).
  bool isInternalMemory(String placeId) => placeById(placeId)?.name == internalMemoryName;

  List<Place> get places => [
        for (final p in _places)
          Place(
            p.id,
            _title(p),
            !p.removable
                ? 'vaultfolder'
                : isServerPlace(p.id)
                    ? 'cloud'
                    : p.name == internalMemoryName
                        ? 'phone'
                        : p.name.startsWith('SD')
                            ? 'sd'
                            : 'drive',
            p.writable ? null : t.placeReadOnly,
            detail: isServerPlace(p.id) ? t.cloudConnectedInFiles : null,
          ),
      ];

  /// True while a listing for [placeId]/[path] is not yet loaded or currently being fetched.
  bool isListingLoading(String placeId, String path) {
    final info = placeById(placeId) ?? _places.firstOrNull;
    if (info == null) return false;
    final key = '${info.id}/$path';
    return !_listings.containsKey(key) || _loading[key] == _listingGen;
  }

  List<FileEntry> entries(String placeId, String path) {
    final info = placeById(placeId) ?? _places.firstOrNull;
    if (info == null) return const [];
    final key = '${info.id}/$path';
    final cached = _listings[key];
    final gen = _listingGen;
    final retryAt = _listingRetryAfter[key];
    final canRetry = retryAt == null || DateTime.now().isAfter(retryAt);
    if (cached == null && canRetry && _loading[key] != gen) {
      _loading[key] = gen;
      services.list(info.id, path).then((items) {
        if (gen != _listingGen) return;
        _listingRetryAfter.remove(key);
        // The trash folders are never listed; other dot-files follow Settings → Files → hidden files.
        _listings[key] = [
          for (final e in items)
            if (e.name != '.Trash-Paranoic' && e.name != '.pfm-trash' && e.name != openedFolder && (Prefs.get<bool>('files.hidden') || !e.name.startsWith('.')))
              _entry(e, info.id),
        ]..sort((a, b) => a.folder == b.folder ? 0 : (a.folder ? -1 : 1));
      }, onError: (_) {
        if (gen != _listingGen) return;
        _listingRetryAfter[key] = DateTime.now().add(const Duration(seconds: 2));
      }).whenComplete(() {
        if (_loading[key] == gen) _loading.remove(key);
        if (gen == _listingGen) _changes.value++;
      });
    }
    return cached ?? const [];
  }

  /// Every entry shown passes here, so links are remembered whatever listed them.
  FileEntry _entry(EntryInfo e, String placeId) {
    if (e.link) { _links.add('$placeId/${e.path}'); } else { _links.remove('$placeId/${e.path}'); }
    return _entryOf(e);
  }

  static FileEntry _entryOf(EntryInfo e) => FileEntry(e.path, e.name, e.folder ? t.folderWithDate(_date(e.modifiedMs)) : '${_size(e.bytes)}${_date(e.modifiedMs)}',
      folder: e.folder, bytes: e.folder ? null : e.bytes, modifiedMs: e.modifiedMs);

  static String size(int bytes) => _size(bytes);

  static String _size(int bytes) {
    final units = [t.unitB, t.unitKb, t.unitMb, t.unitGb, t.unitTb];
    var v = bytes.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i++; }
    final text = i == 0 || v >= 10 ? v.round().toString() : v.toStringAsFixed(1).replaceAll('.', ',');
    return '$text ${units[i]}';
  }

  static String _date(int? ms) {
    if (ms == null) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return ' · ${two(d.day)}.${two(d.month)}.${d.year}';
  }
}

/// Per-volume storage snapshot (used for USB drives and SD cards on Home).
class DriveStorageInfo {
  const DriveStorageInfo({
    required this.placeId,
    required this.title,
    required this.usedGb,
    required this.totalGb,
    required this.usage,
    required this.isUsb,
  });

  final String placeId;
  final String title;
  final double usedGb;
  final double totalGb;
  final List<UsageShare> usage;
  final bool isUsb;
}

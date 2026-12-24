import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/notice.dart' show notify;
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/protection/app_lock.dart' show appLocked, lockApp, startAppLock;
import 'package:paranoic/features/tasks/tasks_sheet.dart';
import 'package:paranoic/platform/core_vaults.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/diagnostics_hub.dart';
import 'package:paranoic/services/media_server.dart';
import 'package:paranoic/services/native.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

/// Starts the core (Android, Windows, Linux). `null` when it cannot start: `coreFailure` says why and the app
/// shows that.
Future<LiveCore?> startCore() async {
  final services = await startNative();
  if (services == null) return null;
  final core = LiveCore(services);
  final vaults = CoreVaults.instance = CoreVaults();
  final saved = await _restoreSettings(services);
  await _syncVolumes(core, initial: true);
  core.restoreHome(saved['home']);
  await core.open();
  _services = services;
  _followJobs(services);
  _followShade(vaults);
  _lockOnHide(services);
  await startAppLock(services);
  userActive();
  _applyScreen();
  Prefs.values.addListener(_applyScreen);
  appLocked.addListener(_applyScreen);
  vaults.openCount.addListener(_applyScreen);
  sensitiveScreenCount.addListener(_applyScreen);
  Device.current.mediaLibrary?.onChanged(() => unawaited(core.syncMediaSilent()));
  _listeners.add(AppLifecycleListener(onResume: () {
    unawaited(_syncVolumes(core));
    if (core.mediaCache != null) unawaited(core.syncMediaSilent());
  }));
  return core;
}

/// Settings live on the device: read them once, then write every change back.
Future<Map<String, Object?>> _restoreSettings(CoreServices services) async {
  var saved = const <String, Object?>{};
  try {
    saved = await services.settings();
    final prefs = saved['prefs'];
    if (prefs is Map) {
      for (final MapEntry(:key, :value) in prefs.entries) {
        if (Prefs.values.value.containsKey(key) && value != null) Prefs.set(key as String, value is List ? value.cast<String>() : value as Object);
      }
    }
    final ui = saved['ui'];
    if (ui is Map) {
      if (ui['theme'] is String) appTheme.value = appThemes.firstWhere((t) => t.id == ui['theme'], orElse: () => appTheme.value);
      if (ui['blur'] is num) UiPrefs.blur.value = (ui['blur'] as num).toDouble();
      if (ui['textScale'] is num) UiPrefs.textScale.value = (ui['textScale'] as num).toDouble();
      if (ui['motion'] is bool) UiPrefs.motion.value = ui['motion'] as bool;
      if (ui['solid'] is bool) UiPrefs.solid.value = ui['solid'] as bool;
    }
  } catch (_) {
    // Unreadable settings: start from the defaults.
  }
  Timer? prefsSaveTimer;
  Timer? uiSaveTimer;
  void flushSaves() {
    if (prefsSaveTimer?.isActive ?? false) {
      prefsSaveTimer?.cancel();
      unawaited(services.setSetting('prefs', Prefs.values.value));
    }
    if (uiSaveTimer?.isActive ?? false) {
      uiSaveTimer?.cancel();
      unawaited(services.setSetting('ui', {
        'theme': appTheme.value.id, 'blur': UiPrefs.blur.value, 'textScale': UiPrefs.textScale.value,
        'motion': UiPrefs.motion.value, 'solid': UiPrefs.solid.value,
      }));
    }
  }
  Prefs.values.addListener(() {
    prefsSaveTimer?.cancel();
    prefsSaveTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(services.setSetting('prefs', Prefs.values.value));
    });
  });
  void saveUi() {
    uiSaveTimer?.cancel();
    uiSaveTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(services.setSetting('ui', {
        'theme': appTheme.value.id, 'blur': UiPrefs.blur.value, 'textScale': UiPrefs.textScale.value,
        'motion': UiPrefs.motion.value, 'solid': UiPrefs.solid.value,
      }));
    });
  }
  Listenable.merge([appTheme, UiPrefs.blur, UiPrefs.textScale, UiPrefs.motion, UiPrefs.solid]).addListener(saveUi);
  _listeners.add(AppLifecycleListener(onInactive: flushSaves, onPause: flushSaves));
  return saved;
}

/// Settings → Security → auto-lock: Quick Lock after this many idle minutes; any touch or key restarts it.
Timer? _idle;
CoreServices? _services;

/// The real core's services, for panels outside the screens (Tasks); null before start.
CoreServices? get liveServices => _services;

/// Protected ImageProviders (encrypted vaults) currently decoded in Flutter's imageCache.
final Set<ImageProvider> _protectedImages = <ImageProvider>{};

/// Registers a protected image provider so Quick Lock / background lock evicts its decoded GPU/RAM frame immediately.
void registerProtectedImage(ImageProvider provider) {
  _protectedImages.add(provider);
}

/// Evicts a single protected image provider from Flutter's imageCache (including live references).
void evictProtectedImage(ImageProvider provider) {
  _protectedImages.remove(provider);
  PaintingBinding.instance.imageCache.evict(provider, includeLive: true);
}

/// Synchronously evicts every protected image from Flutter's global imageCache.
void evictProtectedImages() {
  if (_protectedImages.isEmpty) return;
  final cache = PaintingBinding.instance.imageCache;
  for (final provider in _protectedImages.toList()) {
    cache.evict(provider, includeLive: true);
  }
  _protectedImages.clear();
  cache.clearLiveImages();
}

/// Unified lock operation for manual Quick Lock, auto-lock timer, and background hide:
/// synchronously revokes active protected media streams, closes UI, invalidates active external dialog grants,
/// evicts protected image frames, revokes OpenWithProvider grants, and returns `true` ONLY after Rust confirms `lockAll()`.
///
/// [finishWriting] is the automatic lock: files already being added to an encrypted folder are finished first and
/// that one folder closes right after. A lock the owner asked for never waits.
Future<bool> lockEverything({CoreServices? servicesOverride, bool lockAppScreen = true, bool finishWriting = false}) async {
  final services = servicesOverride ?? _services;
  revokeProtectedMedia();
  if (lockAppScreen) lockApp();
  secretsLocked.value++;
  _invalidateExternalOpsForLock();
  evictProtectedImages();
  unawaited(Device.current.clearSensitiveClipboard());
  unawaited(Device.current.revokeOpenWith());
  if (services == null) return false;
  try {
    if (finishWriting && (await CoreVaults.instance?.lockAllButWriting() ?? false)) return true;
    await services.lockAll();
    CoreVaults.instance?.forgetAll();
    return true;
  } catch (_) {
    // Keep UI locked and report unconfirmed lock so caller warns the user.
    CoreVaults.instance?.forgetAll();
    return false;
  }
}

/// Counts locks of everything (Quick Lock, auto-lock, background hide): open secret screens close synchronously when it changes.
final secretsLocked = ValueNotifier<int>(0);

bool _pendingDiscardedEditsNotice = false;

/// Records that Quick Lock cleared unsaved edits in a protected editor.
/// Stores ONLY a boolean flag — never text or filenames — and displays the notice after unlock.
void markDiscardedUnsavedEditsOnLock() {
  _pendingDiscardedEditsNotice = true;
}

/// Shows the sanitized unsaved-edits notice once the app is unlocked (never while the lock screen is up).
void flushDiscardedEditsNoticeIfUnlocked() {
  if (!_pendingDiscardedEditsNotice || appLocked.value) return;
  _pendingDiscardedEditsNotice = false;
  notify(t.editorDiscardedOnLock);
}

/// Closes the screen [context] belongs to at a lock, together with every sheet or dialog opened over it
/// (`maybePop` would close only the topmost one and leave the secret screen behind it).
void closeAtLock(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  navigator.popUntil((r) => r == route);
  if (route.isCurrent && navigator.canPop()) navigator.pop();
}

/// Players at work now: watching a film without touching the screen is not idleness.
final _playing = <Object>{};

void mediaPlaying(Object player, bool playing) {
  if (playing ? _playing.add(player) : _playing.remove(player)) userActive();
}

void userActive() {
  _idle?.cancel();
  final minutes = Prefs.get<int>('security.autolock');
  if (minutes <= 0 || _services == null) return;
  _idle = Timer(Duration(minutes: minutes), () {
    if (_playing.isNotEmpty) return userActive();
    unawaited(lockEverything(finishWriting: true));
  });
}

/// Screenshots and the recent-apps picture follow Settings → Security (closed by default).
/// Active count of sensitive screens/modals (key cards, recovery keys, opened .paranoic files)
/// that must enforce `FLAG_SECURE` even when `security.screenshots` is enabled (H8).
final sensitiveScreenCount = ValueNotifier<int>(0);

void enterSensitiveScreen() => sensitiveScreenCount.value++;
void leaveSensitiveScreen() {
  if (sensitiveScreenCount.value > 0) sensitiveScreenCount.value--;
}

Future<T> withSensitiveScreen<T>(Future<T> Function() action) async {
  enterSensitiveScreen();
  try {
    return await action();
  } finally {
    leaveSensitiveScreen();
  }
}

bool _externalLockInstalled = false;
bool? _lastScreenshots;
bool? _lastRecents;
void _applyScreen() {
  if (!_externalLockInstalled) {
    _externalLockInstalled = true;
    Device.current.onExternalLock(lockEverything);
  }
  final guard = Device.current.screenGuard;
  if (guard == null) return;
  final sensitiveActive =
      appLocked.value || (CoreVaults.instance?.openCount.value ?? 0) > 0 || sensitiveScreenCount.value > 0;
  final screenshots = Prefs.get<bool>('security.screenshots') && !sensitiveActive;
  final recents = Prefs.get<bool>('security.recents');
  if (_lastScreenshots == screenshots && _lastRecents == recents) return;
  _lastScreenshots = screenshots;
  _lastRecents = recents;
  unawaited(guard.apply(screenshots: screenshots, hideInRecents: recents));
}

/// Internal memory, SD cards and USB drives become places once the system grants access to shared storage;
/// drives that come and go are refreshed whenever the app returns to the screen.
Future<void> syncStorageVolumes(LiveCore core, {bool initial = false}) async {
  final access = Device.current.storageAccess;
  if (access == null) return;
  try {
    final prevNeeded = core.storageNeeded.value;
    final granted = await access.granted();
    core.storageNeeded.value = !granted;
    if (!granted) {
      core.setRemovableVolumePaths(const []);
      // In Android SAF ("selected folders only") mode without "All files access",
      // detach stale direct-filesystem places (e.g. /storage/emulated/0 from an earlier
      // full-access session) while keeping the app folder, WebDAV servers, and SAF folders.
      var detachedAny = false;
      try {
        final currentPlaces = await core.services.places();
        final serverIds = {
          for (final s in await core.services.servers().catchError((_) => const <PlaceInfo>[])) s.id,
        };
        for (final p in currentPlaces) {
          if (!p.removable || serverIds.contains(p.id)) continue;
          final root = await core.services.placeRoot(p.id).catchError((_) => null);
          if (root != null && root.isNotEmpty) {
            try {
              await core.services.forgetPlace(p.id);
              detachedAny = true;
            } catch (_) {}
          }
        }
      } catch (_) {}
      final changed = await core.services.refreshPlaces();
      if (!initial && (changed || detachedAny || prevNeeded != !granted)) {
        await core.reloadPlaces();
        unawaited(core.refreshMedia());
        unawaited(core.refreshHome());
      }
      return;
    }
    final volumes = await access.volumes();
    core.setRemovableVolumePaths([for (final v in volumes) if (v.removable) v.path]);
    final beforeIds = {for (final p in core.readablePlaces) p.id};
    var attachedNew = false;
    for (final v in volumes) {
      try {
        final place = await core.services.attachFolderNamed(v.path, v.label);
        if (!beforeIds.contains(place.id)) attachedNew = true;
      } catch (_) {
        // A volume that cannot be opened stays out.
      }
    }
    final changed = await core.services.refreshPlaces();
    if (!initial && (changed || attachedNew || prevNeeded != !granted)) {
      await core.reloadPlaces();
      unawaited(core.refreshMedia());
      unawaited(core.refreshHome());
    }
  } catch (_) {
    // The system refused to answer: the places stay as they were.
  }
}

Future<void> _syncVolumes(LiveCore core, {bool initial = false}) =>
    syncStorageVolumes(core, initial: initial);

/// Opens the system page where access to shared storage is granted.
Future<void> requestStorageAccess() async => Device.current.storageAccess?.request();

/// Gives back the runtime permissions (camera): they lapse when the app closes. Returns how many were held.
Future<int> revokeRuntimePermissions() async => await Device.current.insights?.revokeRuntimePermissions() ?? 0;

/// The app's page in the system settings, where every permission can be switched off.
Future<void> openAppSettings() async => Device.current.insights?.openAppSettings();

/// System dialogs/pickers explicitly allowed to temporarily leave the foreground without triggering
/// `security.lockOnHide`.
enum ExternalOperation {
  filePicker,
  folderPicker,
  biometricPrompt,
  shareSheet,
  openWith,
}

class _ExternalOpGrant {
  _ExternalOpGrant({
    required this.id,
    required this.operation,
    required this.timeout,
    required this.lockGeneration,
  }) : elapsed = Stopwatch()..start();

  final int id;
  final ExternalOperation operation;
  final Duration timeout;
  final int lockGeneration;
  final Stopwatch elapsed;
  bool hideSeen = false;
  bool completed = false;
  Timer? timer;

  bool get isValid =>
      !completed &&
      lockGeneration == secretsLocked.value &&
      elapsed.elapsed < timeout;

  void dispose() {
    completed = true;
    elapsed.stop();
    timer?.cancel();
    timer = null;
  }
}

/// Quick Lock when the app leaves the screen (Settings → Security → lock on hide).
/// Calls the same unified [lockEverything] path as manual Quick Lock and auto-lock.
///
/// Each explicit in-app system dialog gets its own isolated [_ExternalOpGrant] with
/// unique ID, monotonic [Stopwatch], hard deadline, lock generation, and lifecycle re-check on resume.
final _listeners = <AppLifecycleListener>[];
final Map<int, _ExternalOpGrant> _activeExternalOps = {};
int _nextExternalOpId = 1;
Future<void> Function()? _hideLockOverrideForTest;

void _invalidateExternalOpsForLock() {
  for (final grant in _activeExternalOps.values) {
    grant.dispose();
  }
  _activeExternalOps.clear();
}

/// Removes expired or stale-generation grants; returns true if any expired grant had suppressed a hide.
bool _pruneExpiredExternalOps() {
  var expiredHadHide = false;
  final staleIds = <int>[];
  for (final entry in _activeExternalOps.entries) {
    final g = entry.value;
    if (!g.isValid) {
      if (g.hideSeen && g.lockGeneration == secretsLocked.value) {
        expiredHadHide = true;
      }
      g.dispose();
      staleIds.add(entry.key);
    }
  }
  for (final id in staleIds) {
    _activeExternalOps.remove(id);
  }
  return expiredHadHide;
}

/// True while at least one valid, non-expired external system operation grant is active.
bool get isHideLockSuppressed {
  _pruneExpiredExternalOps();
  return _activeExternalOps.isNotEmpty;
}

Future<void> _fireHideLock() async {
  final override = _hideLockOverrideForTest;
  if (override != null) {
    await override();
  } else {
    await lockEverything(finishWriting: true);
  }
}

void _handleAppHide() {
  if (!Prefs.get<bool>('security.lockOnHide')) return;
  _pruneExpiredExternalOps();
  if (_activeExternalOps.isNotEmpty) {
    for (final grant in _activeExternalOps.values) {
      grant.hideSeen = true;
    }
    return;
  }
  unawaited(_fireHideLock());
}

void _handleAppResume() {
  final expiredHadHide = _pruneExpiredExternalOps();
  if (expiredHadHide && _activeExternalOps.isEmpty && Prefs.get<bool>('security.lockOnHide')) {
    unawaited(_fireHideLock());
  }
}

/// Runs a bounded system-picker / OS-dialog call (file picker, SAF folder picker, biometric prompt,
/// share sheet, openWith) under its own isolated grant without triggering `security.lockOnHide`.
Future<T> runWithoutHideLock<T>(
  Future<T> Function() action, {
  ExternalOperation operation = ExternalOperation.filePicker,
  Duration timeout = const Duration(seconds: 60),
}) async {
  final id = _nextExternalOpId++;
  final grant = _ExternalOpGrant(
    id: id,
    operation: operation,
    timeout: timeout,
    lockGeneration: secretsLocked.value,
  );
  _activeExternalOps[id] = grant;
  grant.timer = Timer(timeout, () {
    final current = _activeExternalOps.remove(id);
    if (current == null) return;
    final hadHide = current.hideSeen && current.lockGeneration == secretsLocked.value;
    current.dispose();
    _pruneExpiredExternalOps();
    if (hadHide && _activeExternalOps.isEmpty && Prefs.get<bool>('security.lockOnHide')) {
      unawaited(_fireHideLock());
    }
  });
  try {
    return await action();
  } finally {
    final removed = _activeExternalOps.remove(id);
    removed?.dispose();
  }
}

/// Test-only hook for verifying hide-lock suppression and safety-timeout expiry.
@visibleForTesting
void handleAppHideForTest({Future<void> Function()? onLock}) {
  _hideLockOverrideForTest = onLock;
  _handleAppHide();
}

@visibleForTesting
void handleAppResumeForTest({Future<void> Function()? onLock}) {
  if (onLock != null) _hideLockOverrideForTest = onLock;
  _handleAppResume();
}

@visibleForTesting
void resetHideLockSuppressionForTest() {
  _invalidateExternalOpsForLock();
  _hideLockOverrideForTest = null;
}

void _lockOnHide(CoreServices services) {
  _listeners.add(AppLifecycleListener(
    onHide: _handleAppHide,
    onResume: _handleAppResume,
  ));
}

/// Matches `core/crates/paranoic-bridge/src/types.rs::error_code`.
String _jobErrorLabel(int? code) => switch (code) {
      1 => 'PermissionDenied',
      2 => 'AlreadyExists',
      3 => 'NotFound',
      4 => 'SourceChanged/Integrity',
      5 => 'LimitExceeded',
      6 => 'Unsupported',
      7 => 'Cancelled',
      8 => 'NeedsAttention',
      9 => 'InvalidInput',
      10 => 'Io',
      11 => 'Other',
      12 => 'NoSpace',
      null => 'none',
      _ => 'code($code)',
    };

/// The core's jobs fill the tasks panel.
void _followJobs(CoreServices services) {
  operations.value = const [];
  final recordedJobIssues = <String>{};
  final vaults = CoreVaults.instance!;
  var ops = const <Op>[];
  void publish() => operations.value = [
        for (final (i, w) in vaults.works.value.indexed)
          Op(-1 - i, 'lock', t.jobEncrypting(w.name), t.jobEncryptingDetail(w.done, w.total, (100 * w.progress).floor()), w.progress, OpState.running,
              jobId: '$_vaultJob${w.token}', plain: t.workEncrypting),
        for (final w in LongWork.running.value)
          Op(-1000 - w.id, w.icon, w.title, w.progress == null ? '' : '${(100 * w.progress!).floor()}%', w.progress, OpState.running,
              jobId: w.jobId, plain: w.title),
        ...ops,
      ];
  vaults.works.addListener(publish);
  LongWork.running.addListener(publish);
  void show(List<JobInfo> jobs) {
    ops = [for (final (i, j) in jobs.indexed) _op(i, j)];
    publish();
    for (final j in jobs) {
      if (j.state == JobState.failed || j.state == JobState.attention) {
        final key = '${j.id}:${j.state.name}:${j.error ?? 0}';
        if (recordedJobIssues.add(key)) {
          final isAttn = j.state == JobState.attention;
          final errName = _jobErrorLabel(j.error);
          DiagnosticsHub.record(
            layer: 'core',
            code: isAttn ? 'JOB_ATTENTION' : 'JOB_FAILED',
            summary: '${j.kind}: ${isAttn ? t.jobAttention : t.jobFailed}',
            detail: 'kind=${j.kind} state=${j.state.name} err=$errName done=${j.done}/${j.total ?? 0}',
            hint: j.error == 12 ? t.diagHintNoSpace : (j.error == 1 ? t.diagHintAllFilesPerm : null),
            severity: isAttn ? DiagSeverity.warn : DiagSeverity.error,
          );
        }
      }
    }
  }
  // The history is up to 128 sealed records: the first screen does not wait behind them.
  Timer(const Duration(seconds: 1), () => services.jobs().then(show, onError: (_) {}));
  services.events().listen((jobs) { if (jobs != null) show(jobs); });
  cancelJob = (id) => id.startsWith(_vaultJob)
      ? vaults.stopWork(int.parse(id.substring(_vaultJob.length)))
      : id.startsWith(LongWork.mark) ? LongWork.stop(id) : services.cancel(id);
}

/// What the shade says about the work now, or null when nothing runs.
ShadeWork? shadeWork(List<Op> ops) {
  final active = [for (final o in ops) if (o.state == OpState.running || o.state == OpState.queued) o];
  if (active.isEmpty) return null;
  final first = active.firstWhere((o) => o.state == OpState.running, orElse: () => active.first);
  final progress = first.progress;
  return (
    title: first.plain ?? t.workRunning,
    text: [
      if (progress != null && progress > 0) '${(100 * progress).floor()}%',
      if (active.length > 1) t.workMore(active.length - 1),
    ].join(' · '),
    progress: progress == null || progress <= 0 ? null : progress,
  );
}

/// The system shade follows open folders and long work. Work shorter than a second is not worth a notice, but when
/// the app is being hidden it is reported at once: Android lets the service start only from the screen.
void _followShade(CoreVaults vaults) {
  final notice = Device.current.shadeNotice;
  if (notice == null) return;
  notice.onStop(stopAllWork);
  Timer? wait;
  (int, ShadeWork?)? last;
  DateTime? since;
  void send() {
    wait?.cancel();
    wait = null;
    final now = (vaults.openCount.value, shadeWork(operations.value));
    if (now == last) return;
    last = now;
    unawaited(notice.show(open: now.$1, work: now.$2, color: Palette.accent.toARGB32()));
  }
  void changed() {
    if (shadeWork(operations.value) == null) {
      since = null;
      return send();
    }
    since ??= DateTime.now();
    final young = DateTime.now().difference(since!) < const Duration(seconds: 1);
    wait ??= Timer(young ? const Duration(seconds: 1) : const Duration(milliseconds: 700), send);
  }
  vaults.openCount.addListener(send);
  operations.addListener(changed);
  _listeners.add(AppLifecycleListener(onInactive: send));
}

/// Encrypting into a folder is not a job of the core's journal; the tasks panel tells it apart by this mark.
const _vaultJob = 'vault:';

Op _op(int index, JobInfo j) {
  final name = j.target == null || j.target!.isEmpty ? '' : ' · ${j.target!.split('/').last}';
  final (icon, title) = switch (j.kind) {
    'createFolder' => ('folder', t.jobNewFolder),
    'createFile' => ('documentCat', t.jobNewFile),
    'copy' => ('copy', t.jobCopy),
    'move' => ('move', t.jobMove),
    'delete' => ('trash', t.jobDelete),
    'rename' => ('edit', t.jobRename),
    'recovery' => ('refresh', t.jobRecovery),
    _ => ('download', t.jobSave),
  };
  final state = switch (j.state) {
    JobState.queued => OpState.queued,
    JobState.running => OpState.running,
    JobState.done => OpState.done,
    _ => OpState.failed,
  };
  final detail = switch (j.state) {
    JobState.failed => switch (j.error) { 12 => t.errNoSpace, 5 => t.errLimit, _ => t.jobFailed },
    JobState.cancelled => t.jobCancelled,
    JobState.attention => t.jobAttention,
    _ => j.total == null || j.total == 0 ? '' : '${(100 * j.done / j.total!).round()}%',
  };
  return Op(index, icon, '$title$name', detail, j.total == null || j.total == 0 ? (state == OpState.done ? 1 : 0) : j.done / j.total!, state,
      jobId: j.id, plain: title);
}

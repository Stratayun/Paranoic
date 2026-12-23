import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart' show notifyError;
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/files/file_actions.dart' show menuSection;
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show lockEverything;
import 'package:paranoic/services/core_services.dart' show JobState;

const _danger = Color(0xFFFFB4A8);

/// Explicit lifecycle state of a removable drive operation.
enum RemovableDriveState {
  connected,
  draining,
  locking,
  detaching,
  syncing,
  ejecting,
  ejected,
  failed,
}

/// Coordinates exclusive, fail-closed removable drive transitions so no operation proceeds
/// if active jobs remain, vault lock fails, core detach fails, volume identity changes, or
/// OS buffer sync fails.
class RemovableDriveController {
  RemovableDriveController._();
  static final instance = RemovableDriveController._();

  final Map<String, RemovableDriveState> _states = <String, RemovableDriveState>{};

  RemovableDriveState stateOf(String rootPath) => _states[rootPath] ?? RemovableDriveState.connected;

  bool _begin(String rootPath) {
    final current = stateOf(rootPath);
    if (current != RemovableDriveState.connected &&
        current != RemovableDriveState.ejected &&
        current != RemovableDriveState.failed) {
      return false;
    }
    _states[rootPath] = RemovableDriveState.draining;
    return true;
  }

  void _set(String rootPath, RemovableDriveState state) {
    _states[rootPath] = state;
  }

  void _release(String rootPath, RemovableDriveState finalState) {
    _states[rootPath] = finalState;
  }
}

/// Counts queued or running core jobs. Throws if the job list cannot be queried so callers fail closed.
Future<int> _countActiveJobs(LiveCore core) async {
  final jobs = await core.services.jobs();
  return jobs.where((j) => j.state == JobState.queued || j.state == JobState.running).length;
}

/// Opens the management sheet for a mounted removable USB drive / SD card:
/// safe eject (flush buffers, close vaults, release handle, unmount / open OS storage settings),
/// formatting through the system settings.
Future<void> showRemovableDriveSheet(
  BuildContext context,
  LiveCore core,
  String placeId,
  String title,
  void Function(String) onNotice, {
  VoidCallback? onEjected,
}) async {
  final rootPath = await core.removableVolumePath(placeId);
  if (!context.mounted) return;
  if (rootPath == null || rootPath.isEmpty) {
    onNotice(t.driveUnavailable);
    return;
  }

  await showGlassSheet<void>(
    context,
    title: title,
    subtitle: t.driveSheetSubtitle,
    body: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        menuSection(t.driveActionsGroup, [
          GlassRow(
            icon: 'usb',
            title: t.driveSafeEjectAction,
            subtitle: t.driveSafeEjectSub,
            tint: Palette.blue,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(confirmSafeEjectDrive(context, core, placeId, title, rootPath, onNotice, onEjected: onEjected));
            },
          ),
          GlassRow(
            icon: 'trash',
            title: t.driveFormatAction,
            subtitle: t.driveFormatSub,
            tint: _danger,
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(confirmFormatDrive(context, core, placeId, title, rootPath, onNotice));
            },
          ),
        ]),
      ],
    ),
  );
}

/// Checks active jobs (blocking while any are running), binds to the current mount session,
/// locks open encrypted folders (fail-closed), detaches the drive from core (fail-closed),
/// re-verifies volume identity, flushes OS buffers, and unmounts / opens Android Storage settings.
Future<void> confirmSafeEjectDrive(
  BuildContext context,
  LiveCore core,
  String placeId,
  String title,
  String rootPath,
  void Function(String) onNotice, {
  VoidCallback? onEjected,
}) async {
  final drives = Device.current.removableDrives;
  if (drives == null) {
    onNotice(t.driveUnavailable);
    return;
  }

  final initialSession = await drives.inspectDrive(rootPath);
  if (!context.mounted) return;
  if (initialSession == null) {
    onNotice(t.driveUnavailable);
    return;
  }

  int activeJobs;
  try {
    activeJobs = await _countActiveJobs(core);
  } catch (e, st) {
    notifyError(layer: 'usb', code: 'DRIVE_JOBS_CHECK_FAIL', summary: t.driveEjectFailed, error: e, stack: st);
    onNotice(t.driveEjectFailed);
    return;
  }

  if (!context.mounted) return;
  final confirmed = await showGlassSheet<bool>(
    context,
    title: t.driveSafeEjectAction,
    subtitle: title,
    body: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (activeJobs > 0) ...[
          Glass2(
            depth: 1,
            radius: 14,
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              RefIcon('alert', size: 17, color: _danger),
              const SizedBox(width: 8),
              Expanded(child: Text(t.driveBlockedByActiveJobs(activeJobs), style: ts(12.5, color: _danger))),
            ]),
          ),
          const SizedBox(height: 10),
        ],
        Text(t.driveSafeEjectConfirmBody, style: ts(13, color: Palette.faint)),
        const SizedBox(height: 14),
        Opacity(
          opacity: activeJobs == 0 ? 1 : .45,
          child: AccentButton(
            label: t.driveSafeEjectConfirmButton,
            icon: 'usb',
            onTap: activeJobs == 0 ? () => Navigator.of(sheet).pop(true) : () {},
          ),
        ),
        const SizedBox(height: 8),
        GhostButton(
          label: t.commonCancel,
          onTap: () => Navigator.of(sheet).pop(false),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) return;

  final ctrl = RemovableDriveController.instance;
  if (!ctrl._begin(rootPath)) {
    onNotice(t.driveEjectFailed);
    return;
  }

  var finalState = RemovableDriveState.failed;
  try {
    // 1. Re-verify zero active jobs (strict gate, never bypass).
    final currentJobs = await _countActiveJobs(core);
    if (currentJobs > 0) {
      onNotice(t.driveBlockedByActiveJobs(currentJobs));
      return;
    }

    // 2. Lock every open encrypted folder — any failure halts ejection immediately.
    ctrl._set(rootPath, RemovableDriveState.locking);
    try {
      final locked = await lockEverything(servicesOverride: core.services, lockAppScreen: false);
      if (!locked) {
        onNotice(t.driveLockFailed);
        return;
      }
    } catch (e, st) {
      notifyError(layer: 'usb', code: 'DRIVE_LOCK_FAIL', summary: t.driveLockFailed, error: e, stack: st);
      onNotice(t.driveLockFailed);
      return;
    }

    // 3. Re-verify mount session identity before detaching and syncing.
    final currentSession = await drives.inspectDrive(rootPath);
    if (currentSession == null || currentSession.sessionId != initialSession.sessionId) {
      onNotice(t.driveVolumeChanged);
      return;
    }

    // 4. Detach from core — any failure halts ejection immediately.
    ctrl._set(rootPath, RemovableDriveState.detaching);
    try {
      await core.services.forgetPlace(placeId);
    } catch (e, st) {
      notifyError(layer: 'usb', code: 'DRIVE_DETACH_FAIL', summary: t.driveDetachFailed, error: e, stack: st);
      onNotice(t.driveDetachFailed);
      return;
    }
    core.invalidateListings();

    // 5. Flush OS buffers and unmount (desktop) or hand off to Android Storage settings.
    ctrl._set(rootPath, RemovableDriveState.ejecting);
    final outcome = await drives.ejectDrive(rootPath);
    await core.reloadPlaces();
    unawaited(core.refreshHome());

    switch (outcome) {
      case EjectOutcome.ejected:
        finalState = RemovableDriveState.ejected;
        Haptics.success();
        onEjected?.call();
        onNotice(t.driveEjectedDone(title));
      case EjectOutcome.needsSystemConfirm:
        finalState = RemovableDriveState.ejected;
        Haptics.success();
        onEjected?.call();
        onNotice(t.driveEjectSystemHandoff(title));
      case EjectOutcome.failed:
        Haptics.error();
        onNotice(t.driveEjectFailed);
    }
  } catch (e, st) {
    notifyError(layer: 'usb', code: 'DRIVE_EJECT_FAIL', summary: t.driveEjectFailed, error: e, stack: st);
    onNotice(t.driveEjectFailed);
  } finally {
    ctrl._release(rootPath, finalState);
  }
}

/// Formatting is the system's job: closes encrypted folders, flushes the drive and opens its storage settings.
Future<void> confirmFormatDrive(
  BuildContext context,
  LiveCore core,
  String placeId,
  String title,
  String rootPath,
  void Function(String) onNotice,
) async {
  final drives = Device.current.removableDrives;
  if (drives == null) {
    onNotice(t.driveUnavailable);
    return;
  }

  final session = await drives.inspectDrive(rootPath);
  if (!context.mounted) return;
  if (session == null) {
    onNotice(t.driveUnavailable);
    return;
  }

  await showGlassSheet<void>(
    context,
    title: t.driveFormatAction,
    subtitle: title,
    body: (sheet) => _FormatDriveBody(
      core: core,
      drives: drives,
      title: title,
      rootPath: rootPath,
      session: session,
      onClose: () => Navigator.of(sheet).pop(),
      onNotice: onNotice,
    ),
  );
}

class _FormatDriveBody extends StatefulWidget {
  const _FormatDriveBody({
    required this.core,
    required this.drives,
    required this.title,
    required this.rootPath,
    required this.session,
    required this.onClose,
    required this.onNotice,
  });

  final LiveCore core;
  final RemovableDriveControl drives;
  final String title;
  final String rootPath;
  final RemovableDriveSession session;
  final VoidCallback onClose;
  final void Function(String) onNotice;

  @override
  State<_FormatDriveBody> createState() => _FormatDriveBodyState();
}

class _FormatDriveBodyState extends State<_FormatDriveBody> {
  bool _busy = false;
  String? _error;

  Future<void> _openSystemFormat() async {
    if (_busy) return;
    final ctrl = RemovableDriveController.instance;
    if (!ctrl._begin(widget.rootPath)) {
      setState(() => _error = t.driveFormatFailed);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    var finalState = RemovableDriveState.failed;
    try {
      final activeJobs = await _countActiveJobs(widget.core);
      if (activeJobs > 0) {
        if (mounted) setState(() => _error = t.driveBlockedByActiveJobs(activeJobs));
        return;
      }
      ctrl._set(widget.rootPath, RemovableDriveState.locking);
      try {
        final locked = await lockEverything(servicesOverride: widget.core.services, lockAppScreen: false);
        if (!locked) {
          if (mounted) setState(() => _error = t.driveLockFailed);
          return;
        }
      } catch (e, st) {
        notifyError(layer: 'usb', code: 'DRIVE_FMT_LOCK_FAIL', summary: t.driveLockFailed, error: e, stack: st);
        if (mounted) setState(() => _error = t.driveLockFailed);
        return;
      }
      final currentSession = await widget.drives.inspectDrive(widget.rootPath);
      if (currentSession == null || currentSession.sessionId != widget.session.sessionId) {
        if (mounted) setState(() => _error = t.driveVolumeChanged);
        return;
      }
      ctrl._set(widget.rootPath, RemovableDriveState.syncing);
      final synced = await widget.drives.syncDrive(widget.rootPath);
      if (!synced) {
        if (mounted) setState(() => _error = t.driveSyncFailed);
        return;
      }
      final opened = await widget.drives.openSystemFormat(widget.rootPath);
      if (!mounted) return;
      finalState = RemovableDriveState.connected;
      widget.onClose();
      widget.onNotice(opened ? t.driveSystemFormatOpened : t.driveUnavailable);
    } catch (e, st) {
      notifyError(layer: 'usb', code: 'DRIVE_FMT_OPEN_FAIL', summary: t.driveFormatFailed, error: e, stack: st);
      if (mounted) setState(() => _error = t.driveFormatFailed);
    } finally {
      ctrl._release(widget.rootPath, finalState);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Glass2(
            depth: 1,
            radius: 14,
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              RefIcon('alert', size: 17, color: _danger),
              const SizedBox(width: 8),
              Expanded(child: Text(t.driveFormatWarning, style: ts(12.5, color: _danger))),
            ]),
          ),
          const SizedBox(height: 8),
          Text(t.driveSystemFormatNote, style: ts(12, color: Palette.faint)),
          if (_error case final err?) ...[
            const SizedBox(height: 6),
            Text(err, style: ts(12, color: _danger)),
          ],
          const SizedBox(height: 12),
          AccentButton(
            label: t.driveSystemFormatButton,
            icon: 'settings',
            onTap: _openSystemFormat,
          ),
        ],
      );
}

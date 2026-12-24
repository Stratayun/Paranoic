import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/features/tasks/tasks_sheet.dart' show LongWork;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart' show notify, notifyError;
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/services/core_services.dart';

/// Monthly reminder period: 30 days in milliseconds.
const int kBackupReminderIntervalMs = 30 * 24 * 60 * 60 * 1000;

/// Returns whether the monthly internal-memory backup reminder should appear on Home.
bool shouldShowMonthlyBackupReminder({DateTime? now, bool hasInternalData = true}) {
  if (!Prefs.get<bool>('backup.monthlyReminder')) return false;
  final lastMs = Prefs.get<int>('backup.lastMs');
  final snoozedMs = Prefs.get<int>('backup.snoozedMs');
  final anchor = lastMs > snoozedMs ? lastMs : snoozedMs;
  if (anchor <= 0) return hasInternalData;
  final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
  return currentMs - anchor >= kBackupReminderIntervalMs;
}

/// Snoozes the monthly reminder for another 30 days.
void snoozeMonthlyBackupReminder({DateTime? now}) {
  Prefs.set('backup.snoozedMs', (now ?? DateTime.now()).millisecondsSinceEpoch);
}

/// Permanently disables monthly backup reminders (re-enableable in Backup settings).
void disableMonthlyBackupReminder() {
  Prefs.set('backup.monthlyReminder', false);
}

String _formatDate(int ms) {
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$d.$m.$y';
}

String _defaultBackupName(DateTime now) {
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return 'paranoic-backup-$y-$m-$d';
}

/// Encrypted full backup and non-overwriting restore of internal memory («В приложении»).
class LiveBackup extends StatefulWidget {
  const LiveBackup({
    super.key,
    required this.core,
    required this.notice,
    this.pickTargetFolder,
    this.pickBackupFile,
  });

  final LiveCore core;
  final ValueChanged<String> notice;

  /// Optional override for widget tests; defaults to [pickFolder].
  final Future<(String, String)?> Function(BuildContext context, LiveCore core, String? initialPlaceId)? pickTargetFolder;

  /// Optional override for widget tests; defaults to [pickPlaceFiles].
  final Future<(String, String)?> Function(BuildContext context, LiveCore core)? pickBackupFile;

  @override
  State<LiveBackup> createState() => _LiveBackupState();
}

class _LiveBackupState extends State<LiveBackup> {
  Future<void> _startCreate() async {
    final core = widget.core;
    final appId = core.appPlaceId;
    final externalTargets = [for (final p in core.targets) if (p.id != appId) p];
    if (externalTargets.isEmpty) {
      widget.notice(t.backupNoExternalTarget);
      return;
    }

    final picked = widget.pickTargetFolder != null
        ? await widget.pickTargetFolder!(context, core, externalTargets.first.id)
        : await pickFolder(
            context,
            core,
            title: t.backupPickFolderTitle,
            action: t.backupPickFolderAction,
            placeId: externalTargets.first.id,
          );
    if (picked == null || !mounted) return;

    final (targetPlaceId, targetPath) = picked;
    if (appId != null && targetPlaceId == appId) {
      widget.notice(t.backupTargetCannotBeInternal);
      return;
    }

    final placeTitle = core.placeTitleById(targetPlaceId) ?? targetPlaceId;
    final whereLabel = targetPath.isEmpty ? placeTitle : '$placeTitle / $targetPath';

    await showGlassSheet<void>(
      context,
      title: t.backupSheetCreateTitle,
      subtitle: t.backupSheetCreateSub(whereLabel),
      avoidKeyboard: true,
      body: (sheet) => _CreateBackupSheet(
        core: core,
        targetPlaceId: targetPlaceId,
        targetPath: targetPath,
        onDone: (summary) {
          Prefs.set('backup.lastMs', DateTime.now().millisecondsSinceEpoch);
          Prefs.set('backup.snoozedMs', 0);
          core.invalidateListings();
          Haptics.success();
          Navigator.of(sheet).pop();
          widget.notice(t.backupCreatedDone(summary.outputName, summary.filesCount, LiveCore.size(summary.bytes)));
        },
      ),
    );
  }

  Future<void> _startRestore() async {
    final core = widget.core;
    (String, String)? picked;
    if (widget.pickBackupFile != null) {
      picked = await widget.pickBackupFile!(context, core);
    } else {
      final list = await pickPlaceFiles(
        context,
        core,
        title: t.backupPickFileTitle,
        action: t.backupPickFileAction,
        extensions: const {'paranoic'},
      );
      picked = list?.firstOrNull;
    }
    if (picked == null || !mounted) return;

    final (sourcePlaceId, sourcePath) = picked;
    if (!sourcePath.toLowerCase().endsWith('.paranoic')) {
      widget.notice(t.backupNotParanoicFile);
      return;
    }

    await showGlassSheet<void>(
      context,
      title: t.backupSheetRestoreTitle,
      subtitle: t.backupSheetRestoreSub,
      avoidKeyboard: true,
      body: (sheet) => _RestoreBackupSheet(
        core: core,
        sourcePlaceId: sourcePlaceId,
        sourcePath: sourcePath,
        onDone: (summary) {
          core.invalidateListings();
          Haptics.success();
          Navigator.of(sheet).pop();
          widget.notice(t.backupRestoredDone(summary.restoredFiles, summary.skippedExisting));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Prefs.values, widget.core.changes]),
        builder: (context, _) {
          final lastMs = Prefs.get<int>('backup.lastMs');
          final reminderOn = Prefs.get<bool>('backup.monthlyReminder');
          final statusLine = lastMs > 0 ? t.backupStatusLast(_formatDate(lastMs)) : t.backupStatusNever;

          return ToolScaffold(
            title: t.backupTitle,
            subtitle: t.backupSub,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Mandatory warning: uninstall erases internal memory, external folders remain.
                Glass2(
                  depth: 1,
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  tint: Palette.sand.withValues(alpha: .10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Palette.sand.withValues(alpha: .18),
                          border: Border.all(color: Palette.sand.withValues(alpha: .36)),
                        ),
                        child: Center(child: RefIcon('issue', size: 18, color: Palette.sand)),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.backupWarningTitle, style: ts(13.5, weight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(t.backupWarningBody, style: ts(12, color: Palette.faint)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Glass2(
                  depth: 1,
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(children: [
                    RefIcon('clock', size: 17, color: lastMs > 0 ? Palette.green : Palette.faint),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        statusLine,
                        style: ts(12.5, weight: FontWeight.w600, color: lastMs > 0 ? Palette.text : Palette.faint),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                GlassList(children: [
                  GlassRow(
                    icon: 'upload',
                    tint: Palette.accent,
                    title: t.backupCreateTitle,
                    subtitle: t.backupCreateSub,
                    subtitleLines: 2,
                    onTap: _startCreate,
                  ),
                  GlassRow(
                    icon: 'undo',
                    tint: Palette.green,
                    title: t.backupRestoreTitle,
                    subtitle: t.backupRestoreSub,
                    subtitleLines: 2,
                    onTap: _startRestore,
                  ),
                ]),
                const SizedBox(height: 12),
                GlassList(children: [
                  GlassRow(
                    icon: 'clock',
                    tint: Palette.blue,
                    title: t.backupReminderTitle,
                    subtitle: t.backupReminderSub,
                    subtitleLines: 2,
                    trailing: GlassSwitch(
                      value: reminderOn,
                      onChanged: (v) {
                        Haptics.tap();
                        Prefs.set('backup.monthlyReminder', v);
                      },
                    ),
                    onTap: () {
                      Haptics.tap();
                      Prefs.set('backup.monthlyReminder', !reminderOn);
                    },
                  ),
                ]),
              ],
            ),
          );
        },
      );
}

class _CreateBackupSheet extends StatefulWidget {
  const _CreateBackupSheet({
    required this.core,
    required this.targetPlaceId,
    required this.targetPath,
    required this.onDone,
  });

  final LiveCore core;
  final String targetPlaceId;
  final String targetPath;
  final ValueChanged<BackupSummary> onDone;

  @override
  State<_CreateBackupSheet> createState() => _CreateBackupSheetState();
}

class _CreateBackupSheetState extends State<_CreateBackupSheet> {
  late final _nameCtrl = TextEditingController(text: _defaultBackupName(DateTime.now()));
  final _passCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _shown = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _passCtrl.clear();
    _confirmCtrl.clear();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final p1 = _passCtrl.text;
    final p2 = _confirmCtrl.text;
    if (p1.length < 8) {
      setState(() => _error = t.backupPasswordShort);
      return;
    }
    if (p1 != p2) {
      setState(() => _error = t.backupPasswordMismatch);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final bytes = Uint8List.fromList(utf8.encode(p1));
    try {
      final summary = await LongWork.run(widget.core.services, 'upload', t.workBackup, () => widget.core.services.createInternalBackup(
        widget.targetPlaceId,
        widget.targetPath,
        _nameCtrl.text.trim(),
        bytes,
      ));
      // The app locked or the sheet was closed meanwhile: the result still has to be said.
      if (!mounted) return notify(t.backupCreatedDone(summary.outputName, summary.filesCount, LiveCore.size(summary.bytes)));
      widget.onDone(summary);
    } on FormatException {
      if (mounted) setState(() => _error = t.backupPasswordShort);
    } on WorkStopped {
      if (mounted) setState(() => _error = t.workStopped);
    } on NoSpaceError {
      if (mounted) setState(() => _error = t.backupCreateNoSpace);
    } on LimitError {
      if (mounted) setState(() => _error = t.backupCreateLimit);
    } catch (e, st) {
      notifyError(layer: 'backup', code: 'BACKUP_CREATE_FAIL', summary: t.backupCreateFailed, error: e, stack: st);
      if (mounted) setState(() => _error = t.backupCreateFailed);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _FieldBox(
            label: t.backupFileNameLabel,
            controller: _nameCtrl,
            enabled: !_busy,
            suffix: Text('.paranoic', style: ts(12, color: Palette.faint)),
          ),
          const SizedBox(height: 10),
          _FieldBox(
            label: t.backupPasswordLabel,
            controller: _passCtrl,
            enabled: !_busy,
            secret: true,
            shown: _shown,
            onToggleShown: () => setState(() => _shown = !_shown),
          ),
          const SizedBox(height: 10),
          _FieldBox(
            label: t.backupPasswordConfirmLabel,
            controller: _confirmCtrl,
            enabled: !_busy,
            secret: true,
            shown: _shown,
            onToggleShown: () => setState(() => _shown = !_shown),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          Text(t.backupPasswordNote, style: ts(11.5, color: Palette.faint)),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: ts(12, color: Palette.red, weight: FontWeight.w600)),
          ],
          const SizedBox(height: 14),
          AccentButton(
            label: _busy ? t.backupCreatingBusy : t.backupCreateTitle,
            icon: 'lock',
            onTap: _busy ? () {} : _submit,
          ),
        ],
      );
}

class _RestoreBackupSheet extends StatefulWidget {
  const _RestoreBackupSheet({
    required this.core,
    required this.sourcePlaceId,
    required this.sourcePath,
    required this.onDone,
  });

  final LiveCore core;
  final String sourcePlaceId;
  final String sourcePath;
  final ValueChanged<RestoreSummary> onDone;

  @override
  State<_RestoreBackupSheet> createState() => _RestoreBackupSheetState();
}

class _RestoreBackupSheetState extends State<_RestoreBackupSheet> {
  final _passCtrl = TextEditingController();
  bool _shown = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _passCtrl.clear();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final pass = _passCtrl.text;
    if (pass.isEmpty) {
      setState(() => _error = t.backupWrongPassword);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final bytes = Uint8List.fromList(utf8.encode(pass));
    try {
      final summary = await LongWork.run(widget.core.services, 'upload', t.workRestore, () => widget.core.services.restoreInternalBackup(
        widget.sourcePlaceId,
        widget.sourcePath,
        bytes,
      ));
      // The app locked or the sheet was closed meanwhile: the result still has to be said.
      if (!mounted) return notify(t.backupRestoredDone(summary.restoredFiles, summary.skippedExisting));
      widget.onDone(summary);
    } on PasswordNeeded {
      if (mounted) setState(() => _error = t.backupWrongPassword);
    } on FormatException {
      if (mounted) setState(() => _error = t.backupInvalidFile);
    } on WorkStopped {
      if (mounted) setState(() => _error = t.workStopped);
    } on NoSpaceError {
      if (mounted) setState(() => _error = t.backupRestoreNoSpace);
    } catch (e, st) {
      notifyError(layer: 'backup', code: 'BACKUP_RESTORE_FAIL', summary: t.backupRestoreFailed, error: e, stack: st);
      if (mounted) setState(() => _error = t.backupRestoreFailed);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fileName = widget.sourcePath.split('/').last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Glass2(
          depth: 1,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            RefIcon('lock', size: 16, color: Palette.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(fileName, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13, weight: FontWeight.w600)),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        _FieldBox(
          label: t.backupPasswordEnterLabel,
          controller: _passCtrl,
          enabled: !_busy,
          secret: true,
          shown: _shown,
          onToggleShown: () => setState(() => _shown = !_shown),
          onSubmitted: (_) => _submit(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: ts(12, color: Palette.red, weight: FontWeight.w600)),
        ],
        const SizedBox(height: 14),
        AccentButton(
          label: _busy ? t.backupRestoringBusy : t.backupRestoreTitle,
          icon: 'undo',
          onTap: _busy ? () {} : _submit,
        ),
      ],
    );
  }
}

class _FieldBox extends StatelessWidget {
  const _FieldBox({
    required this.label,
    required this.controller,
    required this.enabled,
    this.secret = false,
    this.shown = false,
    this.onToggleShown,
    this.onSubmitted,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final bool secret;
  final bool shown;
  final VoidCallback? onToggleShown;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) => Glass2(
        depth: 1,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              obscureText: secret && !shown,
              autocorrect: !secret,
              enableSuggestions: !secret,
              enableIMEPersonalizedLearning: !secret,
              style: ts(14),
              cursorColor: Palette.accent,
              onSubmitted: onSubmitted,
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: label,
                hintStyle: ts(13, color: Palette.faint),
              ),
            ),
          ),
          ?suffix,
          if (secret && onToggleShown != null)
            Pressable(
              onTap: onToggleShown!,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: PeekEye(open: shown, color: Palette.faint, size: 22),
              ),
            ),
        ]),
      );
}

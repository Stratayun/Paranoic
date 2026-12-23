import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/services/app_start.dart' show liveServices;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/design/l10n.dart';

enum OpState { running, paused, queued, done, failed }

/// A background operation: copying, encryption, packing.
class Op {
  const Op(this.id, this.icon, this.title, this.detail, this.progress, this.state, {this.jobId, this.plain});
  final int id;
  /// The title without a file name, for the system shade.
  final String? plain;
  /// The core's job, when this operation is real.
  final String? jobId;
  final String icon, title, detail;
  /// 0..1, or null while unknown.
  final double? progress;
  final OpState state;
}

/// The core's task queue, as the tasks panel shows it.
final operations = ValueNotifier<List<Op>>(const []);

/// Cancels a real job in the core; set when the core is live.
Future<void> Function(String id)? cancelJob;

/// Operations still waiting or working, for the header badge and Tasks card.
int get activeOperations => operations.value.where((o) => o.state != OpState.done && o.state != OpState.failed).length;

/// Stops everything that can be stopped («Stop» in the shade).
void stopAllWork() {
  for (final op in operations.value) {
    if (op.state != OpState.running && op.state != OpState.queued) continue;
    if (op.jobId case final id?) unawaited(cancelJob?.call(id));
  }
}

/// Work the core's journal does not list while it runs: packing, unpacking, a backup, encrypting one file, a transfer.
class LongWork {
  LongWork._(this.icon, this.title, this._stop);
  static var _next = 0;
  final int id = ++_next;
  final String icon, title;
  final Future<void> Function() _stop;
  double? progress;
  String get jobId => '$mark$id';

  /// Marks the ids of this work among the core's jobs.
  static const mark = 'work:';
  static final running = ValueNotifier<List<LongWork>>(const []);

  static LongWork begin(String icon, String title, Future<void> Function() stop) {
    final work = LongWork._(icon, title, stop);
    running.value = [...running.value, work];
    return work;
  }

  void advance(double? now) {
    progress = now?.clamp(0, 1);
    running.value = [...running.value];
  }

  void end() => running.value = [for (final w in running.value) if (w != this) w];

  static Future<void> stop(String jobId) async => running.value.where((w) => w.jobId == jobId).firstOrNull?._stop();

  /// Shows [action] among the tasks and in the shade, with a stop button, for as long as it runs.
  static Future<T> run<T>(CoreServices services, String icon, String title, Future<T> Function() action) async {
    final work = begin(icon, title, services.stopLongWork);
    try {
      return await action();
    } finally {
      work.end();
    }
  }
}

/// Background tasks ONLY: currently running/queued operations and interrupted jobs needing attention.
/// Finished tasks disappear automatically; there is no action history / journal screen.
Future<void> showTasksSheet(BuildContext context, void Function(String) onNotice) => showGlassSheet(
      context,
      title: t.homeTasksTitle,
      subtitle: t.tasksActiveSub,
      body: (_) => const _ActiveTasksBody(),
    );

class _ActiveTasksBody extends StatelessWidget {
  const _ActiveTasksBody();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: operations,
        builder: (context, ops, _) {
          final active = ops.where((o) => o.state == OpState.running || o.state == OpState.paused).toList();
          final queued = ops.where((o) => o.state == OpState.queued).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (liveServices != null) _Attention(services: liveServices!),
            if (active.isEmpty && queued.isEmpty)
              const _EmptyTasks()
            else ...[
              if (active.isNotEmpty) ...[_Label(t.tasksStatusRunning), for (final o in active) _OpRow(op: o)],
              if (queued.isNotEmpty) ...[_Label(t.tasksStatusQueued), for (final o in queued) _OpRow(op: o)],
            ],
          ]);
        },
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Text(text.toUpperCase(), style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
      );
}

class _OpRow extends StatelessWidget {
  const _OpRow({required this.op});
  final Op op;

  @override
  Widget build(BuildContext context) {
    final finished = op.state == OpState.done;
    final paused = op.state == OpState.paused;
    final color = finished ? Palette.green : paused ? Palette.sand : Palette.blue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Glass2(
        depth: 1,
        radius: 18,
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Row(children: [
          IconDisc(finished ? 'check' : op.icon, color: color, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(op.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w500)),
              Text(paused ? t.tasksStatusPaused(op.detail) : op.detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(11.5, color: Palette.faint)),
              if (op.state == OpState.running || paused) ...[
                const SizedBox(height: 6),
                if (op.progress == null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(minHeight: 4, backgroundColor: Palette.text.withValues(alpha: .12), color: color),
                  )
                else TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: op.progress),
                  duration: const Duration(milliseconds: 700),
                  curve: Ease.fill,
                  builder: (context, v, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: v,
                      minHeight: 4,
                      backgroundColor: Palette.text.withValues(alpha: .12),
                      color: color,
                    ),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(width: 4),
          if (op.state == OpState.running || paused) ...[
            _Mini(icon: 'x', onTap: () => _cancel(op)),
          ] else if (op.state == OpState.queued)
            _Mini(icon: 'x', onTap: () => _cancel(op))
          else
            const SizedBox(width: 8),
        ]),
      ),
    );
  }
}

/// Jobs are cancelled in the core; the list follows its events.
void _cancel(Op op) {
  final id = op.jobId;
  if (id != null) cancelJob?.call(id);
}

class _Mini extends StatelessWidget {
  const _Mini({required this.icon, required this.onTap});
  final String icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: SizedBox(width: 36, height: 36, child: Center(child: RefIcon(icon, size: 16, color: Palette.text))),
      );
}

class _EmptyTasks extends StatelessWidget {
  const _EmptyTasks();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(children: [
          RefIcon('taskqueue', size: 30, color: Palette.faint),
          const SizedBox(height: 10),
          Text(t.homeTasksIdle, style: ts(14, weight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(t.tasksEmptyNote,
              textAlign: TextAlign.center, style: ts(12, color: Palette.faint)),
        ]),
      );
}

/// Jobs the core could neither finish nor undo: shown first, each resolved only by the owner's choice.
class _Attention extends StatefulWidget {
  const _Attention({required this.services});
  final CoreServices services;

  @override
  State<_Attention> createState() => _AttentionState();
}

class _AttentionState extends State<_Attention> {
  late Future<List<AttentionInfo>> items = widget.services.attention();

  static String _why(int reason) => switch (reason) {
        1 => t.attnInterruptedWrite,
        2 => t.attnOldVersionBackup,
        3 => t.attnTransferMidway,
        4 => t.attnStagedIncomplete,
        5 => t.attnCryptomatorInterrupted,
        6 => t.attnCryptomatorReopen,
        _ => t.attnNeedsDecision,
      };

  Future<void> _do(Future<void> Function() action, String done) async {
    try {
      await action();
      notify(done);
    } catch (e, st) {
      notifyError(
        layer: 'core',
        code: 'ATTENTION_OP_FAIL',
        summary: t.attnActionFailed,
        error: e,
        stack: st,
      );
    }
    if (mounted) setState(() => items = widget.services.attention());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<AttentionInfo>>(
        future: items,
        builder: (context, snap) {
          final list = snap.data ?? const <AttentionInfo>[];
          if (list.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Label(t.jobAttention),
            for (final a in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Glass2(
                  depth: 1,
                  radius: 18,
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      IconDisc('pulse', color: Palette.sand, size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(a.job.target?.split('/').last ?? t.attnOperationTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13.5, weight: FontWeight.w600)),
                          Text(_why(a.reason), style: ts(11.5, color: Palette.faint)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (a.canFinish)
                        GlassChip(
                          label: t.attnFinishRename,
                          selected: false,
                          onTap: () => _do(() => widget.services.attentionFinish(a.job.id), t.attnRenameFinished),
                        ),
                      if (a.canRestore)
                        GlassChip(
                          label: a.canFinish ? t.attnRestoreName : t.attnRestoreOld,
                          selected: false,
                          onTap: () => _do(() => widget.services.attentionRestore(a.job.id), a.canFinish ? t.attnNameRestored : t.attnRestoringOld),
                        ),
                      if (a.canDiscard)
                        GlassChip(
                          label: t.attnDeleteHiddenCopy,
                          selected: false,
                          onTap: () => _do(() => widget.services.attentionDiscard(a.job.id), t.attnDeletingHiddenCopy),
                        ),
                      if (a.canAccept)
                        GlassChip(
                          label: t.attnVerifyAccept,
                          selected: false,
                          onTap: () => _do(() => widget.services.attentionAccept(a.job.id), t.attnAccepted),
                        ),
                      GlassChip(
                        label: t.attnCheckedClose,
                        selected: false,
                        onTap: () => _do(() => widget.services.attentionReviewed(a.job.id), t.attnClosedUnchanged),
                      ),
                    ]),
                  ]),
                ),
              ),
          ]);
        },
      );
}


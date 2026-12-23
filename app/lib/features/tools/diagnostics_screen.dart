import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/diagnostics_hub.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

/// Advanced Diagnostics & Error Console:
/// - Live device/OS/permissions/memory snapshot
/// - Interactive NeedsAttention inspector (shows exact interrupted/pending Core items & lets user resolve/close them)
/// - Unified RAM-only error & event timeline (Flutter UI + Android Native + Rust Core)
/// - Core self-check (local & optional network servers)
/// - 1-tap Copy Full Report, Save `.txt` Report, and Clear Full Report (Dart + Android + Rust Core)
class ProDiagnosticsScreen extends StatefulWidget {
  const ProDiagnosticsScreen({super.key, required this.core, required this.notice});
  final LiveCore core;
  final void Function(String) notice;

  @override
  State<ProDiagnosticsScreen> createState() => _ProDiagnosticsScreenState();
}

class _ProDiagnosticsScreenState extends State<ProDiagnosticsScreen> {
  String _filter = 'all'; // all | errors | native | app
  List<(int, String, int, int, String)>? _checks;
  List<AttentionInfo> _attention = const [];
  List<DiagEvent> _coreEvents = const [];
  TrashStatsInfo? _trashStats;
  int _activeJobs = 0;
  int _failedJobs = 0;
  bool _runningChecks = false;
  bool _attentionBusy = false;
  bool _showReport = false;
  bool _savingFile = false;
  NativeDeviceDiagnostics? _device;
  String? _fullReport;
  bool _loadingReport = false;

  LiveCore get _live => widget.core;

  static Map<int, String> get _groups => {
    1: t.diagGroupCrypto,
    2: t.diagGroupDeviceKey,
    3: t.tasksJournalTitle,
    4: t.filesPlacesTitle,
    5: t.diagGroupProcess,
    6: t.categoryDocuments,
    7: t.cloudServers,
  };

  static String _checkTitle(String id) => switch (id) {
        'device_key' => t.diagCheckDeviceKey,
        'journal.intact' => t.diagCheckJournalIntact,
        'journal.sealed' => t.diagCheckJournalSealed,
        'journal.unfinished' => t.diagCheckJournalUnfinished,
        'journal.attention' => t.diagCheckJournalAttention,
        'place.connected' => t.diagCheckConnected,
        'place.writable' => t.diagCheckWritable,
        'place.no_replace' => t.diagCheckNoReplace,
        'place.leftovers' => t.diagCheckLeftovers,
        'app.spools' => t.diagCheckAppSpools,
        'process.no_core_dumps' => t.diagCheckNoCoreDumps,
        'process.not_dumpable' => t.diagCheckNotDumpable,
        'pdf.worker' => t.diagCheckPdfWorker,
        'server.https' => t.diagCheckServerHttps,
        'server.reachable' => t.diagCheckServerReachable,
        final x when x.startsWith('crypto.') => t.diagCheckSelfTest(x.substring(7)),
        final x => x,
      };

  static String _attentionWhy(int reason) => switch (reason) {
        1 => t.diagAttnWriteInterrupted,
        2 => t.diagAttnOldVersionBackup,
        3 => t.diagAttnTransferMidway,
        4 => t.diagAttnStagedPublish,
        5 => t.attnCryptomatorInterrupted,
        6 => t.attnCryptomatorReopen,
        _ => t.diagAttnAwaitingConfirm,
      };

  @override
  void initState() {
    super.initState();
    unawaited(_refreshAll());
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _refreshDevice(),
      _refreshAttention(),
      _refreshSubsystems(),
    ]);
  }

  Future<void> _refreshDevice() async {
    final dev = await Device.current.insights?.diagnostics();
    if (mounted) setState(() => _device = dev);
  }

  Future<void> _refreshAttention() async {
    final live = _live;
    try {
      final list = await live.services.attention();
      if (mounted) setState(() => _attention = list);
    } catch (_) {}
  }

  Future<void> _refreshSubsystems() async {
    final live = _live;
    final coreErrs = await DiagnosticsHub.fetchCoreErrors(live);
    TrashStatsInfo? tr;
    try {
      tr = await live.services.trashStats();
    } catch (_) {}
    var active = 0;
    var failed = 0;
    try {
      final jobs = await live.services.jobs();
      for (final j in jobs) {
        if (j.state == JobState.queued || j.state == JobState.running) active++;
        if (j.state == JobState.failed) failed++;
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _coreEvents = coreErrs;
        _trashStats = tr;
        _activeJobs = active;
        _failedJobs = failed;
      });
    }
  }

  Future<void> _resolveAttention(Future<void> Function() action, String done) async {
    if (_attentionBusy) return;
    setState(() => _attentionBusy = true);
    try {
      await action();
      widget.notice(done);
    } catch (e, st) {
      notifyError(
        layer: 'core',
        code: 'DIAG_ATTENTION_FAIL',
        summary: t.attnActionFailed,
        error: e,
        stack: st,
      );
    } finally {
      await _refreshAttention();
      if (_checks != null) unawaited(_runChecks());
      if (_showReport) unawaited(_loadReport());
      if (mounted) setState(() => _attentionBusy = false);
    }
  }

  Future<void> _closeAllAttention() async {
    final live = _live;
    if (_attentionBusy || _attention.isEmpty) return;
    setState(() => _attentionBusy = true);
    var closed = 0;
    try {
      for (final item in [..._attention]) {
        try {
          await live.services.attentionReviewed(item.job.id);
          closed++;
        } catch (_) {}
      }
      widget.notice(t.diagClosedNoticesCount(closed));
    } finally {
      await _refreshAttention();
      if (_checks != null) unawaited(_runChecks());
      if (_showReport) unawaited(_loadReport());
      if (mounted) setState(() => _attentionBusy = false);
    }
  }

  Future<void> _runChecks({bool network = false}) async {
    final live = _live;
    if (_runningChecks) return;
    setState(() => _runningChecks = true);
    try {
      final res = await live.services.selfCheck(network: network);
      await Future.wait([_refreshAttention(), _refreshSubsystems()]);
      for (final c in res) {
        if (c.$3 == 2) {
          DiagnosticsHub.record(
            layer: 'core',
            code: 'SELFCHECK_${c.$2.toUpperCase()}',
            summary: t.diagSelfTestFailed(_checkTitle(c.$2)),
            severity: DiagSeverity.error,
          );
        }
      }
      if (mounted) setState(() => _checks = res);
      if (_showReport) unawaited(_loadReport());
    } catch (e, st) {
      notifyError(
        layer: 'core',
        code: 'SELFCHECK_FAIL',
        summary: t.diagSelfTestCrash,
        error: e,
        stack: st,
      );
    } finally {
      if (mounted) setState(() => _runningChecks = false);
    }
  }

  Future<void> _loadReport() async {
    if (_loadingReport) return;
    setState(() => _loadingReport = true);
    try {
      final text = await DiagnosticsHub.buildFullReport(widget.core, checks: _checks);
      if (mounted) setState(() => _fullReport = text);
    } finally {
      if (mounted) setState(() => _loadingReport = false);
    }
  }

  Future<void> _copyFullReport() async {
    try {
      final text = await DiagnosticsHub.buildFullReport(widget.core, checks: _checks);
      if (mounted) setState(() => _fullReport = text);
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) widget.notice(t.diagFullReportCopied);
    } catch (e, st) {
      notifyError(
        layer: 'ui',
        code: 'DIAG_COPY_FAIL',
        summary: t.diagCopyReportFailed,
        error: e,
        stack: st,
      );
    }
  }

  Future<void> _saveReportFile() async {
    final live = _live;
    if (_savingFile) return;
    setState(() => _savingFile = true);
    try {
      final text = await DiagnosticsHub.buildFullReport(widget.core, checks: _checks);
      final savedPath = await DiagnosticsHub.saveReportToFile(live, text);
      if (mounted) widget.notice(t.diagReportSavedAt(savedPath));
    } catch (e, st) {
      notifyError(
        layer: 'files',
        code: 'DIAG_SAVE_FAIL',
        summary: t.diagSaveReportFailed,
        error: e,
        stack: st,
      );
    } finally {
      if (mounted) setState(() => _savingFile = false);
    }
  }

  Future<void> _clearLogs() async {
    await DiagnosticsHub.clearAll(widget.core);
    await Future.wait([_refreshDevice(), _refreshSubsystems()]);
    if (mounted) setState(() => _fullReport = null);
    if (_showReport) unawaited(_loadReport());
    if (mounted) widget.notice(t.diagLogsCleared);
  }

  List<DiagEvent> _mergedEvents(List<DiagEvent> dartEvents) {
    final merged = <DiagEvent>[...dartEvents, ..._coreEvents];
    final dev = _device;
    if (dev != null) {
      var idx = -1;
      for (final ne in dev.events) {
        merged.add(DiagEvent(
          id: idx--,
          at: DateTime.fromMillisecondsSinceEpoch(ne.atMs),
          severity: switch (ne.severity) {
            'fatal' => DiagSeverity.fatal,
            'warn' => DiagSeverity.warn,
            'info' => DiagSeverity.info,
            _ => DiagSeverity.error,
          },
          layer: 'android:${ne.layer}',
          code: ne.code,
          summary: ne.detail.isEmpty ? t.diagAndroidLayerError : ne.detail,
          detail: ne.detail,
        ));
      }
    }
    merged.sort((a, b) => b.at.compareTo(a.at));
    return switch (_filter) {
      'errors' => [for (final e in merged) if (e.severity == DiagSeverity.error || e.severity == DiagSeverity.fatal) e],
      'native' => [for (final e in merged) if (e.layer.startsWith('android') || e.layer == 'core') e],
      'app' => [for (final e in merged) if (!e.layer.startsWith('android') && e.layer != 'core') e],
      _ => merged,
    };
  }

  Color _sevColor(DiagSeverity s) => switch (s) {
        DiagSeverity.fatal || DiagSeverity.error => const Color(0xFFE7A5A5),
        DiagSeverity.warn => Palette.sand,
        DiagSeverity.info => Palette.blue,
      };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<DiagEvent>>(
        valueListenable: DiagnosticsHub.events,
        builder: (context, dartEvents, _) {
          final allEvents = _mergedEvents(dartEvents);
          final totalErrs = dartEvents.where((e) => e.severity == DiagSeverity.error || e.severity == DiagSeverity.fatal).length +
              (_device?.events.length ?? 0) +
              _coreEvents.length;
          final dev = _device;
          final results = _checks;
          final failed = results?.where((c) => c.$3 == 2).length ?? 0;
          final warned = results?.where((c) => c.$3 == 1).length ?? 0;

          return ToolScaffold(
            title: t.diagScreenTitle,
            subtitle: _attention.isNotEmpty
                ? (totalErrs > 0
                    ? t.diagSubAttentionAndErrors(_attention.length, totalErrs)
                    : t.diagSubAttentionOnly(_attention.length))
                : (totalErrs == 0 ? t.diagSubNoErrors : t.diagSubErrorsCount(totalErrs)),
            actions: [
              ToolButton(
                icon: 'trash',
                onTap: () => unawaited(_clearLogs()),
              ),
              ToolButton(
                icon: 'refresh',
                onTap: () {
                  unawaited(_refreshAll());
                  if (_showReport) unawaited(_loadReport());
                },
              ),
            ],
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Live System Snapshot
                Glass2(
                  depth: 1,
                  radius: 22,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        IconDisc(
                          totalErrs == 0 && _attention.isEmpty ? 'check' : 'issue',
                          size: 38,
                          color: totalErrs > 0
                              ? const Color(0xFFE7A5A5)
                              : _attention.isNotEmpty
                                  ? Palette.sand
                                  : Palette.green,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              totalErrs > 0
                                  ? t.diagHeroErrors(totalErrs)
                                  : _attention.isNotEmpty
                                      ? t.diagHeroAttention(_attention.length)
                                      : t.diagHeroHealthy,
                              style: ts(14.5, weight: FontWeight.w700),
                            ),
                            Text(
                              dev != null
                                  ? '${dev.manufacturer} ${dev.model} · Android ${dev.release} (API ${dev.sdkInt})'
                                  : t.diagEnvFlutter,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ts(11.5, color: Palette.faint),
                            ),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (dev != null) ...[
                            _PillBadge(
                              label: dev.storageGranted ? t.diagAllFilesOk : t.diagNoFileAccess,
                              color: dev.storageGranted ? Palette.green : Palette.sand,
                            ),
                            _PillBadge(
                              label: t.diagRamUsage(dev.heapUsedMb, dev.heapMaxMb),
                              color: Palette.blue,
                            ),
                            if (dev.nativeHeapMb > 0)
                              _PillBadge(
                                label: t.diagBadgeNative(dev.nativeHeapMb),
                                color: Palette.blue,
                              ),
                            if (dev.storageTotalMb > 0)
                              _PillBadge(
                                label: t.diagBadgeFree((dev.storageFreeMb / 1024).toStringAsFixed(1)),
                                color: dev.storageFreeMb < 1024 ? Palette.sand : Palette.green,
                              ),
                            if (dev.safReadSessions > 0 || dev.safWriteSessions > 0)
                              _PillBadge(
                                label: 'SAF R:${dev.safReadSessions} W:${dev.safWriteSessions}',
                                color: Palette.accent,
                              ),
                            if (dev.abis.isNotEmpty)
                              _PillBadge(label: dev.abis.split(',').first.trim(), color: Palette.faint),
                          ],
                          if (_trashStats case final tr?)
                            _PillBadge(
                              label: t.diagBadgeTrash(tr.catalogState.name, tr.readyCount),
                              color: tr.catalogState == TrashCatalogStateInfo.ready || tr.catalogState == TrashCatalogStateInfo.missing
                                  ? Palette.green
                                  : Palette.sand,
                            ),
                          if (_activeJobs > 0 || _failedJobs > 0)
                            _PillBadge(
                              label: t.diagBadgeJobs(_activeJobs, _failedJobs),
                              color: _failedJobs > 0 ? const Color(0xFFE7A5A5) : Palette.accent,
                            ),
                          _PillBadge(
                            label: t.diagBadgeBuild(DiagnosticsHub.buildSha),
                            color: Palette.faint,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 1b. Interactive NeedsAttention Details (explains EXACTLY what needs attention & lets user close it!)
                if (_attention.isNotEmpty) ...[
                  SectionTitle(
                    t.diagAttentionSection(_attention.length),
                    action: _attention.length > 1 ? t.diagDismissAll : null,
                    onAction: _attention.length > 1 ? () => unawaited(_closeAllAttention()) : null,
                  ),
                  for (final a in _attention)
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
                                Text(
                                  a.job.target == null || a.job.target!.isEmpty
                                      ? t.diagCoreOperation
                                      : a.job.target!.split('/').last,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(13.5, weight: FontWeight.w600),
                                ),
                                Text(_attentionWhy(a.reason), style: ts(11.5, color: Palette.faint)),
                                if (a.job.target != null && a.job.target!.contains('/'))
                                  Text(
                                    t.diagPathLabel(a.job.target!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ts(10.5, color: Palette.faint),
                                  ),
                              ]),
                            ),
                          ]),
                          const SizedBox(height: 8),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            if (a.canFinish)
                              GlassChip(
                                label: t.attnFinishRename,
                                selected: false,
                                onTap: () => unawaited(_resolveAttention(() => _live.services.attentionFinish(a.job.id), t.attnRenameFinished)),
                              ),
                            if (a.canRestore)
                              GlassChip(
                                label: a.canFinish ? t.attnRestoreName : t.attnRestoreOld,
                                selected: false,
                                onTap: () => unawaited(_resolveAttention(() => _live.services.attentionRestore(a.job.id), a.canFinish ? t.attnNameRestored : t.attnRestoringOld)),
                              ),
                            if (a.canDiscard)
                              GlassChip(
                                label: t.attnDeleteHiddenCopy,
                                selected: false,
                                onTap: () => unawaited(_resolveAttention(() => _live.services.attentionDiscard(a.job.id), t.attnDeletingHiddenCopy)),
                              ),
                            if (a.canAccept)
                              GlassChip(
                                label: t.attnVerifyAccept,
                                selected: false,
                                onTap: () => unawaited(_resolveAttention(() => _live.services.attentionAccept(a.job.id), t.attnAccepted)),
                              ),
                            GlassChip(
                              label: t.attnCheckedClose,
                              selected: false,
                              onTap: () => unawaited(_resolveAttention(() => _live.services.attentionReviewed(a.job.id), t.diagNoticeDismissed)),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                ],

                // 2. Quick Report Actions
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: AccentButton(
                      label: t.diagCopyReportAction,
                      icon: 'copy',
                      onTap: _copyFullReport,
                    ),
                  ),
                  ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: _savingFile ? t.diagSavingProgress : t.diagSaveTxtAction,
                        icon: 'download',
                        onTap: _saveReportFile,
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 8),
                GhostButton(
                  label: t.diagClearAllAction,
                  icon: 'trash',
                  onTap: _clearLogs,
                ),

                // 3. Live Error & Events Log
                SectionTitle(
                  t.diagErrorLogHeader(allEvents.length),
                  action: t.commonClearLower,
                  onAction: _clearLogs,
                ),
                SizedBox(
                  height: 34,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (id, label) in [
                        ('all', t.mediaAll),
                        ('errors', t.diagFilterErrors),
                        ('native', t.diagFilterCoreAndroid),
                        ('app', t.diagFilterUiTools),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GlassChip(
                            label: label,
                            selected: _filter == id,
                            onTap: () => setState(() => _filter = id),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (allEvents.isEmpty)
                  Glass2(
                    depth: 1,
                    radius: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                    child: Row(children: [
                      RefIcon('check', size: 18, color: Palette.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          t.diagLogEmptyNote,
                          style: ts(12, color: Palette.faint),
                        ),
                      ),
                    ]),
                  )
                else
                  GlassList(children: [
                    for (final ev in allEvents.take(40))
                      GlassRow(
                        icon: ev.severity == DiagSeverity.info ? 'info' : 'issue',
                        tint: _sevColor(ev.severity),
                        title: '${ev.code} · ${ev.summary}',
                        subtitle: '${ev.timeLabel} · ${ev.layer.toUpperCase()}${ev.detail.isNotEmpty ? ' · ${ev.detail}' : ''}',
                        onTap: () => showDiagEventDetails(context, ev),
                      ),
                  ]),

                // 4. Core Self-Check
                ...[
                  SectionTitle(t.diagSelfTestTitle),
                  if (results != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        failed > 0 ? t.diagSelfTestFailedCount(failed) : warned > 0 ? t.diagSelfTestWarnCount(warned) : t.diagSelfTestAllPassed,
                        style: ts(14, weight: FontWeight.w600, color: failed > 0 ? Palette.red : warned > 0 ? Palette.sand : Palette.green),
                      ),
                    ),
                    for (final group in {for (final c in results) c.$1}) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
                        child: Text(_groups[group] ?? t.settingsOtherSection, style: ts(11.5, weight: FontWeight.w600, color: Palette.faint)),
                      ),
                      GlassList(children: [
                        for (final c in results.where((c) => c.$1 == group))
                          GlassRow(
                            icon: switch (c.$3) { 0 => 'check', 2 => 'x', _ => 'pulse' },
                            title: _checkTitle(c.$2),
                            subtitle: [
                              if (c.$2 == 'journal.attention' && c.$4 > 0) t.diagAttentionAboveHint,
                              if (c.$5.isNotEmpty) _live.placeTitleById(c.$5) ?? t.diagPlaceBadge,
                              if (c.$4 > 0) '${c.$4}',
                            ].join(' · '),
                            tint: switch (c.$3) { 0 => Palette.green, 1 => Palette.sand, 2 => Palette.red, _ => Palette.faint },
                            trailing: Text(
                              switch (c.$3) { 0 => 'ok', 1 => t.diagBadgeWarn, 2 => t.diagBadgeError, _ => t.diagBadgeInfo },
                              style: ts(12, color: Palette.faint),
                            ),
                          ),
                      ]),
                    ],
                    const SizedBox(height: 10),
                  ],
                  Row(children: [
                    Expanded(
                      child: GhostButton(
                        label: _runningChecks ? t.commonChecking : t.diagRunChecksAction,
                        icon: 'pulse',
                        onTap: () { if (!_runningChecks) _runChecks(); },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: t.diagIncludeServersToggle,
                        icon: 'cloud',
                        onTap: () { if (!_runningChecks) _runChecks(network: true); },
                      ),
                    ),
                  ]),
                ],

                // 5. Raw Full Report Preview
                const SizedBox(height: 10),
                GhostButton(
                  label: _showReport ? t.diagHideReportText : t.diagShowFullReport,
                  icon: 'documentCat',
                  onTap: () {
                    final next = !_showReport;
                    setState(() => _showReport = next);
                    if (next) unawaited(_loadReport());
                  },
                ),
                if (_showReport) ...[
                  const SizedBox(height: 8),
                  if (_loadingReport && _fullReport == null)
                    const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
                  else if (_fullReport case final text?)
                    Glass2(
                      depth: 1,
                      radius: 18,
                      padding: const EdgeInsets.all(14),
                      child: SelectableText(text, style: ts(11.5)),
                    ),
                ],
                const SizedBox(height: 10),
                Text(
                  t.diagPrivacyFooter,
                  textAlign: TextAlign.center,
                  style: ts(11.5, color: Palette.faint),
                ),
              ],
            ),
          );
        },
      );
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: color.withValues(alpha: .14),
          border: Border.all(color: color.withValues(alpha: .32)),
        ),
        child: Text(label, style: ts(11, weight: FontWeight.w600, color: color)),
      );
}

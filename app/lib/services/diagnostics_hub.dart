import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/design/l10n.dart';

enum DiagSeverity { info, warn, error, fatal }

/// One privacy-safe diagnostic event kept strictly in RAM.
/// An exception leaves only its type and code here: names, paths and texts never get in.
class DiagEvent {
  const DiagEvent({
    required this.id,
    required this.at,
    required this.severity,
    required this.layer,
    required this.code,
    required this.summary,
    this.detail = '',
    this.hint,
    this.stack = '',
  });

  final int id;
  final DateTime at;
  final DiagSeverity severity;
  final String layer; // ui | core | android | files | scanner | archive | vault | media | storage | network
  final String code;
  final String summary;
  final String detail;
  final String? hint;
  final String stack;

  String get timeLabel {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  String get severityTag => switch (severity) {
        DiagSeverity.fatal => 'FATAL',
        DiagSeverity.error => 'ERR',
        DiagSeverity.warn => 'WARN',
        DiagSeverity.info => 'INFO',
      };

  String formatPlain() {
    final buf = StringBuffer()
      ..writeln('[$timeLabel] [$severityTag] [${layer.toUpperCase()}] $code')
      ..writeln(t.diagReportCause(summary));
    if (detail.isNotEmpty) buf.writeln(t.diagReportDetail(detail));
    if (hint != null && hint!.isNotEmpty) buf.writeln(t.diagReportHint(hint!));
    if (stack.isNotEmpty) buf.writeln(t.diagReportStack(stack));
    return buf.toString().trimRight();
  }
}

/// Central RAM-only diagnostic & error capture hub for Paranoic.
/// Captures uncaught Flutter errors, async exceptions, platform channel errors,
/// and structured operational failures across Files, Scanner, Archives, Vaults, and Storage.
class DiagnosticsHub {
  DiagnosticsHub._();

  static const int _maxEvents = 200;
  static bool _installed = false;
  static int _seq = 0;

  static final ValueNotifier<List<DiagEvent>> events = ValueNotifier<List<DiagEvent>>(const []);

  static int get errorCount => events.value
      .where((e) => e.severity == DiagSeverity.error || e.severity == DiagSeverity.fatal)
      .length;

  // A name may hold spaces, quotes and brackets, so nothing tells where a path ends: the rest of the line goes with it.
  static final _unixPathRe = RegExp(r'(file://)?/(storage|sdcard|data|mnt|home|Users|var|tmp)/.*');
  static final _winPathRe = RegExp(r'\b[A-Za-z]:\\.*');
  static final _contentUriRe = RegExp(r'content://.*');
  static final _urlAuthRe = RegExp(r'(https?://)[^@\s/]+@');

  /// What may be said about an exception: its type and code. Its text may hold a file name in any form, and no
  /// pattern tells a name from a word, so the text itself never gets into the report.
  static String describeError(Object? error) => switch (error) {
        null => '',
        final PlatformException e => 'PlatformException(${_codeOnly(e.code)})',
        final FileSystemException e => '${error.runtimeType}${_osCode(e.osError)}',
        final SocketException e => 'SocketException${_osCode(e.osError)}',
        final Enum e => '${error.runtimeType}.${e.name}',
        final StateError e => 'StateError${_state(e.message)}',
        // Written by the language itself, from names of types.
        final TypeError e => 'TypeError: $e',
        _ => '${error.runtimeType}',
      };

  static String _osCode(OSError? os) => os == null || os.errorCode == OSError.noErrorCode ? '' : ' (errno=${os.errorCode})';
  static String _codeOnly(String code) => RegExp(r'^[A-Za-z0-9_.\-]{1,60}$').hasMatch(code) ? code : '?';
  /// The app's own states and its job code; any other text of a StateError may name something.
  static const _states = {'failed', 'unavailable', 'locked', 'no place', 'No element'};
  static String _state(String text) =>
      _states.contains(text) ? ' ($text)' : (RegExp(r'\(code=\d+\)$').stringMatch(text) ?? '').replaceFirst('(', ' (');

  /// Scrubs filesystem paths, content URIs, and URL credentials from a line of the app's own text.
  static String sanitize(String raw, {int maxLen = 280}) {
    if (raw.isEmpty) return '';
    var s = raw
        .replaceAllMapped(_urlAuthRe, (m) => '${m.group(1)}<redacted>@')
        .replaceAll(_contentUriRe, '<content-uri>')
        .replaceAllMapped(_unixPathRe, (m) {
          final v = (m.group(0) ?? '').replaceFirst('file://', '');
          if (v.startsWith('/storage/') || v.startsWith('/sdcard/')) return '<storage>/…';
          if (v.startsWith('/data/')) return '<app-data>/…';
          return '<path>/…';
        })
        .replaceAll(_winPathRe, '<path>\\…')
        .replaceAll('\r', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > maxLen) s = '${s.substring(0, maxLen)}…';
    return s;
  }

  /// Extracts up to 5 compact, sanitized stack frames focused on `package:paranoic/`.
  static String compactStack(StackTrace? stack) {
    if (stack == null) return '';
    final lines = stack.toString().split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final appLines = lines.where((l) => l.contains('package:paranoic/')).take(5).toList();
    final chosen = appLines.isNotEmpty ? appLines : lines.take(4).toList();
    return [for (final l in chosen) '    ${sanitize(l, maxLen: 160)}'].join('\n');
  }

  /// Smart Russian troubleshooting hint inferred from exception type or error code.
  static String? inferHint(Object? error, String code) {
    final text = '${error ?? ''} $code'.toLowerCase();
    if (text.contains('permission') || text.contains('eacces') || text.contains('denied')) {
      return t.diagHintAllFilesPerm;
    }
    if (text.contains('nospace') || text.contains('enospc') || text.contains('no space')) {
      return t.diagHintNoSpace;
    }
    if (text.contains('limitexceeded') || text.contains('limit exceeded') || text.contains('too large')) {
      return t.diagHintWorkerLimit;
    }
    if (text.contains('filenametaken') || text.contains('already exists')) {
      return t.diagHintAlreadyExists;
    }
    if (text.contains('password') || text.contains('wrongpassword')) {
      return t.diagHintWrongPassword;
    }
    if (text.contains('timeout') || text.contains('deadline')) {
      return t.diagHintTimeout;
    }
    if (text.contains('socket') || text.contains('handshake') || text.contains('tls') || text.contains('connection')) {
      return t.diagHintNetwork;
    }
    return null;
  }

  /// Installs global Flutter framework & PlatformDispatcher uncaught error hooks.
  static void install() {
    if (_installed) return;
    _installed = true;

    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      recordError(
        layer: 'ui',
        code: 'FLUTTER_WIDGET',
        summary: t.diagUiRenderFail(details.library ?? 'flutter'),
        error: details.exception,
        stack: details.stack,
        severity: DiagSeverity.error,
      );
      if (kDebugMode && prevFlutter != null) {
        prevFlutter(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      recordError(
        layer: 'ui',
        code: 'ASYNC_UNCAUGHT',
        summary: t.diagUncaughtAsync,
        error: error,
        stack: stack,
        severity: DiagSeverity.fatal,
      );
      return true;
    };
  }

  static final _repeatSuffixRe = RegExp(r' \(×(\d+)\)$');

  static (String base, int count) _stripRepeat(String detail) {
    final m = _repeatSuffixRe.firstMatch(detail);
    if (m == null) return (detail, 1);
    final n = int.tryParse(m.group(1) ?? '') ?? 1;
    return (detail.substring(0, m.start), n);
  }

  /// Records a general diagnostic breadcrumb or warning, collapsing consecutive identical events into `(×N)`.
  static DiagEvent record({
    required String layer,
    required String code,
    required String summary,
    String detail = '',
    String? hint,
    String stack = '',
    DiagSeverity severity = DiagSeverity.info,
  }) {
    final normCode = code.toUpperCase();
    final normSummary = sanitize(summary, maxLen: 180);
    final normDetail = sanitize(detail, maxLen: 260);
    final current = events.value;
    if (current.isNotEmpty) {
      final top = current.first;
      final (topBase, topCount) = _stripRepeat(top.detail);
      if (top.layer == layer &&
          top.code == normCode &&
          top.summary == normSummary &&
          top.severity == severity &&
          topBase == normDetail) {
        final merged = DiagEvent(
          id: ++_seq,
          at: DateTime.now(),
          severity: severity,
          layer: layer,
          code: normCode,
          summary: normSummary,
          detail: normDetail.isEmpty ? '(×${topCount + 1})' : '$normDetail (×${topCount + 1})',
          hint: hint ?? top.hint,
          stack: stack.isNotEmpty ? stack : top.stack,
        );
        events.value = [merged, ...current.skip(1)];
        return merged;
      }
    }
    final event = DiagEvent(
      id: ++_seq,
      at: DateTime.now(),
      severity: severity,
      layer: layer,
      code: normCode,
      summary: normSummary,
      detail: normDetail,
      hint: hint,
      stack: stack,
    );
    final next = [event, ...current];
    if (next.length > _maxEvents) next.removeRange(_maxEvents, next.length);
    events.value = next;
    return event;
  }

  /// Records a caught exception with automatic sanitization, code classification, and user hint.
  static DiagEvent recordError({
    required String layer,
    required String code,
    required String summary,
    Object? error,
    StackTrace? stack,
    String? hint,
    DiagSeverity severity = DiagSeverity.error,
  }) {
    return record(
      layer: layer,
      code: code,
      summary: summary,
      detail: describeError(error),
      hint: hint ?? inferHint(error, code),
      stack: compactStack(stack),
      severity: severity,
    );
  }

  /// Short git commit SHA injected at release build time (`--dart-define=PARANOIC_BUILD_SHA=...`).
  static const String buildSha = String.fromEnvironment('PARANOIC_BUILD_SHA', defaultValue: 'dev');

  static int _clearedAtMs = 0;

  /// Clears Dart and Android native RAM diagnostic rings and marks older Rust Core errors as cleared.
  static Future<void> clearAll([LiveCore? core]) async {
    _clearedAtMs = DateTime.now().millisecondsSinceEpoch;
    events.value = const [];
    await Device.current.insights?.clearDiagnostics();
  }

  /// Strips Rust Core error lines recorded before the last clear and collapses consecutive identical errors.
  static String _filterCoreReport(String raw) {
    final lines = raw.trim().split('\n');
    final headerIdx = lines.indexWhere(
      (l) => l.startsWith('Последние ошибки (') || l.startsWith('Recent errors ('),
    );
    if (headerIdx < 0) return raw.trim();
    final re = RegExp(r'^\s*(\d{10,16})\s+(.*)$');
    final kept = <String>[];
    String? prevBody;
    int prevCount = 0;
    String? prevLine;
    void flushPrev() {
      if (prevLine == null) return;
      kept.add(prevCount > 1 ? '$prevLine (×$prevCount)' : prevLine!);
      prevLine = null;
      prevBody = null;
      prevCount = 0;
    }
    for (var i = headerIdx + 1; i < lines.length; i++) {
      final line = lines[i];
      final m = re.firstMatch(line);
      if (m == null) {
        flushPrev();
        kept.add(line);
        continue;
      }
      final ts = int.tryParse(m.group(1) ?? '') ?? 0;
      if (_clearedAtMs > 0 && ts <= _clearedAtMs) continue;
      final body = m.group(2) ?? '';
      if (body == prevBody && prevLine != null) {
        prevCount++;
      } else {
        flushPrev();
        prevLine = line;
        prevBody = body;
        prevCount = 1;
      }
    }
    flushPrev();
    return [
      ...lines.take(headerIdx),
      t.diagReportRecentErrors(kept.length),
      ...kept,
    ].join('\n');
  }

  /// Parses recent Rust Core errors (honoring [_clearedAtMs], deduplicating consecutive repeats) for the live log UI.
  static Future<List<DiagEvent>> fetchCoreErrors(LiveCore core) async {
    try {
      final raw = await core.services.diagnosticsReportText();
      final lines = raw.trim().split('\n');
      final headerIdx = lines.indexWhere(
        (l) => l.startsWith('Последние ошибки (') || l.startsWith('Recent errors ('),
      );
      if (headerIdx < 0) return const [];
      final out = <DiagEvent>[];
      var syntheticId = -10000;
      final re = RegExp(r'^\s*(\d{10,16})\s+([A-Za-z0-9_.-]+):\s*(.*)$');
      for (var i = headerIdx + 1; i < lines.length; i++) {
        final m = re.firstMatch(lines[i]);
        if (m == null) continue;
        final ts = int.tryParse(m.group(1) ?? '') ?? 0;
        if (_clearedAtMs > 0 && ts <= _clearedAtMs) continue;
        final code = (m.group(2) ?? 'CORE_ERR').toUpperCase();
        final msg = sanitize(m.group(3) ?? '', maxLen: 220);
        final normCode = 'CORE_$code';
        final detail = '$code: $msg';
        if (out.isNotEmpty) {
          final last = out.last;
          final (base, cnt) = _stripRepeat(last.detail);
          if (last.code == normCode && base == detail) {
            out[out.length - 1] = DiagEvent(
              id: last.id,
              at: last.at,
              severity: last.severity,
              layer: last.layer,
              code: last.code,
              summary: last.summary,
              detail: '$base (×${cnt + 1})',
              hint: last.hint,
            );
            continue;
          }
        }
        out.add(DiagEvent(
          id: syntheticId--,
          at: ts > 0 ? DateTime.fromMillisecondsSinceEpoch(ts) : DateTime.now(),
          severity: DiagSeverity.error,
          layer: 'core',
          code: normCode,
          summary: msg.isEmpty ? code : msg,
          detail: detail,
          hint: inferHint('$code $msg', code),
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Builds a complete, privacy-sanitized diagnostic report combining Device, Keystore per-key backing,
  /// Runtime subsystems (AppLock, Trash, Jobs, Places), optional Self-Check results, Rust Core,
  /// Android native ring, and Flutter UI error events. Never includes passwords, keys, or file/vault names.
  static Future<String> buildFullReport(
    LiveCore? core, {
    List<(int, String, int, int, String)>? checks,
  }) async {
    final buf = StringBuffer();
    final now = DateTime.now();
    buf.writeln('=== PARANOIC DIAGNOSTICS REPORT ===');
    buf.writeln(t.diagReportLocalTime(now.toIso8601String()));
    buf.writeln('${t.diagReportPlatform(Device.current.name)} · ${t.diagReportBuild(buildSha)}');
    buf.writeln(t.diagReportSessionErrors(errorCount, events.value.length));

    final insights = Device.current.insights;
    final dev = await insights?.diagnostics();
    if (dev != null) {
      buf.writeln(t.diagReportAndroidSection);
      buf.writeln(t.diagReportModel(dev.manufacturer, dev.model, dev.release, dev.sdkInt));
      buf.writeln('ABI: ${dev.abis}');
      buf.writeln('${t.diagReportJvmHeap(dev.heapUsedMb, dev.heapMaxMb)} · ${t.diagReportNativeHeap(dev.nativeHeapMb)}');
      if (dev.storageTotalMb > 0) {
        buf.writeln(t.diagReportStorage(dev.storageFreeMb, dev.storageTotalMb));
      }
      buf.writeln(t.diagReportSaf(dev.safReadSessions, dev.safWriteSessions));
      final yes = t.commonYesLower, no = t.commonNoneLower;
      buf.writeln('${t.settingsAllFilesTitle}: ${dev.storageGranted ? yes : no}');
      final probe = await insights?.securityProbe();
      if (probe != null) {
        buf.writeln(t.diagReportHwKey(probe.hwLabel, probe.hwLevel));
        if (probe.hwKeyProtections.isNotEmpty) {
          final perKey = [for (final e in probe.hwKeyProtections.entries) '${e.key}=${e.value}'].join(', ');
          buf.writeln(t.diagReportKeys(perKey));
        }
        buf.writeln(t.diagReportThreatProbe(probe.level, probe.signatureOfficial ? 'release' : 'other', probe.debugger, probe.hooks, probe.rooted));
        buf.writeln('Self-defense: a11ySensitive=${probe.accessibilityProtected}, hideOverlays=${probe.overlayProtected}, suspiciousA11y=${probe.suspiciousAccessibility.length}');
      }
      if (dev.events.isNotEmpty) {
        buf.writeln(t.diagReportAndroidErrors(dev.events.length));
        for (final e in dev.events.reversed) {
          final at = DateTime.fromMillisecondsSinceEpoch(e.atMs);
          String two(int n) => n.toString().padLeft(2, '0');
          buf.writeln('[${two(at.hour)}:${two(at.minute)}:${two(at.second)}] [${e.severity.toUpperCase()}] [${e.layer.toUpperCase()}] ${e.code}: ${e.detail}');
        }
      }
    }

    if (core is LiveCore) {
      buf.writeln('');
      buf.writeln(t.diagReportSubsystems);
      try {
        final lock = await core.services.appLockStatus();
        buf.writeln('${t.diagReportLock(lock.state.name, lock.set ? t.commonYesLower : t.commonNoneLower)}${lock.retryAfterMs > 0 ? ', retryAfterMs=${lock.retryAfterMs}' : ''}');
      } catch (e) {
        buf.writeln(t.diagReportLockFailed(describeError(e)));
      }
      try {
        final tr = await core.services.trashStats();
        buf.writeln(
          t.diagReportTrash('catalog=${tr.catalogState.name}, ready=${tr.readyCount}, pending=${tr.pendingCount}, '
              'orphaned=${tr.orphanedCount}, offline=${tr.unavailableCount}, clockJumpPaused=${tr.clockJumpPaused}'),
        );
      } catch (e) {
        buf.writeln(t.diagReportTrashFailed(describeError(e)));
      }
      buf.writeln(t.diagReportPlaces(core.places.length, core.savedServers.length, '${core.vaultCount ?? '—'}', '${core.trashCount}'));
      try {
        final jobs = await core.services.jobs();
        var active = 0, done = 0, failed = 0, attention = 0, cancelled = 0;
        for (final j in jobs) {
          switch (j.state.name) {
            case 'queued' || 'running':
              active++;
            case 'done':
              done++;
            case 'failed':
              failed++;
            case 'attention':
              attention++;
            case 'cancelled':
              cancelled++;
          }
        }
        buf.writeln(t.diagReportJobs(jobs.length, 'active=$active, done=$done, failed=$failed, attention=$attention, cancelled=$cancelled'));
        final notable = [
          for (final j in jobs)
            if (j.state.name != 'done') j,
        ].take(10);
        for (final j in notable) {
          final prog = j.total != null ? '${j.done}/${j.total}' : '${j.done}';
          final err = j.error != null ? ', err=${j.error}' : '';
          buf.writeln('  · ${j.kind} [${j.state.name}] progress=$prog$err');
        }
      } catch (e) {
        buf.writeln(t.diagReportJobsFailed(describeError(e)));
      }

      if (checks != null && checks.isNotEmpty) {
        final pass = checks.where((c) => c.$3 == 0).length;
        final warn = checks.where((c) => c.$3 == 1).length;
        final fail = checks.where((c) => c.$3 == 2).length;
        buf.writeln('');
        buf.writeln(t.diagReportChecks(checks.length));
        buf.writeln(t.diagReportChecksTotal('ok=$pass, warn=$warn, fail=$fail'));
        for (final c in checks) {
          if (c.$3 != 0) {
            final tag = c.$3 == 2 ? 'FAIL' : c.$3 == 1 ? 'WARN' : 'INFO';
            buf.writeln('  [$tag] ${c.$2}${c.$4 > 0 ? ' (count=${c.$4})' : ''}');
          }
        }
      }

      buf.writeln(t.diagReportRustCore);
      try {
        buf.writeln(_filterCoreReport(await core.services.diagnosticsReportText()));
      } catch (e) {
        buf.writeln(t.diagReportCoreFailed(describeError(e)));
      }
    }

    buf.writeln(t.diagReportAppEvents(events.value.length));
    if (events.value.isEmpty) {
      buf.writeln(t.diagReportNoEvents);
    } else {
      for (final e in events.value.take(60)) {
        buf.writeln(e.formatPlain());
      }
    }
    buf.writeln(t.diagReportFooter);
    return buf.toString();
  }

  /// Saves the full sanitized report as a plain `.txt` file in Download (or the app folder).
  static Future<String> saveReportToFile(LiveCore core, String reportText) async {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name = 'paranoic-diag-${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}.txt';
    final devicePlace = core.targets.where((p) => p.removable).firstOrNull ?? core.targets.first;
    final parent = devicePlace.removable ? 'Download' : '';
    try {
      await core.createText(devicePlace.id, parent, name, text: reportText);
      return parent.isEmpty ? name : '$parent/$name';
    } catch (_) {
      final appPlace = core.targets.first;
      await core.createText(appPlace.id, '', name, text: reportText);
      return name;
    }
  }
}

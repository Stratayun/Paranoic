import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart' show TextSource;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/features/viewers/text_editor.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show secretsLocked;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/diagnostics_hub.dart';

class _DiagServices implements CoreServices {
  final _events = StreamController<List<JobInfo>?>.broadcast();
  List<JobInfo> currentJobs = const [];
  int jobsCalls = 0;

  @override
  Stream<List<JobInfo>?> events() => _events.stream;

  void pushJobs(List<JobInfo> jobs) {
    currentJobs = jobs;
    _events.add(jobs);
  }

  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('local', 'Внутренняя память', writable: true, removable: true),
        PlaceInfo('app', 'В приложении', writable: true, removable: false),
      ];

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];


  @override
  Future<List<JobInfo>> jobs() async {
    jobsCalls++;
    return currentJobs;
  }

  @override
  Future<JobInfo> delete(String placeId, String path, {bool recursive = false}) async {
    const job = JobInfo('job-del-1', 'delete', JobState.running, done: 0, total: 10, canCancel: true);
    currentJobs = const [job];
    return job;
  }

  @override
  Future<AppLockStatusInfo> appLockStatus() async => const AppLockStatusInfo(
        state: AppLockStateInfo.unlocked,
        set: true,
      );

  @override
  Future<TrashStatsInfo> trashStats() async => const TrashStatsInfo(
        readyCount: 4,
        totalBytes: 2048,
        unavailableCount: 0,
        pendingCount: 0,
        orphanedCount: 0,
        catalogState: TrashCatalogStateInfo.ready,
        clockJumpPaused: false,
      );

  @override
  Future<String> diagnosticsReportText() async {
    final ts = DateTime.now().millisecondsSinceEpoch + 1000;
    return '''
Paranoic 0.1.0 (build 42d8dff), aarch64-android
PDFium: yes; worker process: yes; platform isolation: yes
Places:
  1. app: reachable yes, read yes, write yes, delete yes, atomic rename yes, directory sync yes
Recent errors (1):
  $ts NotFound: storage operation failed
''';
  }

  @override
  Future<int> trashPurgeExpired(int days) async => 0;

  @override
  Future<String?> placeRoot(String placeId) async => null;

  @override
  Future<PlaceOverview> overview(String placeId) async => const PlaceOverview(
        total: 0,
        free: 0,
        kindBytes: [0, 0, 0, 0, 0, 0],
        kindCounts: [0, 0, 0, 0, 0, 0],
        downloads: 0,
        week: [0, 0, 0, 0, 0, 0, 0],
        folders: [],
        partial: false,
      );

  @override
  Future<List<EntryInfo>> mediaScan(String placeId, {int limit = 200}) async => const [];

  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    Device.current = DesktopDevice(windows: false);
    await DiagnosticsHub.clearAll();
  });

  testWidgets('ToastHost «Подробнее» opens diagnostic sheet above Navigator without crashing and scrubs vault name', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: appNavigatorKey,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        builder: (context, child) => LanguageScope(child: ToastHost(child: child!)),
        home: const Scaffold(body: Center(child: Text('Home'))),
      ),
    );
    await tester.pumpAndSettle();

    notifyError(
      layer: 'vault',
      code: 'VAULT_DELETE_FAIL',
      summary: 'Не удалось удалить хранилище «super-secret-vault»',
      diagSummary: 'Не удалось удалить хранилище',
      error: StateError('delete job failed (code=4)'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Toast shows user-friendly message with vault name, while DiagnosticsHub never stores it.
    expect(find.textContaining('super-secret-vault'), findsOneWidget);
    expect(DiagnosticsHub.events.value.first.summary, 'Не удалось удалить хранилище');
    expect(DiagnosticsHub.events.value.first.summary.contains('super-secret-vault'), isFalse);

    // Tapping «Подробнее» inside ToastHost (above Navigator) must open the modal sheet cleanly.
    await tester.tap(find.text(t.commonDetails));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('VAULT_DELETE_FAIL'), findsOneWidget);
    expect(find.text('Не удалось удалить хранилище'), findsOneWidget);

    // Drain auto-dismiss timer from notifyError cleanly.
    await tester.pump(const Duration(seconds: 6));
  });

  test('A file name never reaches the report, however an exception carries it', () async {
    const names = [
      'Договор с Ивановым 2026.pdf',
      'My diagnosis (final), v2; "signed".pdf',
      "Bob's passport.jpg",
      '診断書.pdf',
      '.hidden folder/клиника',
      'noextension',
    ];
    final long = '${'очень длинная папка/' * 30}конец.txt';
    for (final name in [...names, long]) {
      final errors = <Object>[
        FileSystemException('Cannot open file', '/storage/emulated/0/Мои документы/$name', const OSError('No such file or directory', 2)),
        PathNotFoundException(name, const OSError('No such file or directory', 2)),
        PlatformException(code: 'media_tool', message: 'open failed: /storage/emulated/0/$name: ENOENT', details: name),
        StateError('cannot delete $name'),
        ArgumentError.value(name, 'path', 'bad'),
        FormatException('Unexpected character', name),
        Exception(name),
        name,
      ];
      for (final error in errors) {
        final event = DiagnosticsHub.recordError(layer: 'files', code: 'X', summary: 'Не удалось', error: error, stack: StackTrace.current);
        final text = event.formatPlain();
        for (final word in name.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((w) => w.length > 2)) {
          expect(text, isNot(contains(word)), reason: '${error.runtimeType}: $text');
        }
      }
    }
    // What helps to find the cause stays.
    expect(DiagnosticsHub.describeError(const FileSystemException('x', 'y', OSError('z', 28))), 'FileSystemException (errno=28)');
    expect(DiagnosticsHub.describeError(PlatformException(code: 'wrong_password', message: 'secret')), 'PlatformException(wrong_password)');
    expect(DiagnosticsHub.describeError(StateError('delete job failed (code=4)')), 'StateError (code=4)');
    expect(DiagnosticsHub.describeError(PlatformException(code: 'мой файл.pdf')), 'PlatformException(?)');
    expect(DiagnosticsHub.describeError(StateError('locked')), 'StateError (locked)');
    expect(DiagnosticsHub.describeError(JobState.failed), 'JobState.failed');
    // The app's own line with a path in it: the path goes to its end, spaces and quotes included.
    for (final name in names) {
      final line = DiagnosticsHub.sanitize('Copy failed: /storage/emulated/0/Мои документы/$name');
      expect(line, 'Copy failed: <storage>/…');
    }
    expect(DiagnosticsHub.sanitize(r'Open C:\Users\Анна Петрова\отчёт.docx'), r'Open <path>\…');
    expect(DiagnosticsHub.sanitize('Get https://anna:pass@host/dav'), 'Get https://<redacted>@host/dav');
  });

  test('LiveCore._deleteAndWait wakes immediately on pushed job completion without tight polling', () async {
    final services = _DiagServices();
    final live = LiveCore(services);
    await live.open();

    final deleteFuture = live.deleteAt('local', 'vault-dir', recursive: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final pollsBeforePush = services.jobsCalls;

    services.pushJobs(const [
      JobInfo('job-del-1', 'delete', JobState.done, done: 10, total: 10, canCancel: false),
    ]);
    await deleteFuture;

    // Event-driven wake should avoid tight 15ms polling loops entirely.
    expect(pollsBeforePush, lessThanOrEqualTo(1));
  });

  test('DiagnosticsHub.buildFullReport includes build SHA, subsystem states, jobs summary, self-check, and parses core errors', () async {
    final services = _DiagServices()
      ..currentJobs = const [
        JobInfo('j1', 'delete', JobState.done, done: 10, total: 10, canCancel: false),
        JobInfo('j2', 'copy', JobState.failed, done: 3, total: 10, canCancel: false, target: 'secret/file.pdf', error: 7),
      ];
    final live = LiveCore(services);
    await live.open();

    final report = await DiagnosticsHub.buildFullReport(
      live,
      checks: const [
        (1, 'crypto.aead', 0, 0, ''),
        (3, 'journal.attention', 1, 2, 'local'),
      ],
    );

    // The report follows the interface language: nothing Russian in an English one.
    expect(report, isNot(matches(RegExp('[А-Яа-я]'))));
    expect(report, contains('build='));
    expect(report, contains('--- Subsystems ---'));
    expect(report, contains('App lock: state=unlocked, set=yes'));
    expect(report, contains('Trash: catalog=ready, ready=4'));
    expect(report, contains('Task journal (2): active=0, done=1, failed=1'));
    expect(report, contains('copy [failed] progress=3/10, err=7'));
    expect(report, isNot(contains('secret/file.pdf')));
    expect(report, contains('--- Core self-check (2) ---'));
    expect(report, contains('[WARN] journal.attention (count=2)'));

    final coreErrors = await DiagnosticsHub.fetchCoreErrors(live);
    expect(coreErrors, hasLength(1));
    expect(coreErrors.first.code, 'CORE_NOTFOUND');
    expect(coreErrors.first.layer, 'core');
  });

  testWidgets('Protected TextEditor for vault files saves edits and closes immediately on Quick Lock', (tester) async {
    var savedBody = 'initial secret';
    final source = TextSource(
      savedBody,
      (v) async => savedBody = v,
      (v) async => 'secret_copy.txt',
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: appNavigatorKey,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        builder: (context, child) => LanguageScope(child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TextEditor(
                    name: 'secret.txt',
                    source: source,
                    protected: true,
                    previewInitially: false,
                    onNotice: (_) {},
                  ),
                ),
              ),
              child: const Text('OpenVaultTxt'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('OpenVaultTxt'));
    await tester.pumpAndSettle();
    expect(find.text('secret.txt'), findsOneWidget);
    expect(find.text('initial secret'), findsOneWidget);

    // Quick Lock must immediately wipe & pop protected TextEditor back to home.
    secretsLocked.value++;
    await tester.pumpAndSettle();
    expect(find.text('secret.txt'), findsNothing);
    expect(find.text('OpenVaultTxt'), findsOneWidget);
  });
}

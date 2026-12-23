import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/tools/live_backup.dart';
import 'package:paranoic/services/core_services.dart';

class _BackupServices implements CoreServices {
  final created = <(String placeId, String path, String name, String password)>[];
  final restored = <(String placeId, String path, String password)>[];
  bool failWrongPassword = false;

  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
        PlaceInfo('phone', 'Память телефона', writable: true, removable: true),
      ];

  @override
  Future<String?> placeRoot(String placeId) async =>
      placeId == 'phone' ? '/storage/emulated/0' : '/data/user/0/paranoic/own';

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];


  @override
  Future<BackupSummary> createInternalBackup(
    String targetPlaceId,
    String targetPath,
    String fileName,
    Uint8List password,
  ) async {
    created.add((targetPlaceId, targetPath, fileName, String.fromCharCodes(password)));
    return BackupSummary(
      outputName: '$fileName.paranoic',
      filesCount: 7,
      dirsCount: 2,
      bytes: 4096,
    );
  }

  @override
  Future<RestoreSummary> restoreInternalBackup(
    String sourcePlaceId,
    String sourcePath,
    Uint8List password,
  ) async {
    final pwd = String.fromCharCodes(password);
    restored.add((sourcePlaceId, sourcePath, pwd));
    if (failWrongPassword) throw const PasswordNeeded();
    return const RestoreSummary(restoredFiles: 5, restoredDirs: 1, skippedExisting: 2);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    Prefs.reset('backup.');
  });

  test('monthly backup reminder respects 30-day period, snooze, and disable toggle', () {
    final day0 = DateTime.utc(2026, 1, 1);

    // Never backed up: silent when internal memory is empty, shown when files exist.
    expect(shouldShowMonthlyBackupReminder(now: day0, hasInternalData: false), isFalse);
    expect(shouldShowMonthlyBackupReminder(now: day0, hasInternalData: true), isTrue);

    // Snoozing hides reminder for 29 days, re-triggers on day 30.
    snoozeMonthlyBackupReminder(now: day0);
    expect(shouldShowMonthlyBackupReminder(now: day0.add(const Duration(days: 29)), hasInternalData: true), isFalse);
    expect(shouldShowMonthlyBackupReminder(now: day0.add(const Duration(days: 30)), hasInternalData: true), isTrue);

    // After a backup, hides for 29 days, re-triggers on day 30.
    Prefs.set('backup.lastMs', day0.add(const Duration(days: 30)).millisecondsSinceEpoch);
    expect(shouldShowMonthlyBackupReminder(now: day0.add(const Duration(days: 59)), hasInternalData: true), isFalse);
    expect(shouldShowMonthlyBackupReminder(now: day0.add(const Duration(days: 60)), hasInternalData: true), isTrue);

    // Disabling keeps it off even past 30 days.
    disableMonthlyBackupReminder();
    expect(shouldShowMonthlyBackupReminder(now: day0.add(const Duration(days: 120)), hasInternalData: true), isFalse);
  });

  testWidgets('LiveBackup shows uninstall warning, blocks internal target, creates encrypted backup, and toggles reminder',
      (tester) async {
    final services = _BackupServices();
    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];
    var pickInternalFirst = true;

    await tester.pumpWidget(MaterialApp(
      home: LiveBackup(
        core: core,
        notice: notices.add,
        pickTargetFolder: (_, __, ___) async => pickInternalFirst ? ('own', '') : ('phone', 'Backups'),
      ),
    ));
    await tester.pumpAndSettle();

    // 1. Warning banner is prominently displayed.
    expect(find.text(t.backupWarningTitle), findsOneWidget);
    expect(find.text(t.backupStatusNever), findsOneWidget);

    // 2. Trying to save backup inside internal memory is blocked with notice.
    await tester.tap(find.text(t.backupCreateTitle));
    await tester.pumpAndSettle();
    expect(notices.last, t.backupTargetCannotBeInternal);

    // 3. Choosing external folder opens sheet; short password is rejected, matching >=8 password succeeds.
    pickInternalFirst = false;
    await tester.tap(find.text(t.backupCreateTitle));
    await tester.pumpAndSettle();
    expect(find.text(t.backupSheetCreateTitle), findsOneWidget);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    await tester.enterText(fields.at(0), 'vault-copy');
    await tester.enterText(fields.at(1), '1234');
    await tester.enterText(fields.at(2), '1234');
    await tester.tap(find.text(t.backupCreateTitle).last);
    await tester.pumpAndSettle();
    expect(find.text(t.backupPasswordShort), findsOneWidget);
    expect(services.created, isEmpty);

    await tester.enterText(fields.at(1), 'secret-pass-2026');
    await tester.enterText(fields.at(2), 'secret-pass-2026');
    await tester.tap(find.text(t.backupCreateTitle).last);
    await tester.pumpAndSettle();

    expect(services.created.length, 1);
    expect(services.created.first.$1, 'phone');
    expect(services.created.first.$2, 'Backups');
    expect(services.created.first.$3, 'vault-copy');
    expect(services.created.first.$4, 'secret-pass-2026');
    expect(Prefs.get<int>('backup.lastMs'), greaterThan(0));
    expect(notices.last, contains('vault-copy.paranoic'));

    // 4. Monthly reminder toggle updates Prefs.
    expect(Prefs.get<bool>('backup.monthlyReminder'), isTrue);
    await tester.tap(find.text(t.backupReminderTitle));
    await tester.pumpAndSettle();
    expect(Prefs.get<bool>('backup.monthlyReminder'), isFalse);
  });

  testWidgets('LiveBackup restore validates extension, reports wrong password, and restores cleanly', (tester) async {
    final services = _BackupServices()..failWrongPassword = true;
    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];
    var pickedPath = 'Backups/not-backup.zip';

    await tester.pumpWidget(MaterialApp(
      home: LiveBackup(
        core: core,
        notice: notices.add,
        pickBackupFile: (_, __) async => ('phone', pickedPath),
      ),
    ));
    await tester.pumpAndSettle();

    // Non-.paranoic file is rejected.
    await tester.tap(find.text(t.backupRestoreTitle));
    await tester.pumpAndSettle();
    expect(notices.last, t.backupNotParanoicFile);

    // Valid .paranoic file -> wrong password error shown inline.
    pickedPath = 'Backups/my-copy.paranoic';
    await tester.tap(find.text(t.backupRestoreTitle));
    await tester.pumpAndSettle();
    expect(find.text('my-copy.paranoic'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'wrong-pass');
    await tester.tap(find.text(t.backupRestoreTitle).last);
    await tester.pumpAndSettle();
    expect(find.text(t.backupWrongPassword), findsOneWidget);

    // Correct password succeeds and reports restored/skipped counts.
    services.failWrongPassword = false;
    await tester.enterText(find.byType(TextField), 'secret-pass-2026');
    await tester.tap(find.text(t.backupRestoreTitle).last);
    await tester.pumpAndSettle();
    expect(services.restored.length, 2);
    expect(notices.last, t.backupRestoredDone(5, 2));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/files/drive_actions.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

class _UsbTestDevice extends DesktopDevice implements RemovableDriveControl {
  _UsbTestDevice({this.ejectOutcome = EjectOutcome.needsSystemConfirm}) : super(windows: false);
  final EjectOutcome ejectOutcome;
  final synced = <String>[];
  final ejected = <String>[];
  final systemFormatted = <String>[];
  String currentSessionId = 'ABCD-1234|42|/storage/ABCD-1234';

  @override
  RemovableDriveControl get removableDrives => this;

  @override
  Future<RemovableDriveSession?> inspectDrive(String rootPath) async =>
      RemovableDriveSession(rootPath: rootPath, sessionId: currentSessionId, volumeUuid: 'ABCD-1234');

  @override
  Future<bool> syncDrive(String rootPath) async {
    synced.add(rootPath);
    return true;
  }

  @override
  Future<EjectOutcome> ejectDrive(String rootPath) async {
    synced.add(rootPath);
    ejected.add(rootPath);
    return ejectOutcome;
  }

  @override
  Future<bool> openSystemFormat(String rootPath) async {
    systemFormatted.add(rootPath);
    return true;
  }

}

class _UsbCoreServices implements CoreServices {
  bool lockedAll = false;
  bool failLockAll = false;
  bool failForgetPlace = false;
  final forgotten = <String>[];
  List<JobInfo> runningJobs = const [];

  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
        PlaceInfo('usb1', 'USB Flash', writable: true, removable: true),
      ];

  @override
  Future<String?> placeRoot(String placeId) async =>
      placeId == 'usb1' ? '/storage/ABCD-1234' : '/data/user/0/paranoic/own';

  @override
  Future<List<JobInfo>> jobs() async => runningJobs;

  @override
  Future<void> lockAll() async {
    if (failLockAll) throw StateError('lock failed');
    lockedAll = true;
  }

  @override
  Future<void> forgetPlace(String placeId) async {
    if (failForgetPlace) throw StateError('detach failed');
    forgotten.add(placeId);
  }

  @override
  Future<PlaceOverview> overview(String placeId) async => const PlaceOverview(
        total: 32 * (1 << 30),
        free: 20 * (1 << 30),
        kindBytes: [0, 0, 0, 0, 0, 0],
        kindCounts: [0, 0, 0, 0, 0, 0],
        downloads: 0,
        week: [0, 0, 0, 0, 0, 0, 0],
        folders: [],
        partial: false,
      );

  @override
  Future<List<PlaceInfo>> servers() async => const [];

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];


  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Device.current = DesktopDevice(windows: false));

  testWidgets('showRemovableDriveSheet safe eject locks vaults + flushes + detaches', (tester) async {
    final dev = _UsbTestDevice(ejectOutcome: EjectOutcome.needsSystemConfirm);
    Device.current = dev;
    final services = _UsbCoreServices();
    final core = LiveCore(services);
    core.setRemovableVolumePaths(['/storage/ABCD-1234']);
    await core.reloadPlaces();
    expect(core.isRemovableVolume('usb1'), isTrue);
    expect(core.isRemovableVolume('own'), isFalse);

    final notices = <String>[];
    var ejectedCallback = false;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showRemovableDriveSheet(
              context,
              core,
              'usb1',
              'USB Flash',
              notices.add,
              onEjected: () => ejectedCallback = true,
            ),
            child: const Text('OpenDrive'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('OpenDrive'));
    await tester.pumpAndSettle();

    expect(find.text(t.driveSafeEjectAction), findsOneWidget);
    expect(find.text(t.driveFormatAction), findsOneWidget);

    await tester.tap(find.text(t.driveSafeEjectAction));
    await tester.pumpAndSettle();

    await tester.tap(find.text(t.driveSafeEjectConfirmButton));
    await tester.pumpAndSettle();

    expect(services.lockedAll, isTrue);
    expect(services.forgotten, ['usb1']);
    expect(dev.ejected, ['/storage/ABCD-1234']);
    expect(ejectedCallback, isTrue);
    expect(notices, [t.driveEjectSystemHandoff('USB Flash')]);
  });

  testWidgets('formatting closes encrypted folders, flushes the drive and hands over to the system; a swapped drive stops it', (tester) async {
    final dev = _UsbTestDevice();
    Device.current = dev;
    final services = _UsbCoreServices();
    final core = LiveCore(services);
    core.setRemovableVolumePaths(['/storage/ABCD-1234']);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => confirmFormatDrive(context, core, 'usb1', 'USB Flash', '/storage/ABCD-1234', notices.add),
            child: const Text('FormatDrive'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('FormatDrive'));
    await tester.pumpAndSettle();

    final session = dev.currentSessionId;
    dev.currentSessionId = 'OTHER-9999|99|/storage/ABCD-1234';
    await tester.tap(find.text(t.driveSystemFormatButton));
    await tester.pumpAndSettle();
    expect(find.text(t.driveVolumeChanged), findsOneWidget);
    expect(dev.systemFormatted, isEmpty);

    dev.currentSessionId = session;
    await tester.tap(find.text(t.driveSystemFormatButton));
    await tester.pumpAndSettle();
    expect(services.lockedAll, isTrue);
    expect(dev.synced, ['/storage/ABCD-1234']);
    expect(dev.systemFormatted, ['/storage/ABCD-1234']);
    expect(notices, [t.driveSystemFormatOpened]);
  });

  testWidgets('safe eject halts on lockAll failure and blocks when jobs are active', (tester) async {
    final dev = _UsbTestDevice();
    Device.current = dev;
    final services = _UsbCoreServices()..failLockAll = true;
    final core = LiveCore(services);
    core.setRemovableVolumePaths(['/storage/ABCD-1234']);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => confirmSafeEjectDrive(context, core, 'usb1', 'USB Flash', '/storage/ABCD-1234', notices.add),
            child: const Text('EjectDrive'),
          ),
        ),
      ),
    ));

    // 1. lockAll failure MUST abort ejection before forgetPlace or ejectDrive.
    await tester.tap(find.text('EjectDrive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.driveSafeEjectConfirmButton));
    await tester.pumpAndSettle();
    expect(services.forgotten, isEmpty);
    expect(dev.ejected, isEmpty);
    expect(notices.last, t.driveLockFailed);

    // 2. Active jobs MUST block confirm button.
    services.failLockAll = false;
    services.runningJobs = const [
      JobInfo('j1', 'copy', JobState.running, done: 10, total: 100, canCancel: true),
    ];
    await tester.tap(find.text('EjectDrive'));
    await tester.pumpAndSettle();
    expect(find.text(t.driveBlockedByActiveJobs(1)), findsOneWidget);
    await tester.tap(find.text(t.driveSafeEjectConfirmButton));
    await tester.pumpAndSettle();
    expect(dev.ejected, isEmpty);
    await tester.tap(find.text(t.commonCancel));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
  });
}

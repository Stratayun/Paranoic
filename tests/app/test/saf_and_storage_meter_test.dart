// "selected folders only" (SAF) mode with honest warning and "+ Connect folder",
// partial-access total-only storage meter, per-drive USB/SD storage numbers & animations,
// and partial-access cleanup scope.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/files/files_screen.dart';
import 'package:paranoic/features/home/home_bento.dart';
import 'package:paranoic/features/tools/live_cleanup.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

class _SafDevice extends DesktopDevice implements StorageAccess, MediaLibrary {
  _SafDevice({this.safPickResult}) : super(windows: false);
  final ({String uri, String label})? safPickResult;
  int pickCalls = 0;
  int hygieneCalls = 0;

  @override
  StorageAccess get storageAccess => this;

  @override
  MediaLibrary get mediaLibrary => this;

  @override
  Future<bool> granted() async => false;

  @override
  Future<void> request() async {}

  @override
  Future<List<({String path, String label, bool removable})>> volumes() async => const [];

  @override
  Future<({String uri, String label})?> pickSafFolder() async {
    pickCalls++;
    return safPickResult;
  }

  @override
  Future<void> releaseSafFolder(String uri) async {}

  @override
  Future<HygieneReport?> hygieneScan(String root, {bool deep = false}) async {
    hygieneCalls++;
    return null;
  }

  @override
  Future<void> hygieneScanCancel() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SafStorageServices implements CoreServices {
  final attachedSaf = <(String, String)>[];
  final cleanupScanCalls = <String>[];
  final _places = <PlaceInfo>[
    const PlaceInfo('own', 'Paranoic', writable: true, removable: false),
  ];
  final Map<String, String> _roots = {'own': '/data/user/0/paranoic/own'};
  final Map<String, PlaceOverview> _overviews = {
    'own': const PlaceOverview(
      total: 128 * (1 << 30),
      free: 64 * (1 << 30),
      kindBytes: [2 << 30, 1 << 30, 0, 512 << 20, 0, 0],
      kindCounts: [10, 2, 0, 5, 0, 0],
      downloads: 0,
      week: [0, 0, 0, 0, 0, 0, 1],
      folders: [],
      partial: false,
    ),
  };

  void addUsbDrive() {
    _places.add(const PlaceInfo('usb1', 'USB Flash', writable: true, removable: true));
    _roots['usb1'] = '/storage/ABCD-1234';
    _overviews['usb1'] = const PlaceOverview(
      total: 32 * (1 << 30),
      free: 24 * (1 << 30),
      kindBytes: [0, 4 << 30, 0, 2 << 30, 0, 0],
      kindCounts: [0, 3, 0, 8, 0, 0],
      downloads: 0,
      week: [0, 0, 0, 0, 0, 0, 0],
      folders: [],
      partial: false,
    );
  }

  @override
  Future<List<PlaceInfo>> places() async => List.of(_places);

  @override
  Future<String?> placeRoot(String placeId) async => _roots[placeId];

  @override
  Future<PlaceInfo> attachSafFolder(String treeUri, String label) async {
    attachedSaf.add((treeUri, label));
    final p = PlaceInfo('saf-${attachedSaf.length}', label, writable: true, removable: true);
    _places.add(p);
    return p;
  }

  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => const [];

  @override
  Future<PlaceOverview> overview(String placeId) async =>
      _overviews[placeId] ??
      const PlaceOverview(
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
  Future<List<PlaceInfo>> servers() async => const [];

  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];


  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];

  @override
  Future<CleanupReport> cleanupScan(String placeId, {bool deep = false}) async {
    cleanupScanCalls.add(placeId);
    return const CleanupReport(const [], const [], partial: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Device.current = DesktopDevice(windows: false));

  testWidgets('FilesScreen shows SAF mode card and connects SAF folder without full storage access', (tester) async {
    final dev = _SafDevice(safPickResult: (uri: 'content://tree/primary:Docs', label: 'Docs'));
    Device.current = dev;
    final services = _SafStorageServices();
    final core = LiveCore(services);
    core.storageNeeded.value = true;
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FilesScreen(core: core, onNotice: notices.add)),
    ));
    await tester.pumpAndSettle();

    expect(find.text(t.safModeTitle), findsOneWidget);
    expect(find.text(t.safModeBody), findsOneWidget);
    expect(find.text(t.safConnectAction), findsOneWidget);
    expect(find.text(t.safFullAccessAction), findsOneWidget);

    await tester.tap(find.text(t.safConnectAction));
    await tester.pumpAndSettle();

    expect(dev.pickCalls, 1);
    expect(services.attachedSaf, [('content://tree/primary:Docs', 'Docs')]);
    expect(notices.last, t.safConnectedNotice('Docs'));
  });

  testWidgets('BentoHome shows total-only storage under partial access and separate USB numbers/animation when mounted', (tester) async {
    final services = _SafStorageServices()..addUsbDrive();
    final core = LiveCore(services);
    core.setRemovableVolumePaths(['/storage/ABCD-1234']);
    core.storageNeeded.value = true;
    await core.reloadPlaces();
    await core.refreshHome();

    expect(core.deviceStorage.totalGb, closeTo(128.0, 0.1));
    expect(core.deviceStorage.usedGb, closeTo(64.0, 0.1));
    expect(core.externalDrives.length, 1);
    expect(core.externalDrives.first.title, 'USB Flash');
    expect(core.externalDrives.first.totalGb, closeTo(32.0, 0.1));
    expect(core.externalDrives.first.usedGb, closeTo(8.0, 0.1));
    expect(core.externalDrives.first.isUsb, isTrue);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: BentoHome(
            core: core,
            active: false, // static frame for deterministic widget assertions
            onNotice: (_) {},
            onConfigure: () {},
            onTasks: () {},
            onTab: (_) {},
            onCategory: (_) {},
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    // Phone tab in partial-access mode: shows 50% + total-only note (no category breakdown chips).
    expect(find.text('50'), findsOneWidget);
    expect(find.text(t.homeStoragePartialNote), findsOneWidget);
    expect(find.text(t.homeStoragePhoneTab), findsOneWidget);
    expect(find.text('USB Flash'), findsOneWidget);

    // Switch to USB drive tab: shows USB's own numbers (25% = 8 GB of 32 GB) and hides partial note.
    await tester.tap(find.text('USB Flash'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('25'), findsOneWidget);
    expect(find.text(t.homeStoragePartialNote), findsNothing);
  });

  testWidgets('LiveCleanup skips phone-wide MediaStore hygiene scan in partial-access mode', (tester) async {
    final dev = _SafDevice();
    Device.current = dev;
    final services = _SafStorageServices();
    final core = LiveCore(services);
    core.storageNeeded.value = true;
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: LiveCleanup(core: core, notice: (_) {}),
    ));
    await tester.pumpAndSettle();

    expect(dev.hygieneCalls, 0, reason: 'must not scan phone-wide MediaStore under partial access');
    expect(services.cleanupScanCalls, ['own']);
    expect(find.text(t.safPartialCleanupNote), findsOneWidget);
  });
}

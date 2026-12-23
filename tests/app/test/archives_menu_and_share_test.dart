import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/files/file_actions.dart' show FileAction;
import 'package:paranoic/features/files/files_screen.dart';
import 'package:paranoic/features/files/incoming_share.dart' show showIncomingShareSheet;
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

class _ShareDevice extends DesktopDevice implements IncomingShareReceiver {
  _ShareDevice() : super(windows: false);
  final discarded = <String>[];

  @override
  IncomingShareReceiver get incomingShare => this;

  @override
  Future<List<IncomingShareItem>> takePending() async => const [];

  @override
  Future<void> discard(List<String> stagedPaths) async => discarded.addAll(stagedPaths);

  @override
  void onShareArrived(void Function() listener) {}
}

class _MenuShareServices implements CoreServices {
  final imported = <(String, String, String)>[];
  final verdicts = <String, IncomingFileVerdict>{};

  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
      ];

  @override
  Future<String?> placeRoot(String placeId) async => '/app/own';

  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => const [
        EntryInfo('pack.zip', 'pack.zip', folder: false, bytes: 2048),
        EntryInfo('notes.txt', 'notes.txt', folder: false, bytes: 128),
      ];

  @override
  Future<PlaceOverview> overview(String placeId) async => const PlaceOverview(
        total: 64 * (1 << 30),
        free: 32 * (1 << 30),
        kindBytes: [0, 0, 0, 0, 2048, 128],
        kindCounts: [0, 0, 0, 0, 1, 1],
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
  Future<IncomingFileVerdict> inspectIncomingFile(String stagedPath, String rawName) async =>
      verdicts[stagedPath]!;

  @override
  Future<String> importIncomingFile(String stagedPath, String placeId, String parentPath, String rawName) async {
    imported.add((stagedPath, placeId, rawName));
    return verdicts[stagedPath]?.safeName ?? rawName;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Device.current = DesktopDevice(windows: false));

  testWidgets('Files hub has no standalone Archives section; open folder ⋮ menu groups Create Archive cleanly', (tester) async {
    final services = _MenuShareServices();
    final core = LiveCore(services);
    await core.reloadPlaces();

    // 1. Mobile hub: no standalone Archives tool tile.
    await tester.binding.setSurfaceSize(const Size(400, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FilesScreen(core: core, onNotice: (_) {})),
    ));
    await tester.pumpAndSettle();

    expect(find.text(t.categoryArchives), findsNothing);
    expect(find.text(t.categoryDocuments), findsOneWidget);

    // 2. Open folder: tap ⋮ folder menu and verify View and Tools; creating is left to «+».
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FilesScreen(key: const ValueKey('open'), core: core, initialPlace: 'own', onNotice: (_) {})),
    ));
    await tester.pumpAndSettle();

    expect(find.text('pack.zip'), findsOneWidget);
    // Tap the top folder toolbar ⋮ button (last _Round in the folder toolbar).
    await tester.tap(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Round').last);
    await tester.pumpAndSettle();

    expect(find.text(t.filesMenuGroupCreate), findsNothing);
    expect(find.text(t.filesMenuGroupView), findsOneWidget);
    expect(find.text(t.filesMenuGroupTools), findsOneWidget);
  });

  test('FileAction.share has its own icon, distinct from FileAction.openWith', () {
    expect(FileAction.openWith.icon, 'expand');
    expect(FileAction.share.icon, 'share');
  });

  testWidgets('Incoming Share sheet checks files, blocks bombs, warns on spoof, imports safe only and discards leftovers', (tester) async {
    final dev = _ShareDevice();
    Device.current = dev;
    final services = _MenuShareServices();
    services.verdicts['/cache/s1'] = const IncomingFileVerdict(
      safeName: 'photo.png',
      bytes: 1024,
      detectedKind: 'image',
      detectedMime: 'image/png',
      verdict: 'ok',
      issues: [],
    );
    services.verdicts['/cache/s2'] = const IncomingFileVerdict(
      safeName: 'fake.jpg',
      bytes: 512,
      detectedKind: 'executable',
      detectedMime: 'application/x-elf',
      verdict: 'warning',
      issues: ['extension_mismatch', 'executable_payload'],
    );
    services.verdicts['/cache/s3'] = const IncomingFileVerdict(
      safeName: 'bomb.zip',
      bytes: 4096,
      detectedKind: 'zip',
      detectedMime: 'application/zip',
      verdict: 'blocked',
      issues: ['zip_bomb'],
    );

    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showIncomingShareSheet(
              context,
              core,
              const [
                IncomingShareItem(stagedPath: '/cache/s1', name: 'photo.png', mime: 'image/png', bytes: 1024),
                IncomingShareItem(stagedPath: '/cache/s2', name: 'fake.jpg', mime: 'image/jpeg', bytes: 512),
                IncomingShareItem(stagedPath: '/cache/s3', name: 'bomb.zip', mime: 'application/zip', bytes: 4096),
              ],
              notices.add,
            ),
            child: const Text('Trigger'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text(t.shareIncomingTitle), findsOneWidget);
    expect(find.text('photo.png'), findsOneWidget);
    expect(find.text('fake.jpg'), findsOneWidget);
    expect(find.text('bomb.zip'), findsOneWidget);
    expect(find.text('• ${t.shareIssueExtMismatch}'), findsOneWidget);
    expect(find.text('• ${t.shareIssueZipBomb}'), findsOneWidget);
    // Only the 1 clean (`ok`) file is selected by default.
    expect(find.text(t.shareIncomingSaveCount(1)), findsOneWidget);

    await tester.tap(find.text(t.shareIncomingSaveCount(1)));
    await tester.pumpAndSettle();

    expect(services.imported, [('/cache/s1', 'own', 'photo.png')]);
    expect(dev.discarded, ['/cache/s2', '/cache/s3']);
    expect(notices, [t.shareIncomingSaved(1)]);
  });

  testWidgets('Incoming Share sheet marks password-protected archives Uninspectable and requires explicit opt-in', (tester) async {
    final dev = _ShareDevice();
    Device.current = dev;
    final services = _MenuShareServices();
    services.verdicts['/cache/enc'] = const IncomingFileVerdict(
      safeName: 'locked.7z',
      bytes: 8192,
      detectedKind: '7z',
      detectedMime: 'application/x-7z-compressed',
      verdict: 'uninspectable',
      issues: ['encrypted_archive'],
    );
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showIncomingShareSheet(
              context,
              core,
              const [
                IncomingShareItem(stagedPath: '/cache/enc', name: 'locked.7z', mime: 'application/x-7z-compressed', bytes: 8192),
              ],
              (_) {},
            ),
            child: const Text('TriggerEnc'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('TriggerEnc'));
    await tester.pumpAndSettle();

    expect(find.text('locked.7z'), findsOneWidget);
    expect(find.textContaining(t.shareVerdictUninspectable), findsOneWidget);
    expect(find.text('• ${t.shareIssueEncryptedArchive}'), findsOneWidget);
    // Uninspectable archives must NOT be pre-selected automatically!
    expect(find.text(t.shareIncomingSaveCount(0)), findsOneWidget);

    // Owner explicitly opts in by tapping the row, then saves.
    await tester.tap(find.text('locked.7z'));
    await tester.pumpAndSettle();
    expect(find.text(t.shareIncomingSaveCount(1)), findsOneWidget);
    await tester.tap(find.text(t.shareIncomingSaveCount(1)));
    await tester.pumpAndSettle();
    expect(services.imported, [('/cache/enc', 'own', 'locked.7z')]);
  });
}

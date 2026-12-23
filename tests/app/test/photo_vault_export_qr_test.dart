import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/photo/live_photo_editor.dart';
import 'package:paranoic/features/protection/encrypted_file.dart';
import 'package:paranoic/features/tools/live_transfer.dart';
import 'package:paranoic/features/viewers/live_viewers.dart' show PlaceFile;
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/native.dart' show prioritizeLanHosts;

/// Minimal valid 1x1 PNG so Image.memory decodes cleanly in widget tests.
final _tinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
  0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
  0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D, 0xB0, 0x00, 0x00, 0x00,
  0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeMediaEditor implements MediaEditor {
  final calls = <Map<String, Object?>>[];

  @override
  Future<String> editPhoto(
    String localPath, {
    required double aspectRatio,
    required int quarterTurns,
    required bool mirror,
    required double brightness,
    int maxSide = 0,
    int quality = 92,
    bool stripMetadata = true,
    bool replaceOriginal = false,
  }) async {
    calls.add({
      'path': localPath,
      'aspectRatio': aspectRatio,
      'quarterTurns': quarterTurns,
      'mirror': mirror,
      'brightness': brightness,
      'maxSide': maxSide,
      'quality': quality,
      'stripMetadata': stripMetadata,
      'replaceOriginal': replaceOriginal,
    });
    return replaceOriginal ? 'photo.jpg' : 'photo_small.jpg';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MediaDevice extends DesktopDevice {
  _MediaDevice(this.editor) : super(windows: false);
  final _FakeMediaEditor editor;

  @override
  MediaEditor get mediaEditor => editor;
}

class _TestServices implements CoreServices {
  (String, String)? lastOfferTarget;
  TransferInfo currentTransfer = const TransferInfo(
    phase: 1,
    filesDone: 0,
    filesTotal: 0,
    bytesDone: 0,
    bytesTotal: 0,
    current: '',
    stored: [],
    error: 0,
  );
  List<TransferManifestItem> manifestItems = const [];
  String manifestDigest = 'digest-abc';
  final acceptedDigests = <String>[];
  final warningDecisions = <bool>[];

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
  Future<(String, String, int, List<bool>)> transferOffer({
    required bool send,
    List<(String, String)> files = const [],
    (String, String)? target,
  }) async {
    lastOfferTarget = target;
    return ('session-1', 'paranoic-transfer:2:r:9000:abc:127.0.0.1', 2, [true, false, false, true]);
  }

  @override
  Future<TransferInfo> transferStatus(String id) async => currentTransfer;

  @override
  Future<TransferManifestPage> transferManifestPage(String id, {int offset = 0, int limit = 50}) async {
    final start = offset.clamp(0, manifestItems.length);
    final end = (start + limit).clamp(start, manifestItems.length);
    return TransferManifestPage(
      items: manifestItems.sublist(start, end),
      total: manifestItems.length,
      offset: start,
      digest: manifestDigest,
    );
  }

  @override
  Future<void> transferAccept(String id, {String manifestDigest = ''}) async {
    acceptedDigests.add(manifestDigest);
  }

  @override
  Future<void> transferDecideWarning(String id, {required bool allow}) async {
    warningDecisions.add(allow);
  }

  @override
  Future<void> transferCancel(String id) async {}

  @override
  Future<List<(String, EntryInfo)>> recentFiles() async => const [];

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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeVaults extends Vaults {
  final exports = <Map<String, Object?>>[];

  @override
  bool get available => true;

  @override
  Future<AndroidEncryptedFileResult> exportVaultFileEncrypted(
    int token,
    List<String> path,
    String name,
    String targetPlaceId,
    String targetParent,
    String password, {
    String? keyText,
    AndroidKdfProfile? kdfProfile,
    bool hideName = false,
  }) async {
    exports.add({
      'token': token,
      'path': path,
      'name': name,
      'targetPlaceId': targetPlaceId,
      'targetParent': targetParent,
      'password': password,
      'keyText': keyText,
      'kdfProfile': kdfProfile,
      'hideName': hideName,
    });
    return AndroidEncryptedFileResult(outputPath: '$name.paranoic', originalDeleted: false, bytes: 1024);
  }
}

void main() {
  testWidgets('LivePhotoEditor supports pinch-zoom, resize/quality/metadata controls, copy and replace-original confirmation',
      (tester) async {
    final editor = _FakeMediaEditor();
    Device.current = _MediaDevice(editor);
    final services = _TestServices();
    final file = PlaceFile(services, 'phone', 'DCIM/photo.jpg', 'photo.jpg');

    await tester.pumpWidget(MaterialApp(
      home: LivePhotoEditor(file: file, preview: _tinyPng),
    ));
    await tester.pumpAndSettle();

    // Pinch-to-zoom InteractiveViewer is mounted.
    expect(find.byType(InteractiveViewer), findsOneWidget);

    // Pick resize 1280, quality Medium (78%), and Keep metadata (stripMetadata = false).
    await tester.ensureVisible(find.text('1280'));
    await tester.tap(find.text('1280'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(t.photoEditorQualityMedium));
    await tester.tap(find.text(t.photoEditorQualityMedium));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text(t.photoEditorKeepMeta));
    await tester.tap(find.text(t.photoEditorKeepMeta));
    await tester.pumpAndSettle();

    // Tap Save -> choose Save as copy.
    await tester.tap(find.text(t.photoEditorSaveAction));
    await tester.pumpAndSettle();
    expect(find.text(t.photoEditorSaveAsCopy), findsOneWidget);
    expect(find.text(t.photoEditorReplaceOriginal), findsOneWidget);

    await tester.tap(find.text(t.photoEditorSaveAsCopy));
    await tester.pumpAndSettle();

    expect(editor.calls.length, 1);
    expect(editor.calls.first['maxSide'], 1280);
    expect(editor.calls.first['quality'], 78);
    expect(editor.calls.first['stripMetadata'], false);
    expect(editor.calls.first['replaceOriginal'], false);

    // Test Replace original confirmation path.
    await tester.pumpWidget(MaterialApp(
      home: LivePhotoEditor(key: const ValueKey('replace'), file: file, preview: _tinyPng),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text(t.photoEditorSaveAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.photoEditorReplaceOriginal));
    await tester.pumpAndSettle();
    expect(find.text(t.photoEditorReplaceConfirmTitle), findsOneWidget);

    await tester.tap(find.text(t.photoEditorReplaceOriginal).last);
    await tester.pumpAndSettle();

    expect(editor.calls.length, 2);
    expect(editor.calls.last['replaceOriginal'], true);
    expect(editor.calls.last['stripMetadata'], true);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('exportVaultEntryEncrypted streams open vault entry to chosen folder without delete-original toggle', (tester) async {
    final services = _TestServices();
    final core = LiveCore(services);
    await core.reloadPlaces();
    final vaults = _FakeVaults();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => exportVaultEntryEncrypted(
              context,
              platform: vaults,
              token: 7,
              vaultPath: const ['Docs'],
              entryName: 'contract.pdf',
              core: core,
              onNotice: notices.add,
              pickTarget: (_, __) async => ('phone', 'Exports'),
            ),
            child: const Text('ExportEnc'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('ExportEnc'));
    await tester.pumpAndSettle();

    expect(find.text(t.vaultExportEncryptedSheetTitle), findsOneWidget);
    // Delete-original switch must NOT appear for vault export (original stays safe in vault).
    expect(find.text(t.fileEncryptDeleteOriginal), findsNothing);

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), 'strong-export-2026');
    await tester.enterText(fields.at(1), 'strong-export-2026');
    await tester.ensureVisible(find.text(t.fileEncryptButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.fileEncryptButton));
    await tester.pumpAndSettle();

    expect(vaults.exports.length, 1);
    expect(vaults.exports.first['token'], 7);
    expect(vaults.exports.first['name'], 'contract.pdf');
    expect(vaults.exports.first['targetPlaceId'], 'phone');
    expect(vaults.exports.first['targetParent'], 'Exports');
    expect(vaults.exports.first['password'], 'strong-export-2026');
    expect(notices.last, t.vaultExportEncryptedDone('contract.pdf.paranoic'));
  });

  testWidgets('LiveTransfer defaults receive target to internal memory and allows choosing another folder', (tester) async {
    Device.current = DesktopDevice(windows: false);
    final services = _TestServices();
    final core = LiveCore(services);
    await core.reloadPlaces();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: LiveTransfer(
        core: core,
        notice: notices.add,
        pickDestination: (_, __, ___, ____) async => ('phone', 'Inbox'),
      ),
    ));
    await tester.pumpAndSettle();

    // Shows destination row defaulting to internal memory + incoming security filter note.
    expect(find.text(t.transferTargetLabel), findsOneWidget);
    expect(find.text(t.transferFilterNote), findsOneWidget);

    // Change destination folder to phone / Inbox, then start receiving offer.
    await tester.tap(find.text(t.transferTargetLabel));
    await tester.pumpAndSettle();
    expect(find.textContaining('Inbox'), findsWidgets);

    await tester.tap(find.text(t.transferShowCode));
    await tester.pumpAndSettle();
    expect(services.lastOfferTarget, ('phone', 'Inbox'));
  });

  testWidgets('LiveTransfer shows full paginated manifest, phase 7 warning confirmation, and partial interrupted report', (tester) async {
    Device.current = DesktopDevice(windows: false);
    final services = _TestServices();
    services.manifestItems = [
      for (var i = 0; i < 65; i++) TransferManifestItem(name: 'item_$i.txt', size: 1024),
    ];
    services.manifestDigest = 'manifest-sha-65';
    services.currentTransfer = const TransferInfo(
      phase: 6,
      filesDone: 0,
      filesTotal: 65,
      bytesDone: 0,
      bytesTotal: 65 * 1024,
      current: '',
      stored: [],
      error: 0,
      manifestDigest: 'manifest-sha-65',
    );
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: LiveTransfer(core: core, notice: (_) {}),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text(t.transferShowCode));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    // Phase 6: full manifest button appears for >12 items and opens paginated list.
    expect(find.text(t.transferShowAllFiles(65)), findsOneWidget);
    await tester.ensureVisible(find.text(t.transferShowAllFiles(65)));
    await tester.tap(find.text(t.transferShowAllFiles(65)));
    await tester.pumpAndSettle();
    expect(find.text(t.transferAllFilesTitle), findsOneWidget);
    expect(find.text(t.trashLoadMore(15)), findsOneWidget);
    // Dismiss sheet.
    Navigator.of(tester.element(find.text(t.transferAllFilesTitle))).pop();
    await tester.pumpAndSettle();

    // Accepting binds to the exact manifestDigest.
    await tester.ensureVisible(find.text(t.commonAccept));
    await tester.tap(find.text(t.commonAccept));
    await tester.pumpAndSettle();
    expect(services.acceptedDigests, ['manifest-sha-65']);

    // Phase 7: incoming file warning/uninspectable pauses for explicit owner decision.
    services.currentTransfer = const TransferInfo(
      phase: 7,
      filesDone: 1,
      filesTotal: 65,
      bytesDone: 1024,
      bytesTotal: 65 * 1024,
      current: 'secret.7z',
      stored: ['item_0.txt'],
      error: 0,
      pendingWarning: TransferFileWarning(
        fileName: 'secret.7z',
        verdict: 'uninspectable',
        issues: ['encrypted_archive'],
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text(t.transferWarningTitle), findsOneWidget);
    expect(find.text(t.shareVerdictUninspectable), findsOneWidget);
    expect(find.text('• ${t.shareIssueEncryptedArchive}'), findsOneWidget);

    await tester.ensureVisible(find.text(t.transferAllowFile));
    await tester.tap(find.text(t.transferAllowFile));
    await tester.pumpAndSettle();
    expect(services.warningDecisions, [true]);

    // Partial transfer report when interrupted after 37 of 65 files saved.
    services.currentTransfer = TransferInfo(
      phase: 4,
      outcome: TransferOutcome.partial,
      filesDone: 37,
      filesTotal: 65,
      bytesDone: 37 * 1024,
      bytesTotal: 65 * 1024,
      current: '',
      stored: [for (var i = 0; i < 37; i++) 'item_$i.txt'],
      error: 5,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text(t.transferPartialTitle), findsOneWidget);
    expect(find.text(t.transferPartialSummary(37, 65, 28)), findsOneWidget);
    expect(find.text(t.transferShowSaved(37)), findsOneWidget);
  });

  test('prioritizeLanHosts puts Wi-Fi/Hotspot first, drops cellular/dummy, and keeps VPN only as fallback', () {
    final ordered = prioritizeLanHosts(const [
      ('rmnet_data0', '10.123.45.67'),
      ('dummy0', '192.0.2.1'),
      ('tun0', '10.8.0.2'),
      ('wlan0', '192.168.1.42'),
      ('ap0', '192.168.43.1'),
      ('ccmni0', '100.64.10.5'),
      ('wlan0', '192.168.1.42'),
    ]);
    expect(ordered, ['192.168.1.42', '192.168.43.1', '10.8.0.2']);

    final vpnOnly = prioritizeLanHosts(const [
      ('rmnet_data0', '10.123.45.67'),
      ('wg0', '10.200.0.4'),
    ]);
    expect(vpnOnly, ['10.200.0.4']);
  });
}

// Scans default to internal memory («Сканы»), offline OCR text viewer,
// and full-text PDF/scan search inside Documents.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/tools/live_documents.dart';
import 'package:paranoic/features/tools/live_scanner.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

class _FakeOcrDevice extends DesktopDevice {
  _FakeOcrDevice(this.reply) : super(windows: false);
  final String? reply;
  String? lastLang;

  @override
  Future<String?> recognizeImage(Uint8List imageBytes, {String languages = 'rus+eng'}) async {
    lastLang = languages;
    return reply;
  }
}

class _ScanDocsServices implements CoreServices {
  final createdFolders = <(String, String, String)>[];
  final pdfSearchCalls = <(String, String, String)>[];

  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true),
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
      ];

  @override
  Future<String?> placeRoot(String placeId) async => '/data/$placeId';

  @override
  Future<List<EntryInfo>> list(String placeId, String path) async {
    if (placeId == 'own' && path.isEmpty) {
      return [
        for (final f in createdFolders)
          if (f.$1 == placeId && f.$2 == path) EntryInfo(f.$3, f.$3, folder: true, bytes: 0),
        const EntryInfo('Сканы', 'Сканы', folder: true, bytes: 0),
      ];
    }
    if (placeId == 'own' && path == 'Сканы') {
      return const [
        EntryInfo('Сканы/scan_2026.pdf', 'scan_2026.pdf', folder: false, bytes: 2048),
      ];
    }
    return const [];
  }

  @override
  Future<JobInfo> createFolder(String placeId, String parent, String name) async {
    createdFolders.add((placeId, parent, name));
    return const JobInfo('job-scan-dir', 'createFolder', JobState.done, done: 0, canCancel: false);
  }

  @override
  Future<List<JobInfo>> jobs() async => const [
        JobInfo('job-scan-dir', 'createFolder', JobState.done, done: 0, canCancel: false),
      ];

  @override
  Future<DocumentCatalog> documentCatalog() async => const DocumentCatalog(
        [
          ('own', EntryInfo('Сканы/scan_2026.pdf', 'scan_2026.pdf', folder: false, bytes: 2048)),
        ],
        partial: false,
      );

  @override
  Future<(List<int>, int?)> pdfSearch(String placeId, String path, String query, int start) async {
    pdfSearchCalls.add((placeId, path, query));
    if (path.endsWith('scan_2026.pdf') && query.toLowerCase().contains('договор')) {
      return (const [0, 2], null);
    }
    return (const <int>[], null);
  }

  @override
  Future<List<String>> fileLabels(String placeId, String path) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FreshScanServices extends _ScanDocsServices {
  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => [
        for (final f in createdFolders)
          if (f.$1 == placeId && f.$2 == path) EntryInfo(f.$3, f.$3, folder: true, bytes: 0),
      ];
}

void main() {
  tearDown(() {
    Device.current = DesktopDevice(windows: false);
    Prefs.set('spaces.documents', 'device');
  });

  test('scansHome creates «Сканы» inside internal memory exactly once', () async {
    final services = _FreshScanServices();
    final core = LiveCore(services);
    await core.reloadPlaces();
    expect(await core.scansHome(), ('own', LiveCore.scansFolder));
    expect(await core.scansHome(), ('own', LiveCore.scansFolder));
    expect(services.createdFolders, [('own', '', LiveCore.scansFolder)]);
  });

  testWidgets('LiveScanner defaults to internal memory and exposes offline OCR controls', (tester) async {
    Device.current = _FakeOcrDevice('Договор аренды');
    final services = _ScanDocsServices();
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: LiveScanner(core: core, notice: (_) {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text(t.scannerSaveInternal), findsOneWidget);
    expect(find.text(t.scannerOcrToggle), findsOneWidget);
    expect(find.text(t.scannerOcrLangAuto), findsOneWidget);
  });

  testWidgets('showOcrTextSheet renders recognized text and invokes searchable PDF action', (tester) async {
    var madeCopy = false;
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showOcrTextSheet(
                context,
                title: 'scan.pdf',
                text: 'Договор аренды №42\nInvoice 2026',
                notice: notices.add,
                extraActionLabel: t.viewerOcrSaveSearchable,
                onExtraAction: () => madeCopy = true,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Договор аренды'), findsOneWidget);

    await tester.ensureVisible(find.text(t.viewerOcrSaveSearchable));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.viewerOcrSaveSearchable));
    await tester.pumpAndSettle();
    expect(madeCopy, isTrue);
  });

  testWidgets('LiveDocuments searches inside scanned PDFs and shows matching pages', (tester) async {
    Prefs.set('spaces.documents', 'app');
    final services = _ScanDocsServices();
    final core = LiveCore(services);
    await core.reloadPlaces();

    await tester.pumpWidget(MaterialApp(
      home: LiveDocuments(core: core, notice: (_) {}),
    ));
    await tester.pumpAndSettle();

    // Scan file in internal memory appears under "In app".
    expect(find.text('scan_2026.pdf'), findsOneWidget);

    // Search for a word inside the scan (not in its filename) and trigger PDF content search.
    await tester.enterText(find.byType(TextField), 'договор');
    await tester.pumpAndSettle();
    expect(find.text('scan_2026.pdf'), findsNothing);

    await tester.tap(find.text(t.documentsSearchContentAction).first);
    await tester.pumpAndSettle();

    expect(services.pdfSearchCalls, [('own', 'Сканы/scan_2026.pdf', 'договор')]);
    expect(find.text('scan_2026.pdf'), findsOneWidget);
    expect(find.text(t.documentsMatchPages('1, 3')), findsOneWidget);
  });
}

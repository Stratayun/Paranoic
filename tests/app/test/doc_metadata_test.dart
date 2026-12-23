// Document metadata UI: PDF & Office inspection, stripping, and custom 4-field replacement
// (author, description, date, place).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/tools/doc_metadata.dart';
import 'package:paranoic/services/core_services.dart';

class _MetaServices implements CoreServices {
  var strippedCount = 0;
  final strippedModes = <bool>[];
  (String, String, String, String)? written;

  @override
  Future<DocMetadataInfo> documentMetadataRead(String placeId, String path) async => const DocMetadataInfo(
        format: 'pdf',
        author: 'Old Author',
        title: 'Secret Title',
        description: 'Draft',
        date: '2026-01-01',
        place: 'Berlin',
        software: 'Writer 1.0',
        hasExtra: true,
        hasCommentsOrRevisions: true,
        hasAttachments: true,
        hasSignatures: true,
        hasIncrementalRevisions: true,
      );

  @override
  Future<String> documentMetadataStrip(String placeId, String path, {bool extended = false}) async {
    strippedCount++;
    strippedModes.add(extended);
    return 'report_clean.pdf';
  }

  @override
  Future<String> documentMetadataWrite(
    String placeId,
    String path, {
    required String author,
    required String description,
    required String date,
    required String place,
    bool extended = false,
  }) async {
    written = (author, description, date, place);
    return 'report_meta.pdf';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('isMetadataDocument matches PDF and Office formats only', () {
    for (final name in ['a.pdf', 'b.DOCX', 'c.xlsx', 'd.pptx', 'e.odt', 'f.ods', 'g.odp']) {
      expect(isMetadataDocument(name), isTrue, reason: name);
    }
    for (final name in ['photo.jpg', 'note.txt', 'archive.zip', 'secret.paranoic', 'noext']) {
      expect(isMetadataDocument(name), isFalse, reason: name);
    }
  });

  testWidgets('showDocumentMetadataSheet reads tags, shows warnings, strips in basic/extended modes, and writes custom tags', (tester) async {
    final services = _MetaServices();
    final notices = <String>[];

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => showDocumentMetadataSheet(
              context,
              services,
              'p1',
              'docs/report.pdf',
              'report.pdf',
              notices.add,
            ),
            child: const Text('meta'),
          ),
        ),
      )),
    ));

    // 1. Open metadata sheet: shows extracted author, software, place, and privacy warnings.
    await tester.tap(find.text('meta'));
    await tester.pumpAndSettle();
    expect(find.text('Old Author'), findsOneWidget);
    expect(find.text('Writer 1.0'), findsOneWidget);
    expect(find.text('Berlin'), findsOneWidget);
    expect(find.text(t.viewerMetaExtraPresent), findsOneWidget);
    expect(find.text(t.viewerMetaCommentsPresent), findsOneWidget);
    expect(find.text(t.viewerMetaAttachmentsPresent), findsOneWidget);
    expect(find.text(t.viewerMetaSignaturesPresent), findsOneWidget);
    expect(find.text(t.viewerMetaRevisionsPresent), findsOneWidget);

    // 2. Basic metadata cleanup creates a clean copy with extended=false.
    await tester.ensureVisible(find.text(t.viewerStripDocBasic));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.viewerStripDocBasic));
    await tester.pumpAndSettle();
    expect(services.strippedCount, 1);
    expect(services.strippedModes, [false]);
    expect(notices.last, t.viewerCleanCopySaved('report_clean.pdf'));

    // 3. Reopen and run extended privacy cleanup (extended=true).
    await tester.tap(find.text('meta'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(t.viewerStripDocExtended));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.viewerStripDocExtended));
    await tester.pumpAndSettle();
    expect(services.strippedCount, 2);
    expect(services.strippedModes, [false, true]);

    // 4. Reopen and write custom values (author, description, date, place).
    await tester.tap(find.text('meta'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(t.viewerCustomTags));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.viewerCustomTags));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'New Author');
    await tester.enterText(fields.at(1), 'Public Summary');
    await tester.enterText(fields.at(2), '2026-12-13');
    await tester.enterText(fields.at(3), 'Munich');
    await tester.ensureVisible(find.text(t.viewerSaveCopyWithTags));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.viewerSaveCopyWithTags));
    await tester.pumpAndSettle();

    expect(services.written, ('New Author', 'Public Summary', '2026-12-13', 'Munich'));
    expect(notices.last, t.commonSavedItem('report_meta.pdf'));
  });
}

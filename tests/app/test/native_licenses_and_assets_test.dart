import 'dart:io';

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/icon_set.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/welcome/bot_tour.dart';
import 'package:paranoic/services/native_licenses.dart';

void main() {
  test('THIRD_PARTY_LICENSES.txt parses all required native, font, and Rust core notices', () {
    final file = File('../../app/assets/THIRD_PARTY_LICENSES.txt');
    expect(file.existsSync(), isTrue);
    final raw = file.readAsStringSync();
    final entries = parseNativeLicenses(raw);
    final names = entries.expand((e) => e.packages).toSet();

    expect(names, contains('PDFium (libpdfium.so)'));
    expect(names, contains('Tesseract OCR & Tesseract4Android'));
    expect(names, contains('Inter Font Family'));
    expect(names, contains('media_kit / libmpv / FFmpeg'));
    expect(names, contains('Rust Core Crates (paranoic-core)'));

    final rustEntry = entries.firstWhere((e) => e.packages.contains('Rust Core Crates (paranoic-core)'));
    final rustText = rustEntry.paragraphs.map((p) => p.text).join('\n');
    expect(rustText, contains('sevenz-rust2 0.7.0'));
    expect(rustText, contains('quick-xml 0.41.0'));
    expect(rustText, contains('zip 9.0.5'));
    expect(rustText, contains('chacha20poly1305'));
    expect(rustText, contains('argon2'));
    expect(rustText, contains('ml-kem'));
  });

  testWidgets('registerNativeLicenses adds bundled notices to LicenseRegistry', (tester) async {
    registerNativeLicenses();
    final packages = <String>{};
    await for (final entry in LicenseRegistry.licenses) {
      packages.addAll(entry.packages);
    }
    expect(packages, contains('PDFium (libpdfium.so)'));
    expect(packages, contains('Tesseract OCR & Tesseract4Android'));
    expect(packages, contains('Inter Font Family'));
    expect(packages, contains('Rust Core Crates (paranoic-core)'));
  });

  test('app/assets/LICENSE.txt matches root LICENSE and PRIVACY.md / SECURITY.md / FUNDING exist', () {
    final rootLicense = File('../../LICENSE').readAsStringSync();
    final assetLicense = File('../../app/assets/LICENSE.txt').readAsStringSync();
    expect(assetLicense, equals(rootLicense));
    expect(rootLicense, contains('GNU AFFERO GENERAL PUBLIC LICENSE'));

    final privacy = File('../../PRIVACY.md');
    expect(privacy.existsSync(), isTrue);
    final privacyText = privacy.readAsStringSync();
    // Third-party clouds are out of the product: the policy must not promise them.
    expect(privacyText, isNot(contains('Google Drive')));
    expect(privacyText, isNot(contains('OAuth')));

    expect(File('../../SECURITY.md').existsSync(), isTrue);
    expect(File('../../.github/FUNDING.yml').existsSync(), isTrue);
    expect(File('../../docs/assets/banner.png').existsSync(), isTrue);
  });

  test('Android Adaptive Icon assets and Play Store 512px icon are present', () {
    expect(File('../../docs/assets/paranoic-icon-512.png').existsSync(), isTrue);
    expect(File('../../docs/assets/paranoic-logo-transparent.png').existsSync(), isTrue);
    expect(File('../../app/assets/images/paranoic_logo.png').existsSync(), isTrue);
    expect(File('../../app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').existsSync(), isTrue);
    expect(File('../../app/android/app/src/main/res/drawable/ic_launcher_background.xml').existsSync(), isTrue);
    expect(File('../../app/android/app/src/main/res/drawable/ic_launcher_monochrome.xml').existsSync(), isTrue);
    for (final density in const ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(File('../../app/android/app/src/main/res/mipmap-$density/ic_launcher.png').existsSync(), isTrue);
      expect(File('../../app/android/app/src/main/res/mipmap-$density/ic_launcher_foreground.png').existsSync(), isTrue);
    }
  });

  testWidgets('RefIcon logo renders updated hexagonal P SVG cleanly', (tester) async {
    expect(iconMarkup['logo'], isNotNull);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: RefIcon('logo', size: 48, color: Colors.white)),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('BotTourOverlay walks through 5 concise Aurora Glass steps without robot', (tester) async {
    expect(paranoicTourSteps.length, 5);
    final visitedTabs = <int>[];
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationDelegates,
        home: Scaffold(
          body: Stack(
            children: [
              BotTourOverlay(
                wide: false,
                tabCount: 4,
                onSelectTab: visitedTabs.add,
                onFinish: () => finished = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(t.tourTitleHomeGauge), findsOneWidget);
    expect(visitedTabs, [0]);

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text(t.commonNext));
      await tester.pumpAndSettle();
    }
    expect(visitedTabs, [0, 1, 2, 3, 0]);

    await tester.tap(find.text(t.commonDone));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
  });
}

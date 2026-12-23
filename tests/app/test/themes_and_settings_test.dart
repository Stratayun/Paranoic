// Regression tests for 6 color themes, and logically grouped Settings.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/settings/settings_schema.dart';

void main() {
  tearDown(() {
    appTheme.value = glassTheme;
    UiPrefs.motion.value = true;
    UiPrefs.solid.value = false;
    Prefs.reset('home.');
  });

  test('appThemes exposes 6 unique themes including Nordic Pine, Midnight Plum and Copper Dusk', () {
    expect(appThemes.length, 6);
    expect(appThemes.map((e) => e.id).toSet().length, 6);
    expect(appThemes.map((e) => e.id), containsAll(['glass', 'ocean', 'amoled', 'forest', 'violet', 'ember']));
    for (final theme in appThemes) {
      appTheme.value = theme;
      expect(Palette.background, theme.ground.first);
      expect(Palette.text, theme.text);
    }
  });

  test('settingsPages orders pages into 3 logical groups with Security first and preserves all 8 ids', () {
    Custom dummy(String title) => Custom(title, (_, __) => const SizedBox.shrink());
    final pages = settingsPages({
      'themes': dummy('themes'),
      'textSize': dummy('textSize'),
      'blur': dummy('blur'),
      'mediaFolders': dummy('mediaFolders'),
      'biometrics': dummy('biometrics'),
      'hardware': dummy('hardware'),
      'places': dummy('places'),
      'servers': dummy('servers'),
      'access': dummy('access'),
    });

    expect(
      pages.map((p) => p.id).toList(),
      ['security', 'places', 'look', 'home', 'files', 'media', 'system', 'about'],
    );
    expect(pages[0].group, t.settingsGroupSecurityAccess);
    expect(pages[1].group, t.settingsGroupSecurityAccess);
    expect(pages[2].group, t.settingsGroupInterfaceFiles);
    expect(pages[5].group, t.settingsGroupInterfaceFiles);
    expect(pages[6].group, t.settingsGroupSystemAbout);
    expect(pages[7].group, t.settingsGroupSystemAbout);
  });
}

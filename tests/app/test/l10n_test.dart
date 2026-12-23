// Interface languages: every text exists in every language with the same placeholders, the language follows
// Settings or the system, and a change reaches widgets that are already on screen without losing their state.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';

Map<String, Object?> _arb(String lang) =>
    jsonDecode(File('../../app/lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, Object?>;

Set<String> _keys(Map<String, Object?> arb) => {for (final k in arb.keys) if (!k.startsWith('@')) k};

Set<String> _placeholders(String text) => {for (final m in RegExp(r'\{(\w+)').allMatches(text)) m.group(1)!};

class _Probe extends StatefulWidget {
  const _Probe();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int taps = 0;
  @override
  Widget build(BuildContext context) => GestureDetector(onTap: () => setState(() => taps++), child: Text('${t.tabHome} $taps'));
}

void main() {
  tearDown(() => Prefs.set('system.language', 'system'));

  test('every Russian text has an English translation with the same placeholders', () {
    final ru = _arb('ru'), en = _arb('en');
    expect(_keys(en), _keys(ru), reason: 'a text missing or left over in app_en.arb');
    for (final key in _keys(ru)) {
      final source = _placeholders(ru[key]! as String);
      final translated = _placeholders(en[key]! as String);
      expect(translated.containsAll(source), isTrue, reason: '$key: placeholders $source, translation has $translated');
    }
  });

  test('the language follows Settings, otherwise the system, otherwise English', () {
    Prefs.set('system.language', 'ru');
    expect(appLocale().languageCode, 'ru');
    expect(t.tabHome, 'Главная');
    Prefs.set('system.language', 'en');
    expect(t.tabHome, 'Home');
    Prefs.set('system.language', 'system');
    expect(['ru', 'en'], contains(appLocale().languageCode));
  });

  testWidgets('a language change reaches the screen at once and keeps its state', (tester) async {
    Prefs.set('system.language', 'ru');
    await tester.pumpWidget(const MaterialApp(home: LanguageScope(child: Center(child: _Probe()))));
    await tester.tap(find.text('Главная 0'));
    await tester.pump();
    expect(find.text('Главная 1'), findsOneWidget);
    Prefs.set('system.language', 'en');
    await tester.pump();
    await tester.pump();
    expect(find.text('Home 1'), findsOneWidget, reason: 'the text changed and the counter kept its value');
  });

  test('stored values never change with the language; only what the screen shows does', () {
    Prefs.set('system.language', 'en');
    expect(favoritesLabel, 'Избранное', reason: 'the favourites label is stored with the files');
    expect(vaultsFolder, 'Хранилища', reason: 'the internal vaults folder name on disk never changes with the language');
    expect(const CategoryCount('photo', 'photoCat', 3, 1).title, 'Photos');
    expect(const UsageShare('apps', 1.2, appsShareColor).title, 'Apps');
    expect(const UsageShare('system', 4.5, systemShareColor).title, 'System');
    Prefs.set('system.language', 'ru');
    expect(const CategoryCount('downloads', 'downloadCat', 0, 0).title, 'Загрузки');
    expect(const UsageShare('apps', 1.2, appsShareColor).title, 'Приложения');
    expect(const UsageShare('system', 4.5, systemShareColor).title, 'Система');
  });
}

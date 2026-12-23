// Places are addressed by id; titles are only for the screen and follow the language. Workspace shortcuts saved
// by older versions hold a place's Russian title, and they must still open the right place in any language.
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/files/file_actions.dart';
import 'package:paranoic/services/core_services.dart';

class _Services implements CoreServices {
  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true),
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
      ];
  @override
  Future<String?> placeRoot(String placeId) async => '/data/$placeId';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Prefs.set('system.language', 'system'));

  test('titles follow the language, ids do not', () async {
    final core = LiveCore(_Services());
    await core.reloadPlaces();
    Prefs.set('system.language', 'en');
    expect({for (final p in core.places) p.id: p.title}, {'phone': 'Internal memory', 'own': 'App folder'});
    Prefs.set('system.language', 'ru');
    expect({for (final p in core.places) p.id: p.title}, {'phone': 'Внутренняя память', 'own': 'Папка приложения'});
    expect(core.isInternalMemory('phone'), isTrue);
    expect(core.isInternalMemory('own'), isFalse);
  });

  test('shortcuts saved with a title by an older version still find their place in English', () async {
    final core = LiveCore(_Services());
    await core.reloadPlaces();
    Prefs.set('system.language', 'en');
    expect(core.resolvePlace('own'), 'own', reason: 'new shortcuts hold the id');
    expect(core.resolvePlace('Папка приложения'), 'own', reason: 'old shortcuts hold the Russian title');
    expect(core.resolvePlace('Внутренняя память'), 'phone');
    expect(core.resolvePlace('App folder'), isNull, reason: 'a shown title is never an identifier');
  });

  test('file actions are values; only their titles follow the language', () {
    Prefs.set('system.language', 'en');
    expect(FileAction.copy.title, 'Copy');
    expect(FileAction.delete.title, 'Delete');
    Prefs.set('system.language', 'ru');
    expect(FileAction.copy.title, 'Копировать');
    expect({for (final a in FileAction.values) a.title}.length, FileAction.values.length, reason: 'two actions share a title');
  });
}

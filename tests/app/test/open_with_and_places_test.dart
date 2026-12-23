import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart' show FileEntry;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/core/reading_places.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/files/batch_rename.dart';
import 'package:paranoic/features/files/opened_file.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/core_services.dart';

/// A small place in memory: enough for opening, renaming and the kept settings.
class _Services implements CoreServices {
  final stored = <String, Object?>{};
  final files = <String, (int, int)>{};
  final folders = <String>{};
  final renames = <(String, String)>[];
  var verdict = 'ok';
  var _job = 0;

  JobInfo _done() => JobInfo('${_job++}', 'move', JobState.done, done: 1, canCancel: false);

  @override
  Future<Map<String, Object?>> settings() async => stored;
  @override
  Future<void> setSetting(String key, Object? value) async => stored[key] = value;
  @override
  Future<List<PlaceInfo>> places() async => const [PlaceInfo('own', 'Paranoic', writable: true, removable: false)];
  @override
  Future<List<SavedServerInfo>> savedServers() async => const [];
  @override
  Future<String?> placeRoot(String placeId) async => null;
  @override
  Future<List<EntryInfo>> list(String placeId, String path) async {
    bool here(String p) => path.isEmpty ? !p.contains('/') : p.startsWith('$path/') && !p.substring(path.length + 1).contains('/');
    return [
      for (final f in folders) if (here(f)) EntryInfo(f, f.split('/').last, folder: true, bytes: 0),
      for (final MapEntry(key: p, value: v) in files.entries) if (here(p)) EntryInfo(p, p.split('/').last, folder: false, bytes: v.$1, modifiedMs: v.$2),
    ];
  }

  @override
  Future<JobInfo> createFolder(String placeId, String parent, String name) async { folders.add(name); return _done(); }
  @override
  Future<IncomingFileVerdict> inspectIncomingFile(String stagedPath, String rawName) async => IncomingFileVerdict(
      safeName: rawName, bytes: 4, detectedKind: 'text', detectedMime: 'text/plain', verdict: verdict, issues: const []);
  @override
  Future<String> importIncomingFile(String stagedPath, String placeId, String parentPath, String rawName) async {
    files['$parentPath/$rawName'] = (4, 1);
    return '$parentPath/$rawName';
  }

  @override
  Future<(String, String)> textOpen(String placeId, String path) async => ('text', 'v1');
  @override
  Future<JobInfo> delete(String placeId, String path, {bool recursive = false}) async { files.remove(path); return _done(); }
  @override
  Future<JobInfo> transfer(String fromPlace, String path, String toPlace, String toParent, String name, {required bool move}) async {
    files[toParent.isEmpty ? name : '$toParent/$name'] = files.remove(path)!;
    return _done();
  }

  @override
  Future<JobInfo> rename(String placeId, String path, String newName) async {
    if (files.containsKey(newName)) throw StateError('taken');
    files[newName] = files.remove(path)!;
    renames.add((path, newName));
    return _done();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Phone extends DesktopDevice implements IncomingShareReceiver {
  _Phone() : super(windows: false);
  final discarded = <String>[];
  var returned = 0;
  @override
  IncomingShareReceiver get incomingShare => this;
  @override
  Future<List<IncomingShareItem>> takePending() async => const [];
  @override
  Future<void> discard(List<String> stagedPaths) async => discarded.addAll(stagedPaths);
  @override
  void onShareArrived(void Function() listener) {}
  @override
  Future<void> returnToCaller() async => returned++;
}

void main() {
  late _Services services;
  late LiveCore core;
  late _Phone phone;
  final notices = <String>[];

  setUp(() async {
    services = _Services();
    core = LiveCore(services);
    await core.reloadPlaces();
    Device.current = phone = _Phone();
    notices.clear();
    Prefs.set('home.history', true);
  });
  tearDown(() => Device.current = DesktopDevice(windows: false));

  Future<void> openFrom(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
        onPressed: () => showOpenedFile(context, core, const IncomingShareItem(stagedPath: '/s/1', name: 'Письмо.txt', mime: 'text/plain', bytes: 4, view: true), notices.add),
        child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('a file opened from another app is shown at once and its copy goes away on return', (tester) async {
    await openFrom(tester);
    expect(find.text('Письмо.txt'), findsWidgets);
    expect(services.files.keys, ['${LiveCore.openedFolder}/Письмо.txt']);
    expect(phone.discarded, ['/s/1']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.openedReturn));
    await tester.pumpAndSettle();
    expect(services.files, isEmpty);
    expect(phone.returned, 1);
  });

  testWidgets('what was changed while it was open is kept, not deleted with the copy', (tester) async {
    await openFrom(tester);
    services.files['${LiveCore.openedFolder}/Письмо.txt'] = (9, 2);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(services.files.keys, ['Письмо.txt']);
    expect(notices, [t.openedChangesKept]);
  });

  testWidgets('a suspicious file is not shown: the usual checked sheet asks', (tester) async {
    services.verdict = 'warning';
    await openFrom(tester);
    expect(find.text(t.shareIncomingTitle), findsOneWidget);
    expect(services.files, isEmpty);
  });

  test('after a crash the copy is removed and the owner work is kept', () async {
    services.folders.add(LiveCore.openedFolder);
    services.files['${LiveCore.openedFolder}/a.pdf'] = (4, 1);
    services.files['${LiveCore.openedFolder}/a (заметки).pdf'] = (7, 2);
    services.files['a (заметки).pdf'] = (1, 1);
    services.stored['opened'] = {'path': '${LiveCore.openedFolder}/a.pdf', 'bytes': 4, 'modified': 1};
    expect(await core.settleOpened(), 1);
    expect(services.files.keys, unorderedEquals(['a (заметки).pdf', 'a (заметки) (2).pdf']));
  });

  test('reading places: bounded, off with the history, cleared with it, gone with the file', () async {
    final places = ReadingPlaces(services);
    for (var i = 0; i < ReadingPlaces.limit + 5; i++) { await places.remember(('own', '$i.pdf'), i); }
    expect(await places.of(('own', '0.pdf')), isNull);
    expect(await ReadingPlaces(services).of(('own', '50.pdf')), 50, reason: 'survives a restart');
    await places.remember(null, 7);
    expect((services.stored['reading']! as List).length, ReadingPlaces.limit);
    await places.forget([('own', '50.pdf')]);
    expect(await places.of(('own', '50.pdf')), isNull);
    Prefs.set('home.history', false);
    expect(await places.of(('own', '60.pdf')), isNull);
    Prefs.set('home.history', true);
    await places.clear();
    expect(services.stored['reading'], isEmpty);
  });

  test('batch names keep extensions; renaming onto each other loses nothing', () async {
    FileEntry e(String name) => FileEntry(name, name, '');
    expect(numberedNames('Отпуск', [e('x.jpg'), e('y'), e('.z')]), ['Отпуск 001.jpg', 'Отпуск 002', 'Отпуск 003']);
    services.files.addAll({'Отпуск 002.jpg': (1, 0), 'Отпуск 001.jpg': (2, 0), 'b.jpg': (3, 0)});
    final items = [e('Отпуск 002.jpg'), e('Отпуск 001.jpg'), e('b.jpg')];
    await core.renameMany('own', items, numberedNames('Отпуск', items));
    expect(services.files, {'Отпуск 001.jpg': (1, 0), 'Отпуск 002.jpg': (2, 0), 'Отпуск 003.jpg': (3, 0)});
  });
}

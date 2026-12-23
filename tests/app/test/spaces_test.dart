// Spaces: Media, Documents and Archives show either the phone's memory («На устройстве») or the app's own
// folder («В приложении»); notes go to the «Заметки» folder of the app's own folder, created once.
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/services/core_services.dart';

class FakeServices implements CoreServices {
  final created = <(String, String, String)>[];
  @override
  Future<List<PlaceInfo>> places() async => const [
        PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true),
        PlaceInfo('own', 'Paranoic', writable: true, removable: false),
      ];
  @override
  Future<String?> placeRoot(String placeId) async => '/data/$placeId';
  @override
  Future<List<EntryInfo>> list(String placeId, String path) async =>
      [for (final c in created) if (c.$1 == placeId && c.$2 == path) EntryInfo(c.$3, c.$3, folder: true, bytes: 0)];
  @override
  Future<JobInfo> createFolder(String placeId, String parent, String name) async {
    created.add((placeId, parent, name));
    return const JobInfo('job-1', 'createFolder', JobState.done, done: 0, canCancel: false);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('files of the app folder are «В приложении», everything else «На устройстве»', () async {
    final core = LiveCore(FakeServices());
    await core.reloadPlaces();
    expect(core.appPlaceId, 'own');
    expect(core.inSpace('own', 'app'), isTrue);
    expect(core.inSpace('own', 'device'), isFalse);
    expect(core.inSpace('phone', 'device'), isTrue);
    expect(core.inSpace('phone', 'app'), isFalse);
  });

  test('notes go to the «Заметки» folder of the app folder, created once', () async {
    final services = FakeServices();
    final core = LiveCore(services);
    await core.reloadPlaces();
    expect(await core.notesHome(), ('own', LiveCore.notesFolder));
    expect(await core.notesHome(), ('own', LiveCore.notesFolder));
    expect(services.created, [('own', '', LiveCore.notesFolder)], reason: 'the folder must be created exactly once');
  });
}

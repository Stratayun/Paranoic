// A symbolic link listed by the core is never opened by its path here
// (gallery, Files thumbnails, photo viewer decode by path); it goes through the core, which refuses links
// out of the place. Ordinary files keep the fast path.
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/services/core_services.dart';

class FakeServices implements CoreServices {
  @override
  Future<List<PlaceInfo>> places() async => const [PlaceInfo('docs', 'Документы', writable: true, removable: true)];
  @override
  Future<String?> placeRoot(String placeId) async => '/data/docs';
  @override
  Future<List<EntryInfo>> list(String placeId, String path) async => const [
        EntryInfo('photo.jpg', 'photo.jpg', folder: false, bytes: 10),
        EntryInfo('link.jpg', 'link.jpg', folder: false, bytes: 10, link: true),
      ];
  @override
  Future<List<EntryInfo>> search(String placeId, String query, {int limit = 200}) async =>
      const [EntryInfo('deep/found.jpg', 'found.jpg', folder: false, bytes: 1, link: true)];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('links get no direct path; ordinary files do', () async {
    final core = LiveCore(FakeServices());
    await core.reloadPlaces();
    expect(core.localPathSync('docs', 'photo.jpg'), '/data/docs/photo.jpg');
    expect(core.localPathSync('docs', 'link.jpg'), '/data/docs/link.jpg', reason: 'not listed yet: nothing known');
    core.entries('Документы', '');
    await pumpEventQueue();
    expect(core.entries('Документы', '').map((e) => e.name), containsAll(['photo.jpg', 'link.jpg']));
    expect(core.localPathSync('docs', 'link.jpg'), isNull, reason: 'a listed link must not be opened by its path');
    expect(core.localPathSync('docs', 'photo.jpg'), '/data/docs/photo.jpg', reason: 'ordinary files keep the fast path');
    expect(core.localPathSync('docs', '../x.jpg'), isNull);
    await core.search('found');
    expect(core.localPathSync('docs', 'deep/found.jpg'), isNull, reason: 'a link found by search must not be opened by path');
  });
}

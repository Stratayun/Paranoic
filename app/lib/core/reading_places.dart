import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/services/core_services.dart';

/// Where reading or watching stopped: a PDF page, a share of a book (0..1), milliseconds of a video.
///
/// Kept only for ordinary files, on this device, as long as the history of recent files is on; cleared with it.
/// Files of encrypted folders never get here: they have no [ReadingSpot].
class ReadingPlaces {
  ReadingPlaces(this._services);
  final CoreServices _services;
  static const limit = 100, _setting = 'reading';

  /// Newest last.
  Map<String, num>? _spots;

  static String _key(ReadingSpot spot) => '${spot.$1}\u0000${spot.$2}';
  static bool get _on => Prefs.get<bool>('home.history');

  Future<Map<String, num>> _load() async {
    final known = _spots;
    if (known != null) return known;
    final read = <String, num>{};
    try {
      if ((await _services.settings())[_setting] case final List<dynamic> saved) {
        for (final item in saved) {
          if (item case [final String key, final num at]) read[key] = at;
        }
      }
    } catch (_) {
      // Unreadable: start from nothing.
    }
    return _spots ??= read;
  }

  Future<void> _save(Map<String, num> spots) => _services.setSetting(_setting, [for (final e in spots.entries) [e.key, e.value]]);

  Future<num?> of(ReadingSpot? spot) async => spot == null || !_on ? null : (await _load())[_key(spot)];

  /// Remembers [at]; null forgets (read to the end, or not started).
  Future<void> remember(ReadingSpot? spot, num? at) async {
    if (spot == null || !_on) return;
    final spots = await _load();
    final key = _key(spot);
    if (at == null && !spots.containsKey(key)) return;
    spots.remove(key);
    if (at != null) spots[key] = at;
    while (spots.length > limit) { spots.remove(spots.keys.first); }
    try { await _save(spots); } catch (_) {}
  }

  /// Files that are gone, or went elsewhere, leave no name behind.
  Future<void> forget(Iterable<ReadingSpot> gone) async {
    final spots = await _load();
    if (spots.isEmpty) return;
    final before = spots.length;
    for (final spot in gone) {
      final key = _key(spot);
      spots.removeWhere((k, _) => k == key || k.startsWith('$key/'));
    }
    if (spots.length != before) { try { await _save(spots); } catch (_) {} }
  }

  Future<void> clear() async {
    _spots = {};
    await _save(const {});
  }
}

/// (place id, path) of a file whose reading place may be kept.
typedef ReadingSpot = (String placeId, String path);

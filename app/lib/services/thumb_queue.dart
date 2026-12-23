import 'dart:async';
import 'dart:typed_data';

/// Bounded LRU memory cache + LIFO cancellable request scheduler for ordinary file thumbnails.
///
/// Design invariants:
/// - Hard byte & entry ceilings prevent cache bloat during long scrolling sessions.
/// - LIFO ordering prioritizes tiles currently in the viewport when scrolling fast.
/// - Off-screen tiles cancel their [ThumbHandle] on dispose so wasted FFI/OS work is skipped.
/// - Ordinary files only: encrypted vaults never enter this cache.
class ThumbQueue {
  ThumbQueue({required this.maxConcurrent, this.maxBytes = 20 << 20, this.maxEntries = 1000});

  final int maxConcurrent;
  final int maxBytes;
  final int maxEntries;

  final _cache = <String, Uint8List>{};
  final _pending = <String, _Job>{};
  final _running = <String, _Job>{};
  int _bytes = 0;

  /// Synchronous LRU hit check (promotes entry to most-recently-used).
  Uint8List? peek(String key) {
    final hit = _cache.remove(key);
    if (hit != null) _cache[key] = hit;
    return hit;
  }

  /// Synchronous lookup for the first cached entry whose key starts with [prefix].
  Uint8List? peekByPrefix(String prefix) {
    for (final e in _cache.entries) {
      if (e.key.startsWith(prefix)) return e.value;
    }
    return null;
  }

  /// Requests [key] to be loaded via [load]. Returns a cancellable [ThumbHandle].
  /// If already cached, [onData] is not called synchronously — check [peek] first or use [ThumbHandle.initial].
  ThumbHandle request(
    String key,
    Future<Uint8List?> Function() load, {
    required void Function(Uint8List bytes) onData,
    void Function()? onError,
  }) {
    final cached = peek(key);
    if (cached != null) return ThumbHandle._hit(cached);

    final listener = _Listener(onData, onError);
    final running = _running[key];
    if (running != null) {
      running.listeners.add(listener);
      return ThumbHandle._pending(this, key, listener);
    }
    final existing = _pending.remove(key);
    if (existing != null) {
      existing.listeners.add(listener);
      // Promote to most-recent (LIFO top) since a visible tile just asked for it.
      _pending[key] = existing;
      return ThumbHandle._pending(this, key, listener);
    }

    final job = _Job(key, load)..listeners.add(listener);
    _pending[key] = job;
    _pump();
    return ThumbHandle._pending(this, key, listener);
  }

  /// Convenience Future wrapper for one-off lookups (e.g. Hero preview before pushing viewer).
  Future<Uint8List?> fetch(String key, Future<Uint8List?> Function() load) {
    final cached = peek(key);
    if (cached != null) return Future.value(cached);
    final completer = Completer<Uint8List?>();
    request(
      key,
      load,
      onData: (b) { if (!completer.isCompleted) completer.complete(b); },
      onError: () { if (!completer.isCompleted) completer.complete(null); },
    );
    return completer.future;
  }

  void _cancel(String key, _Listener listener) {
    final pending = _pending[key];
    if (pending != null) {
      pending.listeners.remove(listener);
      if (pending.listeners.isEmpty) _pending.remove(key);
      return;
    }
    final running = _running[key];
    if (running != null) {
      running.listeners.remove(listener);
    }
  }

  void _pump() {
    while (_running.length < maxConcurrent && _pending.isNotEmpty) {
      final key = _pending.keys.last;
      final job = _pending.remove(key)!;
      if (job.listeners.isEmpty) continue;
      _running[key] = job;
      unawaited(_run(job));
    }
  }

  Future<void> _run(_Job job) async {
    try {
      final bytes = await job.load();
      _running.remove(job.key);
      if (bytes != null && bytes.isNotEmpty) {
        _put(job.key, bytes);
        final snapshot = List<_Listener>.of(job.listeners);
        job.listeners.clear();
        for (final l in snapshot) { l.onData(bytes); }
      } else {
        final snapshot = List<_Listener>.of(job.listeners);
        job.listeners.clear();
        for (final l in snapshot) { l.onError?.call(); }
      }
    } catch (_) {
      _running.remove(job.key);
      final snapshot = List<_Listener>.of(job.listeners);
      job.listeners.clear();
      for (final l in snapshot) { l.onError?.call(); }
    } finally {
      _pump();
    }
  }

  void _put(String key, Uint8List bytes) {
    final size = bytes.lengthInBytes;
    if (size > maxBytes ~/ 4) return;
    final prev = _cache.remove(key);
    if (prev != null) _bytes -= prev.lengthInBytes;
    while ((_bytes + size > maxBytes || _cache.length >= maxEntries) && _cache.isNotEmpty) {
      final oldest = _cache.remove(_cache.keys.first)!;
      _bytes -= oldest.lengthInBytes;
    }
    _cache[key] = bytes;
    _bytes += size;
  }

  /// Drops cached bytes (e.g. on manual media refresh).
  void clear() {
    _cache.clear();
    _bytes = 0;
  }
}

class ThumbHandle {
  ThumbHandle._hit(this.initial) : _queue = null, _key = null, _listener = null;
  ThumbHandle._pending(this._queue, this._key, this._listener) : initial = null;

  /// Non-null when the request was satisfied immediately from the LRU cache.
  final Uint8List? initial;
  final ThumbQueue? _queue;
  final String? _key;
  final _Listener? _listener;
  bool _cancelled = false;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final q = _queue;
    final k = _key;
    final l = _listener;
    if (q != null && k != null && l != null) q._cancel(k, l);
  }
}

class _Listener {
  _Listener(this.onData, this.onError);
  final void Function(Uint8List) onData;
  final void Function()? onError;
}

class _Job {
  _Job(this.key, this.load);
  final String key;
  final Future<Uint8List?> Function() load;
  final listeners = <_Listener>[];
}

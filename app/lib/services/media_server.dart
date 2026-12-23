import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:paranoic/bridge/api/media.dart' as media;
import 'package:paranoic/services/core_services.dart';

/// Synchronously revokes every protected (vault) stream and wipes in-memory buffers
/// when Quick Lock, auto-lock, or background lock triggers.
void revokeProtectedMedia() => MediaServer.instance.revokeProtected();

/// Lifecycle state of a served media session.
enum MediaSessionState {
  active,
  revoking,
  closed,
}

/// Wraps a loopback [ServerSocket] to retain handles to accepted TCP [Socket]s by
/// remote port so active HTTP streams can be torn down immediately on Quick Lock
/// even after response headers and Content-Length have been flushed.
class _TrackedServerSocket extends Stream<Socket> implements ServerSocket {
  _TrackedServerSocket(this._inner, this._sockets);

  final ServerSocket _inner;
  final Map<int, Socket> _sockets;

  @override
  InternetAddress get address => _inner.address;

  @override
  int get port => _inner.port;

  @override
  Future<ServerSocket> close() => _inner.close();

  @override
  StreamSubscription<Socket> listen(
    void Function(Socket event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _inner.listen(
      (socket) {
        int? remotePort;
        try {
          remotePort = socket.remotePort;
          _sockets[remotePort] = socket;
          unawaited(
            socket.done.catchError((_) {}).whenComplete(() {
              if (_sockets[remotePort] == socket) {
                _sockets.remove(remotePort);
              }
            }),
          );
        } catch (_) {}
        onData?.call(socket);
      },
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

void _destroySocket(Socket? socket, HttpResponse? response) {
  if (socket != null) {
    try {
      socket.destroy();
      return;
    } catch (_) {}
  }
  if (response != null) {
    try {
      unawaited(
        response.detachSocket(writeHeaders: false).then(
          (s) {
            try { s.destroy(); } catch (_) {}
          },
          onError: (_) {
            try { unawaited(response.close().catchError((_) {})); } catch (_) {}
          },
        ),
      );
    } catch (_) {
      try { unawaited(response.close().catchError((_) {})); } catch (_) {}
    }
  }
}

class _ServedEntry {
  _ServedEntry({
    required this.token,
    this.stream,
    this.bytes,
    required this.mime,
    required this.protected,
    required this.lockEpoch,
  });

  final String token;
  final media.StreamInfo? stream;
  Uint8List? bytes;
  final String mime;
  final bool protected;
  final int lockEpoch;
  MediaSessionState state = MediaSessionState.active;
  int activeRequests = 0;
  final Completer<void> _revokedSignal = Completer<void>();
  final Map<HttpResponse, Socket?> activeResponses = <HttpResponse, Socket?>{};

  bool get revoked => state != MediaSessionState.active;

  Future<void> get onRevoked => _revokedSignal.future;

  void finishRequest(HttpResponse response) {
    activeResponses.remove(response);
    activeRequests = max(0, activeRequests - 1);
    if (state == MediaSessionState.revoking && activeRequests == 0) {
      state = MediaSessionState.closed;
    }
  }

  void revoke({bool closeStream = true}) {
    if (state != MediaSessionState.active) return;
    state = activeRequests > 0 ? MediaSessionState.revoking : MediaSessionState.closed;
    if (!_revokedSignal.isCompleted) _revokedSignal.complete();
    final buf = bytes;
    bytes = null;
    if (buf != null) {
      buf.fillRange(0, buf.length, 0);
    }
    for (final item in activeResponses.entries.toList()) {
      _destroySocket(item.value, item.key);
    }
    activeResponses.clear();
    if (closeStream && stream != null) {
      unawaited(media.streamClose(id: stream!.id).catchError((_) {}));
    }
  }
}

/// Serves open core streams to the player on 127.0.0.1 only, under unguessable addresses, with Range
/// support for seeking. Bytes come from the core chunk by chunk; nothing is written to disk.
class MediaServer {
  MediaServer._();
  static final instance = MediaServer._();

  static const int _maxConcurrentPerToken = 8;
  static const int _memChunkSize = 64 * 1024;
  static const int _streamChunkSize = 256 * 1024;
  static const Duration _idleTimeout = Duration(seconds: 15);
  static const Duration _writeTimeout = Duration(seconds: 10);
  static final RegExp _rangePattern = RegExp(r'^bytes=(\d*)-(\d*)$');

  HttpServer? _server;
  Future<HttpServer>? _starting;
  final _sockets = <int, Socket>{};
  final _open = <String, _ServedEntry>{};
  final _random = Random.secure();
  int _lockEpoch = 0;

  String _token() => List.generate(32, (_) => _random.nextInt(16).toRadixString(16)).join();

  /// Deduplicates concurrent first-start calls so only one loopback listener is bound.
  Future<HttpServer> _start() {
    final running = _server;
    if (running != null) return Future<HttpServer>.value(running);
    return _starting ??= ServerSocket.bind(InternetAddress.loopbackIPv4, 0).then((raw) {
      final server = HttpServer.listenOn(_TrackedServerSocket(raw, _sockets));
      server.idleTimeout = _idleTimeout;
      server.listen(_handle);
      _server = server;
      return server;
    }).catchError((Object error) {
      _starting = null;
      throw error;
    });
  }

  /// Synchronously revokes all protected tokens, zeroes in-memory buffers, tears down active HTTP
  /// sockets immediately, and releases Rust vault streams.
  void revokeProtected() {
    _lockEpoch++;
    final protectedKeys = <String>[
      for (final item in _open.entries)
        if (item.value.protected) item.key,
    ];
    for (final key in protectedKeys) {
      final entry = _open.remove(key);
      entry?.revoke(closeStream: true);
    }
  }

  bool _isEntryRevoked(_ServedEntry entry) =>
      entry.revoked || (entry.protected && entry.lockEpoch != _lockEpoch);

  Future<MediaSource> serve(media.StreamInfo stream, String name, {bool protected = false}) async {
    final epoch = _lockEpoch;
    final server = await _start();
    if (protected && epoch != _lockEpoch) {
      await media.streamClose(id: stream.id).catchError((_) {});
      throw StateError('Media stream revoked during lock');
    }
    final token = _token();
    final entry = _ServedEntry(
      token: token,
      stream: stream,
      mime: _mime(name),
      protected: protected,
      lockEpoch: epoch,
    );
    _open[token] = entry;
    final dot = name.lastIndexOf('.');
    final uri = Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/$token/media${dot >= 0 ? name.substring(dot) : ''}');
    return MediaSource(
      uri,
      () async {
        _open.remove(token);
        entry.revoke(closeStream: false);
        await media.streamClose(id: stream.id).catchError((_) {});
      },
      protected: protected,
    );
  }

  /// Serves decrypted in-memory bytes (e.g. a file from a vault) on 127.0.0.1 only,
  /// wiping on close or immediately on Quick Lock.
  Future<MediaSource> serveBytes(Uint8List bytes, String name, {bool protected = true}) async {
    final epoch = _lockEpoch;
    final server = await _start();
    if (protected && epoch != _lockEpoch) {
      bytes.fillRange(0, bytes.length, 0);
      throw StateError('Protected media revoked during lock');
    }
    final token = _token();
    final entry = _ServedEntry(
      token: token,
      bytes: bytes,
      mime: _mime(name),
      protected: protected,
      lockEpoch: epoch,
    );
    _open[token] = entry;
    final dot = name.lastIndexOf('.');
    final uri = Uri(scheme: 'http', host: '127.0.0.1', port: server.port, path: '/$token/media${dot >= 0 ? name.substring(dot) : ''}');
    return MediaSource(
      uri,
      () async {
        _open.remove(token);
        entry.revoke(closeStream: false);
      },
      protected: protected,
    );
  }

  /// Strict RFC 9110 single byte-range parser.
  /// Returns `(start, end)` on valid single range, or `null` if invalid/unsatisfiable/multi-range.
  static (int, int)? parseByteRange(String header, int size) {
    final match = _rangePattern.firstMatch(header.trim());
    if (match == null) return null;
    final a = match.group(1)!;
    final b = match.group(2)!;
    if (a.isEmpty && b.isEmpty) return null;
    int start;
    int end = size - 1;
    if (a.isEmpty) {
      final suffix = int.tryParse(b);
      if (suffix == null || suffix <= 0) return null;
      start = max(0, size - suffix);
    } else {
      final parsedStart = int.tryParse(a);
      if (parsedStart == null || parsedStart < 0) return null;
      start = parsedStart;
      if (b.isNotEmpty) {
        final parsedEnd = int.tryParse(b);
        if (parsedEnd == null || parsedEnd < 0) return null;
        end = min(parsedEnd, size - 1);
      }
    }
    if (start > end || start >= size) return null;
    return (start, end);
  }

  Future<bool> _flushOrAbort(HttpResponse response, _ServedEntry entry) async {
    if (_isEntryRevoked(entry)) return false;
    try {
      await Future.any<void>([
        response.flush().timeout(_writeTimeout),
        entry.onRevoked,
      ]);
      return !_isEntryRevoked(entry);
    } catch (_) {
      return false;
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final socket = _sockets[request.connectionInfo?.remotePort];
    _ServedEntry? entry;
    var counted = false;
    try {
      final segments = request.uri.pathSegments;
      if (segments.length != 2 || !segments[1].startsWith('media')) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      entry = _open[segments.first];
      if (entry == null || _isEntryRevoked(entry) || (request.method != 'GET' && request.method != 'HEAD')) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if (entry.activeRequests >= _maxConcurrentPerToken) {
        response.statusCode = HttpStatus.tooManyRequests;
        return;
      }
      entry.activeRequests++;
      counted = true;
      entry.activeResponses[response] = socket;

      if (entry.protected) {
        response.persistentConnection = false;
        response.headers.set(HttpHeaders.connectionHeader, 'close');
      }

      final stream = entry.stream;
      final mem = entry.bytes;
      if (stream == null && mem == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final size = stream != null ? stream.size.toInt() : mem!.length;
      if (size == 0) {
        if (request.headers.value(HttpHeaders.rangeHeader) != null) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */0');
          return;
        }
        response.statusCode = HttpStatus.ok;
        response.headers
          ..set(HttpHeaders.contentTypeHeader, entry.mime)
          ..set(HttpHeaders.acceptRangesHeader, 'bytes')
          ..set(HttpHeaders.cacheControlHeader, 'no-store');
        response.contentLength = 0;
        return;
      }

      var start = 0;
      var end = size - 1;
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        final parsed = parseByteRange(range, size);
        if (parsed == null) {
          response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
          return;
        }
        (start, end) = parsed;
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$size');
      }
      response.headers
        ..set(HttpHeaders.contentTypeHeader, entry.mime)
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      response.contentLength = end - start + 1;
      if (request.method == 'HEAD') return;

      if (stream == null) {
        var at = start;
        while (at <= end) {
          if (_isEntryRevoked(entry)) break;
          final current = entry.bytes;
          if (current == null || end >= current.length) break;
          final len = min(_memChunkSize, end - at + 1);
          final chunk = Uint8List.fromList(Uint8List.sublistView(current, at, at + len));
          if (_isEntryRevoked(entry)) {
            chunk.fillRange(0, chunk.length, 0);
            break;
          }
          response.add(chunk);
          at += len;
          if (!await _flushOrAbort(response, entry)) break;
        }
        return;
      }

      var at = start;
      while (at <= end) {
        if (_isEntryRevoked(entry)) break;
        final chunk = await media.streamRead(id: stream.id, offset: BigInt.from(at), len: min(_streamChunkSize, end - at + 1));
        if (_isEntryRevoked(entry) || chunk.isEmpty) {
          chunk.fillRange(0, chunk.length, 0);
          break;
        }
        response.add(chunk);
        at += chunk.length;
        if (!await _flushOrAbort(response, entry)) break;
      }
    } catch (_) {
      // The player closed the connection, timed out, or the stream was revoked.
    } finally {
      final wasRevoked = entry != null && _isEntryRevoked(entry);
      if (entry != null) {
        if (counted) {
          entry.finishRequest(response);
        } else {
          entry.activeResponses.remove(response);
        }
      }
      if (wasRevoked) {
        _destroySocket(socket, response);
      } else {
        try { await response.close(); } catch (_) {}
      }
    }
  }

  static String _mime(String name) => switch (name.split('.').last.toLowerCase()) {
        'mp4' || 'm4v' => 'video/mp4', 'mkv' => 'video/x-matroska', 'webm' => 'video/webm', 'mov' => 'video/quicktime',
        'avi' => 'video/x-msvideo', '3gp' => 'video/3gpp', 'mp3' => 'audio/mpeg', 'flac' => 'audio/flac', 'ogg' || 'opus' => 'audio/ogg',
        'm4a' || 'aac' => 'audio/mp4', 'wav' => 'audio/wav', _ => 'application/octet-stream',
      };
}

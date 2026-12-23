// MediaServer: the loopback server that hands vault and safe media to the player.
// Only the in-memory path is exercised here; it shares the handler, range parser and revocation
// with the stream path, which needs the native core.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/services/media_server.dart';

final server = MediaServer.instance;

Uint8List payload(int size) => Uint8List.fromList(List.generate(size, (i) => (i * 7 + 3) % 251 + 1));

Future<(int, Map<String, String>, List<int>)> get(Uri uri, {String method = 'GET', String? range, String? path}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, path == null ? uri : uri.replace(path: path));
    if (range != null) request.headers.set(HttpHeaders.rangeHeader, range);
    final response = await request.close();
    final body = await response.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    final headers = <String, String>{};
    response.headers.forEach((k, v) => headers[k] = v.join(','));
    return (response.statusCode, headers, body);
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('range parser', () {
    const size = 1000;
    final cases = <String, (int, int)?>{
      'bytes=0-0': (0, 0),
      'bytes=0-999': (0, 999),
      'bytes=10-': (10, 999),
      'bytes=990-5000': (990, 999),
      'bytes=-1': (999, 999),
      'bytes=-5000': (0, 999),
      ' bytes=5-6 ': (5, 6),
      'bytes=999-': (999, 999),
      // Refused: unsatisfiable, malformed, multiple ranges, other units, overflow.
      'bytes=1000-': null,
      'bytes=6-5': null,
      'bytes=-0': null,
      'bytes=-': null,
      'bytes=0-1,5-6': null,
      'bytes = 0-1': null,
      'Bytes=0-1': null,
      'items=0-1': null,
      'bytes=+1-2': null,
      'bytes=0x10-20': null,
      'bytes=-1-2': null,
      'bytes=99999999999999999999999999-': null,
      'bytes=0-99999999999999999999999999': null,
      '': null,
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      test('"$key" → $value', () => expect(MediaServer.parseByteRange(key, size), value));
    }
    test('empty resource satisfies no range', () {
      expect(MediaServer.parseByteRange('bytes=0-', 0), isNull);
      expect(MediaServer.parseByteRange('bytes=-1', 0), isNull);
    });
  });

  group('serving', () {
    test('address: loopback only, unguessable, one per file', () async {
      final a = await server.serveBytes(payload(10), 'HolidayPassport.mp4');
      final b = await server.serveBytes(payload(10), 'b.mp4');
      expect(a.uri.host, '127.0.0.1');
      final token = a.uri.pathSegments.first;
      expect(token, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(b.uri.pathSegments.first, isNot(token));
      expect(a.uri.path, endsWith('/media.mp4'));
      expect(a.uri.toString(), isNot(contains('Holiday')), reason: 'the file name must not be in the address');
      await a.close();
      await b.close();
    });

    test('whole file, ranges, HEAD and refusals', () async {
      final data = payload(300000);
      final copy = Uint8List.fromList(data);
      final source = await server.serveBytes(data, 'clip.mp4');
      final (status, headers, body) = await get(source.uri);
      expect(status, 200);
      expect(body, copy);
      expect(headers['cache-control'], 'no-store');
      expect(headers['accept-ranges'], 'bytes');
      expect(headers['content-type'], 'video/mp4');
      expect(headers['connection'], 'close', reason: 'protected media keeps no connection alive');

      final partial = await get(source.uri, range: 'bytes=70000-70009');
      expect(partial.$1, 206);
      expect(partial.$2['content-range'], 'bytes 70000-70009/300000');
      expect(partial.$3, copy.sublist(70000, 70010));

      final tail = await get(source.uri, range: 'bytes=-5');
      expect(tail.$3, copy.sublist(299995));

      final bad = await get(source.uri, range: 'bytes=0-1,4-5');
      expect(bad.$1, 416);
      expect(bad.$2['content-range'], 'bytes */300000');
      expect(bad.$3, isEmpty);

      final head = await get(source.uri, method: 'HEAD');
      expect(head.$1, 200);
      expect(head.$3, isEmpty);

      for (final method in ['POST', 'PUT', 'DELETE', 'OPTIONS']) {
        expect((await get(source.uri, method: method)).$1, 404, reason: method);
      }
      final token = source.uri.pathSegments.first;
      for (final path in ['/', '/$token', '/$token/', '/$token/x', '/${token}0/media.mp4', '/$token/media.mp4/extra',
          '/${'0' * 32}/media.mp4', '/$token/../$token/media.mp4x/']) {
        expect((await get(source.uri, path: path)).$1, 404, reason: path);
      }
      await source.close();
      expect((await get(source.uri)).$1, 404, reason: 'closed source must be gone');
      expect(data.every((b) => b == 0), isTrue, reason: 'buffer wiped on close');
    });

    test('empty file: 200 with no body, any range 416', () async {
      final source = await server.serveBytes(Uint8List(0), 'e.mp3');
      expect((await get(source.uri)).$1, 200);
      final r = await get(source.uri, range: 'bytes=0-');
      expect(r.$1, 416);
      expect(r.$2['content-range'], 'bytes */0');
      await source.close();
    });

    test('Quick Lock revokes protected media and wipes its buffer; other media stays', () async {
      final secret = payload(4096);
      final open = payload(4096);
      final protectedSource = await server.serveBytes(secret, 'secret.mp4');
      final plainSource = await server.serveBytes(open, 'plain.mp4', protected: false);
      expect((await get(protectedSource.uri)).$1, 200);
      revokeProtectedMedia();
      expect((await get(protectedSource.uri)).$1, 404);
      expect(secret.every((b) => b == 0), isTrue, reason: 'protected buffer wiped at lock');
      final plain = await get(plainSource.uri);
      expect(plain.$1, 200);
      expect(plain.$3, payload(4096));
      await plainSource.close();
      await protectedSource.close();
    });

    Future<(int, int, bool)> lockDuringDownload(Duration wait) async {
      const size = 32 << 20;
      final data = payload(size);
      final source = await server.serveBytes(data, 'long.mp4');
      final client = HttpClient();
      final response = await (await client.getUrl(source.uri)).close();
      var received = 0;
      var lockedAt = -1;
      final done = Completer<void>();
      response.listen((chunk) {
        received += chunk.length;
        if (lockedAt < 0 && received >= 256 * 1024) {
          lockedAt = received;
          revokeProtectedMedia();
        }
      }, onError: (_) { if (!done.isCompleted) done.complete(); }, onDone: () { if (!done.isCompleted) done.complete(); }, cancelOnError: true);
      var ended = true;
      await done.future.timeout(wait, onTimeout: () => ended = false);
      client.close(force: true);
      expect(data.every((b) => b == 0), isTrue, reason: 'buffer wiped at lock');
      await source.close();
      return (lockedAt, received, ended);
    }

    test('a download in progress gets no more data after the lock', () async {
      final (lockedAt, received, _) = await lockDuringDownload(const Duration(seconds: 3));
      expect(lockedAt, greaterThan(0));
      // At most what was already handed to the socket (one 64 KiB chunk plus the socket buffers).
      expect(received - lockedAt, lessThan(1 << 20), reason: 'data kept flowing after the lock');
    });

    test('the cut-off connection is closed', () async {
      final (_, _, ended) = await lockDuringDownload(const Duration(seconds: 3));
      expect(ended, isTrue, reason: 'the player is left waiting on an open connection');
    });

    test('at most 8 parallel requests per file', () async {
      final data = payload(64 << 20);
      final source = await server.serveBytes(data, 'big.mp4');
      final clients = <HttpClient>[];
      final responses = <HttpClientResponse>[];
      for (var i = 0; i < 8; i++) {
        final c = HttpClient();
        clients.add(c);
        responses.add(await (await c.getUrl(source.uri)).close());
      }
      // Eight readers that read nothing hold their slots (the server waits on flush).
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final ninth = await get(source.uri, range: 'bytes=0-0');
      expect(ninth.$1, 429);
      for (final c in clients) { c.close(force: true); }
      await source.close();
    });

    test('not reachable on other interfaces', () async {
      final source = await server.serveBytes(payload(16), 'x.mp4');
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final outside = [for (final i in interfaces) for (final a in i.addresses) if (!a.isLoopback) a];
      for (final address in outside) {
        await expectLater(Socket.connect(address, source.uri.port, timeout: const Duration(seconds: 2)), throwsA(isA<SocketException>()),
            reason: '${address.address} must not reach the media server');
      }
      await source.close();
    });
  });
}

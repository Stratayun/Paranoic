// Own server UI & LiveCore behavior: server places in Files, custom TLS certificate
// TOFU confirmation, MitM block warning on certificate mismatch, and ask-every-time password flow.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/tools/live_servers.dart'
    show connectSavedServer, showCertMismatchSheet, showCustomCertConfirmSheet;
import 'package:paranoic/services/core_services.dart';

class _ServerServices implements CoreServices {
  _ServerServices({this.throwMismatch = false});
  bool throwMismatch;
  bool connected = false;
  String? receivedSecret;

  @override
  Future<List<PlaceInfo>> places() async => [
        const PlaceInfo('phone', 'Внутренняя память', writable: true, removable: true),
        if (connected) const PlaceInfo('srv-1', 'home.local', writable: true, removable: true),
        const PlaceInfo('own', 'Paranoic', writable: true, removable: false),
      ];

  @override
  Future<String?> placeRoot(String placeId) async => placeId == 'srv-1' ? null : '/data/$placeId';

  @override
  Future<List<SavedServerInfo>> savedServers() async => [
        SavedServerInfo(
          id: 'srv-1',
          label: 'home.local',
          url: 'https://home.local/',
          user: 'me',
          connected: connected,
          rememberPassword: false,
          pinnedCert: 'AA:BB:CC:DD',
        ),
      ];

  @override
  Future<PlaceInfo> connectServer(String placeId, {Uint8List? secret}) async {
    if (throwMismatch) throw const CertMismatch();
    if (secret == null || secret.isEmpty) throw const PasswordNeeded();
    receivedSecret = String.fromCharCodes(secret);
    connected = true;
    return const PlaceInfo('srv-1', 'home.local', writable: true, removable: true);
  }

  @override
  Future<ServerCertInfo> probeServerCert(String url) async => const ServerCertInfo(
        host: 'home.local',
        port: 443,
        sha256Hex: '1111111111111111111111111111111111111111111111111111111111111111',
        sha256Colon: '11:22:33:44',
        trustedByCa: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('LiveCore separates connected and disconnected servers and uses cloud icon', () async {
    final services = _ServerServices();
    final core = LiveCore(services);
    await core.reloadPlaces();

    expect(core.isServerPlace('srv-1'), isTrue);
    expect(core.disconnectedServers.map((s) => s.id), ['srv-1']);
    expect(core.places.any((p) => p.id == 'srv-1'), isFalse);

    services.connected = true;
    await core.reloadPlaces();
    expect(core.disconnectedServers, isEmpty);
    final srv = core.places.firstWhere((p) => p.id == 'srv-1');
    expect(srv.icon, 'cloud');
    expect(srv.detail, t.cloudConnectedInFiles);
  });

  testWidgets('showCustomCertConfirmSheet shows SHA-256 fingerprint and respects Cancel / Trust', (tester) async {
    const cert = ServerCertInfo(
      host: 'nas.home',
      port: 8443,
      sha256Hex: 'aabbccdd',
      sha256Colon: 'AA:BB:CC:DD',
      trustedByCa: false,
    );
    bool? decision;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => decision = await showCustomCertConfirmSheet(context, cert),
            child: const Text('probe'),
          ),
        ),
      )),
    ));

    await tester.tap(find.text('probe'));
    await tester.pumpAndSettle();
    expect(find.text(t.cloudCertCustomTitle), findsOneWidget);
    expect(find.text('AA:BB:CC:DD'), findsOneWidget);
    await tester.tap(find.text(t.commonCancel));
    await tester.pumpAndSettle();
    expect(decision, isFalse);

    await tester.tap(find.text('probe'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.cloudCertTrustButton));
    await tester.pumpAndSettle();
    expect(decision, isTrue);
  });

  testWidgets('showCertMismatchSheet shows both fingerprints and blocks connection', (tester) async {
    var forgot = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => showCertMismatchSheet(
              context,
              label: 'home.local',
              expected: 'AA:BB:CC:DD',
              actual: '11:22:33:44',
              onForget: () => forgot = true,
            ),
            child: const Text('warn'),
          ),
        ),
      )),
    ));

    await tester.tap(find.text('warn'));
    await tester.pumpAndSettle();
    expect(find.text(t.cloudCertMismatchTitle), findsOneWidget);
    expect(find.text('AA:BB:CC:DD'), findsOneWidget);
    expect(find.text('11:22:33:44'), findsOneWidget);
    await tester.tap(find.text(t.cloudForgetServer));
    await tester.pumpAndSettle();
    expect(forgot, isTrue);
  });

  testWidgets('connectSavedServer asks password for ephemeral server and blocks on CertMismatch', (tester) async {
    final services = _ServerServices(throwMismatch: true);
    final core = LiveCore(services);
    await core.reloadPlaces();
    final server = core.disconnectedServers.single;
    bool? ok;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => ok = await connectSavedServer(context, core, server, (_) {}),
            child: const Text('connect'),
          ),
        ),
      )),
    ));

    // When cert mismatches, password prompt submits, core throws CertMismatch, MitM warning appears.
    await tester.tap(find.text('connect'));
    await tester.pumpAndSettle();
    expect(find.text(t.cloudEnterPasswordTitle), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'my-server-pass');
    await tester.tap(find.text(t.commonConnect));
    await tester.pumpAndSettle();
    expect(find.text(t.cloudCertMismatchTitle), findsOneWidget);
    expect(find.text('AA:BB:CC:DD'), findsOneWidget);
    expect(find.text('11:22:33:44'), findsOneWidget);
    await tester.tap(find.text(t.commonClose));
    await tester.pumpAndSettle();
    expect(ok, isFalse);

    // When cert matches, password connects and adds server to places.
    services.throwMismatch = false;
    await tester.tap(find.text('connect'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'my-server-pass');
    await tester.tap(find.text(t.commonConnect));
    await tester.pumpAndSettle();
    expect(ok, isTrue);
    expect(services.receivedSecret, 'my-server-pass');
    expect(core.places.any((p) => p.id == 'srv-1'), isTrue);
  });
}

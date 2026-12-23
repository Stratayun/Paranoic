import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/bridge/api/model.dart';
import 'package:paranoic/bridge/api/vaults.dart' show VaultFormat;
import 'package:paranoic/bridge/frb_generated.dart';
import 'package:paranoic/platform/core_vaults.dart';

/// The core's vault calls, in memory: which files are inside and what was asked to lock.
class _Api implements RustLibApi {
  final inside = <String>[];
  final batches = <int>[];
  final locked = <String>[];
  final keptOpen = <List<String>>[];
  final refused = <String>{};
  bool stop = false;
  Completer<void>? gate;

  @override
  Future<String> crateApiVaultsVaultOpenAt({required Spot root, required VaultFormat format, required List<int> password}) async =>
      format == VaultFormat.cryptomator ? 'c:h' : 'h-${root.path}';

  @override
  Future<BigInt> crateApiVaultsVaultAddBatch({required String handle, required List<String> path, required List<Spot> sources}) async {
    await gate?.future;
    if (stop) throw CoreError.cancelled;
    if (locked.contains(handle)) throw CoreError.locked;
    batches.add(sources.length);
    if (sources.any((s) => refused.contains(s.path))) throw CoreError.conflict;
    inside.addAll(sources.map((s) => s.path));
    return BigInt.from(sources.length);
  }

  @override
  Future<(BigInt, BigInt)?> crateApiVaultsVaultWork({required String handle}) async => null;
  @override
  Future<void> crateApiVaultsVaultWorkStop({required String handle}) async => stop = true;
  @override
  Future<void> crateApiVaultsVaultLock({required String handle}) async => locked.add(handle);
  @override
  Future<void> crateApiVaultsLockAllExcept({required List<String> writing}) async => keptOpen.add(writing);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Api api;
  late CoreVaults vaults;
  var mocked = false;

  Future<int> open(String path, {bool cryptomator = false}) async {
    final token = vaults.vaultBegin();
    await vaults.vaultUnlockAt(token, 'phone', path, Uint8List(0), cryptomator: cryptomator);
    return token;
  }

  List<(String, String)> files(int count) => [for (var i = 0; i < count; i++) ('phone', '$i.jpg')];

  setUp(() {
    if (mocked) RustLib.dispose();
    api = _Api();
    RustLib.initMock(api: api);
    mocked = true;
    vaults = CoreVaults();
  });

  test('one refused file does not keep the others out, and the result names it', () async {
    api.refused.add('5.jpg');
    final token = await open('A');
    final result = await vaults.addMany(token, 'A', const [], files(40));
    expect(result.code, isNull);
    expect(result.failed, [('phone', '5.jpg')]);
    expect(result.added.length, 39);
    expect(api.inside.toSet().length, 39);
    expect(api.inside.length, 39, reason: 'no file is added twice');
    expect(vaults.works.value, isEmpty);
  });

  test('Cryptomator is fed one file at a time, so the count stays exact', () async {
    final token = await open('C', cryptomator: true);
    await vaults.addMany(token, 'C', const [], files(3));
    expect(api.batches, [1, 1, 1]);
  });

  test('stopping reports exactly what is inside', () async {
    final token = await open('A');
    api.gate = Completer();
    final running = vaults.addMany(token, 'A', const [], files(40));
    await vaults.stopWork(token);
    api.gate!.complete();
    final result = await running;
    expect(result.code, 'cancelled');
    expect(result.added, isEmpty);
    expect(api.inside, isEmpty);
  });

  test('closing the folder or auto-lock waits for the running add, then locks it', () async {
    final busy = await open('Busy');
    await open('Idle');
    api.gate = Completer();
    final running = vaults.addMany(busy, 'Busy', const [], files(40));
    expect(vaults.works.value.single.total, 40);
    expect(await vaults.lockAllButWriting(), isTrue);
    expect(api.keptOpen, [['h-Busy']]);
    expect(vaults.openCount.value, 1);
    await vaults.vaultLock(busy); // its screen closes
    expect(api.locked, isEmpty, reason: 'still writing');
    api.gate!.complete();
    expect((await running).added.length, 40);
    expect(api.locked, ['h-Busy']);
    expect(vaults.openCount.value, 0);
  });

  test('with nothing being written auto-lock locks everything as before', () async {
    await open('A');
    expect(await vaults.lockAllButWriting(), isFalse);
    expect(api.keptOpen, isEmpty);
  });
}

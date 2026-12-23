import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart';

import 'package:paranoic/bridge/api/documents.dart' as docs;
import 'package:paranoic/bridge/api/media.dart' as media;
import 'package:paranoic/bridge/api/model.dart' as m;
import 'package:paranoic/bridge/api/vaults.dart' as vaults;
import 'package:paranoic/features/viewers/live_viewers.dart' show LiveFile;
import 'package:paranoic/platform/secure_models.dart';
import 'package:paranoic/services/app_start.dart' show runWithoutHideLock;
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/services/media_server.dart';
import 'package:paranoic/design/l10n.dart';

/// Encrypted folders over the shared Rust bridge, in the shapes the vault screens use.
/// A batch of files being encrypted into an open vault.
class VaultWork {
  VaultWork(this.token, this.name, this.total);
  final int token;
  final String name;
  final int total;
  int done = 0;
  double progress = 0;
  bool stopping = false;
}

/// What an add did: the files that are in the vault now, those it refused, and what stopped it, if anything
/// (`cancelled`, `locked`, `no_space`, `attention`).
class VaultAddResult {
  const VaultAddResult(this.added, this.failed, {this.code});
  final List<(String placeId, String relPath)> added, failed;
  final String? code;
}

/// The same code runs on Android, Windows and Linux; keys stay in Rust and in the platform key store.
class CoreVaults {
  /// Set once the core has started.
  static CoreVaults? instance;

  final _picked = <int, (String, Uint8List)>{};
  var _nextToken = 1;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on m.CoreError catch (error) {
      throw PlatformException(code: _code(error));
    }
  }

  static String _code(m.CoreError e) => switch (e) {
        m.CoreError.wrongPassword => 'wrong_password',
        m.CoreError.weakPassword => 'weak_password',
        m.CoreError.reusedPassword => 'reused_password',
        m.CoreError.rateLimited => 'rate_limited',
        m.CoreError.locked || m.CoreError.notSetUp => 'locked',
        m.CoreError.deviceKey => 'device_key',
        m.CoreError.limit => 'limit',
        m.CoreError.invalid => 'invalid_name',
        m.CoreError.conflict => 'already_exists',
        m.CoreError.damaged => 'damaged',
        m.CoreError.denied => 'denied',
        m.CoreError.unsupported => 'unsupported',
        m.CoreError.attention => 'attention',
        m.CoreError.noSpace => 'no_space',
        m.CoreError.notStarted => 'native_unavailable',
        m.CoreError.cancelled => 'cancelled',
        _ => 'notes_unavailable',
      };

  /// The system file picker; up to 15 MiB, read once into memory and wiped after attaching.
  Future<AndroidPickedFile?> pick() async {
    final file = await runWithoutHideLock(() => openFile());
    if (file == null) return null;
    if (await file.length() > 15 * 1024 * 1024) throw PlatformException(code: 'file_limit');
    final token = _nextToken++;
    _picked[token] = (file.name, await file.readAsBytes());
    return AndroidPickedFile(token: token, name: file.name);
  }

  void discard(int fileToken) {
    final picked = _picked.remove(fileToken);
    picked?.$2.fillRange(0, picked.$2.length, 0);
  }

  // ------------------------------------------------------------------ vaults

  /// Open vaults by the screen's token: the core's handle once unlocked.
  final _vaults = <int, String?>{};

  /// How many vaults are open now (the shade notice follows it).
  final openCount = ValueNotifier<int>(0);
  void _recount() => openCount.value = _vaults.values.where((h) => h != null).length;

  // ------------------------------------------------------------ files being added

  /// Batches being encrypted into open vaults now, for the tasks panel and the system shade.
  final works = ValueNotifier<List<VaultWork>>(const []);

  /// Vaults to lock as soon as their batch ends: their screen was closed or the app locked itself meanwhile.
  final _lockAfterWork = <int>{};

  bool _writing(int token) => works.value.any((w) => w.token == token);

  /// Auto-lock while files are being added: everything closes now except the vaults being written, and those
  /// close when their batch ends. Returns false when nothing is being written (then lock everything).
  Future<bool> lockAllButWriting() async {
    final writing = {for (final w in works.value) w.token}.where((token) => _vaults[token] != null).toSet();
    if (writing.isEmpty) return false;
    _lockAfterWork.addAll(writing);
    final handles = [for (final token in writing) _vaults[token]!];
    _vaults.removeWhere((token, _) => !writing.contains(token));
    _exports.clear();
    _recount();
    await vaults.lockAllExcept(writing: handles);
    return true;
  }

  /// Stops a batch: files already added stay, the unfinished one leaves nothing behind.
  Future<void> stopWork(int token) async {
    final work = works.value.where((w) => w.token == token).firstOrNull;
    final handle = _vaults[token];
    if (work == null || handle == null) return;
    work.stopping = true;
    try { await vaults.vaultWorkStop(handle: handle); } on m.CoreError catch (_) {}
  }

  /// Encrypts [sources] into the open vault, a few at a time, and says exactly which of them got in.
  /// Never throws: what stopped it is in the result.
  Future<VaultAddResult> addMany(int token, String name, List<String> path, List<(String placeId, String relPath)> sources) async {
    final added = <(String, String)>[];
    final failed = <(String, String)>[];
    final handle = _vaults[token];
    if (handle == null) return VaultAddResult(added, failed, code: 'locked');
    final work = VaultWork(token, name, sources.length);
    works.value = [...works.value, work];
    void show() => works.value = [...works.value];
    String? code;
    var inBatch = 0;
    final poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      try {
        final now = await vaults.vaultWork(handle: handle);
        if (now == null || !works.value.contains(work)) return;
        final part = now.$2 == BigInt.zero ? 0.0 : now.$1.toDouble() / now.$2.toDouble();
        work.progress = ((work.done + part * inBatch) / work.total).clamp(work.progress, 1.0);
        show();
      } on m.CoreError catch (_) {}
    });
    // Paranoic publishes a batch as one step; Cryptomator adds file by file, so there the count stays exact with one.
    // The mark is `CM` in the core's vaults.rs.
    final batch = handle.startsWith('c:') ? 1 : 32;
    Future<void> put(List<(String, String)> part) async {
      inBatch = part.length;
      await vaults.vaultAddBatch(handle: handle, path: path, sources: [for (final (place, rel) in part) m.Spot(placeId: place, path: rel)]);
      added.addAll(part);
    }
    try {
      for (var i = 0; i < sources.length && code == null; i += batch) {
        final part = sources.sublist(i, i + batch > sources.length ? sources.length : i + batch);
        // One file the vault refuses (the name is taken, the source changed) must not keep the rest out.
        final tries = [part, if (part.length > 1) for (final one in part) [one]];
        for (final (index, attempt) in tries.indexed) {
          if (work.stopping) code = 'cancelled';
          if (code != null) break;
          try {
            await put(attempt);
            if (index == 0) break;
          } on m.CoreError catch (e) {
            if (e case m.CoreError.cancelled || m.CoreError.locked || m.CoreError.noSpace || m.CoreError.attention) {
              code = e == m.CoreError.cancelled ? 'cancelled' : _code(e);
            } else if (attempt.length == 1) {
              failed.add(attempt.single);
            }
          }
        }
        work.done = added.length + failed.length;
        work.progress = work.done / work.total;
        show();
      }
    } finally {
      poll.cancel();
      works.value = [for (final w in works.value) if (w != work) w];
      if (_lockAfterWork.contains(token) && !_writing(token)) {
        _lockAfterWork.remove(token);
        await vaultLock(token);
      }
    }
    return VaultAddResult(added, failed, code: code);
  }

  /// After a lock of everything the core has dropped every handle: none of them is open any more.
  void forgetAll() {
    for (final picked in _picked.values) {
      picked.$2.fillRange(0, picked.$2.length, 0);
    }
    _picked.clear();
    _exports.clear();
    _vaults.clear();
    _lockAfterWork.clear();
    _recount();
  }
  final _exports = <int, String>{};

  String _handle(int token) => _vaults[token] ?? (throw PlatformException(code: 'locked'));

  Future<List<String>> vaultNames() => _guard(() => vaults.vaultNames());

  Future<List<({String placeId, String path, String name, bool cryptomator})>> vaultProbe(String placeId, String path) => _guard(() async {
        final found = await vaults.vaultProbe(folder: m.Spot(placeId: placeId, path: path));
        return [
          for (final v in found)
            (
              placeId: v.root.placeId,
              path: v.root.path,
              name: v.name,
              cryptomator: v.format == vaults.VaultFormat.cryptomator,
            ),
        ];
      });

  int vaultBegin() {
    final token = _nextToken++;
    _vaults[token] = null;
    return token;
  }

  Future<void> vaultUnlock(int token, String name, Uint8List password, {required bool create}) => _guard(() async {
        _vaults[token] = await vaults.vaultOpenNamed(name: name, password: password, create: create);
        _recount();
      });

  /// A vault in any folder of the places (Paranoic or Cryptomator).
  Future<void> vaultUnlockAt(int token, String placeId, String path, Uint8List password, {required bool cryptomator}) => _guard(() async {
        _vaults[token] = await vaults.vaultOpenAt(root: m.Spot(placeId: placeId, path: path),
            format: cryptomator ? vaults.VaultFormat.cryptomator : vaults.VaultFormat.paranoic, password: password);
        _recount();
      });

  /// Non-null when opening this Paranoic vault requires unusually high KDF memory/time and needs approval.
  Future<AndroidVaultCost?> vaultCost(String placeId, String path) => _guard(() async {
        final cost = await vaults.vaultCost(root: m.Spot(placeId: placeId, path: path));
        if (cost == null) return null;
        return AndroidVaultCost(
          memoryKib: cost.memoryKib,
          iterations: cost.iterations,
          lanes: cost.lanes,
          headerHash: cost.headerHash,
        );
      });

  /// Header inspection (requiresKey + deviceBound + optional high KDF cost) without running Argon2id.
  Future<AndroidVaultInfo> vaultInfo(String placeId, String path) => _guard(() async {
        final info = await vaults.vaultInfo(root: m.Spot(placeId: placeId, path: path));
        return AndroidVaultInfo(
          requiresKey: info.requiresKey,
          deviceBound: info.deviceBound,
          cost: info.cost == null
              ? null
              : AndroidVaultCost(
                  memoryKib: info.cost!.memoryKib,
                  iterations: info.cost!.iterations,
                  lanes: info.cost!.lanes,
                  headerHash: info.cost!.headerHash,
                ),
        );
      });

  Future<bool> vaultDeviceBindingAvailable() => _guard(() => vaults.vaultDeviceBindingAvailable());

  /// Opens a high-cost Paranoic vault after the owner confirmed the exact [headerHash] returned by [vaultCost].
  Future<void> vaultUnlockConfirmed(int token, String placeId, String path, Uint8List password, String headerHash) => _guard(() async {
        _vaults[token] = await vaults.vaultOpenConfirmed(
          root: m.Spot(placeId: placeId, path: path),
          password: password,
          headerHash: headerHash,
        );
        _recount();
      });

  static vaults.KdfProfile? _kdf(AndroidKdfProfile? profile) => switch (profile) {
        null => null,
        AndroidKdfProfile.standard => vaults.KdfProfile.standard,
        AndroidKdfProfile.strong => vaults.KdfProfile.strong,
      };

  /// Creates a Paranoic (v1 or v2 key+password) or Cryptomator vault in [placeId]/[parent] (or app's «Хранилища» if [placeId] is null).
  /// Returns the mandatory recovery key text when [deviceBind] is true.
  Future<String?> vaultCreateWithKey(
    int token,
    String? placeId,
    String parent,
    String name,
    Uint8List password, {
    required bool cryptomator,
    Uint8List? keyBytes,
    AndroidKdfProfile? kdfProfile,
    bool deviceBind = false,
  }) =>
      _guard(() async {
        final created = await vaults.vaultCreateWithKey(
          parent: placeId == null ? null : m.Spot(placeId: placeId, path: parent),
          name: name,
          format: cryptomator ? vaults.VaultFormat.cryptomator : vaults.VaultFormat.paranoic,
          password: password,
          key: keyBytes,
          kdf: _kdf(kdfProfile),
          deviceBind: deviceBind,
        );
        _vaults[token] = created.handle;
        _recount();
        return created.recoveryKey;
      });

  /// Opens a Paranoic (v1 or v2 key+password) or Cryptomator vault with optional key and confirmed header hash.
  Future<void> vaultUnlockWithKey(
    int token,
    String placeId,
    String path,
    Uint8List password, {
    required bool cryptomator,
    Uint8List? keyBytes,
    String? headerHash,
  }) =>
      _guard(() async {
        _vaults[token] = await vaults.vaultOpenWithKey(
          root: m.Spot(placeId: placeId, path: path),
          format: cryptomator ? vaults.VaultFormat.cryptomator : vaults.VaultFormat.paranoic,
          password: password,
          key: keyBytes,
          headerHash: headerHash,
        );
        _recount();
      });

  /// Verifies Paranoic vault credentials and stashes its 32-byte slot KEK inside Rust's JNI handoff
  ///. Returns only an opaque one-shot token — Dart never sees KEK bytes.
  Future<String> vaultPrepareBioKek(
    String placeId,
    String path,
    Uint8List password, {
    Uint8List? keyBytes,
    String? headerHash,
  }) =>
      _guard(() => vaults.vaultPrepareBioKek(
            root: m.Spot(placeId: placeId, path: path),
            password: password,
            key: keyBytes,
            headerHash: headerHash,
          ));

  /// Opens a Paranoic vault instantaneously using the one-shot token stashed via JNI by Kotlin.
  Future<void> vaultUnlockWithBioToken(int token, String placeId, String path, String bioToken) => _guard(() async {
        _vaults[token] = await vaults.vaultOpenWithBioToken(
          root: m.Spot(placeId: placeId, path: path),
          token: bioToken,
        );
        _recount();
      });

  Future<void> vaultDiscardBioToken(String bioToken) async {
    try { await vaults.vaultDiscardBioToken(token: bioToken); } catch (_) {}
  }

  // ------------------------------------------------------------------ keys & standalone .paranoic files

  Future<AndroidGeneratedKey> generateKey() => _guard(() async {
        final k = await vaults.keyGenerate();
        return AndroidGeneratedKey(text: k.text, size: k.size, modules: k.modules);
      });

  Future<bool> validateKey(Uint8List raw) => _guard(() => vaults.keyValidate(raw: raw));

  Future<String> generateSecret({required bool passphrase}) =>
      _guard(() => vaults.generateSecret(passphrase: passphrase));

  Future<AndroidVaultInfo> fileInfo(String placeId, String path) => _guard(() async {
        final info = await vaults.fileInfo(at: m.Spot(placeId: placeId, path: path));
        return AndroidVaultInfo(
          requiresKey: info.requiresKey,
          deviceBound: info.deviceBound,
          cost: info.cost == null
              ? null
              : AndroidVaultCost(
                  memoryKib: info.cost!.memoryKib,
                  iterations: info.cost!.iterations,
                  lanes: info.cost!.lanes,
                  headerHash: info.cost!.headerHash,
                ),
        );
      });

  Future<AndroidEncryptedFileResult> fileEncrypt(
    String placeId,
    String path,
    Uint8List password, {
    Uint8List? keyBytes,
    required bool deleteOriginal,
    AndroidKdfProfile? kdfProfile,
    bool hideName = false,
  }) =>
      _guard(() async {
        final r = await vaults.fileEncrypt(
          source: m.Spot(placeId: placeId, path: path),
          password: password,
          key: keyBytes,
          deleteOriginal: deleteOriginal,
          kdf: _kdf(kdfProfile),
          hideName: hideName,
        );
        return AndroidEncryptedFileResult(
          outputPath: r.outputPath,
          originalDeleted: r.originalDeleted,
          bytes: r.bytes.toInt(),
        );
      });

  Future<AndroidOpenedFile> fileOpen(
    String placeId,
    String path,
    Uint8List password, {
    Uint8List? keyBytes,
    String? headerHash,
  }) =>
      _guard(() async {
        final f = await vaults.fileOpen(
          at: m.Spot(placeId: placeId, path: path),
          password: password,
          key: keyBytes,
          headerHash: headerHash,
        );
        return AndroidOpenedFile(
          handle: f.handle,
          name: f.name,
          size: f.size.toInt(),
          modifiedMs: f.modifiedMs.toInt(),
        );
      });

  Future<Uint8List> openedFileRead(String handle, String name) =>
      _guard(() => vaults.vaultRead(handle: handle, path: const [], name: name));

  LiveFile openedFileAsLive(String handle, String name) => _VaultFile(handle, const [], name);

  Future<List<ArchiveEntryInfo>> openedFileArchiveList(String handle, String name) => _guard(() async {
        return [
          for (final e in await docs.archiveList(at: m.Spot(placeId: 'vault:$handle', path: name), password: Uint8List(0)))
            ArchiveEntryInfo(e.path, folder: e.folder, size: e.size.toInt(), encrypted: e.encrypted, weak: e.weak),
        ];
      });

  Future<void> fileExport(String handle, String targetPlaceId, String targetParent, {String? name}) =>
      _guard(() => vaults.fileExport(handle: handle, targetParent: m.Spot(placeId: targetPlaceId, path: targetParent), name: name));

  Future<void> openedFileClose(String handle) async {
    try { await vaults.vaultLock(handle: handle); } on m.CoreError catch (_) {}
  }

  Future<void> vaultCreateAt(int token, String placeId, String parent, String name, Uint8List password, {required bool cryptomator}) =>
      _guard(() async {
        _vaults[token] = await vaults.vaultCreateAt(parent: m.Spot(placeId: placeId, path: parent), name: name,
            format: cryptomator ? vaults.VaultFormat.cryptomator : vaults.VaultFormat.paranoic, password: password);
        _recount();
      });

  Future<void> vaultRecoverAt(int token, String placeId, String path, Uint8List recovery, Uint8List password) => _guard(() async {
        _vaults[token] = await vaults.vaultRecoverAt(root: m.Spot(placeId: placeId, path: path), recovery: recovery, newPassword: password);
        _recount();
      });

  /// Opens a vault with its recovery key and sets the new password in the same step.
  Future<void> vaultRecover(int token, String name, Uint8List recovery, Uint8List password) => _guard(() async {
        _vaults[token] = await vaults.vaultRecoverNamed(name: name, recovery: recovery, newPassword: password);
        _recount();
      });

  Future<void> vaultChangePassword(int token, Uint8List old, Uint8List fresh) =>
      _guard(() => vaults.vaultChangePassword(handle: _handle(token), old: old, new_: fresh));

  /// Full master-key rotation (Re-key) into a new folder, preserving hardware device-binding by default.
  Future<AndroidRotatedVault> vaultRotate(
    int token,
    String? parentPlaceId,
    String parentPath,
    String name,
    Uint8List newPassword, {
    Uint8List? newKeyBytes,
    AndroidKdfProfile? kdfProfile,
    bool? deviceBind,
    bool allowDowngrade = false,
  }) =>
      _guard(() async {
        final r = await vaults.vaultRotate(
          handle: _handle(token),
          parent: parentPlaceId == null ? null : m.Spot(placeId: parentPlaceId, path: parentPath),
          name: name,
          newPassword: newPassword,
          newKey: newKeyBytes,
          kdf: _kdf(kdfProfile),
          deviceBind: deviceBind,
          allowDowngrade: allowDowngrade,
        );
        return AndroidRotatedVault(
          cleanupId: r.cleanupId,
          recoveryKey: r.recoveryKey,
          deviceBound: r.deviceBound,
        );
      });

  /// Deletes the old source vault folder after a verified Re-key and drops its open handle.
  Future<void> vaultDeleteRotatedSource(int token, String cleanupId) => _guard(() async {
        final handle = _handle(token);
        await vaults.vaultDeleteRotatedSource(handle: handle, cleanupId: cleanupId);
        _vaults.remove(token);
        _recount();
      });

  /// A new recovery key to show and the groups (0-based) the owner types back; nothing is kept yet.
  Future<(String, String, List<int>)> vaultRecoveryPrepare(int token, Uint8List password) => _guard(() async {
        final d = await vaults.vaultRecoveryPrepare(handle: _handle(token), password: password);
        return (d.id, d.text, d.ask.toList());
      });

  Future<bool> vaultRecoveryCommit(String id, List<int> indices, List<String> answers) =>
      _guard(() => vaults.vaultRecoveryCommit(id: id, indices: Uint32List.fromList(indices), answers: answers));

  Future<void> vaultRecoveryDiscard(String id) => _guard(() => vaults.vaultRecoveryDiscard(id: id));

  Future<AndroidVaultListing> vaultList(int token, List<String> path) => _guard(() async {
        final listing = await vaults.vaultList(handle: _handle(token), path: path);
        return AndroidVaultListing(
            entries: [
              for (final e in listing.entries)
                AndroidVaultEntry(
                  name: e.name,
                  folder: e.folder,
                  size: e.size.toInt(),
                  modifiedMs: e.modifiedMs.toInt(),
                  lengthUnconfirmed: e.lengthUnconfirmed,
                ),
            ],
            damaged: listing.damaged.toInt());
      });

  Future<void> vaultAdd(int token, List<String> path, int fileToken) => _guard(() async {
        final picked = _picked.remove(fileToken);
        if (picked == null) throw PlatformException(code: 'file_unavailable');
        final (name, bytes) = picked;
        try {
          await vaults.vaultAddBytes(handle: _handle(token), path: path, name: name, data: bytes);
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      });

  /// Encrypts bytes directly into an open vault without closing it or launching a system picker.
  Future<void> vaultAddBytes(int token, List<String> path, String name, Uint8List bytes) => _guard(() async {
        try {
          await vaults.vaultAddBytes(handle: _handle(token), path: path, name: name, data: bytes);
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      });

  /// A file of an open vault for the viewers: photos, PDF, Office and media, decrypted in memory only.
  LiveFile vaultFile(int token, List<String> path, String name) => _VaultFile(_handle(token), path, name);

  /// Opens a text/Markdown file inside an open Paranoic or Cryptomator vault in memory (≤ 16 MiB).
  Future<({String text, String version})> vaultTextOpen(int token, List<String> path, String name) => _guard(() async {
        final doc = await vaults.vaultTextOpen(handle: _handle(token), path: path, name: name);
        return (text: doc.text, version: doc.version);
      });

  /// Atomically saves edited text directly over the exact encrypted object matching [version];
  /// throws [FileChanged] if the vault entry changed externally, returning the new version token on success.
  Future<String> vaultTextSave(int token, List<String> path, String name, String version, String text) async {
    try {
      return await vaults.vaultTextSave(handle: _handle(token), path: path, name: name, version: version, text: text);
    } on m.CoreError catch (error) {
      if (error == m.CoreError.changed) throw const FileChanged();
      throw PlatformException(code: _code(error));
    }
  }

  Future<void> deleteEntry(int token, List<String> path, AndroidVaultEntry entry) =>
      _guard(() => vaults.vaultDelete(handle: _handle(token), path: path, name: entry.name, folder: entry.folder));

  Future<void> renameEntry(int token, List<String> path, AndroidVaultEntry entry, String newName) =>
      _guard(() => vaults.vaultRename(handle: _handle(token), path: path, name: entry.name, newName: newName, folder: entry.folder));

  Future<void> moveEntry(int token, List<String> path, AndroidVaultEntry entry, List<String> target) =>
      _guard(() => vaults.vaultMove(handle: _handle(token), path: path, name: entry.name, target: target, folder: entry.folder));

  Future<void> vaultMkdir(int token, List<String> path, String name) =>
      _guard(() => vaults.vaultMkdir(handle: _handle(token), path: path, name: name));

  Future<Uint8List> vaultPreview(int token, List<String> path, String name) =>
      _guard(() => vaults.vaultRead(handle: _handle(token), path: path, name: name));

  /// Streams an entry from an open vault directly into a standalone `.paranoic` file in [targetPlaceId]/[targetParent].
  Future<AndroidEncryptedFileResult> vaultExportEncrypted(
    int token,
    List<String> path,
    String name,
    String targetPlaceId,
    String targetParent,
    Uint8List password, {
    Uint8List? keyBytes,
    AndroidKdfProfile? kdfProfile,
    bool hideName = false,
  }) =>
      _guard(() async {
        final r = await vaults.vaultExportEncrypted(
          handle: _handle(token),
          path: path,
          name: name,
          targetParent: m.Spot(placeId: targetPlaceId, path: targetParent),
          password: password,
          key: keyBytes,
          kdf: _kdf(kdfProfile),
          hideName: hideName,
        );
        return AndroidEncryptedFileResult(
          outputPath: r.outputPath,
          originalDeleted: r.originalDeleted,
          bytes: r.bytes.toInt(),
        );
      });

  /// Lists entries of a ZIP/7z file inside an open vault via the isolated Rust archive worker.
  Future<List<ArchiveEntryInfo>> vaultArchiveList(int token, List<String> path, String name) => _guard(() async {
        final full = [...path, name].join('/');
        return [
          for (final e in await docs.archiveList(at: m.Spot(placeId: 'vault:${_handle(token)}', path: full), password: Uint8List(0)))
            ArchiveEntryInfo(e.path, folder: e.folder, size: e.size.toInt(), encrypted: e.encrypted, weak: e.weak),
        ];
      });

  /// Streams a decrypted copy of a vault file straight to [targetPlaceId]/[targetParent] in Rust
  /// without loading plaintext into Dart memory or calling unimplemented Android `getSaveLocation` (C3).
  Future<void> vaultExportToSpot(
    int token,
    List<String> path,
    String name,
    String targetPlaceId,
    String targetParent,
  ) =>
      _guard(() => vaults.vaultExport(
            handle: _handle(token),
            path: path,
            name: name,
            targetParent: m.Spot(placeId: targetPlaceId, path: targetParent),
          ));

  /// Where an exported copy goes: chosen by the owner in the system save dialog.
  Future<AndroidPickedFile?> exportTarget(String name) async {
    final location = await runWithoutHideLock(() => getSaveLocation(suggestedName: name, confirmButtonText: t.vaultSaveCopy));
    if (location == null) return null;
    final token = _nextToken++;
    _exports[token] = location.path;
    return AndroidPickedFile(token: token, name: name);
  }

  /// Decrypts a vault file into the chosen place: an explicit action of the owner.
  Future<void> vaultExport(int token, List<String> path, String name, int exportToken) => _guard(() async {
        final target = _exports.remove(exportToken);
        if (target == null) throw PlatformException(code: 'export_failed');
        final bytes = await vaults.vaultRead(handle: _handle(token), path: path, name: name);
        try {
          await File(target).writeAsBytes(bytes, flush: true);
        } on FileSystemException {
          throw PlatformException(code: 'export_failed');
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      });

  Future<void> vaultLock(int token) async {
    if (_writing(token)) {
      _lockAfterWork.add(token);
      return;
    }
    final handle = _vaults.remove(token);
    _recount();
    if (handle != null) {
      try { await vaults.vaultLock(handle: handle); } on m.CoreError catch (_) {}
    }
  }
}

class _VaultFile extends LiveFile {
  const _VaultFile(this.handle, this.path, this.name);
  final String handle;
  final List<String> path;
  @override
  final String name;

  @override
  String get id => 'vault:$handle/${path.join('/')}/$name';
  @override
  Future<(int, Uint8List)?> head(int len) async {
    final s = await media.vaultStreamOpen(handle: handle, path: path, name: name);
    try {
      final size = s.size.toInt();
      return (size, await media.streamRead(id: s.id, offset: BigInt.zero, len: len < size ? len : size));
    } finally {
      await media.streamClose(id: s.id).catchError((_) {});
    }
  }
  @override
  Future<Uint8List> imagePng(int side) => docs.vaultImagePng(handle: handle, path: path, name: name, side: side);
  @override
  Future<(int, Uint8List)> pdfPage(int page, int width) async {
    final p = await docs.vaultPdfPage(handle: handle, path: path, name: name, page: page, width: width);
    return (p.pages, p.png);
  }
  @override
  Future<List<int>> pdfSearch(String query) async =>
      (await docs.vaultPdfSearch(handle: handle, path: path, name: name, query: query, start: 0)).pages.toList();
  @override
  Future<void> pdfClose() => docs.pdfClose();
  @override
  Future<OfficeDoc> officeOpen() async {
    final v = await docs.vaultOfficeOpen(handle: handle, path: path, name: name);
    return OfficeDoc(workbook: v.kind == 2, truncated: v.truncated,
        blocks: [
          for (final b in v.blocks)
            DocBlock(b.kind, heading: b.heading, list: b.list, rows: b.rows, image: b.image, description: b.description,
                runs: [for (final r in b.runs) (text: r.text, bold: r.bold, italic: r.italic, underline: r.underline)]),
        ],
        sheets: [for (final sh in v.sheets) (name: sh.name, rows: sh.rows)]);
  }
  @override
  Future<MediaSource> openMedia() async =>
      MediaServer.instance.serve(await media.vaultStreamOpen(handle: handle, path: path, name: name), name, protected: true);
}

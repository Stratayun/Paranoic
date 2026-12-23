import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:paranoic/platform/core_vaults.dart';
export 'package:paranoic/platform/core_vaults.dart' show VaultAddResult;
import 'package:paranoic/features/viewers/live_viewers.dart' show LiveFile;
import 'package:paranoic/platform/secure_models.dart';
import 'package:paranoic/services/core_services.dart' show ArchiveEntryInfo;

export 'package:paranoic/platform/secure_models.dart';

/// Encrypted folders as the screens see them. All of it runs in the Rust core (`CoreVaults`), the same on
/// every system where the core started; passwords leave Dart as bytes that are wiped after the call.
class Vaults {
  /// The core started, so vaults work.
  bool get available => CoreVaults.instance != null;

  static CoreVaults get _vaults => CoreVaults.instance ?? (throw PlatformException(code: 'native_unavailable'));

  Future<AndroidPickedFile?> pickSecureFile() => _vaults.pick();

  Future<void> discardSecureFile(int fileToken) async => _vaults.discard(fileToken);

  Future<AndroidPickedFile?> chooseVaultExport(String name) => _vaults.exportTarget(name);

  Future<void> exportVaultFile(int token, List<String> path, String name, int fileToken) => _vaults.vaultExport(token, path, name, fileToken);

  Future<List<String>> listVaults() => _vaults.vaultNames();

  Future<List<({String placeId, String path, String name, bool cryptomator})>> probeVaults(String placeId, String path) =>
      _vaults.vaultProbe(placeId, path);

  Future<int> beginVault() async => _vaults.vaultBegin();

  Future<void> unlockVault(int token, String name, String password, {required bool create}) =>
      _withPassword(password, (bytes) => _vaults.vaultUnlock(token, name, bytes, create: create));

  Future<void> unlockVaultAt(int token, String placeId, String path, String password, {required bool cryptomator}) =>
      _withPassword(password, (bytes) => _vaults.vaultUnlockAt(token, placeId, path, bytes, cryptomator: cryptomator));

  Future<AndroidVaultCost?> vaultCost(String placeId, String path) => _vaults.vaultCost(placeId, path);

  Future<AndroidVaultInfo> vaultInfo(String placeId, String path) => _vaults.vaultInfo(placeId, path);

  Future<bool> deviceBindingAvailable() async {
    if (!available) return false;
    try {
      return await _vaults.vaultDeviceBindingAvailable();
    } catch (_) {
      return false;
    }
  }

  Future<void> unlockVaultConfirmed(int token, String placeId, String path, String password, String headerHash) =>
      _withPassword(password, (bytes) => _vaults.vaultUnlockConfirmed(token, placeId, path, bytes, headerHash));

  Future<String?> createVaultWithKey(
    int token,
    String? placeId,
    String parent,
    String name,
    String password, {
    required bool cryptomator,
    String? keyText,
    AndroidKdfProfile? kdfProfile,
    bool deviceBind = false,
  }) async {
    String? recoveryKey;
    await _withPassword(
      password,
      (passBytes) => _withOptionalSecret(
        keyText,
        (keyBytes) async => recoveryKey = await _vaults.vaultCreateWithKey(
          token,
          placeId,
          parent,
          name,
          passBytes,
          cryptomator: cryptomator,
          keyBytes: keyBytes,
          kdfProfile: kdfProfile,
          deviceBind: deviceBind,
        ),
      ),
    );
    return recoveryKey;
  }

  Future<void> unlockVaultWithKey(
    int token,
    String placeId,
    String path,
    String password, {
    required bool cryptomator,
    String? keyText,
    String? headerHash,
  }) =>
      _withPassword(
        password,
        (passBytes) => _withOptionalSecret(
          keyText,
          (keyBytes) => _vaults.vaultUnlockWithKey(
            token,
            placeId,
            path,
            passBytes,
            cryptomator: cryptomator,
            keyBytes: keyBytes,
            headerHash: headerHash,
          ),
        ),
      );

  /// Verifies Paranoic vault credentials and returns an opaque one-shot token for Rust↔Kotlin JNI handoff.
  Future<String> prepareVaultBioKek(
    String placeId,
    String path,
    String password, {
    String? keyText,
    String? headerHash,
  }) async {
    late String token;
    await _withPassword(
      password,
      (passBytes) => _withOptionalSecret(
        keyText,
        (keyBytes) async => token = await _vaults.vaultPrepareBioKek(
          placeId,
          path,
          passBytes,
          keyBytes: keyBytes,
          headerHash: headerHash,
        ),
      ),
    );
    return token;
  }

  /// Opens a Paranoic vault instantaneously with the opaque one-shot token stashed via JNI by Kotlin.
  Future<void> unlockVaultWithBioToken(int token, String placeId, String path, String bioToken) =>
      _vaults.vaultUnlockWithBioToken(token, placeId, path, bioToken);

  Future<void> discardVaultBioToken(String bioToken) => _vaults.vaultDiscardBioToken(bioToken);

  Future<AndroidGeneratedKey> generateKey() => _vaults.generateKey();

  Future<bool> validateKey(String keyText) async {
    late bool ok;
    await _withPassword(keyText, (bytes) async => ok = await _vaults.validateKey(bytes));
    return ok;
  }

  Future<String> generateSecret({required bool passphrase}) => _vaults.generateSecret(passphrase: passphrase);

  Future<AndroidVaultInfo> fileInfo(String placeId, String path) => _vaults.fileInfo(placeId, path);

  Future<AndroidEncryptedFileResult> encryptFile(
    String placeId,
    String path,
    String password, {
    String? keyText,
    required bool deleteOriginal,
    AndroidKdfProfile? kdfProfile,
    bool hideName = false,
  }) async {
    late AndroidEncryptedFileResult result;
    await _withPassword(
      password,
      (passBytes) => _withOptionalSecret(
        keyText,
        (keyBytes) async => result = await _vaults.fileEncrypt(
          placeId,
          path,
          passBytes,
          keyBytes: keyBytes,
          deleteOriginal: deleteOriginal,
          kdfProfile: kdfProfile,
          hideName: hideName,
        ),
      ),
    );
    return result;
  }

  Future<AndroidOpenedFile> openEncryptedFile(
    String placeId,
    String path,
    String password, {
    String? keyText,
    String? headerHash,
  }) async {
    late AndroidOpenedFile opened;
    await _withPassword(
      password,
      (passBytes) => _withOptionalSecret(
        keyText,
        (keyBytes) async => opened = await _vaults.fileOpen(
          placeId,
          path,
          passBytes,
          keyBytes: keyBytes,
          headerHash: headerHash,
        ),
      ),
    );
    return opened;
  }

  Future<Uint8List> readEncryptedFile(String handle, String name) => _vaults.openedFileRead(handle, name);

  LiveFile openedFileAsLive(String handle, String name) => _vaults.openedFileAsLive(handle, name);

  Future<List<ArchiveEntryInfo>> listEncryptedFileZip(String handle, String name) => _vaults.openedFileArchiveList(handle, name);

  Future<void> exportEncryptedFile(String handle, String targetPlaceId, String targetParent, {String? name}) =>
      _vaults.fileExport(handle, targetPlaceId, targetParent, name: name);

  Future<void> closeEncryptedFile(String handle) => _vaults.openedFileClose(handle);

  Future<void> createVaultAt(int token, String placeId, String parent, String name, String password, {required bool cryptomator}) =>
      _withPassword(password, (bytes) => _vaults.vaultCreateAt(token, placeId, parent, name, bytes, cryptomator: cryptomator));

  Future<void> recoverVaultAt(int token, String placeId, String path, String recovery, String password) =>
      _recovering(() => _withPassword(recovery, (key) => _withPassword(password, (fresh) => _vaults.vaultRecoverAt(token, placeId, path, key, fresh))));

  Future<void> recoverVault(int token, String name, String recovery, String password) =>
      _recovering(() => _withPassword(recovery, (key) => _withPassword(password, (fresh) => _vaults.vaultRecover(token, name, key, fresh))));

  /// A recovery key the core cannot parse or that does not fit reads as one honest message.
  Future<void> _recovering(Future<void> Function() call) async {
    try {
      await call();
    } on PlatformException catch (e) {
      if (e.code == 'invalid_name' || e.code == 'wrong_password') throw PlatformException(code: 'bad_recovery');
      rethrow;
    }
  }

  Future<void> changeVaultPassword(int token, String old, String fresh) =>
      _withPassword(old, (a) => _withPassword(fresh, (b) => _vaults.vaultChangePassword(token, a, b)));

  Future<AndroidRotatedVault> rotateVault(
    int token,
    String? parentPlaceId,
    String parentPath,
    String name,
    String newPassword, {
    String? newKeyText,
    AndroidKdfProfile? kdfProfile,
    bool? deviceBind,
    bool allowDowngrade = false,
  }) async {
    late AndroidRotatedVault rotated;
    await _withPassword(
      newPassword,
      (passBytes) => _withOptionalSecret(
        newKeyText,
        (keyBytes) async => rotated = await _vaults.vaultRotate(
          token,
          parentPlaceId,
          parentPath,
          name,
          passBytes,
          newKeyBytes: keyBytes,
          kdfProfile: kdfProfile,
          deviceBind: deviceBind,
          allowDowngrade: allowDowngrade,
        ),
      ),
    );
    return rotated;
  }

  Future<void> deleteRotatedVaultSource(int token, String cleanupId) =>
      _vaults.vaultDeleteRotatedSource(token, cleanupId);

  Future<(String, String, List<int>)> prepareVaultRecovery(int token, String password) async {
    late (String, String, List<int>) draft;
    await _withPassword(password, (bytes) async => draft = await _vaults.vaultRecoveryPrepare(token, bytes));
    return draft;
  }

  Future<bool> commitVaultRecovery(String id, List<int> indices, List<String> answers) => _vaults.vaultRecoveryCommit(id, indices, answers);

  Future<void> discardVaultRecovery(String id) => _vaults.vaultRecoveryDiscard(id);

  Future<AndroidVaultListing> listVaultEntries(int token, List<String> path) => _vaults.vaultList(token, path);

  Future<void> addVaultFile(int token, List<String> path, int fileToken) => _vaults.vaultAdd(token, path, fileToken);
  Future<void> addVaultBytes(int token, List<String> path, String name, Uint8List bytes) => _vaults.vaultAddBytes(token, path, name, bytes);
  Future<VaultAddResult> addVaultFiles(int token, String name, List<String> path, List<(String placeId, String relPath)> sources) =>
      _vaults.addMany(token, name, path, sources);

  /// A vault file for the viewers (photos, PDF, Office, media), decrypted in memory only.
  LiveFile vaultFile(int token, List<String> path, String name) => _vaults.vaultFile(token, path, name);

  Future<void> deleteVaultEntry(int token, List<String> path, AndroidVaultEntry entry) =>
      _vaults.deleteEntry(token, path, entry);

  Future<void> renameVaultEntry(int token, List<String> path, AndroidVaultEntry entry, String newName) =>
      _vaults.renameEntry(token, path, entry, newName);

  /// Moves an entry into another folder of the same open vault; never replaces.
  Future<void> moveVaultEntry(int token, List<String> path, AndroidVaultEntry entry, List<String> target) =>
      _vaults.moveEntry(token, path, entry, target);

  Future<void> makeVaultFolder(int token, List<String> path, String name) => _vaults.vaultMkdir(token, path, name);

  Future<Uint8List> previewVaultFile(int token, List<String> path, String name) => _vaults.vaultPreview(token, path, name);

  Future<({String text, String version})> openVaultText(int token, List<String> path, String name) =>
      _vaults.vaultTextOpen(token, path, name);

  Future<String> saveVaultText(int token, List<String> path, String name, String version, String text) =>
      _vaults.vaultTextSave(token, path, name, version, text);

  /// Streams a decrypted copy of an entry from an open vault straight into [targetPlaceId]/[targetParent]
  /// via Rust (zero Dart RAM buffering, works on Android App/Internal/SAF/USB, Desktop, and WebDAV).
  Future<void> exportVaultFileToSpot(
    int token,
    List<String> path,
    String name,
    String targetPlaceId,
    String targetParent,
  ) =>
      _vaults.vaultExportToSpot(token, path, name, targetPlaceId, targetParent);

  /// Streams an entry from an open vault straight into a standalone `.paranoic` file in [targetPlaceId]/[targetParent].
  Future<AndroidEncryptedFileResult> exportVaultFileEncrypted(
    int token,
    List<String> path,
    String name,
    String targetPlaceId,
    String targetParent,
    String password, {
    String? keyText,
    AndroidKdfProfile? kdfProfile,
    bool hideName = false,
  }) async {
    late AndroidEncryptedFileResult result;
    await _withPassword(
      password,
      (passBytes) => _withOptionalSecret(
        keyText,
        (keyBytes) async => result = await _vaults.vaultExportEncrypted(
          token,
          path,
          name,
          targetPlaceId,
          targetParent,
          passBytes,
          keyBytes: keyBytes,
          kdfProfile: kdfProfile,
          hideName: hideName,
        ),
      ),
    );
    return result;
  }

  /// Lists entries of a ZIP/7z file in an open vault via the isolated Rust archive worker.
  Future<List<ArchiveEntryInfo>> listVaultZip(int token, List<String> path, String name) => _vaults.vaultArchiveList(token, path, name);

  Future<void> lockVault(int token) => _vaults.vaultLock(token);

  /// The password leaves as UTF-8 bytes and is wiped here after the call; Rust wipes its copy.
  Future<void> _withPassword(String password, Future<void> Function(Uint8List) call) async {
    final encoded = utf8.encode(password);
    try {
      await call(encoded);
    } finally {
      encoded.fillRange(0, encoded.length, 0);
    }
  }

  Future<void> _withOptionalSecret(String? secret, Future<void> Function(Uint8List?) call) async {
    if (secret == null || secret.isEmpty) {
      await call(null);
      return;
    }
    final encoded = utf8.encode(secret);
    try {
      await call(encoded);
    } finally {
      encoded.fillRange(0, encoded.length, 0);
    }
  }
}

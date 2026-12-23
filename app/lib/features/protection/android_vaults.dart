import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart' show ResolutionPreset;
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/core/core.dart' show FileEntry, TextSource, vaultsFolder;
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/file_badge.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/peek_eye.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/files/folder_picker.dart';
import 'package:paranoic/features/protection/android_secure_controls.dart';
import 'package:paranoic/features/protection/encrypted_file.dart' show exportVaultEntryEncrypted;
import 'package:paranoic/features/protection/key_card.dart' show KeySourcePicker, pickKeyFileText, scanKeyQr;
import 'package:paranoic/features/protection/rekey_vault.dart' show showRekeyVaultSheet;
import 'package:paranoic/features/protection/vault_add.dart' show addFilesToVault;
import 'package:paranoic/features/tools/camera_shot.dart' show CameraShot;
import 'package:paranoic/features/tools/live_servers.dart' show connectSavedServer;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/features/viewers/live_viewers.dart';
import 'package:paranoic/features/viewers/memory_zip_viewer.dart';
import 'package:paranoic/features/viewers/text_editor.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart'
    show evictProtectedImages, isHideLockSuppressed, secretsLocked, withSensitiveScreen;
import 'package:paranoic/services/core_services.dart' show FileChanged, PlaceInfo;
import 'package:paranoic/shell/navigation.dart' show showInFiles;
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/features/files/delete_flow.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/l10n.dart';

part 'vault_catalog.dart';
part 'vault_browse.dart';
part 'vault_screen.dart';
part 'vault_forms.dart';

/// Canonical device-local identifier for a vault's optional biometric quick-unlock enrollment.
String canonicalVaultBioKey({String? placeId, required String root, String? name}) {
  final effectivePlace = placeId ?? LiveCore.active?.appPlaceId ?? 'app';
  final effectivePath = placeId == null && name != null ? '$vaultsFolder/$name' : root;
  return '$effectivePlace\u0000$effectivePath';
}

/// Bumped whenever vaults are created, pinned, or unpinned so Protection updates immediately.
final vaultCatalogRefresh = ValueNotifier<int>(0);

/// A pinned external encrypted folder pointer (never stores passwords or keys).
typedef PinnedVault = ({String placeId, String path, String name, bool cryptomator});

/// Persists non-sensitive bookmarks to external encrypted folders in [Prefs] (`security.pinnedVaults`).
class PinnedVaults {
  static const _key = 'security.pinnedVaults';

  static List<PinnedVault> all() {
    final raw = Prefs.get<List<String>>(_key);
    final out = <PinnedVault>[];
    final seen = <String>{};
    for (final s in raw) {
      try {
        final m = jsonDecode(s);
        if (m is! Map) continue;
        final placeId = (m['placeId'] ?? '').toString();
        final path = (m['path'] ?? '').toString();
        final name = (m['name'] ?? '').toString();
        final cm = m['cryptomator'] == true;
        if (placeId.isEmpty) continue;
        final k = '$placeId\u0000$path';
        if (!seen.add(k)) continue;
        out.add((
          placeId: placeId,
          path: path,
          name: name.isNotEmpty ? name : (path.isEmpty ? placeId : path.split('/').last),
          cryptomator: cm,
        ));
      } catch (_) {}
    }
    return out;
  }

  static bool contains(String placeId, String path) =>
      all().any((v) => v.placeId == placeId && v.path == path);

  /// Pins an external vault folder. Returns true if newly added, false if already pinned (updated in place).
  static bool pin({required String placeId, required String path, required String name, required bool cryptomator}) {
    final list = all();
    final idx = list.indexWhere((v) => v.placeId == placeId && v.path == path);
    final entry = (placeId: placeId, path: path, name: name, cryptomator: cryptomator);
    final added = idx < 0;
    if (added) {
      list.add(entry);
    } else {
      list[idx] = entry;
    }
    _save(list);
    return added;
  }

  /// Removes a bookmark from the Protection list without touching any files on disk.
  static void unpin(String placeId, String path) {
    final list = all()..removeWhere((v) => v.placeId == placeId && v.path == path);
    _save(list);
  }

  static void _save(List<PinnedVault> list) {
    Prefs.set(_key, [
      for (final v in list)
        jsonEncode({'placeId': v.placeId, 'path': v.path, 'name': v.name, 'cryptomator': v.cryptomator}),
    ]);
    vaultCatalogRefresh.value++;
  }
}

typedef _VaultTransfer = ({List<String> path, String? exportName});

/// Confirms unusually expensive KDF parameters before spending RAM and time checking the password.
Future<bool> confirmVaultCost(BuildContext context, AndroidVaultCost cost) async {
  final (lowSec, highSec) = cost.estimatedSecondsRange();
  final approved = await showGlassSheet<bool>(
    context,
    title: t.vaultHeavyCostTitle,
    subtitle: t.vaultHeavyCostSub,
    body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass2(
        depth: 1,
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Text(
          t.vaultHeavyCostBody(cost.memoryMb, lowSec, highSec, cost.iterations, cost.lanes),
          style: ts(13.5, height: 1.45),
        ),
      ),
      const SizedBox(height: 12),
      AccentButton(label: t.fileOpen, icon: 'lock', onTap: () => Navigator.of(sheet).pop(true)),
      const SizedBox(height: 8),
      GhostButton(label: t.commonCancel, icon: 'x', onTap: () => Navigator.of(sheet).pop(false)),
    ]),
  );
  return approved == true;
}

Future<void> showMandatoryRecoverySheet(
  BuildContext context,
  String recoveryKey,
  ValueChanged<String> onNotice,
) =>
    withSensitiveScreen(() async {
      final lockEpoch = secretsLocked.value;
      BuildContext? sheetContext;
      void onLock() {
        if (secretsLocked.value != lockEpoch && sheetContext != null && sheetContext!.mounted) {
          Navigator.of(sheetContext!).pop();
        }
      }
      secretsLocked.addListener(onLock);
      try {
        await showGlassSheet<void>(
          context,
          title: t.vaultMandatoryRecoveryTitle,
          subtitle: t.vaultMandatoryRecoverySub,
          body: (sheet) {
            sheetContext = sheet;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Glass2(
                depth: 1,
                radius: 16,
                padding: const EdgeInsets.all(14),
                child: Text(
                  recoveryKey,
                  textAlign: TextAlign.center,
                  style: ts(16, weight: FontWeight.w600).copyWith(fontFamily: 'monospace', height: 1.6),
                ),
              ),
              const SizedBox(height: 10),
              Text(t.vaultMandatoryRecoveryBody, style: ts(12.5, color: Palette.sand, height: 1.45)),
              const SizedBox(height: 12),
              GhostButton(
                label: t.transferCopyKey,
                icon: 'copy',
                onTap: () {
                  unawaited(Device.current.copySensitive(recoveryKey));
                  Haptics.tap();
                  onNotice(t.transferKeyCopiedSensitive);
                },
              ),
              const SizedBox(height: 8),
              AccentButton(
                label: t.vaultMandatoryRecoveryConfirm,
                icon: 'check',
                onTap: () => Navigator.of(sheet).pop(),
              ),
            ]);
          },
        );
      } finally {
        secretsLocked.removeListener(onLock);
      }
    });

/// Opens or creates a vault. Without [placeId] it is the app's catalog («Хранилища») by [name];
/// with it, the vault folder [path] of that place, or a new vault inside [path] when [name] is null.
/// When [keyText] is provided while creating a Paranoic vault, a v2 key+password vault is created.
/// When [deviceBind] is true, binds the Paranoic vault to the device hardware chip and displays the
/// mandatory 256-bit recovery key once before entering the vault.
/// [incoming] are files chosen elsewhere: the open vault offers to encrypt them into the folder shown.
Future<void> openAndroidVault(
  BuildContext context,
  ValueChanged<String> onNotice, {
  String? name,
  String? placeId,
  String path = '',
  bool cryptomator = false,
  String? keyText,
  AndroidKdfProfile? kdfProfile,
  bool deviceBind = false,
  List<(String placeId, String relPath)> incoming = const [],
}) async {
  final platform = Vaults();
  final readOnlySaf = placeId != null && (LiveCore.active?.isSafPlace(placeId) ?? false);
  if (name == null && readOnlySaf) {
    onNotice(t.vaultSafReadOnlyBody);
    return;
  }
  var root = path;
  String? confirmedHeaderHash;
  var requiresKey = keyText != null;
  var deviceBound = deviceBind;
  String whereLabel() => placeId == null
      ? t.vaultFormatInsideApp(cryptomator ? 'Cryptomator' : 'Paranoic')
      : '${cryptomator ? 'Cryptomator' : 'Paranoic'} · ${root.isEmpty ? '/' : root}${readOnlySaf ? ' · ${t.placeReadOnly}' : ''}';
  (_VaultTransfer, AndroidPickedFile)? pending;
  try {
    while (context.mounted) {
      final token = await platform.beginVault();
      _VaultTransfer? transfer;
      try {
        final creating = name == null;
        if (!context.mounted) break;
        String? costPlaceId;
        String? costPath;
        if (!creating && !cryptomator) {
          if (placeId != null) {
            costPlaceId = placeId;
            costPath = root;
          } else if (name != null) {
            final appPlaceId = LiveCore.active?.readablePlaces.where((p) => !p.removable).firstOrNull?.id;
            if (appPlaceId != null) {
              costPlaceId = appPlaceId;
              costPath = '$vaultsFolder/$name';
            }
          }
          if (costPlaceId != null && costPath != null) {
            AndroidVaultInfo info;
            try {
              info = await platform.vaultInfo(costPlaceId, costPath);
            } on PlatformException catch (error) {
              if (error.code == 'limit') {
                if (context.mounted) onNotice(t.vaultHeavyCostTooLarge);
                break;
              }
              rethrow;
            }
            if (!context.mounted) break;
            requiresKey = info.requiresKey;
            deviceBound = info.deviceBound;
            final cost = info.cost;
            if (cost != null && confirmedHeaderHash != cost.headerHash) {
              final approved = await confirmVaultCost(context, cost);
              if (!approved || !context.mounted) break;
              confirmedHeaderHash = cost.headerHash;
            }
          }
        }
        final activeCore = LiveCore.active;
        final bio = Device.current.vaultBiometrics;
        final bioKey = creating || cryptomator ? '' : canonicalVaultBioKey(placeId: placeId, root: root, name: name);
        final hasBio = !creating &&
            !cryptomator &&
            bio != null &&
            bioKey.isNotEmpty &&
            costPlaceId != null &&
            costPath != null &&
            await bio.hasEnrollment(bioKey);
        if (!context.mounted) break;
        Future<void> unlockWithCredentials(String chosen, String password, String? enteredKey) async {
          if (!creating && !cryptomator && (requiresKey || confirmedHeaderHash != null) && costPlaceId != null && costPath != null) {
            await platform.unlockVaultWithKey(
              token,
              costPlaceId,
              costPath,
              password,
              cryptomator: false,
              keyText: enteredKey,
              headerHash: confirmedHeaderHash,
            );
          } else if (placeId == null) {
            await platform.unlockVault(token, chosen, password, create: false);
          } else {
            await platform.unlockVaultAt(token, placeId, root, password, cryptomator: cryptomator);
          }
        }

        String? mandatoryRecovery;
        final auth = await showAndroidPassword(
          context,
          title: creating ? (cryptomator ? t.vaultNewCryptomatorTitle : t.vaultNewParanoicTitle) : t.vaultOpenNamed(name!),
          subtitle: switch (pending) {
            (final request, final file) => request.exportName == null
                ? t.vaultAddNamed(file.name)
                : t.vaultExportNamed(request.exportName!),
            null => whereLabel(),
          },
          banner: !creating && !cryptomator && deviceBound ? t.vaultDeviceBindUnlockBadge : null,
          setup: creating,
          askName: creating,
          askKey: !creating && !cryptomator && requiresKey,
          validateKey: platform.validateKey,
          scanKey: activeCore == null ? null : () => scanKeyQr(context, activeCore.services),
          generatePassword: (passphrase) => platform.generateSecret(passphrase: passphrase),
          biometric: hasBio
              ? () async {
                  final res = await bio.unlock(
                    bioKey,
                    title: t.vaultBioPromptOpen(name!),
                    negative: t.bioUsePassword,
                  );
                  switch (res.status) {
                    case 'ok':
                      final bioToken = res.token;
                      if (bioToken == null || bioToken.isEmpty) {
                        await bio.disable(bioKey);
                        throw PlatformException(code: 'biometric_reset');
                      }
                      try {
                        await platform.unlockVaultWithBioToken(token, costPlaceId!, costPath!, bioToken);
                      } on PlatformException catch (error) {
                        if (error.code == 'wrong_password') {
                          await bio.disable(bioKey);
                        }
                        rethrow;
                      } finally {
                        unawaited(platform.discardVaultBioToken(bioToken));
                      }
                    case 'cancelled':
                      throw PlatformException(code: 'biometric_cancelled');
                    case 'invalidated' || 'missing':
                      throw PlatformException(code: 'biometric_reset');
                    default:
                      throw PlatformException(code: 'biometric_unavailable');
                  }
                }
              : null,
          authenticateWithKey: (typedName, password, enteredKey) async {
            final chosen = name ?? typedName;
            if (creating && !cryptomator && (keyText != null || kdfProfile != null || deviceBind)) {
              mandatoryRecovery = await platform.createVaultWithKey(
                token,
                placeId,
                root,
                chosen,
                password,
                cryptomator: false,
                keyText: keyText,
                kdfProfile: kdfProfile,
                deviceBind: deviceBind,
              );
              if (placeId != null) root = root.isEmpty ? chosen : '$root/$chosen';
            } else if (creating) {
              if (placeId == null) {
                await platform.unlockVault(token, chosen, password, create: true);
              } else {
                await platform.createVaultAt(token, placeId, root, chosen, password, cryptomator: cryptomator);
                root = root.isEmpty ? chosen : '$root/$chosen';
              }
            } else {
              await unlockWithCredentials(chosen, password, enteredKey);
            }
            name = chosen;
            if (creating) {
              // Automatically pin external vaults created outside the app's internal «Хранилища» folder.
              final appPlaceId = LiveCore.active?.readablePlaces.where((p) => !p.removable).firstOrNull?.id;
              final isInternal = placeId == null || (placeId == appPlaceId && path == vaultsFolder);
              if (!isInternal) {
                PinnedVaults.pin(placeId: placeId, path: root, name: chosen, cryptomator: cryptomator);
              } else {
                vaultCatalogRefresh.value++;
              }
              LiveCore.active?.invalidateListings();
              unawaited(LiveCore.active?.refreshHome());
            }
          },
          recover: creating || cryptomator || readOnlySaf || (requiresKey && !deviceBound) ? null : (key, password) => placeId == null
              ? platform.recoverVault(token, name!, key, password)
              : platform.recoverVaultAt(token, placeId, root, key, password),
        );
        if (!context.mounted || auth == null || name == null) break;

        if (mandatoryRecovery case final recoveryKey?) {
          await showMandatoryRecoverySheet(context, recoveryKey, onNotice);
          if (!context.mounted) break;
        }

        List<String> inside = const [];
        if (pending case (final request, final file)) {
          final exportName = request.exportName;
          if (exportName == null) {
            await platform.addVaultFile(token, request.path, file.token);
          } else {
            await platform.exportVaultFile(token, request.path, exportName, file.token);
          }
          pending = null;
          inside = request.path;
          if (!context.mounted) break;
          onNotice(exportName == null ? t.vaultFileAdded : t.vaultCopySaved);
        }

        final activeBioKey = canonicalVaultBioKey(placeId: placeId, root: root, name: name);
        ModalRoute<dynamic>? vaultRoute;
        transfer = await pushTool<_VaultTransfer>(
          context,
          Builder(builder: (routeContext) {
            vaultRoute = ModalRoute.of(routeContext);
            return _AndroidVaultScreen(
              platform: platform,
              name: name!,
              token: token,
              initialPath: inside,
              onNotice: onNotice,
              where: whereLabel(),
              recovery: !cryptomator && !requiresKey,
              paranoic: !cryptomator,
              requiresKey: requiresKey,
              deviceBound: !cryptomator && deviceBound,
              bioKey: activeBioKey,
              confirmedHeaderHash: confirmedHeaderHash,
              sourcePlaceId: placeId,
              sourcePath: root,
              readOnlySaf: readOnlySaf,
              incoming: incoming,
            );
          }),
        );
        await vaultRoute?.completed;
      } finally {
        await platform.lockVault(token);
      }

      if (!context.mounted || transfer == null) break;
      final exportName = transfer.exportName;
      final file = exportName == null ? await platform.pickSecureFile() : await platform.chooseVaultExport(exportName);
      if (file == null) break;
      pending = (transfer, file);
    }
  } on PlatformException catch (error) {
    if (context.mounted) onNotice(androidSecureError(error));
  } finally {
    if (pending case (_, final file)) {
      await platform.discardSecureFile(file.token);
    }
  }
}

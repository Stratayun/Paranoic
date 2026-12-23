import 'package:flutter/foundation.dart';

/// The app's preferences as one observable map, so every screen reads the same value and the app redraws on a change.
/// Stored on the device.
class Prefs {
  static const _defaults = <String, Object>{
    'home.history': true,
    'home.hideRecent': false,
    'home.storageMotion': true,
    'workspace.pins': <String>[],
    'look.formatColor': true,
    'files.view': 'list',
    'files.density': 'comfort',
    'files.thumbs': true,
    'files.hidden': false,
    'files.sort': 'name',
    'files.foldersFirst': true,
    'vault.sort': 'name',
    'media.columns': 4,
    'media.newestFirst': true,
    'media.sort': 'dateDesc',
    'media.byDay': true,
    'media.muted': true,
    'media.details': false,
    'media.excludedFolders': <String>[],
    // Spaces: which branch a screen shows, 'device' (memory of the phone) or 'app' (the app's own folder).
    'spaces.media': 'device',
    'spaces.documents': 'device',
    'security.autolock': 5,
    'security.lockOnHide': true,
    'security.biometrics': false,
    'security.screenshots': false,
    'security.recents': true,
    'security.pinnedVaults': <String>[],
    'security.vaultBioTipSeen': false,
    'system.haptics': true,
    'system.language': 'system',
    'system.welcomeDone': false,
    'backup.monthlyReminder': true,
    'backup.lastMs': 0,
    'backup.snoozedMs': 0,
    'trash.days': 30,
  };

  static final values = ValueNotifier<Map<String, Object>>(Map.of(_defaults));
  /// Narrow notifier for root welcome routing so unrelated preference changes never rebuild MaterialApp.
  static final welcomeDone = ValueNotifier<bool>(_defaults['system.welcomeDone']! as bool);
  /// Narrow notifier for UI language so unrelated preference changes never rebuild GlassShell.
  static final language = ValueNotifier<String>(_defaults['system.language']! as String);

  static T get<T>(String key) => values.value[key] as T;

  static void set(String key, Object value) {
    final prev = values.value[key];
    if (prev == value) return;
    if (prev is List && value is List && listEquals(prev, value)) return;
    values.value = {...values.value, key: value};
    if (key == 'system.welcomeDone' && value is bool) welcomeDone.value = value;
    if (key == 'system.language' && value is String) language.value = value;
  }

  /// Puts keys starting with [prefix] back to their defaults.
  static void reset(String prefix) {
    final next = {
      ...values.value,
      for (final e in _defaults.entries) if (e.key.startsWith(prefix)) e.key: e.value,
    };
    values.value = next;
    welcomeDone.value = next['system.welcomeDone']! as bool;
    language.value = next['system.language']! as String;
  }
}

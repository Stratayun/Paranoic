import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

bool _registered = false;

/// Registers native, font, and Rust core third-party license notices bundled in
/// `assets/THIRD_PARTY_LICENSES.txt` with Flutter's [LicenseRegistry] once per process.
void registerNativeLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    String? raw;
    for (final key in const [
      'assets/THIRD_PARTY_LICENSES.txt',
      'packages/paranoic/assets/THIRD_PARTY_LICENSES.txt',
    ]) {
      try {
        raw = await rootBundle.loadString(key);
        if (raw.isNotEmpty) break;
      } catch (_) {
        // Try next candidate asset key.
      }
    }
    if (raw == null || raw.isEmpty) return;
    for (final entry in parseNativeLicenses(raw)) {
      yield entry;
    }
  });
}

/// Parses `=== PACKAGE: <name> ===` sections from `THIRD_PARTY_LICENSES.txt`.
List<LicenseEntry> parseNativeLicenses(String raw) {
  final header = RegExp(r'^=== PACKAGE: (.+?) ===$', multiLine: true);
  final matches = header.allMatches(raw).toList();
  final entries = <LicenseEntry>[];
  for (var i = 0; i < matches.length; i++) {
    final name = matches[i].group(1)!.trim();
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : raw.length;
    final body = raw.substring(start, end).trim();
    if (name.isEmpty || body.isEmpty) continue;
    entries.add(LicenseEntryWithLineBreaks([name], body));
  }
  return entries;
}

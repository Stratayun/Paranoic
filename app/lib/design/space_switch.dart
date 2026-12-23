import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/design/l10n.dart';

/// «На устройстве / В приложении»: which branch of a space (Media, Documents, Archives) a screen shows.
/// [prefKey] is one of `spaces.*` in [Prefs]: 'device' (memory of the phone) or 'app' (the app's own folder).
class SpaceSwitch extends StatelessWidget {
  const SpaceSwitch({super.key, required this.prefKey, this.deviceCount, this.appCount});
  final String prefKey;
  final int? deviceCount;
  final int? appCount;

  static String _label(String base, int? count) => count == null ? base : '$base ($count)';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: Prefs.values,
        builder: (context, _, _) => Segmented(
          options: [
            ('device', _label(t.spaceDevice, deviceCount)),
            ('app', _label(t.spaceApp, appCount)),
          ],
          value: Prefs.get<String>(prefKey),
          onChanged: (v) => Prefs.set(prefKey, v as String),
        ),
      );
}

/// The branch a screen shows: 'device' or 'app'.
String spaceOf(String prefKey) => Prefs.get<String>(prefKey);

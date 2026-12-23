import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/l10n.dart';

/// Shown when the core could not open the app's data: nothing is changed, nothing is shown in its place.
class StartFailure extends StatelessWidget {
  const StartFailure({super.key, required this.code});
  final String code;

  String get _reason => switch (code) {
        'damaged' => t.startJournalDamaged,
        'denied' => t.startKeyUnavailable,
        'library' => t.startCoreMissing,
        _ => t.startCoreFailed,
      };

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.transparent, body: Stack(children: [
        const Positioned.fill(child: AuroraBackdrop()),
        SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Glass2(radius: 30, padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(alignment: Alignment.centerLeft, child: IconDisc('shield', color: Palette.sand, size: 48)),
            const SizedBox(height: 14),
            Text(t.startTitle, style: ts(20, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(_reason, style: ts(13.5, color: Palette.faint, height: 20)),
            const SizedBox(height: 10),
            Text(t.startCode(code), style: ts(12, color: Palette.faint)),
          ])),
        )))),
      ]));
}

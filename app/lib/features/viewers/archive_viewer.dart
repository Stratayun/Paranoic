import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/theme.dart';

class _Check extends StatelessWidget {
  const _Check({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(duration: const Duration(milliseconds: 180), width: 22, height: 22,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: on ? Palette.accentFill : null,
          border: Border.all(color: on ? Colors.transparent : Palette.text.withValues(alpha: .4), width: 1.5)),
      child: on ? Center(child: RefIcon('check', size: 13, color: Palette.ink)) : null);
}

/// Exported for other lists that need the same round check.
class RoundCheck extends StatelessWidget {
  const RoundCheck({super.key, required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => _Check(on: on);
}

/// Used where a panel needs a plain glass card.
Widget card(Widget child) => Glass2(depth: 1, radius: 20, padding: const EdgeInsets.all(14), child: child);

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/prefs.dart';

/// Touch feedback, off with Settings → System → «Тактильный отклик».
abstract final class Haptics {
  static bool get _on => Prefs.get<bool>('system.haptics');

  /// A press of a button or a row.
  static void tap() { if (_on) HapticFeedback.selectionClick(); }

  /// Something finished well (saved, unlocked).
  static void success() { if (_on) HapticFeedback.lightImpact(); }

  /// A refusal, such as a wrong password: two firm pulses.
  static Future<void> error() async {
    if (!_on) return;
    await HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 110));
    await HapticFeedback.heavyImpact();
  }
}

/// Shakes its child sideways each time [trigger] changes (a wrong password), tinting it red meanwhile.
class Shake extends StatefulWidget {
  const Shake({super.key, required this.trigger, required this.child, this.radius = 14});
  final int trigger;
  final Widget child;
  final double radius;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger) controller.forward(from: 0);
  }

  @override
  void dispose() { controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: controller, child: widget.child, builder: (context, child) {
        final t = controller.value;
        final running = controller.isAnimating;
        // Four swings that die out; the red fades over the same time.
        final dx = running ? math.sin(t * math.pi * 8) * 10 * (1 - t) : 0.0;
        final red = running ? (1 - t) : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: DecoratedBox(position: DecorationPosition.foreground,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(color: const Color(0xFFE5534B).withValues(alpha: red), width: 1.6),
                color: const Color(0xFFE5534B).withValues(alpha: red * .12)),
            child: child));
      });
}

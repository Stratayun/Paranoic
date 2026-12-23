import 'package:flutter/widgets.dart';

import 'package:paranoic/design/haptics.dart';

/// The reference button feedback: a short dim on press (`transition: filter .14s`).
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => down = true),
        onTapCancel: () => setState(() => down = false),
        onTapUp: (_) => setState(() => down = false),
        onTap: () { Haptics.tap(); widget.onTap(); },
        // A slight press-in, not a dim: dimming glass makes it lose its backdrop and flash dark.
        child: AnimatedScale(scale: down ? .97 : 1, duration: const Duration(milliseconds: 140), curve: Curves.easeOut, child: widget.child),
      );
}

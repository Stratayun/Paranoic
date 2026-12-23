import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/l10n.dart';

/// Leaving an editor with unsaved changes asks first. [save] tells whether everything is on disk.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.name, required this.dirty, required this.save, required this.child});
  final String name;
  final bool dirty;
  final Future<bool> Function() save;
  final Widget child;

  Future<void> _ask(BuildContext context) async {
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final keep = await showGlassSheet<bool>(context, title: t.editorLeaveTitle, subtitle: name, body: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AccentButton(label: t.commonSave, icon: 'check', onTap: () => Navigator.of(sheet).pop(true)),
        const SizedBox(height: 8),
        GhostButton(label: t.editorLeaveWithoutSaving, icon: 'x', onTap: () => Navigator.of(sheet).pop(false)),
      ]));
    if (keep == null || (keep && !await save())) return;
    // The lock may have closed the editor meanwhile.
    if (route != null && route.isCurrent) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !dirty,
        onPopInvokedWithResult: (popped, _) { if (!popped) _ask(context); },
        child: child,
      );
}

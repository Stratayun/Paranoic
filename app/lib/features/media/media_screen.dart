import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/features/media/live_gallery.dart';

/// Media: photos, videos and audio of every place, by day, with albums.
class MediaScreen extends StatelessWidget {
  const MediaScreen({super.key, required this.core, required this.onNotice, this.initialFilter, this.bottomInset = 0});
  final String? initialFilter;
  final LiveCore core;
  final void Function(String) onNotice;
  final double bottomInset;

  @override
  Widget build(BuildContext context) =>
      LiveGallery(core: core, onNotice: onNotice, initialFilter: initialFilter, bottomInset: bottomInset);
}

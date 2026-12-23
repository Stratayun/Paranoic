import 'package:material_ui/material_ui.dart';

/// A request to show a folder in Files: (place id, folder path). The shell answers it.
final filesRequest = ValueNotifier<(String, String)?>(null);

/// Closes the tool pages and opens [path] of the place [place] (its id; a title saved by an older version also works).
void showInFiles(BuildContext context, String place, String path) {
  Navigator.of(context).popUntil((route) => route.isFirst);
  filesRequest.value = (place, path);
}

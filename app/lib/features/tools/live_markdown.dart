import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/viewers/sheet_editor.dart';
import 'package:paranoic/features/viewers/text_editor.dart';
import 'package:paranoic/services/core_services.dart';
import 'package:paranoic/design/l10n.dart';

/// The formats a new file can have, with what a new file starts with.
List<(String, String, String)> get newTextFormats => [
  ('md', t.newTextMdTitle, t.newTextMdTemplate),
  ('txt', t.viewerToolText, ''),
  ('csv', t.newTextCsvTitle, t.newTextCsvTemplate),
  ('json', 'JSON', '{\n  \n}\n'),
  ('html', t.newTextHtmlTitle, t.newTextHtmlTemplate),
  ('docx', t.filesDocWord, ''),
  ('xlsx', t.filesDocExcel, ''),
  ('odt', t.filesDocOdt, ''),
];

/// [at]: the place and folder to create in; the folder open in Files when not given.
Future<void> openNewText(BuildContext context, LiveCore core, ValueChanged<String> notice, {String extension = 'md', (String, String)? at}) async {
  final (place, path) = at ?? core.here;
  final destination = core.placeTitleById(place);
  final format = newTextFormats.firstWhere((f) => f.$1 == extension, orElse: () => newTextFormats.first);
  final created = await showGlassSheet<(String, TextSource)>(context, title: t.newTextCreateTitle(format.$2),
    subtitle: path.isEmpty ? destination : '$destination / $path', avoidKeyboard: true,
    body: (_) => _NewTextForm(extension: format.$1, create: (name) => core.createText(place, path, name, text: format.$3)));
  if (created == null || !context.mounted) return;
  final (name, source) = created;
  core.rememberFile(place, path.isEmpty ? name : '$path/$name');
  await pushTool<void>(context, name.toLowerCase().endsWith('.xlsx') ? SheetEditor(name: name, source: source, onNotice: notice)
      : TextEditor(name: name, onNotice: notice, source: source, previewInitially: false));
}

class _NewTextForm extends StatefulWidget {
  const _NewTextForm({required this.create, this.extension = 'md'});
  final Future<TextSource> Function(String) create;
  final String extension;

  @override
  State<_NewTextForm> createState() => _NewTextFormState();
}

class _NewTextFormState extends State<_NewTextForm> {
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final input = _name.text.trim();
    if (input.isEmpty) {
      setState(() => _error = t.newTextEnterFilename);
      return;
    }
    final name = input.contains('.') ? input : '$input.${widget.extension}';
    final extension = name.split('.').last.toLowerCase();
    if (!{for (final f in newTextFormats) f.$1, 'markdown'}.contains(extension)) {
      setState(() => _error = t.newTextAllowedExts(newTextFormats.map((f) => '.${f.$1}').join(', ')));
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final source = await widget.create(name);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop((name, source));
      }
    } on FileNameTaken {
      if (mounted) setState(() => _error = t.newTextFileExists);
    } catch (_) {
      if (mounted) setState(() => _error = t.newTextCreateFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Glass2(depth: 1, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14), child: TextField(
      controller: _name, enabled: !_busy, onSubmitted: (_) => _submit(),
      decoration: InputDecoration(hintText: t.newTextUntitled(widget.extension), border: InputBorder.none),
    )),
    if (_error case final error?) ...[
      const SizedBox(height: 8),
      Text(error, style: ts(12, color: Palette.sand)),
    ],
    const SizedBox(height: 10),
    AccentButton(label: _busy ? t.commonCreating : t.newTextCreateAndOpen, icon: 'edit', onTap: _submit),
  ]);
}

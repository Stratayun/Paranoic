import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/viewers/unsaved_guard.dart';
import 'package:paranoic/services/core_services.dart' show FileChanged;

/// A table made in the app (XLSX): one sheet of plain cells, the chosen one is edited in the bar below.
class SheetEditor extends StatefulWidget {
  const SheetEditor({super.key, required this.name, required this.source, required this.onNotice});
  final String name;
  /// Rows as lines, cells split by tabs.
  final TextSource source;
  final void Function(String) onNotice;

  @override
  State<SheetEditor> createState() => _SheetEditorState();
}

class _SheetEditorState extends State<SheetEditor> {
  static const maxRows = 2000, maxColumns = 128;
  static const double _width = 118, _height = 40, _numbers = 44;

  late final List<List<String>> _rows = [for (final line in widget.source.text.split('\n')) line.split('\t')];
  late String _saved;
  bool _dirty = false;
  bool _saving = false;
  int _row = 0, _column = 0;
  late final _cell = TextEditingController(text: _at(0, 0));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _saved = _text();
  }

  @override
  void dispose() {
    _cell.dispose();
    _focus.dispose();
    super.dispose();
  }

  String _at(int row, int column) => row < _rows.length && column < _rows[row].length ? _rows[row][column] : '';
  int get _columns => _rows.fold(0, (most, row) => math.max(most, row.length));

  String _text() {
    final lines = [for (final row in _rows) row.join('\t').replaceFirst(RegExp(r'\t+$'), '')];
    while (lines.length > 1 && lines.last.isEmpty) { lines.removeLast(); }
    return lines.join('\n');
  }

  static String columnName(int index) => index < 26 ? String.fromCharCode(65 + index) : '${columnName(index ~/ 26 - 1)}${columnName(index % 26)}';

  void _put(String value) {
    while (_rows.length <= _row) { _rows.add([]); }
    final row = _rows[_row];
    while (row.length <= _column) { row.add(''); }
    row[_column] = value.replaceAll(RegExp(r'[\t\r\n]+'), ' ');
    setState(() => _dirty = true);
  }

  void _select(int row, int column) {
    setState(() {
      _row = row.clamp(0, maxRows - 1);
      _column = column.clamp(0, maxColumns - 1);
      final value = _at(_row, _column);
      _cell.value = TextEditingValue(text: value, selection: TextSelection.collapsed(offset: value.length));
    });
    _focus.requestFocus();
  }

  void _change(VoidCallback change) {
    change();
    _dirty = true;
    _select(_row, _column);
  }

  Future<bool> _save() async {
    if (_saving) return false;
    final value = _text();
    if (value == _saved) { setState(() => _dirty = false); return true; }
    setState(() => _saving = true);
    try {
      await widget.source.save(value);
      _saved = value;
      if (mounted) setState(() => _dirty = _text() != value);
      Haptics.success();
      widget.onNotice(t.editorSavedName(widget.name));
      return !_dirty;
    } on FileChanged {
      if (mounted) _changedElsewhere(value);
    } catch (_) {
      Haptics.error();
      widget.onNotice(t.editorSaveFailedName(widget.name));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    return false;
  }

  /// The file changed after it was opened: it is never overwritten; the edit may be kept as a copy.
  void _changedElsewhere(String value) => showGlassSheet<void>(context, title: t.editorFileChangedTitle, subtitle: t.editorFileChangedSub,
      body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AccentButton(label: t.editorSaveAsCopy, icon: 'copy', onTap: () async {
          Navigator.of(sheet).pop();
          try {
            final name = await widget.source.saveCopy(value);
            _saved = value;
            if (mounted) setState(() => _dirty = _text() != value);
            Haptics.success();
            widget.onNotice(t.editorSavedAs(name));
          } catch (_) {
            Haptics.error();
            widget.onNotice(t.commonSaveCopyFailed);
          }
        }),
        const SizedBox(height: 8),
        GhostButton(label: t.commonCancel, icon: 'x', onTap: () => Navigator.of(sheet).pop()),
      ]));

  void _menu() {
    final row = '${_row + 1}', column = columnName(_column);
    showGlassSheet<void>(context, title: '$column$row', subtitle: widget.name, body: (sheet) {
      Widget action(String icon, String title, bool enabled, VoidCallback change) => GlassRow(icon: icon, title: title, onTap: () {
        Navigator.of(sheet).pop();
        if (enabled) _change(change);
      });
      return GlassList(children: [
        action('plus', t.sheetInsertRow(row), _rows.length < maxRows, () { if (_row < _rows.length) _rows.insert(_row, []); }),
        action('plus', t.sheetInsertColumn(column), _columns < maxColumns, () {
          for (final r in _rows) { if (_column < r.length) r.insert(_column, ''); }
        }),
        action('trash', t.sheetDeleteRow(row), true, () { if (_row < _rows.length) _rows.removeAt(_row); }),
        action('trash', t.sheetDeleteColumn(column), true, () {
          for (final r in _rows) { if (_column < r.length) r.removeAt(_column); }
        }),
      ]);
    });
  }

  Widget _label(String text, double width, bool active) => Container(width: width, height: _height, alignment: Alignment.center,
      child: Text(text, style: ts(11.5, weight: FontWeight.w600, color: active ? Palette.accent : Palette.faint)));

  @override
  Widget build(BuildContext context) {
    final columns = math.min(maxColumns, math.max(8, _columns + 2)), rows = math.min(maxRows, math.max(30, _rows.length + 20));
    final line = BorderSide(color: Palette.text.withValues(alpha: .1));
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return UnsavedGuard(name: widget.name, dirty: _dirty, save: _save, child: ToolScaffold(
      title: '${_dirty ? '• ' : ''}${widget.name}',
      subtitle: t.sheetSubtitle,
      scroll: false,
      maxWidth: 1400,
      actions: [
        if (_dirty) ToolButton(icon: 'check', active: true, onTap: _save),
        ToolButton(icon: 'more', onTap: _menu),
      ],
      bottom: Padding(padding: EdgeInsets.only(bottom: keyboard), child: Glass2(
        radius: 22, liveBlur: true, padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
        child: Row(children: [
          Text('${columnName(_column)}${_row + 1}', style: ts(12.5, weight: FontWeight.w600, color: Palette.accent)),
          const SizedBox(width: 10),
          Expanded(child: TextField(
            controller: _cell, focusNode: _focus, style: ts(14), cursorColor: Palette.accent, textInputAction: TextInputAction.next,
            onChanged: _put, onEditingComplete: () => _select(_row + 1, _column),
            decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: t.sheetCellHint, hintStyle: ts(13.5, color: Palette.faint)),
          )),
          ToolButton(icon: 'next', size: 36, onTap: () => _select(_row, _column + 1)),
        ]),
      )),
      body: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SizedBox(width: _numbers + columns * _width, child: Column(children: [
        Row(children: [
          const SizedBox(width: _numbers),
          for (var c = 0; c < columns; c++) _label(columnName(c), _width, c == _column),
        ]),
        Expanded(child: ListView.builder(
          itemExtent: _height,
          padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + keyboard + 90),
          itemCount: rows,
          itemBuilder: (context, r) => Row(children: [
            _label('${r + 1}', _numbers, r == _row),
            for (var c = 0; c < columns; c++)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _select(r, c),
                child: Container(
                  width: _width, height: _height, alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: r == _row && c == _column
                      ? BoxDecoration(color: Palette.accent.withValues(alpha: .1), border: Border.all(color: Palette.accent, width: 1.5))
                      : BoxDecoration(border: Border(right: line, bottom: line)),
                  child: Text(_at(r, c), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(13)),
                ),
              ),
          ]),
        )),
      ]))),
    ));
  }
}

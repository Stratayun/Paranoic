import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/features/viewers/archive_viewer.dart' show RoundCheck;
import 'package:paranoic/features/viewers/unsaved_guard.dart';
import 'package:paranoic/features/viewers/zoom_bar.dart';
import 'package:paranoic/services/app_start.dart'
    show closeAtLock, flushDiscardedEditsNoticeIfUnlocked, markDiscardedUnsavedEditsOnLock, secretsLocked;
import 'package:paranoic/services/core_services.dart' show FileChanged;
import 'package:paranoic/design/l10n.dart';

/// Text and Markdown unified with PDF/EPUB document viewers: clean reading canvas with theme & font scale,
/// one-tap edit mode, find & replace, and an Obsidian-style floating toolbar + expandable block menu for Markdown.
class TextEditor extends StatefulWidget {
  const TextEditor({
    super.key,
    required this.name,
    this.text,
    required this.onNotice,
    this.source,
    this.previewInitially = true,
    this.protected = false,
  });
  final String name;
  final String? text;
  /// A real file: its text, and saving through the core.
  final TextSource? source;
  final bool previewInitially;
  /// When true (file opened from an encrypted vault), Quick Lock wipes all buffers and closes the editor at once.
  final bool protected;
  final void Function(String) onNotice;

  @override
  State<TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends State<TextEditor> {
  late final text = TextEditingController(text: widget.source?.text ?? widget.text ?? '');
  final _focusNode = FocusNode();
  final find = TextEditingController(), replace = TextEditingController();
  late bool preview = widget.previewInitially && markdown && (widget.text == null || widget.source != null);
  bool saving = false;
  bool finding = false, focus = false;
  /// Reading theme matching PDF/EPUB: 0 dark glass, 1 light paper, 2 sepia.
  int _theme = 0;
  double _fontScale = 1.0;
  bool _showZoom = false;
  late String saved = text.text;
  final _undo = <String>[];
  String _lastSnapshot = '';
  final int _lockEpoch = secretsLocked.value;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _lastSnapshot = text.text;
    if (widget.protected) secretsLocked.addListener(_onSecretsLocked);
  }

  void _onSecretsLocked() {
    if (!widget.protected || secretsLocked.value == _lockEpoch || _locked) return;
    final hadUnsaved = dirty;
    _locked = true;
    text.clear();
    find.clear();
    replace.clear();
    _undo.clear();
    saved = '';
    _lastSnapshot = '';
    if (hadUnsaved) {
      markDiscardedUnsavedEditsOnLock();
    }
    if (mounted) closeAtLock(context);
    if (hadUnsaved) {
      WidgetsBinding.instance.addPostFrameCallback((_) => flushDiscardedEditsNoticeIfUnlocked());
    }
  }

  bool get markdown {
    final name = widget.name.toLowerCase();
    return name.endsWith('.md') || name.endsWith('.markdown') || office;
  }

  /// A DOCX or ODT made in the app: written as Markdown, saved as a document.
  bool get office {
    final name = widget.name.toLowerCase();
    return name.endsWith('.docx') || name.endsWith('.odt');
  }

  bool get dirty => text.text != saved;

  void _pushUndo() {
    if (text.text == _lastSnapshot) return;
    _undo.add(_lastSnapshot);
    if (_undo.length > 40) _undo.removeAt(0);
    _lastSnapshot = text.text;
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    final prev = _undo.removeLast();
    _lastSnapshot = prev;
    setState(() {
      text.value = TextEditingValue(text: prev, selection: TextSelection.collapsed(offset: prev.length));
    });
    Haptics.tap();
  }

  Future<void> _save() async {
    if (_locked) return;
    final source = widget.source;
    if (source == null) {
      setState(() => saved = text.text);
      Haptics.success();
      widget.onNotice(t.editorSavedName(widget.name));
      return;
    }
    if (saving || !dirty) return;
    final value = text.text;
    setState(() => saving = true);
    try {
      await source.save(value);
      if (mounted && !_locked) setState(() => saved = value);
      Haptics.success();
      widget.onNotice(t.editorSavedName(widget.name));
    } on FileChanged {
      if (mounted && !_locked) _changedElsewhere(source, value);
    } catch (_) {
      Haptics.error();
      widget.onNotice(t.editorSaveFailedName(widget.name));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  /// The file changed after it was opened: it is never overwritten; the owner may keep the edit as a copy.
  void _changedElsewhere(TextSource source, String value) => showGlassSheet<void>(context, title: t.editorFileChangedTitle,
      subtitle: t.editorFileChangedSub, body: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AccentButton(label: t.editorSaveAsCopy, icon: 'copy', onTap: () async {
            Navigator.of(sheet).pop();
            try {
              final name = await source.saveCopy(value);
              if (mounted && !_locked) setState(() => saved = value);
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

  @override
  void dispose() {
    if (widget.protected) {
      secretsLocked.removeListener(_onSecretsLocked);
      text.clear();
      find.clear();
      replace.clear();
      _undo.clear();
      saved = '';
      _lastSnapshot = '';
    }
    text.dispose();
    _focusNode.dispose();
    find.dispose();
    replace.dispose();
    super.dispose();
  }

  /// Wraps the selection (or inserts at the cursor) with [left] and [right].
  void _wrap(String left, String right) {
    _pushUndo();
    final sel = text.selection.isValid ? text.selection : TextSelection.collapsed(offset: text.text.length);
    final inner = sel.textInside(text.text);
    final next = text.text.replaceRange(sel.start, sel.end, '$left$inner$right');
    _lastSnapshot = next;
    setState(() => text.value = TextEditingValue(text: next,
        selection: TextSelection.collapsed(offset: sel.start + left.length + inner.length)));
    _focusNode.requestFocus();
  }

  /// Puts [prefix] at the start of the current line (replacing a leading `/` slash command if present).
  void _line(String prefix) {
    _pushUndo();
    final at = text.selection.isValid ? text.selection.start : text.text.length;
    final start = at == 0 ? 0 : text.text.lastIndexOf('\n', at - 1) + 1;
    final lineText = text.text.substring(start, at);
    final replaceEnd = lineText == '/' ? at : start;
    final next = text.text.replaceRange(start, replaceEnd, prefix);
    _lastSnapshot = next;
    final nextOffset = replaceEnd == at ? start + prefix.length : at + prefix.length;
    setState(() => text.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: nextOffset)));
    _focusNode.requestFocus();
  }

  /// Inserts a multi-line block at the cursor (replacing a standalone `/` slash line if present).
  void _insertBlock(String block) {
    _pushUndo();
    final sel = text.selection.isValid ? text.selection : TextSelection.collapsed(offset: text.text.length);
    final start = sel.start == 0 ? 0 : text.text.lastIndexOf('\n', sel.start - 1) + 1;
    final linePrefix = text.text.substring(start, sel.start);
    final from = linePrefix == '/' ? start : sel.start;
    final prefix = from > 0 && text.text[from - 1] != '\n' ? '\n' : '';
    final payload = '$prefix$block';
    final next = text.text.replaceRange(from, sel.end, payload);
    _lastSnapshot = next;
    setState(() => text.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: from + payload.length)));
    _focusNode.requestFocus();
  }

  /// Whether the cursor sits right after a standalone `/` on a new line (Obsidian slash-command cue).
  bool get _atSlashCommand {
    if (!markdown || preview) return false;
    final sel = text.selection;
    if (!sel.isValid || !sel.isCollapsed || sel.start == 0) return false;
    final start = text.text.lastIndexOf('\n', sel.start - 1) + 1;
    return text.text.substring(start, sel.start) == '/';
  }

  /// Ticks or unticks a task line from the preview.
  void _toggle(int index) {
    _pushUndo();
    final lines = text.text.split('\n');
    final l = lines[index];
    lines[index] = l.startsWith('- [ ] ') ? l.replaceFirst('- [ ] ', '- [x] ') : l.replaceFirst('- [x] ', '- [ ] ');
    final next = lines.join('\n');
    _lastSnapshot = next;
    setState(() => text.text = next);
    Haptics.tap();
  }

  int get matches => find.text.isEmpty ? 0 : find.text.allMatches(text.text).length;

  /// Obsidian-style expandable block & formatting menu.
  void _formatMenu() => showGlassSheet<void>(
        context,
        title: t.editorInsertBlockTitle,
        subtitle: t.editorMarkdownSub,
        body: (sheet) {
          void pick(VoidCallback fn) {
            Navigator.of(sheet).pop();
            fn();
          }
          Widget pill(String label, VoidCallback fn) => Pressable(
                onTap: () => pick(fn),
                child: Glass2(
                  depth: 1,
                  radius: 13,
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                  child: Text(label, style: ts(13, weight: FontWeight.w600)),
                ),
              );
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.editorHeadingsSection, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              pill(t.editorMdH1, () => _line('# ')),
              pill(t.editorMdH2, () => _line('## ')),
              pill(t.editorMdH3, () => _line('### ')),
              pill(t.editorMdBold, () => _wrap('**', '**')),
              pill(t.editorMdItalic, () => _wrap('*', '*')),
              if (!office) pill(t.editorMdStrike, () => _wrap('~~', '~~')),
            ]),
            const SizedBox(height: 14),
            Text(t.editorListsSection, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
            const SizedBox(height: 8),
            GlassList(children: [
              GlassRow(icon: 'check', title: t.editorMdChecklist, subtitle: t.editorMdChecklistSub, onTap: () => pick(() => _line('- [ ] '))),
              GlassRow(icon: 'grid', title: t.editorMdBulletList, subtitle: t.editorMdBulletSub, onTap: () => pick(() => _line('- '))),
              GlassRow(icon: 'documentCat', title: t.editorMdNumberedList, subtitle: t.editorMdNumberedSub, onTap: () => pick(() => _line('1. '))),
              GlassRow(icon: 'edit', title: t.editorMdQuote, subtitle: t.editorMdQuoteSub, onTap: () => pick(() => _line('> '))),
              GlassRow(icon: 'documentCat', title: t.editorMdCodeBlock, subtitle: t.editorMdCodeSub, onTap: () => pick(() => _insertBlock('```\n\n```\n'))),
              GlassRow(icon: 'grid', title: t.editorMdTable, subtitle: t.editorMdTableSub,
                  onTap: () => pick(() => _insertBlock(t.editorMdTableTemplate))),
              if (!office) GlassRow(icon: 'globe', title: t.editorMdLink, subtitle: t.editorMdLinkSub, onTap: () => pick(() => _wrap('[', '](https://)'))),
              GlassRow(icon: 'next', title: t.editorMdDivider, subtitle: '---', onTap: () => pick(() => _insertBlock('---\n'))),
            ]),
          ]);
        },
      );

  /// Unified document settings menu matching PDF & EPUB viewers (reading theme, font size, reading mode).
  void _docMenu() => showGlassSheet<void>(
        context,
        title: t.editorViewTitle,
        subtitle: widget.name,
        body: (sheet) => StatefulBuilder(
          builder: (context, setSheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t.viewerReadingTheme, style: ts(12, color: Palette.faint)),
            const SizedBox(height: 6),
            Segmented(
              options: [(0, t.viewerThemeGlass), (1, t.viewerThemeLight), (2, t.viewerThemeSepia)],
              value: _theme,
              onChanged: (v) {
                setState(() => _theme = v as int);
                setSheet(() {});
              },
            ),
            const SizedBox(height: 14),
            DocumentZoomMenuSection(
              zoom: _fontScale,
              onChanged: (v) {
                setState(() => _fontScale = clampDocZoom(v));
                setSheet(() {});
              },
            ),
            const SizedBox(height: 12),
            GlassList(children: [
              GlassRow(
                icon: 'expand',
                title: t.viewerReadingMode,
                subtitle: t.viewerReadingModeSub,
                onTap: () {
                  Navigator.of(sheet).pop();
                  setState(() { focus = true; finding = false; _showZoom = false; });
                },
              ),
              if (dirty)
                GlassRow(
                  icon: 'check',
                  title: t.editorSaveChanges,
                  tint: Palette.accent,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    _save();
                  },
                ),
            ]),
          ]),
        ),
      );

  (Color?, Color, Color) _themeColors() => switch (_theme) {
        1 => (const Color(0xFFF6F4EE), const Color(0xFF1F1D1A), const Color(0xFF6B655D)),
        2 => (const Color(0xFFF3E9D2), const Color(0xFF33281A), const Color(0xFF7A664C)),
        _ => (null, Palette.text, Palette.faint),
      };

  Widget? _bottomBar(BuildContext context) {
    if (focus) return null;
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final zoomStrip = _showZoom
        ? Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: DocumentZoomBar(zoom: _fontScale, onChanged: (v) => setState(() => _fontScale = v)),
          )
        : null;
    if (markdown && !preview) {
      return Padding(
        padding: EdgeInsets.only(bottom: kb > 0 ? kb : 0),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ?zoomStrip,
          if (_atSlashCommand)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Center(
                child: Pressable(
                  onTap: _formatMenu,
                  child: Glass2(
                    radius: 16,
                    liveBlur: true,
                    tint: Palette.accentWash,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      RefIcon('plus', size: 15, color: Palette.accent),
                      const SizedBox(width: 6),
                      Text(t.editorInsertBlockHint, style: ts(12.5, weight: FontWeight.w600, color: Palette.text)),
                    ]),
                  ),
                ),
              ),
            ),
          Glass2(
            radius: 22,
            liveBlur: true,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Row(children: [
              ToolButton(icon: 'plus', active: _atSlashCommand, size: 38, onTap: _formatMenu),
              const SizedBox(width: 2),
              _QuickKey('B', bold: true, onTap: () => _wrap('**', '**')),
              _QuickKey('I', italic: true, onTap: () => _wrap('*', '*')),
              _QuickKey('☐', onTap: () => _line('- [ ] ')),
              _QuickKey('•', onTap: () => _line('- ')),
              if (!office) _QuickKey('</>', onTap: () => _wrap('`', '`')),
              const Spacer(),
              if (_undo.isNotEmpty) ToolButton(icon: 'rotate', size: 36, onTap: _doUndo),
              ToolButton(icon: 'eye', size: 38, onTap: () {
                FocusScope.of(context).unfocus();
                setState(() => preview = true);
              }),
              if (dirty) ToolButton(icon: 'check', active: true, size: 38, onTap: _save),
            ]),
          ),
        ]),
      );
    }
    if (!markdown && dirty) {
      return Padding(
        padding: EdgeInsets.only(bottom: kb > 0 ? kb : 0),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ?zoomStrip,
          Glass2(
            radius: 22,
            liveBlur: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(children: [
              Text(t.editorUnsavedChanges, style: ts(12.5, color: Palette.faint)),
              const Spacer(),
              if (_undo.isNotEmpty) ToolButton(icon: 'rotate', size: 36, onTap: _doUndo),
              const SizedBox(width: 4),
              AccentButton(label: saving ? t.commonSaving : t.commonSave, icon: 'check', onTap: _save),
            ]),
          ),
        ]),
      );
    }
    if (_showZoom) {
      return Padding(
        padding: EdgeInsets.only(bottom: kb > 0 ? kb : 0),
        child: DocumentZoomBar(zoom: _fontScale, onChanged: (v) => setState(() => _fontScale = v)),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final words = RegExp(r'\S+').allMatches(text.text).length;
    final (surface, fg, muted) = _themeColors();
    final modeLabel = markdown ? (preview ? t.mediaPropReading : t.commonEdit) : t.viewerToolText;
    final zoomPct = (_fontScale * 100).round();
    final card = surface == null
        ? Glass2(
            depth: 1,
            radius: 22,
            padding: const EdgeInsets.all(18),
            child: _content(fg, muted),
          )
        : Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
            ),
            child: _content(fg, muted),
          );

    return UnsavedGuard(name: widget.name, dirty: dirty, save: () async { await _save(); return !dirty; }, child: ToolScaffold(
      title: '${dirty ? '• ' : ''}${widget.name}',
      subtitle: t.editorStatusWordsZoom(modeLabel, words, zoomPct),
      chrome: !focus,
      maxWidth: 820,
      actions: [
        if (markdown)
          ToolButton(
            icon: 'edit',
            active: !preview,
            onTap: () {
              setState(() => preview = !preview);
              if (!preview) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _focusNode.requestFocus());
              } else {
                FocusScope.of(context).unfocus();
              }
            },
          ),
        ToolButton(icon: 'zoom', active: _showZoom || zoomPct != 100, onTap: () => setState(() => _showZoom = !_showZoom)),
        ToolButton(icon: 'search', active: finding, onTap: () => setState(() { finding = !finding; if (finding) preview = false; })),
        if (dirty) ToolButton(icon: 'check', active: true, onTap: _save),
        ToolButton(icon: 'more', onTap: _docMenu),
      ],
      bottom: _bottomBar(context),
      body: GestureDetector(
        onDoubleTap: preview || focus ? () => setState(() => focus = !focus) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: finding
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Glass2(
                      depth: 1,
                      radius: 16,
                      padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
                      child: Column(children: [
                        Row(children: [
                          Expanded(
                            child: _Field(
                              controller: find,
                              hint: t.commonFind,
                              protected: widget.protected,
                              onChanged: () => setState(() {}),
                            ),
                          ),
                          Text('$matches', style: ts(12, color: Palette.faint)),
                        ]),
                        Row(children: [
                          Expanded(
                            child: _Field(
                              controller: replace,
                              hint: t.editorReplaceHint,
                              protected: widget.protected,
                              onChanged: () {},
                            ),
                          ),
                          TextButtonLike(t.mediaAll, () {
                            if (find.text.isEmpty) return;
                            _pushUndo();
                            final n = matches;
                            final next = text.text.replaceAll(find.text, replace.text);
                            _lastSnapshot = next;
                            setState(() => text.text = next);
                            widget.onNotice(t.editorReplacedCount(n));
                          }),
                        ]),
                      ]),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          card,
          if (focus)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Center(
                child: Pressable(
                  onTap: () => setState(() => focus = false),
                  child: Glass2(
                    depth: 1,
                    radius: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: Text(t.editorExitReadingMode, style: ts(12.5, weight: FontWeight.w500)),
                  ),
                ),
              ),
            ),
        ]),
      ),
    ));
  }

  Widget _content(Color fg, Color muted) => preview
      ? _Markdown(text.text, onToggle: _toggle, fg: fg, muted: muted, scale: _fontScale)
      : TextField(
          controller: text,
          focusNode: _focusNode,
          maxLines: null,
          minLines: 18,
          enableIMEPersonalizedLearning: !widget.protected,
          enableSuggestions: !widget.protected,
          autocorrect: !widget.protected,
          onChanged: (_) {
            if ((text.text.length - _lastSnapshot.length).abs() >= 12 || text.text.endsWith('\n')) {
              _pushUndo();
            }
            setState(() {});
          },
          style: TextStyle(
            fontFamily: markdown ? fontFamily : 'monospace',
            fontSize: 14.5 * _fontScale,
            height: 1.65,
            color: fg,
          ),
          cursorColor: Palette.accent,
          decoration: InputDecoration(
            border: InputBorder.none,
            isCollapsed: true,
            hintText: markdown ? t.editorMarkdownPlaceholder : t.editorPlainPlaceholder,
            hintStyle: TextStyle(fontFamily: fontFamily, fontSize: 14.5 * _fontScale, color: muted),
          ),
        );
}

class _QuickKey extends StatelessWidget {
  const _QuickKey(this.label, {required this.onTap, this.bold = false, this.italic = false});
  final String label;
  final VoidCallback onTap;
  final bool bold, italic;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          height: 36,
          constraints: const BoxConstraints(minWidth: 36),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          child: Text(
            label,
            style: ts(13.5, weight: bold ? FontWeight.w800 : FontWeight.w600).copyWith(
              fontStyle: italic ? FontStyle.italic : null,
            ),
          ),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.hint, required this.onChanged, this.protected = false});
  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;
  final bool protected;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        enableIMEPersonalizedLearning: !protected,
        enableSuggestions: !protected,
        autocorrect: !protected,
        onChanged: (_) => onChanged(),
        style: ts(14),
        cursorColor: Palette.accent,
        decoration: InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          hintText: hint,
          hintStyle: ts(13.5, color: Palette.faint),
        ),
      );
}

class TextButtonLike extends StatelessWidget {
  const TextButtonLike(this.label, this.onTap, {super.key});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Container(margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(11), gradient: Palette.accentFill),
      child: Text(label, style: ts(12.5, weight: FontWeight.w600, color: Palette.ink))));
}

/// Clean Markdown reader matching LiveOfficeViewer & LivePdfViewer typography and themes.
class _Markdown extends StatelessWidget {
  const _Markdown(this.source, {required this.onToggle, required this.fg, required this.muted, required this.scale});
  final String source;
  final ValueChanged<int> onToggle;
  final Color fg, muted;
  final double scale;

  TextSpan _inline(String s, TextStyle style) {
    final spans = <TextSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*|~~(.+?)~~|`(.+?)`|\[(.+?)\]\((.+?)\)');
    var at = 0;
    for (final m in re.allMatches(s)) {
      spans.add(TextSpan(text: s.substring(at, m.start)));
      if (m.group(1) != null) {
        spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
      } else if (m.group(3) != null) {
        spans.add(TextSpan(text: m.group(3), style: TextStyle(color: muted, decoration: TextDecoration.lineThrough)));
      } else if (m.group(4) != null) {
        spans.add(TextSpan(text: ' ${m.group(4)} ', style: TextStyle(fontFamily: 'monospace', backgroundColor: fg.withValues(alpha: .1))));
      } else {
        spans.add(TextSpan(text: m.group(5), style: TextStyle(color: Palette.blue, decoration: TextDecoration.underline)));
      }
      at = m.end;
    }
    spans.add(TextSpan(text: s.substring(at)));
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final body = TextStyle(fontFamily: fontFamily, fontSize: 14.5 * scale, height: 1.62, color: fg);
    final lines = source.split('\n');
    final widgets = <Widget>[];
    var inCode = false;
    final codeBuf = StringBuffer();

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        if (!inCode) {
          inCode = true;
          codeBuf.clear();
        } else {
          inCode = false;
          widgets.add(Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: fg.withValues(alpha: .07),
              border: Border.all(color: fg.withValues(alpha: .12)),
            ),
            child: SelectableText(
              codeBuf.toString().trimRight(),
              style: TextStyle(fontFamily: 'monospace', fontSize: 12.5 * scale, height: 1.5, color: fg),
            ),
          ));
        }
        continue;
      }
      if (inCode) {
        codeBuf.writeln(line);
        continue;
      }

      if (line.startsWith('# ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: Text(line.substring(2), style: TextStyle(fontFamily: fontFamily, fontSize: 23 * scale, fontWeight: FontWeight.w700, color: fg)),
        ));
      } else if (line.startsWith('## ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 5),
          child: Text(line.substring(3), style: TextStyle(fontFamily: fontFamily, fontSize: 18 * scale, fontWeight: FontWeight.w600, color: fg)),
        ));
      } else if (line.startsWith('### ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(line.substring(4), style: TextStyle(fontFamily: fontFamily, fontSize: 15.5 * scale, fontWeight: FontWeight.w600, color: fg)),
        ));
      } else if (line.startsWith('- [ ] ') || line.startsWith('- [x] ')) {
        final checked = line.startsWith('- [x] ');
        final idx = i;
        widgets.add(Pressable(
          onTap: () => onToggle(idx),
          child: Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 2), child: RoundCheck(on: checked)),
              const SizedBox(width: 10),
              Expanded(child: Text.rich(_inline(line.substring(6), checked ? body.copyWith(color: muted, decoration: TextDecoration.lineThrough) : body))),
            ]),
          ),
        ));
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('•  ', style: body.copyWith(color: Palette.accent, fontWeight: FontWeight.w700)),
            Expanded(child: Text.rich(_inline(line.substring(2), body))),
          ]),
        ));
      } else if (line.startsWith('> ')) {
        widgets.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: Palette.accent, width: 3)),
            color: fg.withValues(alpha: .04),
          ),
          child: Text.rich(_inline(line.substring(2), body.copyWith(color: muted, fontStyle: FontStyle.italic))),
        ));
      } else if (line.trim() == '---' || line.trim() == '***') {
        widgets.add(Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 12), color: fg.withValues(alpha: .16)));
      } else if (line.trim().isEmpty) {
        widgets.add(const SizedBox(height: 8));
      } else {
        widgets.add(Padding(padding: const EdgeInsets.only(bottom: 4), child: Text.rich(_inline(line, body))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widgets);
  }
}

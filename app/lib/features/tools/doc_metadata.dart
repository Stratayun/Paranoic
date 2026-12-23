import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/services/core_services.dart';

/// Document extensions supported by pure-Rust metadata read/strip/replace.
const metadataDocExtensions = {'pdf', 'docx', 'xlsx', 'pptx', 'odt', 'ods', 'odp'};

bool isMetadataDocument(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot >= name.length - 1) return false;
  return metadataDocExtensions.contains(name.substring(dot + 1).toLowerCase());
}

/// Reusable 4-field metadata editor (author, description, date, place) owning its own
/// [TextEditingController]s so disposal always happens safely after the sheet dismiss animation.
class CustomMetadataForm extends StatefulWidget {
  const CustomMetadataForm({
    super.key,
    this.initialAuthor = '',
    this.initialDescription = '',
    this.initialDate = '',
    this.initialPlace = '',
    required this.onSave,
  });

  final String initialAuthor;
  final String initialDescription;
  final String initialDate;
  final String initialPlace;
  final Future<void> Function(String author, String description, String date, String place) onSave;

  @override
  State<CustomMetadataForm> createState() => _CustomMetadataFormState();
}

class _CustomMetadataFormState extends State<CustomMetadataForm> {
  late final _author = TextEditingController(text: widget.initialAuthor);
  late final _desc = TextEditingController(text: widget.initialDescription);
  late final _date = TextEditingController(text: widget.initialDate);
  late final _place = TextEditingController(text: widget.initialPlace);
  var _busy = false;

  @override
  void dispose() {
    _author.dispose();
    _desc.dispose();
    _date.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onSave(_author.text, _desc.text, _date.text, _place.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (ctrl, label, hint) in [
          (_author, t.viewerMetaAuthor, t.viewerMetaAuthorHint),
          (_desc, t.viewerMetaDescription, t.viewerMetaDescriptionHint),
          (_date, t.viewerMetaDate, t.viewerMetaDateHint),
          (_place, t.viewerMetaPlace, t.viewerMetaPlaceHint),
        ]) ...[
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 4), child: Text(label, style: ts(12, weight: FontWeight.w600, color: Palette.faint))),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Glass2(
              depth: 1,
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TextField(
                controller: ctrl,
                enabled: !_busy,
                style: ts(14.5),
                cursorColor: Palette.accent,
                decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: ts(13.5, color: Palette.faint)),
              ),
            ),
          ),
        ],
        AccentButton(
          label: _busy ? t.viewerSavingWithMeta : t.viewerSaveCopyWithTags,
          icon: 'check',
          onTap: _submit,
        ),
      ]);
}

/// Inspects metadata of a PDF or Office document and offers non-destructive stripping (`_clean`)
/// or custom tag replacement (`_meta`) into a sibling file.
Future<void> showDocumentMetadataSheet(
  BuildContext context,
  CoreServices services,
  String placeId,
  String path,
  String name,
  ValueChanged<String> notice, {
  VoidCallback? onChanged,
}) async {
  final futureMeta = services.documentMetadataRead(placeId, path);
  await showGlassSheet<void>(
    context,
    title: name,
    subtitle: t.viewerInfoAndMeta,
    body: (sheet) => FutureBuilder<DocMetadataInfo>(
      future: futureMeta,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
        }
        final meta = snap.data;
        if (meta == null) {
          return Text(t.viewerWriteMetaFailed, style: ts(13, color: Palette.sand));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GlassList(children: [
            GlassRow(icon: 'documentCat', title: t.commonFile, subtitle: '$name (${meta.format.toUpperCase()})', trailing: const SizedBox()),
            if (meta.author.isNotEmpty) GlassRow(icon: 'edit', title: t.viewerMetaAuthor, subtitle: meta.author, trailing: const SizedBox()),
            if (meta.title.isNotEmpty) GlassRow(icon: 'info', title: t.viewerMetaTitle, subtitle: meta.title, trailing: const SizedBox()),
            if (meta.description.isNotEmpty) GlassRow(icon: 'documentCat', title: t.viewerMetaDescription, subtitle: meta.description, trailing: const SizedBox()),
            if (meta.date.isNotEmpty) GlassRow(icon: 'clock', title: t.viewerMetaDate, subtitle: meta.date, trailing: const SizedBox()),
            if (meta.place.isNotEmpty) GlassRow(icon: 'globe', title: t.viewerMetaPlace, subtitle: meta.place, trailing: const SizedBox()),
            if (meta.software.isNotEmpty) GlassRow(icon: 'settings', title: t.viewerMetaSoftware, subtitle: meta.software, trailing: const SizedBox()),
            if (meta.hasExtra)
              GlassRow(icon: 'shield', title: t.viewerMetaExtraTitle, subtitle: t.viewerMetaExtraPresent, tint: Palette.sand, trailing: const SizedBox()),
            if (meta.hasCommentsOrRevisions)
              GlassRow(icon: 'edit', title: t.viewerMetaCommentsTitle, subtitle: t.viewerMetaCommentsPresent, tint: Palette.sand, trailing: const SizedBox()),
            if (meta.hasAttachments)
              GlassRow(icon: 'documentCat', title: t.viewerMetaAttachmentsTitle, subtitle: t.viewerMetaAttachmentsPresent, tint: Palette.sand, trailing: const SizedBox()),
            if (meta.hasSignatures)
              GlassRow(icon: 'shield', title: t.viewerMetaSignaturesTitle, subtitle: t.viewerMetaSignaturesPresent, tint: Palette.sand, trailing: const SizedBox()),
            if (meta.hasIncrementalRevisions)
              GlassRow(icon: 'clock', title: t.viewerMetaRevisionsTitle, subtitle: t.viewerMetaRevisionsPresent, tint: Palette.sand, trailing: const SizedBox()),
            if (meta.isEmpty)
              GlassRow(icon: 'check', title: t.viewerMetaNone, tint: Palette.green, trailing: const SizedBox()),
          ]),
          const SizedBox(height: 12),
          GhostButton(
            label: t.viewerStripDocBasic,
            icon: 'shield',
            onTap: () async {
              Navigator.of(sheet).pop();
              notice(t.viewerCreatingCleanCopy);
              try {
                final saved = await services.documentMetadataStrip(placeId, path, extended: false);
                Haptics.success();
                LiveCore.active?.invalidateListings();
                onChanged?.call();
                notice(t.viewerCleanCopySaved(saved));
              } catch (_) {
                Haptics.error();
                notice(t.viewerStripMetaFailed);
              }
            },
          ),
          const SizedBox(height: 8),
          GhostButton(
            label: t.viewerStripDocExtended,
            icon: 'shield',
            onTap: () async {
              Navigator.of(sheet).pop();
              notice(t.viewerCreatingCleanCopy);
              try {
                final saved = await services.documentMetadataStrip(placeId, path, extended: true);
                Haptics.success();
                LiveCore.active?.invalidateListings();
                onChanged?.call();
                notice(t.viewerCleanCopySaved(saved));
              } catch (_) {
                Haptics.error();
                notice(t.viewerStripMetaFailed);
              }
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4, right: 4, bottom: 8),
            child: Text(t.viewerStripDocExtendedHint, style: ts(11.5, color: Palette.faint)),
          ),
          GhostButton(
            label: t.viewerCustomTags,
            icon: 'edit',
            onTap: () {
              Navigator.of(sheet).pop();
              unawaited(_showCustomDocEditor(context, services, placeId, path, meta, notice, onChanged: onChanged));
            },
          ),
        ]);
      },
    ),
  );
}

Future<void> _showCustomDocEditor(
  BuildContext context,
  CoreServices services,
  String placeId,
  String path,
  DocMetadataInfo existing,
  ValueChanged<String> notice, {
  VoidCallback? onChanged,
}) =>
    showGlassSheet<void>(
      context,
      title: t.viewerCustomMetaTitle,
      subtitle: t.viewerCustomMetaSub,
      avoidKeyboard: true,
      body: (sheet) => CustomMetadataForm(
        initialAuthor: existing.author,
        initialDescription: existing.description,
        initialDate: existing.date,
        initialPlace: existing.place,
        onSave: (author, desc, date, place) async {
          try {
            final saved = await services.documentMetadataWrite(
              placeId,
              path,
              author: author,
              description: desc,
              date: date,
              place: place,
            );
            if (sheet.mounted) Navigator.of(sheet).pop();
            Haptics.success();
            LiveCore.active?.invalidateListings();
            onChanged?.call();
            notice(t.commonSavedItem(saved));
          } catch (_) {
            Haptics.error();
            notice(t.viewerWriteMetaFailed);
          }
        },
      ),
    );

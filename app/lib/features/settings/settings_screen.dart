import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show LicenseEntry, LicenseRegistry;
import 'package:flutter/services.dart' show Clipboard, ClipboardData, rootBundle;
import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/pressable.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/features/protection/app_lock.dart' show AppLockSettings;
import 'package:paranoic/features/settings/default_apps.dart';
import 'package:paranoic/features/settings/settings_schema.dart';
import 'package:paranoic/features/tools/tools.dart' show openTool;
import 'package:paranoic/features/welcome/bot_tour.dart' show startBotTour;
import 'package:paranoic/main.dart' show core;
import 'package:paranoic/services/app_start.dart' show openAppSettings, requestStorageAccess, revokeRuntimePermissions;
import 'package:paranoic/services/native_licenses.dart';
import 'package:paranoic/platform/device.dart';

/// Settings: a hub of sections with a search over every setting, and one page per section.
/// On wide screens the hub stays on the left and the open section on the right.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.onBack, required this.onNotice, this.initialPage});
  final VoidCallback onBack;
  final void Function(String) onNotice;
  final String? initialPage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String? page = widget.initialPage;
  final search = TextEditingController();

  @override
  void dispose() { search.dispose(); super.dispose(); }

  void open(String id) => setState(() { page = id; search.clear(); });

  void act(Act a) {
    switch (a.notice) {
      case 'reset:look':
        appTheme.value = glassTheme;
        UiPrefs.solid.value = false;
        UiPrefs.blur.value = 1;
        UiPrefs.textScale.value = 1;
        UiPrefs.motion.value = true;
        Prefs.reset('look.');
        widget.onNotice(t.settingsLookResetNotice);
      case 'welcome:restart':
        Prefs.set('system.welcomeDone', false);
      case 'tour:start':
        widget.onBack();
        startBotTour();
      case 'history:clear':
        final live = core;
        {
          live.clearRecentFiles().then((_) {
            if (mounted) widget.onNotice(t.settingsRecentForgottenNotice);
          }, onError: (Object _) {
            if (mounted) widget.onNotice(t.homeRecentClearFailed);
          });
        }
      case 'reset:home':
        Prefs.reset('home.');
        widget.onNotice(t.settingsHomeResetNotice);
      case 'haptic:test':
        () async {
          Haptics.tap();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          Haptics.success();
          await Future<void>.delayed(const Duration(milliseconds: 600));
          await Haptics.error();
        }();
        widget.onNotice(Prefs.get<bool>('system.haptics') ? t.settingsHapticsTestNotice : t.settingsHapticsOffNotice);
      case 'about:version':
        _facts(t.settingsVersionTitle, [
          ('appinfo', 'Paranoic', appVersion),
          ('shield', t.settingsCoreLabel, t.settingsCoreValue),
          ('settings', t.settingsPlatformLabel, Device.current.name),
        ]);
      case 'about:cert':
        _facts(t.settingsSigningKeyTitle, [('key', 'SHA-256', releaseCertificate)], copy: releaseCertificate,
            remark: t.settingsSigningKeyNote);
      case 'about:license':
        rootBundle.loadString('assets/LICENSE.txt').then((text) {
          if (!mounted) return;
          pushTool(context, ToolScaffold(title: 'GNU AGPL 3.0', subtitle: t.settingsAppLicenseTitle,
              body: SelectableText(text, style: ts(11.5, height: 17))));
        }, onError: (Object _) => widget.onNotice(t.settingsLicenseUnavailable));
      case 'about:thirdparty':
        pushTool(context, const _ThirdPartyLicensesScreen());
      case 'about:privacy':
        _facts(t.settingsPrivacyTitle, [
          ('shield', t.spaceDevice, t.settingsPrivacyLocalTitle),
          ('globe', t.settingsNetworkSection, t.settingsPrivacyNetworkBody),
          ('monitoring', t.settingsAnalyticsLabel, t.settingsAnalyticsBody),
        ]);
      case 'about:source':
        Clipboard.setData(const ClipboardData(text: sourceUrl));
        widget.onNotice(t.settingsSourceCopied);
      case 'about:bug':
        Clipboard.setData(const ClipboardData(text: '$sourceUrl/issues'));
        widget.onNotice(t.settingsBugLinkCopied);
        openTool(context, 'diagnostics', core, widget.onNotice);
      case 'tool:diagnostics':
        openTool(context, 'diagnostics', core, widget.onNotice);
      case 'tool:formats':
        openTool(context, 'formats', core, widget.onNotice);
      default:
        widget.onNotice(a.notice);
    }
  }

  void _facts(String title, List<(String, String, String)> rows, {String? copy, String? remark}) => showGlassSheet<void>(context,
      title: title, body: (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassList(children: [
              for (final (icon, name, value) in rows)
                GlassRow(icon: icon, title: name, subtitle: value, subtitleLines: 4, trailing: const SizedBox()),
            ]),
            if (remark != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(remark, style: ts(11.5, color: Palette.faint))),
            if (copy != null) ...[
              const SizedBox(height: 10),
              GhostButton(label: t.commonCopyAction, icon: 'copy', onTap: () {
                Clipboard.setData(ClipboardData(text: copy));
                widget.onNotice(t.commonCopied);
              }),
            ],
          ]));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Prefs.values, appTheme, UiPrefs.solid, UiPrefs.blur, UiPrefs.textScale, UiPrefs.motion]),
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 860;
          final pages = settingsPages(_custom);
          final current = pages.where((p) => p.id == (page ?? (wide ? pages.first.id : null))).firstOrNull;
          final hub = _Hub(pages: pages, selected: wide ? current?.id : null, search: search, onOpen: open,
              onSearch: () => setState(() {}));
          final detail = current == null ? null : _PageView(page: current, onBack: wide ? null : () => setState(() => page = null), onAct: act,
              notice: widget.onNotice);
          // The title and the way out are in the shell's header.
          return wide
              ? Glass2(radius: 30, padding: const EdgeInsets.all(14), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 320, child: hub),
                const SizedBox(width: 14),
                Expanded(child: PaneSwitcher(child: KeyedSubtree(key: ValueKey(current?.id), child: detail!))),
              ]))
              : PaneSwitcher(child: KeyedSubtree(key: ValueKey(current?.id), child: detail ?? hub));
        }),
      );

  /// Takes back what can be taken from inside the app and leads to the system pages for the rest.
  void _revokeAll(BuildContext context, void Function(String) notice, bool filesOff) => showGlassSheet<void>(context,
      title: t.settingsRevokePermsTitle, subtitle: t.settingsRevokePermsSub, body: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassList(children: [
              GlassRow(icon: 'scan', title: t.settingsRevokeStepCamera, subtitle: t.settingsRevokeStepCameraSub, onTap: () async {
                final held = await revokeRuntimePermissions();
                notice(held == 0 ? t.settingsCameraNotGranted : t.settingsCameraWillRevoke);
              }),
              GlassRow(icon: 'permissions', title: t.settingsRevokeStepAllFiles, subtitle: filesOff ? t.settingsAllFilesAlreadyOff : t.settingsAllFilesToggleNote,
                  tint: filesOff ? Palette.green : null, onTap: filesOff ? null : requestStorageAccess),
              GlassRow(icon: 'settings', title: t.settingsRevokeStepOther, subtitle: t.settingsAndroidAppPageSub, onTap: openAppSettings),
            ]),
            const SizedBox(height: 8),
            Text(t.settingsRevokeAndroidNote,
                style: ts(11.5, color: Palette.faint)),
          ]));

  Map<String, Custom> get _custom => {
        'access': Custom(t.welcomeStepFiles, (context, notice) {
          final live = core;
          if (Device.current.storageAccess == null) {
            return Text(t.settingsDesktopAccessNote, style: ts(12.5, color: Palette.faint));
          }
          return ValueListenableBuilder(valueListenable: live.storageNeeded, builder: (context, needed, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                GlassList(children: [
                  GlassRow(icon: needed ? 'x' : 'check', title: t.settingsAllFilesTitle,
                      subtitle: needed ? t.settingsAllFilesOffSub : t.settingsAllFilesOnSub,
                      tint: needed ? Palette.sand : Palette.green, trailing: const SizedBox()),
                  GlassRow(icon: 'scan', title: t.viewerMetaCamera, subtitle: t.settingsCameraAskedOnScan, trailing: const SizedBox()),
                ]),
                const SizedBox(height: 8),
                needed
                    ? AccentButton(label: t.settingsGrantInAndroid, icon: 'permissions', onTap: requestStorageAccess)
                    : GhostButton(label: t.settingsChangeInAndroid, icon: 'permissions', onTap: requestStorageAccess),
                const SizedBox(height: 6),
                Text(t.settingsAndroidSinglePermNote,
                    style: ts(11.5, color: Palette.faint)),
                const SizedBox(height: 12),
                GhostButton(label: t.settingsRevokePermsTitle, icon: 'x', onTap: () => _revokeAll(context, notice, needed)),
              ]));
        }),
        'places': Custom(t.settingsDrivesSection, (context, notice) {
          final places = core.places;
          return GlassList(children: [
            for (final p in places)
              GlassRow(icon: p.icon, title: p.title, subtitle: p.detail ?? p.value ?? '', trailing: const SizedBox()),
          ]);
        }),
        'mediaFolders': Custom(t.settingsExcludedFoldersTitle, (context, notice) {
          final excluded = Prefs.get<List<String>>('media.excludedFolders');
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.settingsExcludedFoldersTitle, style: ts(14, weight: FontWeight.w500)),
                Text(
                  excluded.isEmpty ? t.settingsExcludedFoldersNone : t.galleryHiddenFoldersCount(excluded.length),
                  style: ts(11.5, color: Palette.faint),
                ),
              ])),
              if (excluded.isNotEmpty)
                Pressable(
                  onTap: () {
                    Prefs.set('media.excludedFolders', <String>[]);
                    notice(t.settingsExcludedRestored);
                  },
                  child: Text(t.commonReset, style: ts(12, weight: FontWeight.w600, color: Palette.accent)),
                ),
            ]),
            if (excluded.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final key in excluded)
                  GlassChip(
                    label: '${key.split('/').where((s) => s.isNotEmpty).lastOrNull ?? key} ×',
                    selected: false,
                    onTap: () => Prefs.set('media.excludedFolders', [for (final k in excluded) if (k != key) k]),
                  ),
              ]),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(t.settingsExcludedConfigureHint, style: ts(11.5, color: Palette.faint)),
              ),
          ]);
        }),
        if (Device.current.defaultApps case final apps?)
          'defaults': Custom(t.defaultsTitle, (context, notice) => DefaultAppsCard(apps: apps, notice: notice),
              subtitle: [for (final (_, formats) in defaultFormats) ...formats].join(' ')),
        'biometrics': Custom(t.settingsAppSignInTitle, (context, notice) => AppLockSettings(notice: notice)),
        'hardware': Custom(t.settingsHwSecuritySection, (context, _) => const _HardwareSecurityCard()),
        'servers': Custom(t.cloudTitle, (context, notice) {
          final live = core;
          return FutureBuilder<int>(
            future: live.services.servers().then((s) => s.length, onError: (_) => 0),
            builder: (context, snap) {
              final count = snap.data ?? 0;
              return Pressable(
                onTap: () => openTool(context, 'servers', core, notice),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.cloudTitle, style: ts(14, weight: FontWeight.w500)),
                      Text(t.settingsCloudSub, style: ts(11.5, color: Palette.faint)),
                    ])),
                    const SizedBox(width: 8),
                    Text(count == 0 ? t.commonNoneLower : '$count', style: ts(12, color: Palette.faint)),
                    const SizedBox(width: 6),
                    RefIcon('chev', size: 15, color: Palette.faint),
                  ]),
                ),
              );
            },
          );
        }),
        'themes': Custom(
          t.settingsThemeTitle,
          (context, _) => LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 560 ? 6 : 3;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    for (var r = 0; r < appThemes.length; r += cols) ...[
                      if (r > 0) const SizedBox(height: 10),
                      Row(
                        children: [
                          for (var c = 0; c < cols; c++) ...[
                            if (c > 0) const SizedBox(width: 8),
                            Expanded(
                              child: r + c < appThemes.length
                                  ? _ThemeCard(
                                      theme: appThemes[r + c],
                                      selected: appTheme.value == appThemes[r + c],
                                      onTap: () {
                                        Haptics.tap();
                                        appTheme.value = appThemes[r + c];
                                      },
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          subtitle: appThemes.map((th) => th.name).join(', '),
        ),
        'textSize': Custom(t.settingsTextSizeTitle, (context, _) => _SliderRow(title: t.settingsTextSizeTitle, value: UiPrefs.textScale.value, min: .9, max: 1.2,
            divisions: 6, label: '${(UiPrefs.textScale.value * 100).round()}%', onChanged: (v) => UiPrefs.textScale.value = v)),
        'blur': Custom(t.settingsBlurTitle, (context, _) => _SliderRow(title: t.settingsBlurTitle, value: UiPrefs.blur.value, min: 0, max: 1.6,
            divisions: 8, label: UiPrefs.blur.value == 0 ? t.settingsBlurClear : '${(UiPrefs.blur.value * 100).round()}%',
            onChanged: (v) => UiPrefs.blur.value = v)),
      };
}

class _Hub extends StatelessWidget {
  const _Hub({required this.pages, required this.selected, required this.search, required this.onOpen, required this.onSearch});
  final List<SettingsPage> pages;
  final String? selected;
  final TextEditingController search;
  final ValueChanged<String> onOpen;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final hits = q.isEmpty ? null : [
      for (final p in pages)
        for (final s in p.sections)
          for (final i in s.items)
            if ('${i.title} ${i.subtitle ?? ''} ${p.title}'.toLowerCase().contains(q)) (p, s, i),
    ];

    // Group pages preserving their schema order.
    final groups = <(String, List<SettingsPage>)>[];
    for (final p in pages) {
      if (groups.isEmpty || groups.last.$1 != p.group) {
        groups.add((p.group, [p]));
      } else {
        groups.last.$2.add(p);
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass2(depth: 1, radius: 16, padding: const EdgeInsets.only(left: 12, right: 6), child: Row(children: [
        RefIcon('search', size: 17, color: Palette.faint),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: search, onChanged: (_) => onSearch(), style: ts(14), cursorColor: Palette.accent,
            decoration: InputDecoration(border: InputBorder.none, isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 12),
                hintText: t.settingsSearchHint, hintStyle: ts(13.5, color: Palette.faint)))),
        if (q.isNotEmpty) Pressable(onTap: () { search.clear(); onSearch(); },
            child: Padding(padding: const EdgeInsets.all(6), child: RefIcon('x', size: 16, color: Palette.faint))),
      ])),
      const SizedBox(height: 6),
      if (hits == null)
        for (final (groupTitle, items) in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 7),
            child: Text(
              groupTitle.toUpperCase(),
              style: ts(10.5, weight: FontWeight.w600, color: Palette.faint).copyWith(letterSpacing: 0.7),
            ),
          ),
          GlassList(children: [
            for (final p in items)
              _Selected(
                on: p.id == selected,
                child: GlassRow(icon: p.icon, title: p.title, subtitle: p.subtitle, tint: p.tint(), onTap: () => onOpen(p.id)),
              ),
          ]),
        ]
      else if (hits.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Column(children: [
          RefIcon('search', size: 26, color: Palette.faint),
          const SizedBox(height: 8),
          Text(t.settingsNoMatches, style: ts(13.5, weight: FontWeight.w500)),
          Text(t.settingsTryAnotherWord, style: ts(12, color: Palette.faint)),
        ]))
      else ...[
        const SizedBox(height: 6),
        GlassList(children: [
          for (final (p, s, i) in hits.take(12))
            GlassRow(icon: p.icon, tint: p.tint(), title: i.title, subtitle: [p.title, ?s.title].join(' · '), onTap: () => onOpen(p.id)),
        ]),
      ],
      const SizedBox(height: 14),
      Center(child: Text('Paranoic $appVersion · Rust', style: ts(11, color: Palette.faint))),
    ]);
  }
}

class _Selected extends StatelessWidget {
  const _Selected({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(duration: const Duration(milliseconds: 200),
      color: on ? Palette.accentWash : Colors.transparent, child: child);
}

class _PageView extends StatelessWidget {
  const _PageView({required this.page, required this.onBack, required this.onAct, required this.notice});
  final SettingsPage page;
  final VoidCallback? onBack;
  final ValueChanged<Act> onAct;
  final void Function(String) notice;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (onBack != null) ...[
            Pressable(onTap: onBack!, child: SizedBox(width: 38, height: 38,
                child: Glass2(depth: 1, radius: 13, child: Center(child: RefIcon('back', size: 18, color: Palette.text))))),
            const SizedBox(width: 10),
          ],
          IconDisc(page.icon, color: page.tint(), size: 38),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(page.title, style: ts(17, weight: FontWeight.w700)),
            Text(page.subtitle, style: ts(11.5, color: Palette.faint)),
          ])),
        ]),
        for (final s in page.sections) ...[
          if (s.title != null) Padding(padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
              child: Text(s.title!.toUpperCase(), style: ts(11, weight: FontWeight.w600, color: Palette.faint)))
          else const SizedBox(height: 12),
          if (s.items.length == 1 && s.items.first is Custom && s.title == null)
            (s.items.first as Custom).build(context, notice)
          else
            Glass2(depth: 1, radius: 20, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < s.items.length; i++) ...[
                if (i > 0) Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 14), color: Palette.text.withValues(alpha: .08)),
                _ItemView(item: s.items[i], onAct: onAct, notice: notice),
              ],
            ])),
        ],
      ]);
}

class _ItemView extends StatelessWidget {
  const _ItemView({required this.item, required this.onAct, required this.notice});
  final Item item;
  final ValueChanged<Act> onAct;
  final void Function(String) notice;

  Widget _text(String title, String? sub, {Color? color}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: ts(14, weight: FontWeight.w500, color: color)),
        if (sub != null) Text(sub, style: ts(11.5, color: Palette.faint)),
      ]);

  @override
  Widget build(BuildContext context) {
    const pad = EdgeInsets.symmetric(horizontal: 14, vertical: 12);
    return switch (item) {
      Toggle(:final title, :final subtitle, :final bind, :final off) => Pressable(onTap: () => bind.set(!bind.get()), child: Padding(padding: pad,
          child: Row(children: [
            Expanded(child: _text(title, bind.get() ? subtitle : (off ?? subtitle))),
            const SizedBox(width: 10),
            GlassSwitch(value: bind.get(), onChanged: bind.set),
          ]))),
      Choice(:final title, :final subtitle, :final bind, :final options) => Padding(padding: pad, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _text(title, subtitle),
            const SizedBox(height: 10),
            Segmented(options: options, value: bind.get(), onChanged: bind.set),
          ])),
      Act a => Pressable(onTap: () => onAct(a), child: Padding(padding: pad, child: Row(children: [
          Expanded(child: _text(a.title, a.subtitle, color: a.danger ? Palette.red : null)),
          if (a.value != null) ...[const SizedBox(width: 8), Text(a.value!, style: ts(12, color: Palette.faint))],
          const SizedBox(width: 6),
          RefIcon('chev', size: 15, color: Palette.faint),
        ]))),
      Custom c => Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 4), child: c.build(context, notice)),
    };
  }
}

/// A segmented control: the chosen value carries the accent, the selection glides between options.
class Segmented extends StatelessWidget {
  const Segmented({super.key, required this.options, required this.value, required this.onChanged});
  final List<(Object, String)> options;
  final Object value;
  final ValueChanged<Object> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / options.length;
        final at = options.indexWhere((o) => o.$1 == value);
        return Container(height: 36, decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
            color: Palette.text.withValues(alpha: .07), border: Border.all(color: Palette.text.withValues(alpha: .12))),
          child: Stack(children: [
            AnimatedPositioned(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic, left: at * w, top: 0, bottom: 0, width: w,
                child: Padding(padding: const EdgeInsets.all(3), child: DecoratedBox(decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9), gradient: Palette.accentFill)))),
            Row(children: [
              for (var i = 0; i < options.length; i++)
                Expanded(child: Pressable(onTap: () => onChanged(options[i].$1), child: Center(child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 200), style: ts(12.5, weight: FontWeight.w600, color: i == at ? Palette.ink : Palette.text),
                    child: Text(options[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis))))),
            ]),
          ]));
      });
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({required this.title, required this.value, required this.min, required this.max, required this.label,
    required this.onChanged, this.divisions});
  final String title, label;
  final double value, min, max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: ts(14, weight: FontWeight.w500))),
          Text(label, style: ts(12, color: Palette.faint)),
        ]),
        GlassSlider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged),
      ]);
}

/// A theme as a little window: its ground, two of its lights and a glass card.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.theme, required this.selected, required this.onTap});
  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(onTap: onTap, child: Column(children: [
        AnimatedContainer(duration: const Duration(milliseconds: 220), height: 82,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18),
              border: Border.all(color: selected ? theme.accent : Palette.text.withValues(alpha: .15), width: selected ? 2 : 1),
              boxShadow: selected ? [BoxShadow(color: theme.accent.withValues(alpha: .35), blurRadius: 16)] : null),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Stack(fit: StackFit.expand, children: [
            DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: theme.ground))),
            Positioned(left: -20, top: -24, child: _Blob(theme.lights[0], 80)),
            Positioned(right: -24, bottom: -28, child: _Blob(theme.lights[2], 90)),
            Center(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: Container(width: 52, height: 32, decoration: BoxDecoration(borderRadius: BorderRadius.circular(10),
                  color: Colors.white.withValues(alpha: .10), border: Border.all(color: Colors.white.withValues(alpha: .25))),
                child: Center(child: Container(width: 26, height: 7, decoration: BoxDecoration(borderRadius: BorderRadius.circular(4),
                    gradient: LinearGradient(colors: [theme.accent, theme.accentDeep])))))))),
            if (selected) Positioned(right: 6, top: 6, child: Container(width: 18, height: 18,
                decoration: BoxDecoration(shape: BoxShape.circle, color: theme.accent),
                child: Center(child: RefIcon('check', size: 11, color: theme.ink)))),
          ]))),
        const SizedBox(height: 6),
        Text(
          theme.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ts(11.5, weight: selected ? FontWeight.w600 : FontWeight.w400),
        ),
      ]));
}

class _Blob extends StatelessWidget {
  const _Blob(this.color, this.size);
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle,
      gradient: RadialGradient(colors: [color.withValues(alpha: .75), color.withValues(alpha: 0)])));
}

/// Glass-styled third-party licenses viewer replacing the default Material LicensePage.
class _ThirdPartyLicensesScreen extends StatefulWidget {
  const _ThirdPartyLicensesScreen();

  @override
  State<_ThirdPartyLicensesScreen> createState() => _ThirdPartyLicensesScreenState();
}

class _ThirdPartyLicensesScreenState extends State<_ThirdPartyLicensesScreen> {
  late final Future<Map<String, List<LicenseEntry>>> _future = _collect();
  final _query = TextEditingController();

  static Future<Map<String, List<LicenseEntry>>> _collect() async {
    registerNativeLicenses();
    final byPkg = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final pkg in entry.packages) {
        (byPkg[pkg] ??= []).add(entry);
      }
    }
    return byPkg;
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _openPackage(String pkg, List<LicenseEntry> entries) {
    final text = [
      for (final e in entries)
        e.paragraphs.map((p) => p.text).join('\n\n'),
    ].join('\n\n────────────────────────\n\n');
    pushTool(context, ToolScaffold(
      title: pkg,
      subtitle: t.licensesCount(entries.length),
      body: SelectableText(text, style: ts(12, height: 18)),
    ));
  }

  @override
  Widget build(BuildContext context) => ToolScaffold(
        title: t.licensesTitle,
        subtitle: 'Paranoic $appVersion',
        body: FutureBuilder<Map<String, List<LicenseEntry>>>(
          future: _future,
          builder: (context, snap) {
            final map = snap.data;
            if (map == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
            final q = _query.text.trim().toLowerCase();
            final names = map.keys.where((k) => q.isEmpty || k.toLowerCase().contains(q)).toList()..sort();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Glass2(depth: 1, radius: 16, padding: const EdgeInsets.only(left: 12, right: 6), child: Row(children: [
                RefIcon('search', size: 17, color: Palette.faint),
                const SizedBox(width: 8),
                Expanded(child: TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  style: ts(14),
                  cursorColor: Palette.accent,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 11),
                    hintText: t.licensesSearch(map.length),
                    hintStyle: ts(13.5, color: Palette.faint),
                  ),
                )),
                if (q.isNotEmpty)
                  Pressable(onTap: () => setState(_query.clear), child: Padding(padding: const EdgeInsets.all(6), child: RefIcon('x', size: 16, color: Palette.faint))),
              ])),
              const SizedBox(height: 10),
              GlassList(children: [
                for (final pkg in names)
                  GlassRow(
                    icon: 'documentCat',
                    title: pkg,
                    subtitle: t.licensesCount(map[pkg]!.length),
                    onTap: () => _openPackage(pkg, map[pkg]!),
                  ),
              ]),
            ]);
          },
        ),
      );
}

/// Honest device hardware security capability card in Settings -> Security:
/// shows whether this phone has a dedicated StrongBox security chip (e.g. Pixel Titan M,
/// Samsung Knox Vault), a standard CPU TEE, or software-only Keystore, and lists the exact
/// hardware protections supported on this device.
class _HardwareSecurityCard extends StatefulWidget {
  const _HardwareSecurityCard();

  @override
  State<_HardwareSecurityCard> createState() => _HardwareSecurityCardState();
}

class _HardwareSecurityCardState extends State<_HardwareSecurityCard> {
  late final Future<SecurityProbeSnapshot?> _probeFuture =
      Device.current.insights?.securityProbe() ?? Future<SecurityProbeSnapshot?>.value(null);

  @override
  Widget build(BuildContext context) => FutureBuilder<SecurityProbeSnapshot?>(
        future: _probeFuture,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text(t.commonWorking, style: ts(12, color: Palette.faint)),
              ]),
            );
          }
          final probe = snap.data;
          final bool isStrongBox = probe?.hwStrongBox == true || probe?.hwLevel == 'strongbox';
          final bool isTee = !isStrongBox && (probe?.hwBacked == true || probe?.hwLevel == 'tee');
          final Color accent = isStrongBox
              ? Palette.green
              : isTee
                  ? Palette.blue
                  : Palette.sand;
          final String title = isStrongBox
              ? (probe != null && probe.hwChipVendor.isNotEmpty
                  ? t.settingsHwChipStrongBoxVendor(probe.hwChipVendor)
                  : t.settingsHwChipStrongBox)
              : isTee
                  ? t.settingsHwChipTee
                  : t.settingsHwChipSoftware;
          final String detail = isStrongBox
              ? t.settingsHwStrongBoxDetail
              : isTee
                  ? t.settingsHwTeeDetail
                  : t.settingsHwSoftwareDetail;
          final caps = <(String, Color)>[
            if (isStrongBox) (t.settingsHwCapStrongBox, Palette.green),
            if (isTee) (t.settingsHwCapTee, Palette.blue),
            if (isStrongBox || isTee) (t.settingsHwCapDeviceBind, accent),
            if (probe?.hwBiometricStrong == true) (t.settingsHwCapBiometric, Palette.green),
            if (!isStrongBox && !isTee) (t.settingsHwCapNone, Palette.sand),
          ];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  color: accent.withValues(alpha: .15),
                  border: Border.all(color: accent.withValues(alpha: .35)),
                ),
                child: Center(child: RefIcon('shield', size: 17, color: accent)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: ts(13.5, weight: FontWeight.w600, color: accent)),
                  if (probe != null && probe.deviceModel.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(probe.deviceModel, style: ts(11, color: Palette.faint)),
                  ],
                  const SizedBox(height: 4),
                  Text(detail, style: ts(11.5, color: Palette.faint)),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Text(t.settingsHwSupportsRow, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (label, tint) in caps)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: tint.withValues(alpha: .14),
                      border: Border.all(color: tint.withValues(alpha: .35)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      StatusDot(tint, size: 5.5),
                      const SizedBox(width: 5),
                      Text(label, style: ts(11, weight: FontWeight.w600, color: tint)),
                    ]),
                  ),
              ],
            ),
            if (probe != null && probe.hwKeyProtections.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(t.settingsHwPerKeyTitle, style: ts(11, weight: FontWeight.w600, color: Palette.faint)),
              const SizedBox(height: 6),
              for (final (keyId, name) in <(String, String)>[
                ('lockHmac', t.settingsHwKeyLock),
                ('journal', t.settingsHwKeyJournal),
                ('quickUnlock', t.settingsHwKeyQuick),
                ('vaultBiometrics', t.settingsHwKeyVaultBio),
                ('vaultBind', t.settingsHwKeyVaultBind),
              ])
                if (probe.hwKeyProtections.containsKey(keyId))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(children: [
                      Expanded(child: Text(name, style: ts(11.5, color: Palette.faint))),
                      _perKeyBadge(probe.hwKeyProtections[keyId] ?? 'unknown'),
                    ]),
                  ),
            ],
          ]);
        },
      );

  Widget _perKeyBadge(String level) {
    final (label, color) = switch (level) {
      'strongbox' => (t.settingsHwLevelStrongBox, Palette.green),
      'tee' => (t.settingsHwLevelTee, Palette.blue),
      'software' => (t.settingsHwLevelSoftware, Palette.sand),
      'unavailable' => (t.settingsHwLevelUnavailable, Palette.faint),
      _ => (t.settingsHwLevelUnknown, Palette.sand),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: color.withValues(alpha: .12),
        border: Border.all(color: color.withValues(alpha: .3)),
      ),
      child: Text(label, style: ts(10.5, weight: FontWeight.w600, color: color)),
    );
  }
}


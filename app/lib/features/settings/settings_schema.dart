import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/l10n.dart';

/// A value a setting reads and writes.
class Bind<T> {
  const Bind(this.get, this.set);
  final T Function() get;
  final void Function(T) set;
}

Bind<T> pref<T extends Object>(String key) => Bind(() => Prefs.get<T>(key), (v) => Prefs.set(key, v));

/// One line of a settings page. [title] and [subtitle] also feed the settings search.
sealed class Item {
  const Item(this.title, {this.subtitle});
  final String title;
  final String? subtitle;
}

/// An on/off setting; [off] replaces the subtitle while it is off.
class Toggle extends Item {
  const Toggle(super.title, this.bind, {super.subtitle, this.off});
  final Bind<bool> bind;
  final String? off;
}

/// One of a few values: a segmented control under the title.
class Choice extends Item {
  const Choice(super.title, this.bind, this.options, {super.subtitle});
  final Bind<Object> bind;
  final List<(Object, String)> options;
}

/// A row that does something or opens something.
/// The app's version, set by the release build (`--dart-define=APP_VERSION=…`).
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.1');

/// The release signing certificate, as Android shows it.
const releaseCertificate = 'B8:0C:B7:32:D9:F9:2D:0F:74:71:FA:0F:84:FC:51:E7:80:9F:84:4D:EC:C6:BB:60:DC:90:E8:10:90:5F:4A:87';
const sourceUrl = 'https://github.com/Stratayun/Paranoic';

class Act extends Item {
  const Act(super.title, this.notice, {super.subtitle, this.value, this.danger = false});
  final String notice;
  final String? value;
  final bool danger;
}

/// A hand-built block, such as the theme cards.
class Custom extends Item {
  const Custom(super.title, this.build, {super.subtitle});
  final Widget Function(BuildContext, void Function(String) notice) build;
}

class Section {
  const Section(this.title, this.items);
  final String? title;
  final List<Item> items;
}

class SettingsPage {
  const SettingsPage(this.id, this.title, this.subtitle, this.icon, this.tint, this.sections, {required this.group});
  final String id, title, subtitle, icon, group;
  final Color Function() tint;
  final List<Section> sections;
}

Bind<Object> _wrap<T extends Object>(Bind<T> b) => Bind(() => b.get(), (v) => b.set(v as T));

/// The whole settings tree, grouped logically:
/// 1) Security & access (core Paranoic priorities)
/// 2) Interface & files (daily appearance and file workflows)
/// 3) System & app (language, diagnostics, haptics, legal/about)
List<SettingsPage> settingsPages(Map<String, Custom> custom) => [
      // ── 1. Security & access ──
      SettingsPage(
        'security',
        t.settingsSecurityTitle,
        t.settingsSecuritySub,
        'shield',
        () => Palette.green,
        [
          Section(t.welcomeStepLock, [
            Choice(t.securityAutolock, _wrap(pref<int>('security.autolock')), [(1, t.duration1Min), (5, t.duration5Min), (15, t.duration15Min), (0, t.commonNever)],
                subtitle: t.settingsAutolockSub),
            Toggle(t.securityLockOnHide, pref('security.lockOnHide'), subtitle: t.settingsLockOnHideSub,
                off: t.settingsLockOnHideOff),
            custom['biometrics']!,
          ]),
          Section(t.viewerFitScreen, [
            Toggle(t.settingsScreenshotsTitle, pref('security.screenshots'), subtitle: t.settingsScreenshotsSub,
                off: t.settingsScreenshotsOff),
            Toggle(t.settingsHideRecentsTitle, pref('security.recents'), subtitle: t.settingsHideRecentsSub),
          ]),
          Section(t.settingsHwSecuritySection, [custom['hardware']!]),
        ],
        group: t.settingsGroupSecurityAccess,
      ),
      SettingsPage(
        'places',
        t.settingsPlacesTitle,
        t.settingsPlacesSub,
        'drive',
        () => Palette.blue,
        [
          Section(t.settingsAccessSection, [custom['access']!]),
          Section(t.settingsDrivesSection, [custom['places']!]),
          Section(t.settingsNetworkSection, [
            custom['servers']!,
          ]),
        ],
        group: t.settingsGroupSecurityAccess,
      ),

      // ── 2. Interface & files ──
      SettingsPage(
        'look',
        t.settingsLookTitle,
        t.settingsLookSub,
        'palette',
        () => Palette.sand,
        [
          Section(t.settingsThemeTitle, [custom['themes']!]),
          Section(t.settingsLookSection, [
            Choice(t.settingsSurfacesTitle, Bind(() => UiPrefs.solid.value, (v) => UiPrefs.solid.value = v as bool),
                [(false, t.viewerThemeGlass), (true, t.settingsSurfacesSolid)], subtitle: t.settingsSurfacesSub),
            custom['textSize']!,
            if (!UiPrefs.solid.value) custom['blur']!,
            Toggle(t.settingsAnimationsTitle, Bind(() => UiPrefs.motion.value, (v) => UiPrefs.motion.value = v),
                subtitle: t.settingsAnimationsSub, off: t.settingsAnimationsOff),
            Choice(t.settingsFormatIconsTitle, _wrap(pref<bool>('look.formatColor')), [(true, t.settingsFormatIconsColor), (false, t.settingsFormatIconsMono)]),
          ]),
          Section(null, [Act(t.settingsResetLookTitle, 'reset:look', subtitle: t.settingsResetLookSub)]),
        ],
        group: t.settingsGroupInterfaceFiles,
      ),
      SettingsPage(
        'home',
        t.tabHome,
        t.settingsHomeSub,
        'home',
        () => Palette.blue,
        [
          Section(t.homeDeviceStorage, [
            Toggle(t.settingsStorageMotionTitle, pref('home.storageMotion'),
                subtitle: t.settingsStorageMotionSub,
                off: t.settingsStorageMotionOff),
          ]),
          Section(t.settingsHistoryPrivacySection, [
            Toggle(t.settingsHideRecentTitle, pref('home.hideRecent'),
                subtitle: t.settingsHideRecentSub,
                off: t.settingsHideRecentOff),
            Toggle(t.settingsKeepRecentTitle, pref('home.history'), subtitle: t.settingsKeepRecentSub,
                off: t.settingsKeepRecentOff),
            Act(t.settingsClearHistoryTitle, 'history:clear', subtitle: t.settingsClearHistorySub),
          ]),
          Section(null, [Act(t.settingsResetHomeTitle, 'reset:home', subtitle: t.settingsResetHomeSub)]),
        ],
        group: t.settingsGroupInterfaceFiles,
      ),
      SettingsPage(
        'files',
        t.tabFiles,
        t.settingsFilesSub,
        'folder',
        () => Palette.text,
        [
          Section(t.settingsLookSection, [
            Choice(t.settingsDefaultViewTitle, _wrap(pref<String>('files.view')), [('list', t.settingsViewList), ('grid', t.settingsViewGrid)]),
            Choice(t.settingsDensityTitle, _wrap(pref<String>('files.density')), [('compact', t.settingsDensityCompact), ('comfort', t.settingsDensityComfortable)]),
            Toggle(t.settingsThumbnailsTitle, pref('files.thumbs'), subtitle: t.settingsThumbnailsSub, off: t.settingsThumbnailsOff),
            Toggle(t.settingsHiddenFilesTitle, pref('files.hidden'), subtitle: t.settingsHiddenFilesSub, off: t.settingsHiddenFilesOff),
          ]),
          Section(t.filesSortTitle, [
            Choice(t.filesSortTitle, _wrap(pref<String>('files.sort')), [('name', t.commonName), ('date', t.viewerMetaDate), ('size', t.filesPropSize), ('type', t.filesPropType)]),
            Toggle(t.settingsFoldersFirstTitle, pref('files.foldersFirst')),
          ]),
          Section(t.trashTitle, [
            Choice(
              t.settingsTrashRetentionTitle,
              _wrap(pref<int>('trash.days')),
              [(7, t.trashDaysOption(7)), (14, t.trashDaysOption(14)), (30, t.trashDaysOption(30))],
              subtitle: t.settingsTrashRetentionSub,
            ),
          ]),
        ],
        group: t.settingsGroupInterfaceFiles,
      ),
      if (custom['defaults'] case final defaults?)
        SettingsPage('defaults', t.defaultsTitle, t.defaultsSub, 'documentCat', () => Palette.sand, [Section(null, [defaults])],
            group: t.settingsGroupInterfaceFiles),
      SettingsPage(
        'media',
        t.tabMedia,
        t.settingsMediaSub,
        'images',
        () => Palette.green,
        [
          Section(t.settingsGallerySection, [
            Choice(t.settingsPhotosPerRowTitle, _wrap(pref<int>('media.columns')), const [(3, '3'), (4, '4'), (5, '5')], subtitle: t.settingsPhotosPerRowSub),
            Choice(t.filesSortTitle, Bind(() => Prefs.get<String>('media.sort'), (v) {
              final mode = v as String;
              Prefs.set('media.sort', mode);
              if (mode == 'dateDesc') Prefs.set('media.newestFirst', true);
              if (mode == 'dateAsc') Prefs.set('media.newestFirst', false);
            }), [('dateDesc', t.gallerySortNewest), ('dateAsc', t.gallerySortOldest), ('nameAsc', t.commonName), ('sizeDesc', t.filesPropSize)]),
            Toggle(t.galleryGroupByDay, pref('media.byDay')),
            custom['mediaFolders']!,
          ]),
          Section(t.settingsViewingSection, [
            Toggle(t.galleryMuteVideos, pref('media.muted'), subtitle: t.settingsMuteVideosSub, off: t.settingsMuteVideosOff),
            Toggle(t.settingsPhotoInfoTitle, pref('media.details'), subtitle: t.settingsPhotoInfoSub, off: t.settingsPhotoInfoOff),
          ]),
        ],
        group: t.settingsGroupInterfaceFiles,
      ),

      // ── 3. System & app ──
      SettingsPage(
        'system',
        t.usageSystem,
        t.settingsSystemSub,
        'pulse',
        () => Palette.sand,
        [
          Section(t.welcomeStepLanguage, [
            Choice(t.welcomeStepLanguage, _wrap(pref<String>('system.language')), [('system', t.languageSystem), ('ru', 'Русский'), ('en', 'English')]),
          ]),
          Section(t.settingsHapticsSection, [
            Toggle(t.settingsHapticsTitle, pref('system.haptics'), subtitle: t.settingsHapticsSub),
            Act(t.settingsTestHapticsTitle, 'haptic:test', subtitle: t.settingsTestHapticsSub),
          ]),
          Section(t.settingsOtherSection, [
            Act(t.settingsTourTitle, 'tour:start', subtitle: t.settingsTourSub),
            Act(t.settingsSetupWizardTitle, 'welcome:restart', subtitle: t.settingsSetupWizardSub),
          ]),
        ],
        group: t.settingsGroupSystemAbout,
      ),
      SettingsPage(
        'about',
        t.settingsAboutTitle,
        t.settingsAboutSub,
        'appinfo',
        () => Palette.text,
        [
          Section(null, [
            Act(t.settingsVersionTitle, 'about:version', value: appVersion),
            Act(t.settingsSigningKeyTitle, 'about:cert', value: 'B8:0C … 4A:87'),
          ]),
          Section(t.settingsLicensesSection, [
            Act(t.settingsAppLicenseTitle, 'about:license', subtitle: t.settingsAppLicenseSub),
            Act(t.licensesTitle, 'about:thirdparty', subtitle: t.settingsThirdPartySub),
            Act(t.settingsPrivacyTitle, 'about:privacy', subtitle: t.settingsPrivacySub),
          ]),
          Section(t.settingsSupportSection, [
            Act(t.toolDiagnosticsTitle, 'tool:diagnostics', subtitle: t.settingsDiagnosticsSub),
            Act(t.toolFormatsTitle, 'tool:formats', subtitle: t.settingsFormatsSub),
            Act(t.settingsSourceCodeTitle, 'about:source', subtitle: t.settingsSourceCodeSub),
            Act(t.settingsReportBugTitle, 'about:bug', subtitle: t.settingsReportBugSub),
          ]),
        ],
        group: t.settingsGroupSystemAbout,
      ),
    ];

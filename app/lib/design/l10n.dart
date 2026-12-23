import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/l10n/gen/app_localizations.dart';

export 'package:paranoic/l10n/gen/app_localizations.dart' show AppLocalizations;

/// The interface language: the one chosen in Settings, or the system's when it is one we have.
/// Texts live in `lib/l10n/app_*.arb`; Russian is the source, the others are its translations.
Locale appLocale() {
  final chosen = Prefs.get<String>('system.language');
  final supported = {for (final l in AppLocalizations.supportedLocales) l.languageCode};
  if (supported.contains(chosen)) return Locale(chosen);
  final system = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
  return Locale(supported.contains(system) ? system : 'en');
}

/// The texts in the current language. Works without a BuildContext, so toasts, notices and diagnostics
/// read the same texts as the screens.
AppLocalizations get t => lookupAppLocalizations(appLocale());

/// Everything the app needs to speak a language: its own texts and the system widgets' texts.
const appLocalizationDelegates = <LocalizationsDelegate<Object?>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// Everything below it follows the interface language: a change in Settings reaches every screen at once,
/// without a restart and without losing what is open. Texts read through [t] do not depend on the
/// localizations, so every widget below is built again (each keeps its state).
class LanguageScope extends StatefulWidget {
  const LanguageScope({super.key, required this.child});
  final Widget child;

  @override
  State<LanguageScope> createState() => _LanguageScopeState();
}

class _LanguageScopeState extends State<LanguageScope> {
  @override
  void initState() {
    super.initState();
    Prefs.language.addListener(_changed);
  }

  @override
  void dispose() {
    Prefs.language.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    // setState schedules the frame after which every widget below is marked to build again.
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void rebuild(Element element) {
        element.markNeedsBuild();
        element.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

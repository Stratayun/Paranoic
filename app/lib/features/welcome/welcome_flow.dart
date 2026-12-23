import 'package:material_ui/material_ui.dart';

import 'package:paranoic/core/live_core.dart';
import 'package:paranoic/design/aurora.dart';
import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/notice.dart';
import 'package:paranoic/design/prefs.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/features/protection/android_vaults.dart';
import 'package:paranoic/features/protection/app_lock.dart' show AppLockSettings;
import 'package:paranoic/features/protection/new_vault.dart';
import 'package:paranoic/features/settings/settings_screen.dart' show Segmented;
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/platform/vaults.dart';
import 'package:paranoic/services/app_start.dart' show requestStorageAccess;

/// First-run onboarding: follows the device language automatically (changeable later in Settings),
/// then walks through file access (Android), app lock & auto-lock, and the first encrypted folder.
/// Every step is optional; «Skip setup» opens the app right away.
class WelcomeFlow extends StatefulWidget {
  const WelcomeFlow({super.key, required this.core});
  final LiveCore core;

  @override
  State<WelcomeFlow> createState() => _WelcomeFlowState();
}

class _WelcomeFlowState extends State<WelcomeFlow> {
  int step = 0;
  final asksStorage = Device.current.storageAccess != null;

  List<(String, String, String)> get steps => [
        if (asksStorage) (t.welcomeStepFiles, 'files', 'drive'),
        (t.welcomeStepLock, 'lock', 'lock'),
        (t.welcomeStepVault, 'vault', 'vaultfolder'),
      ];

  void _finish() {
    Haptics.success();
    Prefs.set('system.welcomeDone', true);
  }

  void _notice(String text) => notify(text);

  @override
  Widget build(BuildContext context) {
    final list = steps;
    final current = step.clamp(0, list.length - 1);
    final (title, id, stepIcon) = list[current];
    final last = current == list.length - 1;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          const Positioned.fill(child: AuroraBackdrop()),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Glass2(
                    radius: 30,
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            _PrismBadge(icon: current == 0 ? 'logo' : stepIcon),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    current == 0 ? t.welcomeTitle : title,
                                    style: ts(20, weight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    current == 0
                                        ? t.welcomeTagline
                                        : t.welcomeStepProgress(current + 1, list.length, title),
                                    style: ts(12.5, color: Palette.faint),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            for (var i = 0; i < list.length; i++) ...[
                              Expanded(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(4),
                                    color: i <= current
                                        ? Palette.accent
                                        : Palette.text.withValues(alpha: .12),
                                  ),
                                ),
                              ),
                              if (i + 1 < list.length) const SizedBox(width: 6),
                            ],
                          ],
                        ),
                        if (current == 0) ...[
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _TrustChip(icon: 'shield', label: t.welcomeBadgeLocal),
                              _TrustChip(icon: 'eye', label: t.welcomeBadgeNoTelemetry),
                              _TrustChip(icon: 'lock', label: t.welcomeBadgeOffline),
                            ],
                          ),
                        ],
                        const SizedBox(height: 18),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          child: KeyedSubtree(
                            key: ValueKey(id),
                            child: switch (id) {
                              'files' => _files(),
                              'lock' => _lock(),
                              _ => _vault(),
                            },
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            if (current > 0)
                              Expanded(
                                child: GhostButton(
                                  label: t.commonBack,
                                  icon: 'back',
                                  onTap: () => setState(() => step = current - 1),
                                ),
                              ),
                            if (current > 0) const SizedBox(width: 8),
                            Expanded(
                              child: AccentButton(
                                label: last ? t.commonFinish : t.commonNext,
                                icon: last ? 'check' : 'next',
                                onTap: () {
                                  Haptics.tap();
                                  if (last) {
                                    _finish();
                                  } else {
                                    setState(() => step = current + 1);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        if (!last) ...[
                          const SizedBox(height: 6),
                          GhostButton(label: t.welcomeLater, icon: 'x', onTap: _finish),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _text(String s) => Text(s, style: ts(13.5, color: Palette.faint, height: 20));

  Widget _files() {
    final live = widget.core;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _text(t.welcomeFilesNote),
        const SizedBox(height: 14),
        ValueListenableBuilder(
          valueListenable: live.storageNeeded,
          builder: (context, needed, _) => needed
              ? AccentButton(
                  label: t.welcomeOpenAndroidSettings,
                  icon: 'permissions',
                  onTap: requestStorageAccess,
                )
              : Glass2(
                  depth: 1,
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      IconDisc('check', color: Palette.green, size: 34),
                      const SizedBox(width: 10),
                      Expanded(child: Text(t.welcomeAccessGranted, style: ts(14, weight: FontWeight.w600))),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _lock() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _text(t.welcomeLockNote),
          const SizedBox(height: 12),
          Text(t.securityAutolock, style: ts(13, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Segmented(
            options: [
              (1, t.duration1Min),
              (5, t.duration5Min),
              (15, t.duration15Min),
              (0, t.commonNever),
            ],
            value: Prefs.get<int>('security.autolock'),
            onChanged: (v) => setState(() => Prefs.set('security.autolock', v)),
          ),
          const SizedBox(height: 12),
          _switch(t.securityLockOnHide, 'security.lockOnHide'),
          const SizedBox(height: 14),
          AppLockSettings(notice: _notice),
        ],
      );

  Widget _switch(String title, String key) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Expanded(child: Text(title, style: ts(14))),
            GlassSwitch(
              value: Prefs.get<bool>(key),
              onChanged: (v) => setState(() => Prefs.set(key, v)),
            ),
          ],
        ),
      );

  Widget _vault() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _text(t.welcomeVaultNote1),
          const SizedBox(height: 8),
          _text(t.welcomeVaultNote2),
          const SizedBox(height: 14),
          if (Vaults().available)
            GhostButton(
              label: t.vaultCreateTitle,
              icon: 'vaultfolder',
              onTap: () => LiveCore.active == null
                  ? openAndroidVault(context, _notice)
                  : newLiveVault(context, LiveCore.active!, _notice),
            ),
        ],
      );
}

class _PrismBadge extends StatelessWidget {
  const _PrismBadge({required this.icon});
  final String icon;

  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Palette.accent.withValues(alpha: .26),
              appTheme.value.accentDeep.withValues(alpha: .14),
            ],
          ),
          border: Border.all(color: Palette.accent.withValues(alpha: .42)),
          boxShadow: [
            BoxShadow(
              color: Palette.accent.withValues(alpha: .22),
              blurRadius: 16,
              spreadRadius: -2,
            ),
          ],
        ),
        child: Center(child: RefIcon(icon, size: 26, color: Palette.text)),
      );
}

class _TrustChip extends StatelessWidget {
  const _TrustChip({required this.icon, required this.label});
  final String icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: Palette.text.withValues(alpha: .06),
          border: Border.all(color: Palette.text.withValues(alpha: .12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            RefIcon(icon, size: 13, color: Palette.accent),
            const SizedBox(width: 6),
            Text(label, style: ts(11.5, weight: FontWeight.w500)),
          ],
        ),
      );
}

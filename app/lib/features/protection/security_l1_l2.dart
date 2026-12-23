import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:paranoic/design/controls.dart';
import 'package:paranoic/design/glass2.dart';
import 'package:paranoic/design/haptics.dart';
import 'package:paranoic/design/icons.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/design/theme.dart';
import 'package:paranoic/design/tool_page.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/app_start.dart' show lockEverything;

/// Human-readable summary of sensitive capabilities held by a suspicious accessibility service.
String accessibilityCapsSummary(SuspiciousAccessibilityService svc) {
  final caps = <String>[
    if (svc.canReadScreen) t.secBoundsCapReadScreen,
    if (svc.canTakeScreenshot) t.secBoundsCapScreenshot,
    if (svc.canKeyEvents) t.secBoundsCapKeys,
    if (svc.canGestures) t.secBoundsCapGestures,
  ];
  return caps.isEmpty ? svc.packageName : '${svc.packageName} · ${caps.join(', ')}';
}

/// Non-blocking warning banner shown when suspicious third-party accessibility services are active.
class SuspiciousAccessibilityBanner extends StatelessWidget {
  const SuspiciousAccessibilityBanner({
    super.key,
    required this.services,
    this.onOpenSettings,
  });

  final List<SuspiciousAccessibilityService> services;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) return const SizedBox.shrink();
    return Glass2(
      depth: 1,
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconDisc('issue', size: 38, color: Palette.sand),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.secBoundsA11yWarnBannerTitle, style: ts(13.5, weight: FontWeight.w700, color: Palette.sand)),
              const SizedBox(height: 3),
              Text(t.secBoundsA11yWarnBannerBody, style: ts(12, color: Palette.faint, height: 1.38)),
            ]),
          ),
        ]),
        const SizedBox(height: 10),
        for (final svc in services)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: RefIcon('shield', size: 14, color: Palette.sand),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(svc.label.isNotEmpty ? svc.label : svc.packageName, style: ts(12.5, weight: FontWeight.w600)),
                  Text(accessibilityCapsSummary(svc), style: ts(11, color: Palette.faint)),
                ]),
              ),
            ]),
          ),
        if (onOpenSettings != null) ...[
          const SizedBox(height: 4),
          GhostButton(label: t.secBoundsA11yOpenSettings, icon: 'settings', onTap: onOpenSettings!),
        ],
      ]),
    );
  }
}

/// L1 + L2 Protection Boundaries & Live Security Probe screen (including self-defense).
class ProtectionBoundariesScreen extends StatefulWidget {
  const ProtectionBoundariesScreen({super.key, required this.notice});
  final void Function(String) notice;

  @override
  State<ProtectionBoundariesScreen> createState() => _ProtectionBoundariesScreenState();
}

class _ProtectionBoundariesScreenState extends State<ProtectionBoundariesScreen> {
  late final AppLifecycleListener _lifecycle;
  SecurityProbeSnapshot? _probe;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_refresh()));
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final p = await Device.current.insights?.securityProbe();
    if (mounted) {
      setState(() {
        _probe = p;
        _loading = false;
      });
    }
  }

  void _openA11ySettings() {
    unawaited(Device.current.insights?.openAccessibilitySettings());
  }

  @override
  Widget build(BuildContext context) {
    final p = _probe;
    final levelColor = switch (p?.level) {
      'alert' => Palette.red,
      'warn' => Palette.sand,
      _ => Palette.green,
    };
    return ToolScaffold(
      title: t.secBoundsTitle,
      subtitle: t.secBoundsSub,
      actions: [
        ToolButton(icon: 'refresh', onTap: () => unawaited(_refresh())),
      ],
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // 1. Live Hardware Key, ThreatProbe & Self-Defense Card
        Glass2(
          depth: 1,
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: _loading
              ? const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
              : p == null
                  ? Text(t.secBoundsAndroidOnly, style: ts(12.5, color: Palette.faint))
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        IconDisc(p.level == 'clean' ? 'shield' : 'issue', size: 40, color: levelColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              switch (p.level) {
                                'alert' => t.secBoundsAlert,
                                'warn' => t.secBoundsWarn,
                                _ => t.secBoundsClean,
                              },
                              style: ts(14.5, weight: FontWeight.w700),
                            ),
                            Text(p.hwLabel, style: ts(12, color: p.hwBacked ? Palette.green : Palette.sand)),
                          ]),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      GlassList(children: [
                        GlassRow(
                          icon: 'key',
                          tint: p.hwStrongBox ? Palette.green : p.hwBacked ? Palette.blue : Palette.sand,
                          title: t.secBoundsHwKey,
                          subtitle: p.hwLabel,
                          trailing: Text(p.hwLevel.toUpperCase(), style: ts(11, weight: FontWeight.w700, color: Palette.faint)),
                        ),
                        GlassRow(
                          icon: p.accessibilityProtected ? 'shield' : 'info',
                          tint: p.accessibilityProtected ? Palette.green : Palette.sand,
                          title: t.secBoundsA11yProtectTitle,
                          subtitle: p.accessibilityProtected ? t.secBoundsA11yProtectOn : t.secBoundsA11yProtectOff,
                          trailing: const SizedBox(),
                        ),
                        GlassRow(
                          icon: p.overlayProtected ? 'shield' : 'info',
                          tint: p.overlayProtected ? Palette.green : Palette.sand,
                          title: t.secBoundsOverlayProtectTitle,
                          subtitle: p.overlayProtected ? t.secBoundsOverlayProtectOn : t.secBoundsOverlayProtectOff,
                          trailing: const SizedBox(),
                        ),
                        GlassRow(
                          icon: p.suspiciousAccessibility.isEmpty ? 'check' : 'issue',
                          tint: p.suspiciousAccessibility.isEmpty ? Palette.green : Palette.sand,
                          title: t.secBoundsA11yServicesTitle,
                          subtitle: p.suspiciousAccessibility.isEmpty
                              ? t.secBoundsA11yServicesClean
                              : t.secBoundsA11yServicesWarn(p.suspiciousAccessibility.length),
                          onTap: p.suspiciousAccessibility.isEmpty ? null : _openA11ySettings,
                          trailing: p.suspiciousAccessibility.isEmpty ? const SizedBox() : null,
                        ),
                        GlassRow(
                          icon: p.signatureOfficial ? 'check' : 'info',
                          tint: p.signatureOfficial ? Palette.green : Palette.sand,
                          title: t.secBoundsApkSig,
                          subtitle: p.signatureOfficial ? t.secBoundsSigOfficial : t.secBoundsSigLocal,
                          trailing: const SizedBox(),
                        ),
                        GlassRow(
                          icon: (p.debugger || p.hooks) ? 'x' : 'check',
                          tint: (p.debugger || p.hooks) ? Palette.red : Palette.green,
                          title: t.secBoundsDebugger,
                          subtitle: (p.debugger || p.hooks) ? t.secBoundsDebuggerHit : t.secBoundsDebuggerClean,
                          trailing: const SizedBox(),
                        ),
                        GlassRow(
                          icon: p.rooted ? 'pulse' : 'check',
                          tint: p.rooted ? Palette.sand : Palette.green,
                          title: t.secBoundsRoot,
                          subtitle: p.rooted ? t.secBoundsRootHit : t.secBoundsRootClean,
                          trailing: const SizedBox(),
                        ),
                      ]),
                    ]),
        ),

        if (p != null && p.suspiciousAccessibility.isNotEmpty) ...[
          const SizedBox(height: 10),
          SuspiciousAccessibilityBanner(
            services: p.suspiciousAccessibility,
            onOpenSettings: _openA11ySettings,
          ),
        ],

        // 2. Quick Lock controls
        SectionTitle(t.secBoundsQuickLockSection),
        GlassList(children: [
          GlassRow(
            icon: 'lock',
            tint: Palette.accent,
            title: t.secBoundsLockNow,
            subtitle: t.secBoundsLockNowSub,
            onTap: () async {
              final ok = await lockEverything();
              Haptics.success();
              widget.notice(ok ? t.secBoundsAllLocked : t.protectionNoSessions);
            },
          ),
          GlassRow(
            icon: 'shield',
            tint: Palette.blue,
            title: t.secBoundsTileTitle,
            subtitle: t.secBoundsTileSub,
            trailing: const SizedBox(),
          ),
        ]),

        // 3. Honest Protection Boundaries
        SectionTitle(t.secBoundsProtectsTitle),
        GlassList(children: [
          GlassRow(
            icon: 'check',
            tint: Palette.green,
            title: t.secBoundsProtectsVaults,
            subtitle: t.secBoundsProtectsVaultsBody,
            trailing: const SizedBox(),
          ),
          GlassRow(
            icon: 'check',
            tint: Palette.green,
            title: t.secBoundsProtectsLost,
            subtitle: t.secBoundsProtectsLostBody,
            trailing: const SizedBox(),
          ),
          GlassRow(
            icon: 'check',
            tint: Palette.green,
            title: t.secBoundsProtectsLeaks,
            subtitle: t.secBoundsProtectsLeaksBody,
            trailing: const SizedBox(),
          ),
        ]),
        SectionTitle(t.secBoundsLimitsTitle),
        GlassList(children: [
          GlassRow(
            icon: 'info',
            tint: Palette.sand,
            title: t.secBoundsLimitsRoot,
            subtitle: t.secBoundsLimitsRootBody,
            trailing: const SizedBox(),
          ),
          GlassRow(
            icon: 'info',
            tint: Palette.sand,
            title: t.secBoundsLimitsExported,
            subtitle: t.secBoundsLimitsExportedBody,
            trailing: const SizedBox(),
          ),
        ]),
      ]),
    );
  }
}

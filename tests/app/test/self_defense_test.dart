// Self-defense: live window protection indicators (ACCESSIBILITY_DATA_SENSITIVE,
// setHideOverlayWindows) and non-blocking warning for suspicious third-party accessibility services.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:paranoic/design/l10n.dart';
import 'package:paranoic/features/protection/security_l1_l2.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';

class _FakeInsightsDevice extends DesktopDevice implements SystemInsights {
  _FakeInsightsDevice(this._snapshot) : super(windows: false);
  final SecurityProbeSnapshot _snapshot;
  var openedAccessibilitySettings = 0;

  @override
  SystemInsights get insights => this;

  @override
  Future<SecurityProbeSnapshot?> securityProbe() async => _snapshot;

  @override
  Future<void> openAccessibilitySettings() async {
    openedAccessibilitySettings++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Device.current = DesktopDevice(windows: false));

  testWidgets('ProtectionBoundariesScreen shows active self-defense flags when clean', (tester) async {
    Device.current = _FakeInsightsDevice(const SecurityProbeSnapshot(
      level: 'clean',
      apkSignature: 'AA:BB',
      signatureOfficial: true,
      debugger: false,
      hooks: false,
      rooted: false,
      signals: [],
      hwExists: true,
      hwLevel: 'strongbox',
      hwLabel: 'StrongBox',
      hwStrongBox: true,
      hwBacked: true,
      overlayProtected: true,
      accessibilityProtected: true,
      suspiciousAccessibility: [],
    ));

    await tester.pumpWidget(MaterialApp(
      home: ProtectionBoundariesScreen(notice: (_) {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text(t.secBoundsA11yProtectOn), findsOneWidget);
    expect(find.text(t.secBoundsOverlayProtectOn), findsOneWidget);
    expect(find.text(t.secBoundsA11yServicesClean), findsOneWidget);
    expect(find.byType(SuspiciousAccessibilityBanner), findsNothing);
  });

  testWidgets('Suspicious third-party accessibility service shows non-blocking warning and opens settings', (tester) async {
    const rogue = SuspiciousAccessibilityService(
      label: 'ScreenHelper',
      packageName: 'com.example.rogue',
      canReadScreen: true,
      canTakeScreenshot: true,
      canKeyEvents: false,
      canGestures: false,
      declaredTool: false,
    );
    final fake = _FakeInsightsDevice(const SecurityProbeSnapshot(
      level: 'warn',
      apkSignature: 'AA:BB',
      signatureOfficial: true,
      debugger: false,
      hooks: false,
      rooted: false,
      signals: ['suspicious_accessibility'],
      hwExists: true,
      hwLevel: 'tee',
      hwLabel: 'TEE',
      hwStrongBox: false,
      hwBacked: true,
      overlayProtected: true,
      accessibilityProtected: true,
      suspiciousAccessibility: [rogue],
    ));
    Device.current = fake;

    await tester.pumpWidget(MaterialApp(
      home: ProtectionBoundariesScreen(notice: (_) {}),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(SuspiciousAccessibilityBanner), findsOneWidget);
    expect(find.text(t.secBoundsA11yWarnBannerTitle), findsOneWidget);
    expect(find.text('ScreenHelper'), findsOneWidget);
    expect(find.textContaining(t.secBoundsCapReadScreen), findsOneWidget);
    expect(find.textContaining(t.secBoundsCapScreenshot), findsOneWidget);

    await tester.scrollUntilVisible(find.text(t.secBoundsA11yOpenSettings), 200);
    await tester.tap(find.text(t.secBoundsA11yOpenSettings));
    await tester.pump();
    expect(fake.openedAccessibilitySettings, 1);
  });
}

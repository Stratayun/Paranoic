// The platform layer: screens follow what the device can do, never the name of the system.
import 'package:flutter_test/flutter_test.dart';
import 'package:paranoic/platform/desktop_device.dart';
import 'package:paranoic/platform/device.dart';
import 'package:paranoic/services/media_tools.dart';

class _EditorOnly extends DesktopDevice implements MediaEditor {
  _EditorOnly() : super(windows: false);
  @override
  MediaEditor get mediaEditor => this;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => Device.current = DesktopDevice(windows: false));

  test('a computer does not pretend to have phone capabilities', () {
    final linux = DesktopDevice(windows: false);
    expect(linux.name, 'linux');
    expect(linux.hasCamera, isFalse);
    expect(linux.storageAccess, isNull);
    expect(linux.mediaLibrary, isNull);
    expect(linux.mediaEditor, isNull);
    expect(linux.fingerprint, isNull);
    expect(linux.screenGuard, isNull);
    expect(linux.insights, isNull);
    expect(linux.shadeNotice, isNull);
    expect(DesktopDevice(windows: true).name, 'windows');
  });

  test('media tools follow the device capability, not the system name', () {
    Device.current = DesktopDevice(windows: false);
    expect(MediaTools.supported, isFalse);
    Device.current = _EditorOnly();
    expect(MediaTools.supported, isTrue);
  });
}

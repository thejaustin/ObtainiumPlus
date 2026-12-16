import 'dart:typed_data';

import 'package:android_package_manager/android_package_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/providers/native_provider.dart';
import 'package:obtainium/services/app_install_service.dart';

class _FakeAppInfo implements ApplicationInfo {
  int iconCalls = 0;

  @override
  Future<Uint8List?> getAppIcon({
    int quality = 100,
    BitmapCompressFormat format = BitmapCompressFormat.png,
  }) async {
    iconCalls++;
    return Uint8List.fromList([9]);
  }

  @override
  Future<String?> getAppLabel() async => 'plugin label';

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakePackageInfo implements PackageInfo {
  _FakePackageInfo(this.applicationInfo);

  @override
  final ApplicationInfo applicationInfo;

  @override
  String? get packageName => 'com.example.app';

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const native = MethodChannel('dev.thejaustin.obtainiumplus/native');
  const fontPlugin = MethodChannel('android_system_font');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(native, null);
    messenger.setMockMethodCallHandler(fontPlugin, null);
  });

  test('label and icon come from the background channel', () async {
    messenger.setMockMethodCallHandler(
      native,
      (call) async => {
        'com.example.app': {
          'label': 'Example',
          'icon': Uint8List.fromList([1, 2]),
        },
      },
    );
    final appInfo = _FakeAppInfo();
    final result = await AppInstallService.getLabelAndIcon(
      _FakePackageInfo(appInfo),
    );
    expect(result.label, 'Example');
    expect(result.icon, [1, 2]);
    expect(appInfo.iconCalls, 0);
  });

  test('label and icon fall back to the plugin without the channel', () async {
    final appInfo = _FakeAppInfo();
    final result = await AppInstallService.getLabelAndIcon(
      _FakePackageInfo(appInfo),
    );
    expect(result.label, 'plugin label');
    expect(result.icon, [9]);
    expect(appInfo.iconCalls, 1);
  });

  test('system font path prefers the background channel', () async {
    messenger.setMockMethodCallHandler(
      native,
      (call) async => call.method == 'getSystemFontPath' ? '/ours.ttf' : null,
    );
    messenger.setMockMethodCallHandler(
      fontPlugin,
      (call) async => '/plugin.ttf',
    );
    expect(await NativeFeatures.systemFontPath(), '/ours.ttf');

    messenger.setMockMethodCallHandler(native, null);
    expect(await NativeFeatures.systemFontPath(), '/plugin.ttf');
  });
}

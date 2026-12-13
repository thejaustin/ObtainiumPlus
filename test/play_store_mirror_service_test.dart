import 'dart:convert';

import 'package:android_package_manager/android_package_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:obtainium/services/play_store_mirror_service.dart';

class _FakeApplicationInfo implements ApplicationInfo {
  _FakeApplicationInfo(this.flags);

  @override
  final int? flags;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePackageInfo implements PackageInfo {
  _FakePackageInfo({
    required this.packageName,
    this.versionName,
    this.versionCode,
    int flags = 0,
  }) : applicationInfo = _FakeApplicationInfo(flags);

  @override
  final String? packageName;

  @override
  final String? versionName;

  @override
  final int? versionCode;

  @override
  final ApplicationInfo? applicationInfo;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() {
    PlayStoreMirrorService.batchRequestOverride = null;
    PlayStoreMirrorService.detailRequestOverride = null;
  });

  group('PlayStoreMirrorService.isNewerVersion', () {
    test('detects genuine semantic updates (regression for inverted check)', () {
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '1.2.3',
          latestVersion: '1.2.4',
        ),
        isTrue,
      );
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '9.2.8',
          latestVersion: '9.2.10',
          currentVersionCode: 100,
          latestVersionCode: 105,
        ),
        isTrue,
      );
    });

    test('rejects equal versions with different prefixes like v1.2.3', () {
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '1.2.3',
          latestVersion: 'v1.2.3',
        ),
        isFalse,
      );
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '1.2.3',
          latestVersion: '1.2.3',
          currentVersionCode: 10,
          latestVersionCode: 11,
        ),
        isFalse,
      );
    });

    test('rejects downgrades by versionCode or versionName', () {
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '2.0.0',
          latestVersion: '1.9.9',
        ),
        isFalse,
      );
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '1.0.0',
          latestVersion: '2.0.0',
          currentVersionCode: 200,
          latestVersionCode: 150,
        ),
        isFalse,
      );
      expect(
        PlayStoreMirrorService.isNewerVersion(
          currentVersion: '2.0.0',
          latestVersion: '1.9.9',
          currentVersionCode: 100,
          latestVersionCode: 105,
        ),
        isFalse,
      );
    });
  });

  group('PlayStoreMirrorService.isScannablePackage', () {
    test('includes user apps and updated system apps, excludes stubs and tracked', () {
      expect(
        PlayStoreMirrorService.isScannablePackage(
          packageName: 'com.spotify.music',
          flags: 0,
          trackedAppIds: const {},
        ),
        isTrue,
      );
      // FLAG_SYSTEM (1) | FLAG_UPDATED_SYSTEM_APP (128)
      expect(
        PlayStoreMirrorService.isScannablePackage(
          packageName: 'com.android.chrome',
          flags: 1 | 128,
          trackedAppIds: const {},
        ),
        isTrue,
      );
      // Un-updated system stub
      expect(
        PlayStoreMirrorService.isScannablePackage(
          packageName: 'com.oem.stub',
          flags: 1,
          trackedAppIds: const {},
        ),
        isFalse,
      );
      // Already tracked
      expect(
        PlayStoreMirrorService.isScannablePackage(
          packageName: 'com.spotify.music',
          flags: 0,
          trackedAppIds: const {'com.spotify.music'},
        ),
        isFalse,
      );
      // Core GMS / overlays
      expect(
        PlayStoreMirrorService.isScannablePackage(
          packageName: 'com.google.android.gms',
          flags: 1 | 128,
          trackedAppIds: const {},
        ),
        isFalse,
      );
      expect(
        PlayStoreMirrorService.isScannablePackage(
          packageName: 'com.vendor.theme.overlay',
          flags: 0,
          trackedAppIds: const {},
        ),
        isFalse,
      );
    });
  });

  group('PlayStoreMirrorService.scanForUpdates batching and fallback', () {
    test('batches packages, filters ABIs, and streams found updates', () async {
      final batchSizes = <int>[];
      PlayStoreMirrorService.batchRequestOverride = (uri, headers, body) async {
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final items = decoded['app_info_for_update'] as List;
        batchSizes.add(items.length);
        final responses = <Map<String, dynamic>>[];
        for (final entry in items) {
          final pkg = (entry as Map)['package_name'] as String;
          if (pkg == 'com.example.outdated') {
            responses.add({
              'package_name': pkg,
              'title': 'Outdated App',
              'version_code': '20',
              'version_name': '2.0.0',
              'developer': 'Example Dev',
              'whatsnew': 'Faster scans!',
              'native_code': ['arm64-v8a'],
            });
          } else if (pkg == 'com.example.wrongabi') {
            responses.add({
              'package_name': pkg,
              'title': 'Wrong ABI',
              'version_code': '20',
              'version_name': '2.0.0',
              'native_code': ['x86'],
            });
          }
        }
        return http.Response(
          jsonEncode({'retcode': 0, 'app_update_response': responses}),
          200,
        );
      };

      final pkgs = [
        _FakePackageInfo(
          packageName: 'com.example.outdated',
          versionName: '1.0.0',
          versionCode: 10,
        ),
        _FakePackageInfo(
          packageName: 'com.example.wrongabi',
          versionName: '1.0.0',
          versionCode: 10,
        ),
        for (int i = 0; i < 45; i++)
          _FakePackageInfo(
            packageName: 'com.example.uptodate$i',
            versionName: '1.0.0',
            versionCode: 10,
          ),
      ];

      final streamed = <String>[];
      final updates = await PlayStoreMirrorService.scanForUpdates(
        trackedApps: const {},
        onUpdateFound: (u) => streamed.add(u.appId),
        installedPackagesOverride: pkgs,
        deviceInfoOverride: (sdkInt: 35, abis: const ['arm64-v8a']),
      );

      // 47 packages split into 40 + 7 batches
      expect(batchSizes..sort(), [7, 40]);
      expect(updates.map((u) => u.appId), ['com.example.outdated']);
      expect(updates.first.changeLog, 'Faster scans!');
      expect(streamed, ['com.example.outdated']);
    });

    test('falls back to get_app_detail when batch endpoint fails', () async {
      PlayStoreMirrorService.batchRequestOverride = (uri, headers, body) async {
        return http.Response('error', 503);
      };
      PlayStoreMirrorService.detailRequestOverride = (uri, headers) async {
        final pkg = uri.queryParameters['package_name'];
        if (pkg == 'com.example.app') {
          return http.Response(
            jsonEncode({
              'retcode': 0,
              'app_detail': {
                'package_name': pkg,
                'title': 'Fallback App',
                'version_code': '5',
                'version_name': '1.5.0',
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'retcode': 1}), 200);
      };

      final updates = await PlayStoreMirrorService.scanForUpdates(
        trackedApps: const {},
        installedPackagesOverride: [
          _FakePackageInfo(
            packageName: 'com.example.app',
            versionName: '1.0.0',
            versionCode: 1,
          ),
        ],
        deviceInfoOverride: (sdkInt: 35, abis: const ['arm64-v8a']),
      );

      expect(updates.length, 1);
      expect(updates.first.name, 'Fallback App');
      expect(updates.first.latestVersion, '1.5.0');
    });
  });
}

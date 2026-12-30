import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/logs_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// There is no log database in tests.
class _NoLogs implements LogsProvider {
  @override
  Future<Log> add(String message, {LogLevel level = LogLevel.info}) async =>
      Log(message, level);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');

  test('a background provider finds the apps saved on disk', () async {
    final root = Directory.systemTemp.createTempSync('bg_loads_apps');
    addTearDown(() => root.deleteSync(recursive: true));
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      pathChannel,
      (_) async => root.path,
    );
    addTearDown(
      () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathChannel,
        null,
      ),
    );
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.initializeSettings();

    final provider = AppsProvider(
      isBg: true,
      settingsProvider: settings,
      logsProvider: _NoLogs(),
    );
    addTearDown(provider.dispose);
    await provider.initializationDone;

    final app = App(
      'com.example.saved',
      'https://github.com/example/saved',
      'example',
      'Saved',
      null,
      '1.0',
      const [],
      0,
      const {},
      null,
      false,
    );
    final dir = await provider.getAppsDir();
    expect(dir.path, startsWith(root.path));
    File(
      '${dir.path}/${app.id}.json',
    ).writeAsStringSync(jsonEncode(app.toJson()));

    expect(provider.apps, isEmpty);
    await provider.loadAppsWithInstallState();
    expect(provider.apps.keys, [app.id]);
    expect(provider.getAppsSortedByUpdateCheckTime(), [app.id]);
  });

  // The July 2026 move to BackgroundUpdateService dropped the load, so every
  // scheduled check ran on an empty list and ended without an error.
  test('the background check loads the apps before picking what to check', () {
    final source = File(
      'lib/services/background_update_service.dart',
    ).readAsStringSync();
    final load = source.indexOf(
      'await appsProvider.loadAppsWithInstallState()',
    );
    expect(load, isNonNegative);
    expect(
      load,
      lessThan(
        source.indexOf('AppUpdateService.getAppsSortedByUpdateCheckTime'),
      ),
    );
  });
}

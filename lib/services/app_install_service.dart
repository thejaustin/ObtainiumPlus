import 'dart:async';
import 'dart:io';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:android_package_installer/android_package_installer.dart';
import 'package:android_package_manager/android_package_manager.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/logs_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/services/app_file_service.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:share_plus/share_plus.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:obtainium/models/app_in_memory.dart';
import 'package:obtainium/models/downloaded_artifact.dart';
import 'package:obtainium/installers/installer.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/services/privileged_ops_service.dart';
import 'package:obtainium/installers/install_landed.dart';
import 'package:obtainium/installers/external_installer.dart';
import 'package:obtainium/installers/root_installer.dart';
import 'package:obtainium/installers/shizuku_installer.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/services/usage_stats_service.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/signing_cert_utils.dart';
import 'package:obtainium/models/install_history_entry.dart';

final pm = AndroidPackageManager();
// Full flags (with signing certs) used for single-package lookups only.
final packageInfoFlags = PackageInfoFlags({PMFlag.getSigningCertificates});
// Lightweight flags for bulk listing — signing certs bloat the Binder parcel
// to hundreds of MB on devices with many apps, causing TransactionTooLargeException.
final _listPackageFlags = PackageInfoFlags(const {});

class AppInstallService {
  AppInstallService._();

  static Completer<void>? _activeInstallCommitLock;

  /// Serializes package installation commits to avoid concurrent Package Manager
  /// Service (PMS) lock contention (mInstallLock) across parallel downloads.
  /// Times out after 90 seconds so a stalled prompt cannot block queued installs.
  static Future<T> _synchronizedCommit<T>(
    Future<T> Function() action, {
    Duration lockTimeout = const Duration(seconds: 90),
  }) async {
    while (_activeInstallCommitLock != null) {
      try {
        await _activeInstallCommitLock!.future.timeout(lockTimeout);
      } catch (_) {
        // If a previous commit timed out or stalled, break out and reset
        _activeInstallCommitLock = null;
        break;
      }
    }
    final completer = Completer<void>();
    _activeInstallCommitLock = completer;
    try {
      return await action().timeout(lockTimeout);
    } finally {
      _activeInstallCommitLock = null;
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  static List<PackageInfo>? _cachedInstalledPackages;
  static Map<String, PackageInfo>? _cachedInstalledPackagesByName;
  static DateTime? _cachedInstalledPackagesTimestamp;
  static Future<List<PackageInfo>>? _inFlightInstalledPackagesQuery;
  static const Duration _installedPackagesTtl = Duration(seconds: 10);

  /// Invalidates the in-memory installed package list cache so the next query
  /// re-checks the live PackageManager binder service.
  static void invalidateInstalledPackagesCache() {
    _cachedInstalledPackages = null;
    _cachedInstalledPackagesByName = null;
    _cachedInstalledPackagesTimestamp = null;
  }

  /// The cached package map while it is still within the TTL. Single-package
  /// lookups used to read the list with no TTL, so post-install checks saw
  /// the pre-install version until something invalidated the cache.
  static Map<String, PackageInfo>? get _freshInstalledPackagesByName {
    final ts = _cachedInstalledPackagesTimestamp;
    if (ts == null || DateTime.now().difference(ts) >= _installedPackagesTtl) {
      return null;
    }
    return _cachedInstalledPackagesByName;
  }

  static Future<List<PackageInfo>> getAllInstalledInfo({
    bool forceRefresh = false,
  }) async {
    final cached = _cachedInstalledPackages;
    final timestamp = _cachedInstalledPackagesTimestamp;
    if (!forceRefresh &&
        cached != null &&
        timestamp != null &&
        DateTime.now().difference(timestamp) < _installedPackagesTtl) {
      return cached;
    }

    if (_inFlightInstalledPackagesQuery != null) {
      return await _inFlightInstalledPackagesQuery!;
    }

    final queryFuture = () async {
      try {
        final result =
            await pm
                .getInstalledPackages(flags: _listPackageFlags)
                .timeout(const Duration(seconds: 15)) ??
            [];
        if (result.isNotEmpty) {
          _cachedInstalledPackages = result;
          _cachedInstalledPackagesByName = {
            for (final p in result)
              if (p.packageName != null) p.packageName!: p,
          };
          _cachedInstalledPackagesTimestamp = DateTime.now();
        }
        return result;
      } catch (e) {
        talker.error('Error fetching installed packages: ${e.toString()}');
        return <PackageInfo>[];
      }
    }();

    // Cleared on completion rather than in a `finally` inside the closure:
    // a synchronous throw would run that before this assignment and leave a
    // finished (empty) future cached forever.
    _inFlightInstalledPackagesQuery = queryFuture;
    unawaited(
      queryFuture.whenComplete(() {
        if (identical(_inFlightInstalledPackagesQuery, queryFuture)) {
          _inFlightInstalledPackagesQuery = null;
        }
      }),
    );
    return await queryFuture;
  }

  static Future<PackageInfo?> getInstalledInfo(
    String? packageName, {
    bool printErr = true,
    // Install verification must see the live package, not a snapshot taken
    // up to 10 s earlier (before the install).
    bool bypassCache = false,
  }) async {
    if (packageName != null) {
      // Check fast in-memory package cache first (0ms IPC)
      var byName = bypassCache ? null : _freshInstalledPackagesByName;
      if (!bypassCache &&
          byName == null &&
          _cachedInstalledPackagesByName != null) {
        // The list was loaded before but has expired: one bulk refresh (shared
        // by concurrent callers) beats a binder call per app in loops such as
        // imports.
        await getAllInstalledInfo();
        byName = _freshInstalledPackagesByName;
      }
      if (byName != null) {
        final hit = byName[packageName];
        if (hit != null) return hit;
        for (final alias in AppConstants.getAliasesFor(packageName)) {
          final a = byName[alias];
          if (a != null) return a;
        }
      }

      try {
        final info = await pm
            .getPackageInfo(packageName: packageName, flags: _listPackageFlags)
            .timeout(const Duration(seconds: 15));
        if (info != null) return info;
      } catch (e) {
        if (printErr) {
          talker.warning('getPackageInfo: $e');
        }
      }
      // Check known aliases if direct lookup fails (e.g. ShizukuPlus drop-in vs standalone)
      final aliases = AppConstants.getAliasesFor(packageName);
      for (final alias in aliases) {
        try {
          final info = await pm
              .getPackageInfo(packageName: alias, flags: _listPackageFlags)
              .timeout(const Duration(seconds: 5));
          if (info != null) return info;
        } catch (_) {}
      }
    }
    return null;
  }

  static Future<void> uninstallApp(String appId) async {
    final info = await getInstalledInfo(appId, printErr: false);
    final targetPkg = info?.packageName ?? appId;
    var intent = AndroidIntent(
      action: 'android.intent.action.DELETE',
      data: 'package:$targetPkg',
      flags: <int>[Flag.FLAG_ACTIVITY_NEW_TASK],
      package: 'vnd.android.package-archive',
    );
    await intent.launch();
    invalidateInstalledPackagesCache();
  }

  static Future<bool> canDowngradeApps() async =>
      (await getInstalledInfo('com.berdik.letmedowngrade')) != null;

  static String? _ownPackageId;

  /// The package id this build is actually running as. Debug and F-Droid
  /// builds carry an applicationIdSuffix, so the hard-coded constant would
  /// point at an app that is not installed.
  static Future<String> ownPackageId() async {
    final cached = _ownPackageId;
    if (cached != null) return cached;
    try {
      final String? id = await const MethodChannel(
        'dev.thejaustin.obtainiumplus/native',
      ).invokeMethod<String>('getPackageName');
      if (id != null && id.isNotEmpty) {
        _ownPackageId = id;
        return id;
      }
    } catch (e) {
      talker.warning('ownPackageId failed: $e');
    }
    return AppConstants.obtainiumPlusId;
  }

  static Future<String> _resolveOwnId(String appId) async =>
      appId == AppConstants.obtainiumPlusId ? await ownPackageId() : appId;

  static Future<void> _launchSettingsIntent(AndroidIntent intent) async {
    try {
      await intent.launch();
    } catch (e) {
      talker.warning('Failed to launch settings intent: $e');
      rethrow;
    }
  }

  static Future<void> openAppSettings(String appId) async {
    final resolved = await _resolveOwnId(appId);
    final info = await getInstalledInfo(resolved, printErr: false);
    final targetPkg = info?.packageName ?? resolved;
    final AndroidIntent intent = AndroidIntent(
      action: 'action_application_details_settings',
      data: 'package:$targetPkg',
    );
    await _launchSettingsIntent(intent);
  }

  static Future<void> openNotificationSettings(String appId) async {
    final resolved = await _resolveOwnId(appId);
    final info = await getInstalledInfo(resolved, printErr: false);
    final targetPkg = info?.packageName ?? resolved;
    final AndroidIntent intent = AndroidIntent(
      action: 'android.settings.APP_NOTIFICATION_SETTINGS',
      arguments: <String, dynamic>{
        'android.provider.extra.APP_PACKAGE': targetPkg,
      },
    );
    await _launchSettingsIntent(intent);
  }

  static Future<void> openBatteryOptimizationSettings() async {
    const AndroidIntent intent = AndroidIntent(
      action: 'android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS',
    );
    await intent.launch();
  }

  // Shows the native Allow/Deny "ignore battery optimizations" popup
  // directly, instead of sending the user to the full OS settings list —
  // quicker, and works reliably on Samsung (One UI honors the standard
  // dialog). Xiaomi/MIUI is known to suppress or ignore this dialog, so it
  // falls back to the settings page there. The settings page remains
  // available separately as a manual fallback for any other OEM quirks.
  static Future<bool> requestBatteryOptimizationExemption({
    PrivilegedBackend backend = PrivilegedBackend.system,
  }) async {
    // Silent whitelist through Shizuku/root when chosen; otherwise (or on any
    // failure) fall through to the standard dialog below.
    final ownId = backend == PrivilegedBackend.system
        ? null
        : await PrivilegedOps.ownPackageId();
    if (ownId != null &&
        await PrivilegedOps.run(
          PrivilegedOp.batteryWhitelist,
          ownId,
          backend,
        )) {
      return true;
    }
    final manufacturer = (await DeviceInfoPlugin().androidInfo).manufacturer
        .toLowerCase();
    final isMiui = ['xiaomi', 'redmi', 'poco'].any(manufacturer.contains);
    if (isMiui) {
      await openBatteryOptimizationSettings();
      return false;
    }
    final status = await Permission.ignoreBatteryOptimizations.status;
    if (status.isDenied) {
      await Permission.ignoreBatteryOptimizations.request();
    } else if (!status.isGranted) {
      await openBatteryOptimizationSettings();
      return false;
    }
    return true;
  }

  static Future<void> openInstallUnknownAppsSettings(String appId) async {
    final resolved = await _resolveOwnId(appId);
    final AndroidIntent intent = AndroidIntent(
      action: 'android.settings.MANAGE_UNKNOWN_APP_SOURCES',
      data: 'package:$resolved',
    );
    await _launchSettingsIntent(intent);
  }

  static Future<void> openOverlaySettings(String appId) async {
    final resolved = await _resolveOwnId(appId);
    final AndroidIntent intent = AndroidIntent(
      action: 'android.settings.action.MANAGE_OVERLAY_PERMISSION',
      data: 'package:$resolved',
    );
    await _launchSettingsIntent(intent);
  }

  static Future<void> openUsageAccessSettings() async {
    await UsageStatsService.openUsageAccessSettings();
  }

  static Future<bool> isUsageAccessGranted() async {
    return UsageStatsService.isUsageAccessGranted();
  }

  static Future<void> openApp(String appId) async {
    try {
      final info = await getInstalledInfo(appId, printErr: false);
      final targetPkg = info?.packageName ?? appId;
      await pm.openApp(targetPkg);
    } catch (e) {
      talker.warning('openApp failed for $appId: $e');
    }
  }

  static const _nativeChannel = MethodChannel(
    'dev.thejaustin.obtainiumplus/native',
  );

  /// Labels and small PNG icons ([sizePx] square) for [packages] in one
  /// native call, rendered on a background thread (MainActivity
  /// `getLabelsAndIcons`). Packages that no longer exist are omitted.
  /// Throws [MissingPluginException]/[PlatformException] so callers can fall
  /// back to the per-package plugin calls.
  static Future<Map<String, ({String? label, Uint8List? icon})>>
  getLabelsAndIcons(List<String> packages, {int sizePx = 96}) async {
    final raw = await _nativeChannel.invokeMethod<Map<Object?, Object?>>(
      'getLabelsAndIcons',
      {'packages': packages, 'sizePx': sizePx},
    );
    final out = <String, ({String? label, Uint8List? icon})>{};
    raw?.forEach((key, value) {
      if (key is! String || value is! Map) return;
      final label = value['label'];
      final icon = value['icon'];
      out[key] = (
        label: label is String && label.isNotEmpty ? label : null,
        icon: icon is Uint8List && icon.isNotEmpty ? icon : null,
      );
    });
    return out;
  }

  /// Label and icon of one installed package. Uses the background-thread
  /// [getLabelsAndIcons]; the plugin encodes full-size PNGs on the Android main
  /// thread and froze the app when saving many apps (OBTAINIUMPLUS-5B), so it
  /// is only the fallback where our channel is missing (background isolate).
  static Future<({String? label, Uint8List? icon})> getLabelAndIcon(
    PackageInfo info,
  ) async {
    final packageName = info.packageName;
    if (packageName != null) {
      try {
        final result = (await getLabelsAndIcons([packageName]))[packageName];
        if (result != null) return result;
      } catch (_) {}
    }
    String? label;
    Uint8List? icon;
    try {
      icon = await info.applicationInfo?.getAppIcon();
    } catch (_) {}
    try {
      label = await info.applicationInfo?.getAppLabel();
    } catch (_) {}
    return (label: label, icon: icon);
  }

  /// Abandons leftover PackageInstaller sessions for [packageName] so a fresh
  /// install does not hit STATUS_FAILURE_CONFLICT. Returns how many were cleared.
  static Future<int> abandonStaleSessions(String packageName) async {
    try {
      final int? n = await _nativeChannel.invokeMethod<int>(
        'abandonStaleSessions',
        {'packageName': packageName},
      );
      return n ?? 0;
    } catch (e) {
      return 0;
    }
  }

  static Future<bool> setUpdateOwnership(String packageName) async {
    try {
      final bool? result = await _nativeChannel.invokeMethod<bool>(
        'setUpdateOwnership',
        {'packageName': packageName},
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> checkInstallConstraints(String packageName) async {
    try {
      // The native side only resolves once the OS's own constraint-check
      // callback fires (app not in foreground/not interacting/not in call);
      // if that condition never becomes true this would otherwise hang the
      // whole per-app background update loop forever.
      final bool? result = await _nativeChannel
          .invokeMethod<bool>('checkInstallConstraints', {
            'packageName': packageName,
          })
          .timeout(const Duration(seconds: 15));
      return result ?? true;
    } catch (e) {
      return true;
    }
  }

  static Future<bool> requestUserPreapproval(String packageName) async {
    try {
      final bool? result = await _nativeChannel.invokeMethod<bool>(
        'requestUserPreapproval',
        {'packageName': packageName},
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  /// Android 15+ (API 34) app archiving: uninstalls [packageName] but keeps
  /// its user data, freeing APK/cache space; the OS shows it as "archived"
  /// in the launcher. Returns false (no-op) on older Android or on failure.
  static Future<bool> requestArchive(String packageName) async {
    try {
      final bool? result = await _nativeChannel.invokeMethod<bool>(
        'requestArchive',
        {'packageName': packageName},
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> isAppArchived(String packageName) async {
    try {
      final bool? result = await _nativeChannel.invokeMethod<bool>(
        'isAppArchived',
        {'packageName': packageName},
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  static Future<void> openXiaomiAutostartSettings() async {
    final AndroidIntent intent = AndroidIntent(
      action: 'miui.intent.action.OP_AUTO_START',
      componentName:
          'com.miui.securitycenter/com.miui.permcenter.autostart.AutoStartManagementActivity',
    );
    try {
      await intent.launch();
    } catch (e) {
      // Fallback to security center
      final AndroidIntent fallback = AndroidIntent(
        action: 'android.intent.action.MAIN',
        package: 'com.miui.securitycenter',
      );
      try {
        await fallback.launch();
      } catch (e2) {
        unawaited(openAppSettings('dev.thejaustin.obtainiumplus'));
      }
    }
  }

  static Future<void> openXiaomiBatterySaverSettings() async {
    // This is more complex across MIUI versions, usually app settings is best
    // but we can try to open the power center
    final AndroidIntent intent = AndroidIntent(
      action: 'miui.intent.action.POWER_HIDE_MODE_LIST',
      componentName:
          'com.miui.securitycenter/com.miui.powercenter.PowerSettings',
    );
    try {
      await intent.launch();
    } catch (e) {
      openAppSettings('dev.thejaustin.obtainiumplus');
    }
  }

  static Future<bool> canInstallSilently(
    App app,
    BehaviorSettingsProvider behaviorSettings,
    PlusSettingsProvider plusSettings,
    UpdateSettingsProvider updateSettings,
    LogsProvider logs,
  ) async {
    if (!updateSettings.enableBackgroundUpdates) {
      return false;
    }
    if (app.additionalSettings['exemptFromBackgroundUpdates'] == true) {
      logs.add('Exempted from BG updates: ${app.id}');
      return false;
    }
    if (app.apkUrls.length > 1) {
      logs.add('Multiple APK URLs: ${app.id}');
      return false;
    }

    final AndroidDeviceInfo osInfo;
    try {
      osInfo = await DeviceInfoPlugin().androidInfo.timeout(
        const Duration(seconds: 15),
      );
    } catch (e) {
      logs.add('Failed to get device info: ${app.id} (${e.toString()})');
      return false;
    }
    String? installerPackageName;
    try {
      installerPackageName = osInfo.version.sdkInt >= 30
          ? (await pm
                    .getInstallSourceInfo(packageName: app.id)
                    .timeout(const Duration(seconds: 15)))
                ?.installingPackageName
          : (await pm
                .getInstallerPackageName(packageName: app.id)
                .timeout(const Duration(seconds: 15)));
    } catch (e) {
      logs.add(
        'Failed to get installed package details: ${app.id} (${e.toString()})',
      );
      return false;
    }

    final appInstallerMode = installerModeFor(
      app,
      behaviorSettings.installerMode,
    );
    if (appInstallerMode == InstallerMode.root.name) {
      return true;
    }
    if (appInstallerMode == InstallerMode.shizuku.name) {
      final status = await ShizukuInstaller(
        SettingsProvider(behaviorSettings.prefs),
      ).checkPermissionWithRetry();
      if (status?.startsWith('granted') == true ||
          status?.startsWith('authorized') == true) {
        return true;
      }
      // Fall through: with Shizuku down, the system installer can still
      // update silently when this app installed the target.
      logs.add('Shizuku not ready ($status); using standard rules: ${app.id}');
    }

    int? targetSDK = (await getInstalledInfo(
      app.id,
    ))?.applicationInfo?.targetSdkVersion;
    int requiredSDK = osInfo.version.sdkInt - 3;
    if (!(targetSDK != null && targetSDK >= requiredSDK)) {
      logs.add(
        'App currently targets API $targetSDK which is too low for background updates (requires API $requiredSDK): ${app.id}',
      );
      return false;
    }

    // Android 14+ Install Constraints check
    if (osInfo.version.sdkInt >= 34) {
      bool constraintsMet = await checkInstallConstraints(app.id);
      if (!constraintsMet) {
        logs.add(
          'Install constraints not met (app in use or device busy): ${app.id}',
        );
        return false;
      }
    }

    if (app.id == obtainiumId ||
        app.id == '$obtainiumId.fdroid' ||
        app.id == '$obtainiumId.debug') {
      return false;
    }
    if (installerPackageName != obtainiumId &&
        installerPackageName != '$obtainiumId.fdroid' &&
        installerPackageName != '$obtainiumId.debug') {
      return false;
    }
    if (osInfo.version.sdkInt < 31) {
      logs.add('Android SDK too old: ${osInfo.version.sdkInt}');
      return false;
    }
    return true;
  }

  /// Runs [AndroidPackageInstaller.installApk] while concurrently polling
  /// package manager info. On certain OEM launchers / Android versions,
  /// the system package installer intent result is never delivered back over
  /// the method channel if Obtainium was backgrounded or recreated.
  /// Polling detects successful installation without hanging the batch queue (#3255).
  static Future<int?> installStockWithPolling({
    required String apkFilePath,
    required String packageName,
    int? targetVersionCode,
    String? targetVersionName,
    int? existingVersionCode,
    String? existingVersionName,
    bool? wasInstalled,
    int? existingUpdateTime,
    bool skipIfLanded = false,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final installedBefore =
        wasInstalled ??
        (existingVersionCode != null || existingVersionName != null);
    bool landed(PackageInfo info) => hasInstallLanded(
      wasInstalled: installedBefore,
      existingCode: existingVersionCode,
      existingName: existingVersionName,
      existingUpdateTime: existingUpdateTime,
      targetCode: targetVersionCode,
      targetName: targetVersionName,
      currentCode: info.versionCode,
      currentName: info.versionName,
      currentUpdateTime: info.lastUpdateTime,
    );
    if (skipIfLanded) {
      // A fallback after Shizuku/root/external reported failure: that
      // install may have landed anyway (e.g. Shizuku updating itself), and
      // a second system prompt for the same version would only confuse.
      final info = await getInstalledInfo(packageName, printErr: false);
      if (info != null && landed(info)) return 0;
    }
    // A leftover session for this package makes the commit fail with
    // STATUS_FAILURE_CONFLICT.
    await abandonStaleSessions(packageName);
    final completer = Completer<int?>();
    Timer? timer;
    int elapsedMs = 0;
    final maxMs = timeout.inMilliseconds;

    void scheduleNextPoll() {
      // Fast adaptive polling: 350ms for the first 8s, then 1000ms
      final currentIntervalMs = elapsedMs < 8000 ? 350 : 1000;
      timer = Timer(Duration(milliseconds: currentIntervalMs), () async {
        if (completer.isCompleted) return;
        elapsedMs += currentIntervalMs;
        if (elapsedMs >= maxMs) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
          return;
        }

        try {
          final info = await getInstalledInfo(packageName, printErr: false);
          if (info != null && landed(info) && !completer.isCompleted) {
            completer.complete(0); // Success detected via package manager!
            return;
          }
        } catch (_) {}

        if (!completer.isCompleted) {
          scheduleNextPoll();
        }
      });
    }

    scheduleNextPoll();

    AndroidPackageInstaller.installApk(apkFilePath: apkFilePath)
        .then((code) {
          if (!completer.isCompleted) {
            completer.complete(code);
          }
        })
        .catchError((err) {
          if (!completer.isCompleted) {
            completer.completeError(err);
          }
        });

    final result = await completer.future;
    timer?.cancel();
    return result;
  }

  static Future<bool> installApkStandalone(
    File file,
    BuildContext context,
    BehaviorSettingsProvider behaviorSettings,
    PlusSettingsProvider plusSettings,
    UpdateSettingsProvider updateSettings,
    LogsProvider logs, {
    bool shizukuPretendToBeGooglePlay = false,
  }) async {
    PackageInfo? newInfo;
    try {
      newInfo = await pm.getPackageArchiveInfo(archiveFilePath: file.path);
    } catch (e) {
      talker.error(
        'Error getting package archive info during installApkStandalone: ${e.toString()}',
      );
    }

    if (newInfo == null || newInfo.packageName == null) {
      throw Exception('Invalid APK file');
    }
    final targetPackageName = newInfo.packageName!;

    PackageInfo? appInfo = await getInstalledInfo(targetPackageName);
    logs.add(
      'Standalone Installing "$targetPackageName" version "${newInfo.versionName}" versionCode "${newInfo.versionCode}"${appInfo != null ? ' (from existing version "${appInfo.versionName}" versionCode "${appInfo.versionCode}")' : ''}',
    );

    final settingsProvider = SettingsProvider(behaviorSettings.prefs);
    final installer = Installer.create(settingsProvider);
    final nonNullNewInfo = newInfo;
    final int? code = await _synchronizedCommit(() async {
      if (installer is RootInstaller) {
        final res = await installer.installApk([
          file.path,
        ], appId: targetPackageName);
        return res.errorCode ?? (res.isSuccess ? 0 : 3);
      } else if (installer is ShizukuInstaller) {
        final InstallResult res;
        try {
          res = await installer.installApk(
            [file.path],
            appId: targetPackageName,
            installOptions: {
              'shizukuPretendToBeGooglePlay': shizukuPretendToBeGooglePlay,
              'targetVersionCode': nonNullNewInfo.versionCode,
              'targetVersionName': nonNullNewInfo.versionName,
              'existingVersionCode': appInfo?.versionCode,
              'existingVersionName': appInfo?.versionName,
              'wasInstalled': appInfo != null,
              'existingUpdateTime': appInfo?.lastUpdateTime,
              // Android 14+: claim update ownership on first install so
              // later updates can stay silent (upstream #3445).
              'requestUpdateOwnership': appInfo == null,
            },
          );
        } on ShizukuUnavailableError {
          if (!settingsProvider.shizukuFallbackToSystem) rethrow;
          return await installStockWithPolling(
            apkFilePath: file.path,
            packageName: targetPackageName,
            targetVersionCode: nonNullNewInfo.versionCode,
            targetVersionName: nonNullNewInfo.versionName,
            existingVersionCode: appInfo?.versionCode,
            existingVersionName: appInfo?.versionName,
            wasInstalled: appInfo != null,
            existingUpdateTime: appInfo?.lastUpdateTime,
          );
        }
        return res.errorCode ?? (res.isSuccess ? 0 : 3);
      } else if (installer is ExternalInstaller) {
        final res = await installer.installApk([
          file.path,
        ], appId: targetPackageName);
        return res.errorCode ?? (res.isSuccess ? 0 : 3);
      } else {
        return await installStockWithPolling(
          apkFilePath: file.path,
          packageName: targetPackageName,
          targetVersionCode: nonNullNewInfo.versionCode,
          targetVersionName: nonNullNewInfo.versionName,
          existingVersionCode: appInfo?.versionCode,
          existingVersionName: appInfo?.versionName,
          wasInstalled: appInfo != null,
          existingUpdateTime: appInfo?.lastUpdateTime,
        );
      }
    });

    if (code == null) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(tr('installConfirmationError'))),
        );
      }
      return false;
    } else if (code == 0) {
      return true;
    } else if (code == 3) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(tr('installationCancelled'))));
      }
    } else {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(tr('installFailedWithCode', args: ['$code']))),
        );
      }
    }
    return false;
  }

  static Future<bool> installApk(
    DownloadedApk file,
    BuildContext? firstTimeWithContext,
    BehaviorSettingsProvider behaviorSettings,
    PlusSettingsProvider plusSettings,
    UpdateSettingsProvider updateSettings,
    LogsProvider logs,
    Map<String, AppInMemory> apps, {
    bool needsBGWorkaround = false,
    bool shizukuPretendToBeGooglePlay = false,
    List<DownloadedApk> additionalAPKs = const [],
    Future<void> Function(List<App>)? saveApps,
  }) async {
    if (firstTimeWithContext != null &&
        behaviorSettings.beforeNewInstallsShareToAppVerifier &&
        (await getInstalledInfo('dev.soupslurpr.appverifier')) != null) {
      // Share by path: reading a 100+ MB APK into memory on the UI isolate
      // froze the app and risked OOM.
      XFile f = XFile(
        file.file.path,
        mimeType: 'application/vnd.android.package-archive',
      );
      if (firstTimeWithContext.mounted) {
        ScaffoldMessenger.of(firstTimeWithContext).showSnackBar(
          SnackBar(
            content: Text(tr('appVerifierInstructionToast')),
            duration: const Duration(seconds: 5),
          ),
        );
      }
      await Share.shareXFiles([f]);
    }
    PackageInfo? newInfo;
    try {
      newInfo = await pm.getPackageArchiveInfo(archiveFilePath: file.file.path);
    } catch (e) {
      talker.error(
        'Error getting package archive info during installApk: ${e.toString()}',
      );
    }
    if (newInfo == null) {
      try {
        AppFileService.deleteFile(file.file);
        for (var a in additionalAPKs) {
          AppFileService.deleteFile(a.file);
        }
      } catch (e) {
        //
      }
      throw BadDownloadError(appId: file.appId);
    }
    if (apps[file.appId] == null) {
      throw ObtainiumError(tr('appNotFound'));
    }
    final targetPackageName = newInfo.packageName ?? apps[file.appId]!.app.id;
    PackageInfo? appInfo = await getInstalledInfo(apps[file.appId]!.app.id);
    logs.add(
      'Installing "$targetPackageName" version "${newInfo.versionName}" versionCode "${newInfo.versionCode}"${appInfo != null ? ' (from existing version "${appInfo.versionName}" versionCode "${appInfo.versionCode}")' : ''}',
    );
    // versionCode is int? in the plugin — null on Android 15 for apps using
    // longVersionCode > Integer.MAX_VALUE. Fall back to 0 to skip downgrade check.
    final newVersionCode = newInfo.versionCode ?? 0;
    final existingVersionCode = appInfo?.versionCode ?? 0;
    final settingsProvider = SettingsProvider(behaviorSettings.prefs);
    if (appInfo != null &&
        newVersionCode > 0 &&
        existingVersionCode > 0 &&
        newVersionCode < existingVersionCode &&
        !(await canDowngradeApps())) {
      if (settingsProvider.showAppDowngradeError) {
        throw DowngradeError(
          existingVersionCode,
          newVersionCode,
          appId: apps[file.appId]!.app.id,
        );
      }
    }
    int? code;
    var allAPKs = [file.file.path];
    for (final a in additionalAPKs) {
      try {
        final splitInfo = await pm.getPackageArchiveInfo(
          archiveFilePath: a.file.path,
        );
        final splitPkg = splitInfo?.packageName;
        if (splitPkg != null && splitPkg != targetPackageName) {
          logs.add(
            'Dropping split "${a.file.path}" with mismatched package "$splitPkg" (expected "$targetPackageName")',
          );
          continue;
        }
      } catch (e) {
        // Archive info unavailable: keep the split.
      }
      allAPKs.add(a.file.path);
    }

    // Pre-flight signer check. Android rejects an update signed by an
    // unrelated key with a generic "package conflicts with an existing
    // package" error, so catch it first with a clear, actionable message.
    // Skipped (never blocks) when signing info is unavailable.
    try {
      final apkHashes = await apkFilesSigningCertHashes(allAPKs);
      if (apkHashes.isNotEmpty) {
        final userHashes = parseAllowedSigningCertHashes(
          apps[file.appId]?.app.settings.getStringOrNull(
            'allowedSigningCertHashes',
          ),
        );
        if (userHashes.isNotEmpty && !apkHashes.every(userHashes.contains)) {
          logs.add(
            'Blocked install of "$targetPackageName": signer not in the allowed list',
            level: LogLevel.warning,
          );
          throw SigningCertMismatchError(
            hardBlock: true,
            expected: userHashes,
            actual: apkHashes,
          );
        }
        // The lightweight installed-info query omits signing certificates,
        // so fetch them for just this package.
        Set<String> installedHashes = {};
        if (appInfo != null) {
          final withSigning = await pm.getPackageInfo(
            packageName: appInfo.packageName ?? targetPackageName,
            flags: packageInfoFlags,
          );
          installedHashes = certHashesFromSigningInfo(withSigning?.signingInfo);
        }
        // Only block when the two signers share nothing: a rotated key
        // (lineage overlap) is still a valid update.
        if (settingsProvider.verifySigningCertHashes &&
            installedHashes.isNotEmpty &&
            apkHashes.intersection(installedHashes).isEmpty) {
          logs.add(
            'Blocked install of "$targetPackageName": signer differs from the installed app',
            level: LogLevel.warning,
          );
          throw SigningCertMismatchError(
            hardBlock: false,
            expected: installedHashes,
            actual: apkHashes,
          );
        }
      }
    } on SigningCertMismatchError {
      rethrow;
    } catch (e) {
      logs.add('Signer pre-check skipped: $e', level: LogLevel.warning);
    }

    // The workaround marks the app updated before the install (its result
    // never arrives in the background, and a self-update ends this process).
    // Remember what it replaced so a failed install doesn't stay "updated".
    String? versionBeforeMark;
    var markedEarly = false;
    Future<void> executeBgWorkaroundIfNeeded() async {
      // The getInstalledInfo/canDowngradeApps awaits above can outlast the app
      // being removed/untracked elsewhere in the meantime — skip, don't crash.
      if (needsBGWorkaround && apps[file.appId] != null && !markedEarly) {
        versionBeforeMark = apps[file.appId]!.app.installedVersion;
        markedEarly = true;
        apps[file.appId]!.app.installedVersion =
            apps[file.appId]!.app.latestVersion;
        if (saveApps != null) {
          await saveApps([apps[file.appId]!.app]);
        }
      }
    }

    Future<void> undoEarlyMark() async {
      if (!markedEarly || apps[file.appId] == null) return;
      markedEarly = false;
      apps[file.appId]!.app.installedVersion = versionBeforeMark;
      if (saveApps != null) {
        await saveApps([apps[file.appId]!.app]);
      }
    }

    final installer = Installer.create(settingsProvider, apps[file.appId]?.app);
    final nonNullNewInfo = newInfo;

    try {
      code = await _synchronizedCommit(() async {
        int? commitCode;
        if (installer is RootInstaller) {
          try {
            final rootResult = await installer.installApk(
              allAPKs,
              appId: apps[file.appId]!.app.id,
            );
            if (rootResult.isSuccess) {
              commitCode = 0;
            } else if (rootResult.isCancelled ||
                rootResult.isAlreadyInstalled) {
              commitCode = 3;
            } else {
              commitCode = rootResult.errorCode ?? 1;
            }
            if (commitCode != 0 && commitCode != 3) {
              // Definitive PackageInstaller verdicts (invalid, conflict, storage,
              // incompatible) would fail identically in the stock installer, so
              // report them directly instead of retrying and hiding the cause.
              if (const {4, 5, 6, 7, -2, -4, -7}.contains(commitCode)) {
                throw InstallError(commitCode, appId: file.appId);
              }
              throw Exception("Root installer failed with code $commitCode");
            }
          } catch (e) {
            if (e is InstallError) rethrow;
            logs.add(
              'Root install failed: $e, falling back to AndroidPackageInstaller',
            );
            await executeBgWorkaroundIfNeeded();
            commitCode = await installStockWithPolling(
              apkFilePath: allAPKs.join(','),
              packageName: targetPackageName,
              targetVersionCode: nonNullNewInfo.versionCode,
              targetVersionName: nonNullNewInfo.versionName,
              existingVersionCode: appInfo?.versionCode,
              existingVersionName: appInfo?.versionName,
              wasInstalled: appInfo != null,
              existingUpdateTime: appInfo?.lastUpdateTime,
              skipIfLanded: true,
            );
          }
        } else if (installer is ExternalInstaller) {
          try {
            final extResult = await installer.installApk(
              allAPKs,
              appId: apps[file.appId]!.app.id,
            );
            if (extResult.isSuccess) {
              commitCode = 0;
            } else if (extResult.isAlreadyInstalled || extResult.isCancelled) {
              commitCode = 3;
            } else {
              commitCode = extResult.errorCode ?? 1;
            }
            if (commitCode != 0 && commitCode != 3) {
              // Definitive PackageInstaller verdicts (invalid, conflict, storage,
              // incompatible) would fail identically in the stock installer, so
              // report them directly instead of retrying and hiding the cause.
              if (const {4, 5, 6, 7, -2, -4, -7}.contains(commitCode)) {
                throw InstallError(commitCode, appId: file.appId);
              }
              throw Exception(
                "External installer failed with code $commitCode",
              );
            }
          } catch (e) {
            if (e is InstallError) rethrow;
            logs.add(
              'External install failed: $e, falling back to AndroidPackageInstaller',
            );
            await executeBgWorkaroundIfNeeded();
            commitCode = await installStockWithPolling(
              apkFilePath: allAPKs.join(','),
              packageName: targetPackageName,
              targetVersionCode: nonNullNewInfo.versionCode,
              targetVersionName: nonNullNewInfo.versionName,
              existingVersionCode: appInfo?.versionCode,
              existingVersionName: appInfo?.versionName,
              wasInstalled: appInfo != null,
              existingUpdateTime: appInfo?.lastUpdateTime,
              skipIfLanded: true,
            );
          }
        } else if (installer is ShizukuInstaller) {
          try {
            final shizukuResult = await installer.installApk(
              allAPKs,
              appId: apps[file.appId]!.app.id,
              installOptions: {
                'shizukuPretendToBeGooglePlay': shizukuPretendToBeGooglePlay,
                'targetVersionCode': nonNullNewInfo.versionCode,
                'targetVersionName': nonNullNewInfo.versionName,
                'existingVersionCode': appInfo?.versionCode,
                'existingVersionName': appInfo?.versionName,
                'wasInstalled': appInfo != null,
                'existingUpdateTime': appInfo?.lastUpdateTime,
                // Android 14+: claim update ownership on first install so
                // later updates can stay silent (upstream #3445).
                'requestUpdateOwnership': appInfo == null,
              },
            );
            if (shizukuResult.isSuccess) {
              commitCode = 0;
            } else if (shizukuResult.isAlreadyInstalled ||
                shizukuResult.isCancelled) {
              commitCode = 3;
            } else {
              commitCode = shizukuResult.errorCode ?? 1;
            }
            if (commitCode == ShizukuInstaller.confirmationTimeoutCode) {
              // The install may still land; a second (stock) install now
              // would race it.
              throw ObtainiumError(tr('installConfirmationError'));
            }
            if (commitCode != 0 && commitCode != 3) {
              // Definitive PackageInstaller verdicts (invalid, conflict, storage,
              // incompatible) would fail identically in the stock installer, so
              // report them directly instead of retrying and hiding the cause.
              if (const {4, 5, 6, 7, -2, -4, -7}.contains(commitCode)) {
                throw InstallError(commitCode, appId: file.appId);
              }
              throw Exception("Shizuku failed with code $commitCode");
            }
          } catch (e) {
            if (e is ObtainiumError) rethrow;
            if (e is ShizukuUnavailableError &&
                !settingsProvider.shizukuFallbackToSystem) {
              throw ObtainiumError(tr('shizukuBinderNotFound'));
            }
            logs.add(
              'Shizuku install failed: $e, falling back to AndroidPackageInstaller',
            );
            await executeBgWorkaroundIfNeeded();
            commitCode = await installStockWithPolling(
              apkFilePath: allAPKs.join(','),
              packageName: targetPackageName,
              targetVersionCode: nonNullNewInfo.versionCode,
              targetVersionName: nonNullNewInfo.versionName,
              existingVersionCode: appInfo?.versionCode,
              existingVersionName: appInfo?.versionName,
              wasInstalled: appInfo != null,
              existingUpdateTime: appInfo?.lastUpdateTime,
              skipIfLanded: true,
            );
          }
        } else {
          await executeBgWorkaroundIfNeeded();
          commitCode = await installStockWithPolling(
            apkFilePath: allAPKs.join(','),
            packageName: targetPackageName,
            targetVersionCode: nonNullNewInfo.versionCode,
            targetVersionName: nonNullNewInfo.versionName,
            existingVersionCode: appInfo?.versionCode,
            existingVersionName: appInfo?.versionName,
            wasInstalled: appInfo != null,
            existingUpdateTime: appInfo?.lastUpdateTime,
          );
        }
        return commitCode;
      });
    } catch (_) {
      await undoEarlyMark();
      rethrow;
    }
    bool installed = false;
    if (code != 0) await undoEarlyMark();
    if (code == null) {
      try {
        AppFileService.deleteFile(file.file);
      } catch (e) {
        //
      }
      throw ObtainiumError(tr('installConfirmationError'));
    } else if (code != 0 && code != 3) {
      try {
        AppFileService.deleteFile(file.file);
      } catch (e) {
        //
      }
      throw InstallError(code, appId: file.appId);
    } else if (code == 0) {
      installed = true;
      // App may have been removed while the install dialog was shown; skip update.
      if (apps[file.appId] != null) {
        final targetApp = apps[file.appId]!.app;
        final now = DateTime.now();
        final prevVersion = targetApp.installedVersion;
        targetApp.installedVersion = targetApp.latestVersion;
        targetApp.firstInstalledAt ??= now;
        targetApp.lastInstalledAt = now;
        targetApp.installHistory.add(
          InstallHistoryEntry(
            version: targetApp.latestVersion,
            previousVersion: prevVersion != targetApp.latestVersion
                ? prevVersion
                : null,
            timestamp: now,
            installerMethod: installer.runtimeType.toString().replaceAll(
              'Installer',
              '',
            ),
            versionCode: nonNullNewInfo.versionCode,
          ),
        );
        // Persist the new installedVersion and refresh PackageInfo so the UI
        // immediately reflects the installed state without waiting for next load.
        // Drop the pre-install package snapshot first, or the save reads the
        // old version back and the update still shows as pending.
        invalidateInstalledPackagesCache();
        if (saveApps != null) {
          await saveApps([targetApp]);
        }

        // Android 14+ Update Ownership
        var osInfo = await DeviceInfoPlugin().androidInfo;
        if (osInfo.version.sdkInt >= 34 &&
            plusSettings.plusEnableUpdateOwnership) {
          await setUpdateOwnership(apps[file.appId]!.app.id);
        }
      }

      // May already be gone (parallel cleanup); never fail a finished install.
      try {
        await file.file.delete(recursive: true);
      } catch (_) {}
      invalidateInstalledPackagesCache();
    } else if (code == 3 &&
        firstTimeWithContext != null &&
        firstTimeWithContext.mounted) {
      ScaffoldMessenger.of(
        firstTimeWithContext,
      ).showSnackBar(SnackBar(content: Text(tr('installationCancelled'))));
    }
    return installed;
  }

  static Future<bool> installApkDir(
    DownloadedDir dir,
    BuildContext? firstTimeWithContext,
    BehaviorSettingsProvider behaviorSettings,
    PlusSettingsProvider plusSettings,
    UpdateSettingsProvider updateSettings,
    LogsProvider logs,
    Map<String, AppInMemory> apps, {
    bool needsBGWorkaround = false,
    bool shizukuPretendToBeGooglePlay = false,
    Future<void> Function(List<App>)? saveApps,
  }) async {
    var somethingInstalled = false;
    final settingsProvider = SettingsProvider(behaviorSettings.prefs);
    final installer = Installer.create(settingsProvider, apps[dir.appId]?.app);
    try {
      MultiAppMultiError errors = MultiAppMultiError();
      if (installer.wantsContainerHandoff) {
        try {
          final result = await _synchronizedCommit(
            () => installer.installApk(
              [dir.file.path],
              appId: dir.appId,
              installOptions: {
                'shizukuPretendToBeGooglePlay': shizukuPretendToBeGooglePlay,
              },
            ),
          );
          if (result.isError) {
            throw InstallError(result.errorCode!, appId: dir.appId);
          }
          if (result.isSuccess) {
            somethingInstalled = true;
            if (apps[dir.appId] != null) {
              final targetApp = apps[dir.appId]!.app;
              final now = DateTime.now();
              final prevVersion = targetApp.installedVersion;
              targetApp.installedVersion = targetApp.latestVersion;
              targetApp.firstInstalledAt ??= now;
              targetApp.lastInstalledAt = now;
              targetApp.installHistory.add(
                InstallHistoryEntry(
                  version: targetApp.latestVersion,
                  previousVersion: prevVersion != targetApp.latestVersion
                      ? prevVersion
                      : null,
                  timestamp: now,
                  installerMethod: installer.runtimeType.toString().replaceAll(
                    'Installer',
                    '',
                  ),
                ),
              );
              if (saveApps != null) {
                await saveApps([targetApp]);
              }
            }
          }
          dir.file.delete(recursive: true);
          return somethingInstalled;
        } catch (e) {
          logs.add(
            'Could not install container from ${dir.type}: ${e.toString()}',
          );
          errors.add(dir.appId, e, appName: apps[dir.appId]?.name);
          throw errors;
        }
      }

      List<File> APKFiles = [];
      for (var file
          in dir.extracted
              .listSync(recursive: true, followLinks: false)
              .whereType<File>()) {
        if (file.path.toLowerCase().endsWith('.apk')) {
          APKFiles.add(file);
        } else if (file.path.toLowerCase().endsWith('.obb')) {
          await moveObbFile(file, dir.appId);
        }
      }

      APKFiles.sort((a, b) {
        final aName = a.uri.pathSegments.last.toLowerCase();
        final bName = b.uri.pathSegments.last.toLowerCase();
        final aIsBase =
            aName == 'base.apk' || aName.startsWith(dir.appId.toLowerCase());
        final bIsBase =
            bName == 'base.apk' || bName.startsWith(dir.appId.toLowerCase());
        if (aIsBase && !bIsBase) return -1;
        if (!aIsBase && bIsBase) return 1;
        return aName.compareTo(bName);
      });

      if (APKFiles.isEmpty) {
        throw ObtainiumError(tr('noAPKFound'));
      }
      if (firstTimeWithContext != null && !firstTimeWithContext.mounted) {
        return false;
      }
      try {
        var wasInstalled = await installApk(
          DownloadedApk(dir.appId, APKFiles[0]),
          firstTimeWithContext,
          behaviorSettings,
          plusSettings,
          updateSettings,
          logs,
          apps,
          needsBGWorkaround: needsBGWorkaround,
          shizukuPretendToBeGooglePlay: shizukuPretendToBeGooglePlay,
          additionalAPKs: APKFiles.sublist(
            1,
          ).map((a) => DownloadedApk(dir.appId, a)).toList(),
          saveApps: saveApps,
        );
        somethingInstalled = somethingInstalled || wasInstalled;
        dir.file.delete(recursive: true);
      } catch (e) {
        logs.add('Could not install APKs from ${dir.type}: ${e.toString()}');
        errors.add(dir.appId, e, appName: apps[dir.appId]?.name);
      }
      if (errors.idsByErrorString.isNotEmpty) {
        throw errors;
      }
    } finally {
      dir.extracted.delete(recursive: true);
    }
    return somethingInstalled;
  }

  static Future<void> moveObbFile(File file, String appId) async {
    if (!file.path.toLowerCase().endsWith('.obb')) return;

    if ((await DeviceInfoPlugin().androidInfo).version.sdkInt <= 29) {
      await Permission.storage.request();
    } else {
      await Permission.manageExternalStorage.request();
    }

    String obbDirPath = "${await getStorageRootPath()}/Android/obb/$appId";
    Directory(obbDirPath).createSync(recursive: true);

    String obbFileName = file.path.split("/").last;
    await file.copy("$obbDirPath/$obbFileName");
  }

  static Future<String> getStorageRootPath() async {
    return '/${(await AppFileService.getAppStorageDir()).uri.pathSegments.sublist(0, 3).join('/')}';
  }
}

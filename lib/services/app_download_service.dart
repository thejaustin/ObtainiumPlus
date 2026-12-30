import 'dart:async';
import 'dart:io';
import 'package:android_package_manager/android_package_manager.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/different_signer_dialog.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/models/app.dart';
import 'package:obtainium/models/app_in_memory.dart';
import 'package:obtainium/models/downloaded_artifact.dart';
import 'package:obtainium/core/logging/app_logger.dart';
import 'package:obtainium/providers/logs_provider.dart' hide AppLogger;
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/models/app_source.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/url_validator.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/services/app_variant_service.dart';
import 'package:obtainium/components/variant_conflict_dialog.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:obtainium/services/app_update_service.dart';
import 'package:obtainium/services/app_file_service.dart';
import 'package:obtainium/services/download_install_pipeline.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:provider/provider.dart';

import 'package:obtainium/installers/installer.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/installers/external_installer.dart';
import 'package:obtainium/installers/root_installer.dart';
import 'package:obtainium/installers/shizuku_installer.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';

import 'package:obtainium/utils/signing_cert_utils.dart';
import 'package:obtainium/utils/source_utils.dart';

/// Cache file stem for a downloaded asset; includes the target version so a
/// same-URL new release cannot reuse an older cache entry.
String _cacheStem(App app, String downloadUrl) {
  final v = app.latestVersion.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return '${app.id}-$v-${downloadUrl.hashCode}';
}

/// Work to do once a batch is finished, decided in the "another build is
/// installed" dialog. Uninstalling waits for the end of the batch because
/// removing a Shizuku manager would break the installs still queued behind it.
class _VariantFollowUps {
  /// Exact package names to uninstall.
  final uninstall = <String>{};

  /// App ID -> build to uninstall once that app's install succeeds.
  final replaceOnSuccess = <String, String>{};

  /// Tracked app ID -> installed build's package to track instead.
  final retrack = <String, String>{};

  /// App IDs (after retracking) to reopen the file picker for.
  final repick = <String>{};

  bool get isEmpty => uninstall.isEmpty && retrack.isEmpty && repick.isEmpty;
}

class AppDownloadService {
  AppDownloadService._();

  static final pm = AndroidPackageManager();

  // Helper for moving string to end of list
  static List<String> moveStrToEnd(
    List<String> list,
    String str, {
    String? strB,
  }) {
    // Stable: removing by precomputed index shifted the second match.
    final moved = list.where((e) => e == str || e == strB).toList();
    list.removeWhere((e) => e == str || e == strB);
    list.addAll(moved);
    return list;
  }

  static Future<File> _handleAPKIDChange({
    required App app,
    required PackageInfo newInfo,
    required File downloadedFile,
    required String downloadUrl,
    required Map<String, AppInMemory> apps,
    required Future<void> Function(List<String>) removeApps,
    required Future<void> Function(List<App>, {bool onlyIfExists}) saveApps,
  }) async {
    var isTempIdBool = SourceUtils.isTempId(app);
    // newInfo.packageName is String? — null means the APK archive couldn't report
    // its package name; treat it as "no ID change" to avoid a null crash.
    if (newInfo.packageName != null && app.id != newInfo.packageName) {
      final areAliases = AppConstants.arePackageAliases(
        app.id,
        newInfo.packageName!,
      );
      if (apps[app.id] != null &&
          !isTempIdBool &&
          !app.allowIdChange &&
          !areAliases) {
        throw IDChangedError(newInfo.packageName!, appId: app.id);
      }
      var idChangeWasAllowed = app.allowIdChange || areAliases;
      app.allowIdChange = false;
      var originalAppId = app.id;
      // newInfo.packageName comes from parsing the downloaded (not-yet-installed)
      // APK's manifest via getPackageArchiveInfo, not a verified installed package —
      // sanitize before it's used to build a file path below.
      app.id = URLValidator.sanitizeAppId(newInfo.packageName!);
      downloadedFile = downloadedFile.renameSync(
        '${downloadedFile.parent.path}/${_cacheStem(app, downloadUrl)}.${downloadedFile.path.split('.').last}',
      );
      if (apps[originalAppId] != null) {
        await removeApps([originalAppId]);
        await saveApps([
          app,
        ], onlyIfExists: !isTempIdBool && !idChangeWasAllowed);
      }
    }
    return downloadedFile;
  }

  static Future<List<String>> downloadAndInstallLatestApps({
    required List<String> appIds,
    required Map<String, AppInMemory> apps,
    required SettingsProvider settingsProvider,
    required BehaviorSettingsProvider behaviorSettings,
    required PlusSettingsProvider plusSettings,
    required UpdateSettingsProvider updateSettings,
    required LogsProvider logs,
    required Directory APKDir,
    required Function() notifyListeners,
    required Future<void> Function(List<App>, {bool onlyIfExists}) saveApps,
    required Future<void> Function(List<String>) removeApps,
    required Function(String, {bool ignoreCache}) checkUpdate,
    required Future<MapEntry<String, String>?> Function(
      App,
      BuildContext?,
      bool, {
      bool evenIfSingleChoice,
    })
    confirmAppFileUrl,
    required Future<bool> Function(App) canInstallSilently,
    required Future<void> Function(BuildContext)
    waitForUserToReturnToForeground,
    BuildContext? context,
    NotificationsProvider? notificationsProvider,
    bool forceParallelDownloads = false,
    bool useExisting = true,
    bool Function(String appId)? isCancelled,
  }) async {
    notificationsProvider =
        notificationsProvider ?? context?.read<NotificationsProvider>();

    var preparationResult = await _prepareAppsForInstall(
      appIds: appIds,
      apps: apps,
      saveApps: (apps) => saveApps(apps, onlyIfExists: true),
      checkUpdate: checkUpdate,
      confirmAppFileUrl: confirmAppFileUrl,
      canInstallSilently: canInstallSilently,
      checkSigners: settingsProvider.verifySigningCertHashes,
      context: context,
    );

    List<String> appsToInstall =
        preparationResult['appsToInstall'] as List<String>;

    MultiAppMultiError errors = MultiAppMultiError();
    for (final id in preparationResult['otherSignerIds'] as List<String>) {
      errors.add(
        id,
        ObtainiumError(tr('differentSignerSkipped')),
        appName: apps[id]?.name,
      );
    }
    List<String> installedIds = [];

    // Installing a Shizuku provider restarts the binder the other installs
    // go through, so it goes last — before only Obtainium+ itself.
    for (final provider in ShizukuInstaller.providerPackages) {
      appsToInstall = moveStrToEnd(appsToInstall, provider);
    }
    appsToInstall = moveStrToEnd(
      appsToInstall,
      'dev.thejaustin.obtainiumplus',
      strB: 'imranr98_obtainium_github.com',
    );
    appsToInstall = moveStrToEnd(
      appsToInstall,
      'dev.thejaustin.obtainiumplus.fdroid',
    );

    // Installing these must wait for every other install (see above).
    final installLastIds = {
      ...ShizukuInstaller.providerPackages,
      'dev.thejaustin.obtainiumplus',
      'imranr98_obtainium_github.com',
      'dev.thejaustin.obtainiumplus.fdroid',
    };
    final followUps = _VariantFollowUps();
    final parallel =
        forceParallelDownloads || behaviorSettings.parallelDownloads;
    final notUpdatedNames = <String>[];
    // Each app installs as soon as its download finishes, while the rest keep
    // downloading; installs themselves stay one at a time.
    await runDownloadInstallPipeline<Map<String, dynamic>>(
      ids: appsToInstall,
      downloadConcurrency: parallel
          ? settingsProvider.updateDownloadConcurrencyLimit
          : 1,
      installLast: installLastIds.contains,
      download: (id) => _downloadAppWrapper(
        id: id,
        apps: apps,
        settingsProvider: settingsProvider,
        behaviorSettings: behaviorSettings,
        plusSettings: plusSettings,
        updateSettings: updateSettings,
        logs: logs,
        APKDir: APKDir,
        notifyListeners: notifyListeners,
        canInstallSilently: canInstallSilently,
        waitForUserToReturnToForeground: waitForUserToReturnToForeground,
        removeApps: removeApps,
        saveApps: saveApps,
        errors: errors,
        // context may be from a disposed widget by now; only forward it
        // while still mounted
        context: context?.mounted == true ? context : null,
        notificationsProvider: notificationsProvider,
        useExisting: useExisting,
        skipInstalls: true,
        isCancelled: isCancelled,
      ),
      install: (queuedId, res) async {
        // The download may have moved the app to a new ID (see
        // _downloadAppWrapper).
        final id = (res['id'] as String?) ?? queuedId;
        final file = res['downloadedFile'] as DownloadedApk?;
        final dir = res['downloadedDir'] as DownloadedDir?;
        // Cancelled or failed to download; do not attempt install
        if (file == null && dir == null) return;
        if (isCancelled?.call(id) == true) return;
        if (errors.appIdNames.containsKey(id)) return;
        final isUpdate = apps[id]?.installedInfo != null;
        final installed = await _installApp(
          id: id,
          variantFollowUps: followUps,
          willBeSilent: (res['willBeSilent'] as bool?) ?? false,
          downloadedFile: file,
          downloadedDir: dir,
          apps: apps,
          settingsProvider: settingsProvider,
          behaviorSettings: behaviorSettings,
          plusSettings: plusSettings,
          updateSettings: updateSettings,
          logs: logs,
          notifyListeners: notifyListeners,
          saveApps: (appList) => saveApps(appList),
          notificationsProvider: notificationsProvider,
          context: context?.mounted == true ? context : null,
        );
        final replaced = followUps.replaceOnSuccess.remove(id);
        if (installed) {
          if (replaced != null) followUps.uninstall.add(replaced);
          installedIds.add(id);
        } else if (isUpdate) {
          // New installs already say "cancelled"; updates said nothing.
          notUpdatedNames.add(apps[id]?.name ?? id);
        }
      },
      onInstallError: (id, e) => errors.add(id, e, appName: apps[id]?.name),
    );

    if (notUpdatedNames.isNotEmpty && context != null && context.mounted) {
      final n = notUpdatedNames.length;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            plural(
              'updateNotFinished',
              n,
              args: [n == 1 ? notUpdatedNames.single : '$n'],
            ),
          ),
        ),
      );
    }

    if (!followUps.isEmpty) {
      await _runVariantFollowUps(
        followUps,
        apps: apps,
        removeApps: removeApps,
        saveApps: saveApps,
        logs: logs,
      );
      final repick = followUps.repick.where((id) => apps[id] != null).toList();
      if (repick.isNotEmpty && context != null && context.mounted) {
        // The prepare step opens the file picker for apps with several files.
        installedIds.addAll(
          await downloadAndInstallLatestApps(
            appIds: repick,
            apps: apps,
            settingsProvider: settingsProvider,
            behaviorSettings: behaviorSettings,
            plusSettings: plusSettings,
            updateSettings: updateSettings,
            logs: logs,
            APKDir: APKDir,
            notifyListeners: notifyListeners,
            saveApps: saveApps,
            removeApps: removeApps,
            checkUpdate: checkUpdate,
            confirmAppFileUrl: confirmAppFileUrl,
            canInstallSilently: canInstallSilently,
            waitForUserToReturnToForeground: waitForUserToReturnToForeground,
            context: context,
            notificationsProvider: notificationsProvider,
            forceParallelDownloads: forceParallelDownloads,
            useExisting: useExisting,
            isCancelled: isCancelled,
          ),
        );
      }
    }

    errors.successfulAppIds = installedIds;
    if (errors.idsByErrorString.isNotEmpty) {
      throw errors;
    }

    return installedIds;
  }

  static Future<void> _runVariantFollowUps(
    _VariantFollowUps followUps, {
    required Map<String, AppInMemory> apps,
    required Future<void> Function(List<String>) removeApps,
    required Future<void> Function(List<App>, {bool onlyIfExists}) saveApps,
    required LogsProvider logs,
  }) async {
    for (final entry in followUps.retrack.entries) {
      final app = apps[entry.key]?.app;
      if (app == null || apps[entry.value] != null) continue;
      logs.add(
        'Tracking installed build "${entry.value}" instead of "${entry.key}"',
      );
      await removeApps([entry.key]);
      app.id = entry.value;
      await saveApps([app], onlyIfExists: false);
    }
    for (final pkg in followUps.uninstall) {
      logs.add('Asking to uninstall replaced build "$pkg"');
      try {
        // Exact package: AppInstallService.uninstallApp resolves aliases and
        // could target the build that was just installed.
        await AndroidIntent(
          action: 'android.intent.action.DELETE',
          data: 'package:$pkg',
          flags: <int>[Flag.FLAG_ACTIVITY_NEW_TASK],
        ).launch();
      } catch (e) {
        logs.add(
          'Could not open uninstall for "$pkg": $e',
          level: LogLevel.warning,
        );
      }
    }
  }

  /// Returns false when the install should not go ahead (the user picked
  /// something else, or there's no one to ask). See [AppVariantService].
  static Future<bool> _checkOtherInstalledBuild({
    required String id,
    required DownloadedApk file,
    required Map<String, AppInMemory> apps,
    required BehaviorSettingsProvider behaviorSettings,
    required LogsProvider logs,
    required _VariantFollowUps? followUps,
    Future<void> Function(List<App>)? saveApps,
    BuildContext? context,
  }) async {
    final app = apps[id]?.app;
    if (app == null) return true;
    String? apkPackage;
    try {
      apkPackage = (await pm.getPackageArchiveInfo(
        archiveFilePath: file.file.path,
      ))?.packageName;
    } catch (_) {}
    if (apkPackage == null) return true;

    final rememberedChoice =
        app.additionalSettings[AppVariantService.rememberedChoiceKey]
            as String?;
    if (!behaviorSettings.askAboutOtherInstalledBuilds ||
        rememberedChoice == AppVariantService.keepBothValue) {
      return true;
    }

    // Fast path for normal updates: if the APK's exact package is already
    // installed, skip probing variant suffixes.
    if (await AppVariantService.isInstalledExactly(pm, apkPackage)) {
      return true;
    }

    final variants = await AppVariantService.findInstalledVariants(
      pm,
      apkPackage,
    );
    final action = AppVariantService.decide(
      apkPackageInstalled: false,
      installedVariants: variants,
      rememberedChoice: rememberedChoice,
      askEnabled: behaviorSettings.askAboutOtherInstalledBuilds,
      hasContext: context != null && context.mounted,
    );
    if (action == VariantAction.install) return true;
    final installed = variants.first;
    if (action == VariantAction.hold) {
      logs.add(
        'Held install of "$apkPackage": "${installed.packageName}" is installed',
        level: LogLevel.warning,
      );
      throw ObtainiumError(
        tr('variantHeldInBackground', args: [app.finalName, installed.label]),
      );
    }

    final decision = await showVariantConflictDialog(
      context!,
      appName: app.finalName,
      apkPackage: apkPackage,
      installed: installed,
      canPickOtherFile: app.apkUrls.length > 1,
    );
    logs.add(
      'Another build "${installed.packageName}" is installed; user chose ${decision.choice.name}',
    );
    switch (decision.choice) {
      case VariantChoice.keepBoth:
        if (decision.dontAskAgain) {
          app.additionalSettings[AppVariantService.rememberedChoiceKey] =
              AppVariantService.keepBothValue;
          await saveApps?.call([app]);
        }
        return true;
      case VariantChoice.replace:
        followUps?.replaceOnSuccess[id] = installed.packageName;
        return true;
      case VariantChoice.useInstalled:
        followUps?.retrack[id] = installed.packageName;
        followUps?.repick.add(installed.packageName);
        return false;
      case VariantChoice.cancel:
        // Track what's actually on the device rather than the skipped build.
        if (AppConstants.arePackageAliases(id, installed.packageName)) {
          followUps?.retrack[id] = installed.packageName;
        }
        return false;
    }
  }

  static Future<Map<String, dynamic>> downloadApp({
    required App app,
    required Map<String, AppInMemory> apps,
    required SettingsProvider settingsProvider,
    required LogsProvider logs,
    required Directory APKDir,
    required Function() notifyListeners,
    required Future<void> Function(List<String>) removeApps,
    required Future<void> Function(List<App>, {bool onlyIfExists}) saveApps,
    BuildContext? context,
    NotificationsProvider? notificationsProvider,
    bool useExisting = true,
    bool Function(String appId)? isCancelled,
    // When false, the finally block skips the downloadProgress=null reset so
    // _installApp can take over immediately without a visible null flash.
    bool clearProgressOnComplete = true,
  }) async {
    var notifId = DownloadNotification(app.finalName, 0, appId: app.id).id;
    if (apps[app.id] != null) {
      apps[app.id]!.downloadProgress = 0;
      notifyListeners();
    }
    try {
      AppSource source = SourceProvider().getSource(
        app.url,
        overrideSource: app.overrideSource,
      );
      var additionalSettingsPlusSourceConfig = {
        ...app.additionalSettings,
        ...(await source.getSourceConfigValues(
          app.additionalSettings,
          settingsProvider,
        )),
      };
      final apkIndex = app.preferredApkIndex < app.apkUrls.length
          ? app.preferredApkIndex
          : 0;
      String downloadUrl = await source.assetUrlPrefetchModifier(
        await source.generalReqPrefetchModifier(
          app.apkUrls[apkIndex].value,
          additionalSettingsPlusSourceConfig,
        ),
        app.url,
        additionalSettingsPlusSourceConfig,
      );

      logs.logEvent('DownloadStarted', {
        'appId': app.id,
        'url': downloadUrl,
        'source': source.name,
      });

      var notif = DownloadNotification(app.finalName, 100, appId: app.id);
      notificationsProvider?.cancel(notif.id);
      int? prevProg;
      DateTime? lastNotificationTime;
      var fileNameNoExt = _cacheStem(app, downloadUrl);
      if (source.urlsAlwaysHaveExtension) {
        fileNameNoExt =
            '$fileNameNoExt.${app.apkUrls[apkIndex].key.split('.').last}';
      }
      var headers = await source.getRequestHeaders(
        app.additionalSettings,
        downloadUrl,
        forAPKDownload: true,
      );
      void onDownloadProgress(
        double? progress, [
        int? received,
        int? total,
        double? speedBytesPerSec,
      ]) {
        int? prog = (progress == null || progress.isNaN || progress.isInfinite)
            ? null
            : progress.ceil();
        if (apps[app.id] != null) {
          if (received != null) {
            apps[app.id]!.downloadReceivedBytes = received;
          }
          if (total != null) apps[app.id]!.downloadTotalBytes = total;
          apps[app.id]!.downloadSpeedBytesPerSec = speedBytesPerSec;
          apps[app.id]!.downloadProgress = progress;
          // notifyListeners() removed here to prevent massive UI rebuilds
        }
        notif = DownloadNotification(
          app.finalName,
          prog ?? 100,
          appId: app.id,
          receivedBytes: received,
          totalBytes: total,
          speedBytesPerSec: speedBytesPerSec,
        );
        final now = DateTime.now();
        final shouldNotify =
            prog != null &&
            prevProg != prog &&
            (prevProg == null ||
                prog == 100 ||
                ((prog - prevProg!).abs() >= 2 &&
                    (lastNotificationTime == null ||
                        now.difference(lastNotificationTime!).inMilliseconds >=
                            300)));
        if (shouldNotify) {
          notificationsProvider?.notify(notif);
          prevProg = prog;
          lastNotificationTime = now;
        }
      }

      Future<File> runDownload({required bool reuseExisting}) =>
          AppFileService.downloadFileWithRetry(
            downloadUrl,
            fileNameNoExt,
            source.urlsAlwaysHaveExtension,
            onDownloadProgress,
            APKDir.path,
            useExisting: reuseExisting,
            headers: headers,
            allowInsecure:
                app.additionalSettings['allowInsecure'] == true ||
                source.allowInsecureRedirects,
            logs: logs,
            isCancelled: isCancelled != null ? () => isCancelled(app.id) : null,
            useSmartRetries: settingsProvider.plusEnableSmartRetries,
          );

      var downloadedFile = await runDownload(reuseExisting: useExisting);

      // Verify SHA-256 digest if available; if a cached/resumed file fails,
      // delete it and re-download fresh once before failing.
      final expectedSha = AppFileService.resolveExpectedSha256(
        app.additionalSettings,
        downloadUrl: downloadUrl,
        originalUrl: app.apkUrls[apkIndex].value,
      );
      downloadedFile = await AppFileService.verifyDownloadedFileSha256(
        downloadedFile: downloadedFile,
        expectedSha256: expectedSha,
        usedExisting: useExisting,
        redownloadFresh: () {
          prevProg = null;
          lastNotificationTime = null;
          return runDownload(reuseExisting: false);
        },
        logs: logs,
      );

      logs.logEvent('DownloadCompleted', {
        'appId': app.id,
        'path': downloadedFile.path,
        'size': await downloadedFile.length(),
      });

      if (apps[app.id] != null) {
        apps[app.id]!.downloadProgress = clearProgressOnComplete ? null : 100;
        notifyListeners();
        notif = DownloadNotification(
          app.finalName,
          -1,
          appId: app.id,
          totalBytes: apps[app.id]!.downloadTotalBytes,
        );
        notificationsProvider?.notify(notif);
      }

      if (!downloadedFile.existsSync() || downloadedFile.lengthSync() == 0) {
        try {
          if (downloadedFile.existsSync()) downloadedFile.deleteSync();
        } catch (_) {}
        throw ObtainiumError('Downloaded file is missing or empty');
      }

      PackageInfo? newInfo;
      var isAPK = downloadedFile.path.toLowerCase().endsWith('.apk');
      var isXAPK = downloadedFile.path.toLowerCase().endsWith('.xapk');
      Directory? apkDir;
      if (isAPK) {
        try {
          newInfo = await pm.getPackageArchiveInfo(
            archiveFilePath: downloadedFile.path,
          );
        } catch (e) {
          talker.error('Error getting package archive info: ${e.toString()}');
          newInfo = null;
        }
      } else {
        var res = await _processDownloadedArchive(
          downloadedFile,
          app.id,
          app.additionalSettings['zippedApkFilterRegEx'],
        );
        newInfo = res['newInfo'];
        apkDir = res['apkDir'];
      }

      if (newInfo == null) {
        try {
          downloadedFile.delete();
        } catch (_) {}
        try {
          apkDir?.deleteSync(recursive: true);
        } catch (_) {}
        throw ObtainiumError('Could not get ID from APK');
      }

      downloadedFile = await _handleAPKIDChange(
        app: app,
        newInfo: newInfo,
        downloadedFile: downloadedFile,
        downloadUrl: downloadUrl,
        apps: apps,
        removeApps: removeApps,
        saveApps: saveApps,
      );

      for (var file in downloadedFile.parent.listSync()) {
        var fn = file.path.split('/').last;
        if (fn.startsWith('${app.id}-') &&
            FileSystemEntity.isFileSync(file.path) &&
            file.path != downloadedFile.path) {
          file.delete(recursive: true);
        }
      }

      return {
        'newInfo': newInfo,
        'downloadedFile': downloadedFile,
        'downloadUrl': downloadUrl,
        'isAPK': isAPK,
        'apkDir': apkDir,
        'isXAPK': isXAPK,
      };
    } finally {
      notificationsProvider?.cancel(notifId);
      if (clearProgressOnComplete && apps[app.id] != null) {
        apps[app.id]!.downloadProgress = null;
        notifyListeners();
      }
    }
  }

  static Future<List<String>> downloadAppAssets({
    required List<String> appIds,
    required Map<String, AppInMemory> apps,
    required SettingsProvider settingsProvider,
    required LogsProvider logs,
    required Function() notifyListeners,
    required Future<MapEntry<String, String>?> Function(
      App,
      BuildContext?,
      bool, {
      bool evenIfSingleChoice,
    })
    confirmAppFileUrl,
    required Function(String, {bool ignoreCache}) checkUpdate,
    required BuildContext context,
    bool forceParallelDownloads = false,
  }) async {
    NotificationsProvider notificationsProvider = context
        .read<NotificationsProvider>();
    List<MapEntry<MapEntry<String, String>, App>> filesToDownload = [];
    for (var id in appIds) {
      if (apps[id] == null) {
        throw ObtainiumError(tr('appNotFound'));
      }
      MapEntry<String, String>? fileUrl;
      var refreshBeforeDownload =
          apps[id]!.app.additionalSettings['refreshBeforeDownload'] == true ||
          apps[id]!.app.apkUrls.isNotEmpty &&
              apps[id]!.app.apkUrls.first.value == 'placeholder';
      if (refreshBeforeDownload) {
        await checkUpdate(apps[id]!.app.id, ignoreCache: true);
      }
      if (apps[id]!.app.apkUrls.isNotEmpty ||
          apps[id]!.app.otherAssetUrls.isNotEmpty) {
        MapEntry<String, String>? tempFileUrl = await confirmAppFileUrl(
          apps[id]!.app,
          context.mounted == true ? context : null,
          true,
          evenIfSingleChoice: true,
        );
        if (tempFileUrl != null) {
          var s = SourceProvider().getSource(
            apps[id]!.app.url,
            overrideSource: apps[id]!.app.overrideSource,
          );
          var additionalSettingsPlusSourceConfig = {
            ...apps[id]!.app.additionalSettings,
            ...(await s.getSourceConfigValues(
              apps[id]!.app.additionalSettings,
              settingsProvider,
            )),
          };
          fileUrl = MapEntry(
            tempFileUrl.key,
            await s.assetUrlPrefetchModifier(
              await s.generalReqPrefetchModifier(
                tempFileUrl.value,
                additionalSettingsPlusSourceConfig,
              ),
              apps[id]!.app.url,
              additionalSettingsPlusSourceConfig,
            ),
          );
        }
      }
      if (fileUrl != null) {
        filesToDownload.add(MapEntry(fileUrl, apps[id]!.app));
      }
    }

    MultiAppMultiError errors = MultiAppMultiError();
    List<String> downloadedIds = [];

    Future<void> downloadFn(MapEntry<String, String> fileUrl, App app) async {
      DateTime? lastExportNotifTime;
      try {
        String downloadPath =
            '${await AppInstallService.getStorageRootPath()}/Download';
        await AppFileService.downloadFile(
          fileUrl.value,
          fileUrl.key,
          true,
          (double? progress) {
            final pct = progress?.ceil() ?? 0;
            final now = DateTime.now();
            if (pct < 100 &&
                lastExportNotifTime != null &&
                now.difference(lastExportNotifTime!).inMilliseconds < 300) {
              return;
            }
            lastExportNotifTime = now;
            notificationsProvider.notify(
              DownloadNotification(fileUrl.key, pct),
            );
          },
          downloadPath,
          headers: await SourceProvider()
              .getSource(app.url, overrideSource: app.overrideSource)
              .getRequestHeaders(
                app.additionalSettings,
                fileUrl.value,
                forAPKDownload: fileUrl.key.endsWith('.apk') ? true : false,
              ),
          useExisting: false,
          allowInsecure: app.additionalSettings['allowInsecure'] == true,
          logs: logs,
        );
        notificationsProvider.notify(
          DownloadedNotification(fileUrl.key, fileUrl.value),
        );
      } catch (e) {
        errors.add(fileUrl.key, e);
      } finally {
        notificationsProvider.cancel(DownloadNotification(fileUrl.key, 0).id);
      }
    }

    if (!forceParallelDownloads && !settingsProvider.parallelDownloads) {
      for (var urlWithApp in filesToDownload) {
        await downloadFn(urlWithApp.key, urlWithApp.value);
      }
    } else {
      await Future.wait(
        filesToDownload.map(
          (urlWithApp) => downloadFn(urlWithApp.key, urlWithApp.value),
        ),
      );
    }
    if (errors.idsByErrorString.isNotEmpty) {
      throw errors;
    }
    return downloadedIds;
  }

  static Future<Map<String, dynamic>> _prepareAppsForInstall({
    required List<String> appIds,
    required Map<String, AppInMemory> apps,
    required Function(List<App>) saveApps,
    required Function(String, {bool ignoreCache}) checkUpdate,
    required Future<MapEntry<String, String>?> Function(
      App,
      BuildContext?,
      bool, {
      bool evenIfSingleChoice,
    })
    confirmAppFileUrl,
    required Future<bool> Function(App) canInstallSilently,
    required bool checkSigners,
    BuildContext? context,
  }) async {
    List<String> appsToInstall = [];
    // Skipped by a bulk update because Android would refuse them.
    final otherSignerIds = <String>[];
    List<String> trackOnlyAppsToUpdate = [];
    for (var id in appIds) {
      if (apps[id] == null) {
        throw ObtainiumError(tr('appNotFound'));
      }
      MapEntry<String, String>? apkUrl;
      var trackOnly = apps[id]!.app.additionalSettings['trackOnly'] == true;
      var refreshBeforeDownload =
          apps[id]!.app.additionalSettings['refreshBeforeDownload'] == true ||
          apps[id]!.app.apkUrls.isNotEmpty &&
              apps[id]!.app.apkUrls.first.value == 'placeholder';
      if (refreshBeforeDownload) {
        await checkUpdate(apps[id]!.app.id, ignoreCache: true);
        if (apps[id] == null) continue;
      }
      // Before any other prompt or the download: Android refuses an update
      // signed with another key, whichever installer is used.
      if (!trackOnly &&
          checkSigners &&
          await releaseSignerDiffers(id, apps[id]!.app.additionalSettings)) {
        if (context == null || !context.mounted) {
          AppLogger.info('Skipping $id: the release has a different signer');
          continue;
        }
        if (appIds.length > 1) {
          otherSignerIds.add(id);
          continue;
        }
        final tryAnyway = await showDialog<bool>(
          context: context,
          builder: (_) => DifferentSignerDialog(appName: apps[id]!.name),
        );
        if (tryAnyway != true || apps[id] == null) continue;
      }
      if (!trackOnly) {
        apkUrl = await confirmAppFileUrl(
          apps[id]!.app,
          context?.mounted == true ? context : null,
          false,
        );
        if (apps[id] == null) continue;
      }
      if (apkUrl != null) {
        int urlInd = apps[id]!.app.apkUrls
            .map((e) => e.value)
            .toList()
            .indexOf(apkUrl.value);
        if (urlInd >= 0 && urlInd != apps[id]!.app.preferredApkIndex) {
          apps[id]!.app.preferredApkIndex = urlInd;
          await saveApps([apps[id]!.app]);
        }
        if (context != null || await canInstallSilently(apps[id]!.app)) {
          appsToInstall.add(id);

          // Android 14+ User Pre-approval for non-silent installs (context required)
          var osInfo = await DeviceInfoPlugin().androidInfo;
          if (context != null && context.mounted) {
            final plusSettingsProvider = Provider.of<PlusSettingsProvider>(
              context,
              listen: false,
            );
            if (osInfo.version.sdkInt >= 34 &&
                plusSettingsProvider.plusEnableUserPreapproval) {
              AppInstallService.requestUserPreapproval(apps[id]!.app.id);
            }
          }
        }
      }
      if (trackOnly) {
        trackOnlyAppsToUpdate.add(id);
      }
    }
    await saveApps(
      trackOnlyAppsToUpdate.map((e) {
        var a = apps[e]!.app;
        a.installedVersion = a.latestVersion;
        return a;
      }).toList(),
    );
    return {'appsToInstall': appsToInstall, 'otherSignerIds': otherSignerIds};
  }

  static Future<Map<String, dynamic>> _processDownloadedArchive(
    File downloadedFile,
    String appId,
    String? zippedApkFilterRegEx,
  ) async {
    String apkDirPath = '${downloadedFile.path}-dir';
    await AppFileService.unzipFile(downloadedFile.path, apkDirPath);
    var apkDir = Directory(apkDirPath);
    var apks = apkDir
        .listSync()
        .where((e) => e.path.toLowerCase().endsWith('.apk'))
        .toList();

    FileSystemEntity? temp;
    apks.removeWhere((element) {
      bool res = element.uri.pathSegments.last.startsWith(appId);
      if (res) {
        temp = element;
      }
      return res;
    });
    if (temp != null) {
      apks = [temp!, ...apks];
    }

    if (zippedApkFilterRegEx?.isNotEmpty == true) {
      var reg = RegExp(zippedApkFilterRegEx!);
      apks.removeWhere((apk) {
        var shouldDelete = !reg.hasMatch(apk.uri.pathSegments.last);
        if (shouldDelete) {
          try {
            apk.deleteSync();
          } catch (_) {}
        }
        return shouldDelete;
      });
    }

    if (apks.isEmpty) {
      throw NoAPKError();
    }

    PackageInfo? newInfo;
    for (var i = 0; i < apks.length; i++) {
      try {
        newInfo = await pm.getPackageArchiveInfo(archiveFilePath: apks[i].path);
        if (newInfo != null) {
          break;
        }
      } catch (e) {
        if (i == apks.length - 1) {
          rethrow;
        }
      }
    }
    return {'newInfo': newInfo, 'apkDir': apkDir};
  }

  /// Whether [app] installs through Shizuku (its own install method, else the
  /// global one).
  static bool _usesShizuku(
    App? app,
    BehaviorSettingsProvider behaviorSettings,
  ) =>
      installerModeFor(app, behaviorSettings.installerMode) ==
      InstallerMode.shizuku.name;

  static Future<void> _checkInstallPermissions(
    SettingsProvider settingsProvider,
    BehaviorSettingsProvider behaviorSettings,
    bool willBeSilent, [
    App? app,
  ]) async {
    final installer = Installer.create(settingsProvider, app);
    if (installer is ExternalInstaller) {
      if (behaviorSettings.externalInstallerPackage == null) {
        throw ObtainiumError(tr('externalInstallerRequired'));
      }
      return;
    }
    if (installer is RootInstaller) {
      final hasRoot = await installer.checkPermission();
      if (!hasRoot) {
        if (!willBeSilent &&
            (await behaviorSettings.getInstallPermission(enforce: false))) {
          talker.warning(
            'Root unavailable, falling back to AndroidPackageInstaller',
          );
          return;
        }
        throw ObtainiumError(tr('rootNotDetected'));
      }
      return;
    }
    if (installer is ShizukuInstaller) {
      final resCode = await installer.checkPermissionWithRetry();
      final isGranted =
          resCode?.startsWith('authorized') == true ||
          resCode?.startsWith('granted') == true;
      if (isGranted) return;

      // ShizukuInstaller hands off to the system installer when the binder
      // is down (if allowed), so don't fail the install here. A silent
      // install only got this far if the system installer can do it
      // silently too.
      if (settingsProvider.shizukuFallbackToSystem &&
          (willBeSilent ||
              await behaviorSettings.getInstallPermission(enforce: false))) {
        talker.warning(
          'Shizuku unavailable ($resCode), falling back to AndroidPackageInstaller',
        );
        return;
      }
      await installer.ensurePermission();
      return;
    }
    if (!(await behaviorSettings.getInstallPermission(enforce: false))) {
      throw ObtainiumError(tr('cancelled'));
    }
  }

  static Future<bool> _installApp({
    required String id,
    _VariantFollowUps? variantFollowUps,
    required bool willBeSilent,
    required DownloadedApk? downloadedFile,
    required DownloadedDir? downloadedDir,
    required Map<String, AppInMemory> apps,
    required SettingsProvider settingsProvider,
    required BehaviorSettingsProvider behaviorSettings,
    required PlusSettingsProvider plusSettings,
    required UpdateSettingsProvider updateSettings,
    required LogsProvider logs,
    required Function() notifyListeners,
    Future<void> Function(List<App>)? saveApps,
    NotificationsProvider? notificationsProvider,
    BuildContext? context,
  }) async {
    apps[id]?.downloadProgress = -1;
    notifyListeners();
    try {
      if (apps[id] == null) throw ObtainiumError(tr('appNotFound'));
      if (downloadedFile == null && downloadedDir == null) {
        return false;
      }
      if (downloadedFile != null &&
          !await _checkOtherInstalledBuild(
            id: id,
            file: downloadedFile,
            apps: apps,
            behaviorSettings: behaviorSettings,
            logs: logs,
            followUps: variantFollowUps,
            saveApps: saveApps,
            // Not contextIfNewInstall: alias-aware installed info makes this
            // look like an update when only the other build is installed.
            context: context?.mounted == true ? context : null,
          )) {
        return false;
      }
      bool sayInstalled = false;
      var contextIfNewInstall = apps[id]?.installedInfo == null
          ? context
          : null;
      bool needBGWorkaround =
          (willBeSilent &&
              context == null &&
              !_usesShizuku(apps[id]?.app, behaviorSettings)) ||
          AppConstants.plusAppIds.contains(id) ||
          apps[id]!.app.additionalSettings['persistentVersionTracking'] == true;
      bool shizukuPretendToBeGooglePlay =
          behaviorSettings.shizukuPretendToBeGooglePlay ||
          apps[id]!.app.additionalSettings['shizukuPretendToBeGooglePlay'] ==
              true;

      logs.logEvent('InstallStarted', {
        'appId': id,
        'shizuku': _usesShizuku(apps[id]?.app, behaviorSettings),
        'bgWorkaround': needBGWorkaround,
      });

      if (downloadedFile != null) {
        sayInstalled = await AppInstallService.installApk(
          downloadedFile,
          contextIfNewInstall,
          behaviorSettings,
          plusSettings,
          updateSettings,
          logs,
          apps,
          needsBGWorkaround: needBGWorkaround,
          shizukuPretendToBeGooglePlay: shizukuPretendToBeGooglePlay,
          saveApps: saveApps,
        );
      } else if (downloadedDir != null) {
        sayInstalled = await AppInstallService.installApkDir(
          downloadedDir,
          contextIfNewInstall,
          behaviorSettings,
          plusSettings,
          updateSettings,
          logs,
          apps,
          needsBGWorkaround: needBGWorkaround,
          shizukuPretendToBeGooglePlay: shizukuPretendToBeGooglePlay,
          saveApps: saveApps,
        );
      } else {
        return false;
      }
      if (sayInstalled) {
        AppUpdateService.invalidateCache(id);
        // Re-evaluate remaining updates — update the notification if some apps
        // still need updates, cancel it if all are now up-to-date.
        final remaining = apps.values
            .where((a) {
              return AppUpdateService.areVersionsDifferent(
                a.app,
                a.app.installedVersion,
                a.app.latestVersion,
              );
            })
            .map((a) => a.app)
            .toList();
        if (remaining.isEmpty) {
          notificationsProvider?.cancel(UpdateNotification([]).id);
        } else {
          notificationsProvider?.notify(UpdateNotification(remaining));
        }
      }
      if (willBeSilent && context == null && apps[id] != null) {
        if (!_usesShizuku(apps[id]?.app, behaviorSettings)) {
          notificationsProvider?.notify(
            SilentUpdateAttemptNotification([apps[id]!.app], id: id.hashCode),
          );
        } else {
          notificationsProvider?.notify(
            SilentUpdateNotification(
              [apps[id]!.app],
              sayInstalled,
              id: id.hashCode,
            ),
          );
        }
      }
      logs.logEvent('InstallCompleted', {'appId': id, 'success': sayInstalled});
      return sayInstalled;
    } finally {
      apps[id]?.downloadProgress = null;
      notifyListeners();
    }
  }

  static Future<Map<String, dynamic>> _downloadAppWrapper({
    required String id,
    required Map<String, AppInMemory> apps,
    required SettingsProvider settingsProvider,
    required BehaviorSettingsProvider behaviorSettings,
    required PlusSettingsProvider plusSettings,
    required UpdateSettingsProvider updateSettings,
    required LogsProvider logs,
    required Directory APKDir,
    required Function() notifyListeners,
    required Future<bool> Function(App) canInstallSilently,
    required Future<void> Function(BuildContext)
    waitForUserToReturnToForeground,
    required Future<void> Function(List<String>) removeApps,
    required Future<void> Function(List<App>, {bool onlyIfExists}) saveApps,
    required MultiAppMultiError errors,
    BuildContext? context,
    NotificationsProvider? notificationsProvider,
    bool useExisting = true,
    bool skipInstalls = false,
    bool Function(String appId)? isCancelled,
  }) async {
    bool willBeSilent = false;
    DownloadedApk? downloadedFile;
    DownloadedDir? downloadedDir;
    // The downloaded APK can report a different package than the tracked one
    // (e.g. Shizuku+'s drop-in build uses stock Shizuku's ID). downloadApp
    // then re-keys the app under that ID, updating this App in place, so
    // everything after the download must use app.id, not the original [id].
    final App? app = apps[id]?.app;
    var currentId = id;
    try {
      if (app == null) {
        throw ObtainiumError(tr('appNotFound'));
      }
      var downloadedArtifact = await downloadApp(
        app: app,
        apps: apps,
        settingsProvider: settingsProvider,
        logs: logs,
        APKDir: APKDir,
        notifyListeners: notifyListeners,
        removeApps: removeApps,
        saveApps: saveApps,
        context: context,
        notificationsProvider: notificationsProvider,
        useExisting: useExisting,
        isCancelled: isCancelled,
        // Keep progress visible during the handoff to _installApp so the
        // banner doesn't flicker null→-1 between download and install.
        clearProgressOnComplete: false,
      );
      currentId = app.id;
      if (downloadedArtifact['isAPK'] == true) {
        downloadedFile = DownloadedApk(
          currentId,
          downloadedArtifact['downloadedFile'] as File,
        );
      } else {
        downloadedDir = DownloadedDir(
          currentId,
          downloadedArtifact['downloadedFile'] as File,
          downloadedArtifact['apkDir'] as Directory,
          downloadedArtifact['isXAPK']
              ? DownloadedDirType.XAPK
              : DownloadedDirType.ZIP,
        );
      }

      if (apps[currentId] == null) throw ObtainiumError(tr('appNotFound'));
      willBeSilent = await canInstallSilently(apps[currentId]!.app);
      await _checkInstallPermissions(
        settingsProvider,
        behaviorSettings,
        willBeSilent,
        apps[currentId]!.app,
      );

      if (!willBeSilent &&
          context != null &&
          context.mounted &&
          !_usesShizuku(apps[currentId]?.app, behaviorSettings)) {
        await waitForUserToReturnToForeground(context);
      }
    } catch (e) {
      if (e is! DownloadCancelledError) {
        errors.add(currentId, e, appName: apps[currentId]?.name);
      }
      // Clear progress on cancellation
      if (apps[currentId] != null) {
        apps[currentId]!.downloadProgress = null;
        notifyListeners();
      }
    }
    return {
      'id': currentId,
      'willBeSilent': willBeSilent,
      'downloadedFile': downloadedFile,
      'downloadedDir': downloadedDir,
    };
  }
}

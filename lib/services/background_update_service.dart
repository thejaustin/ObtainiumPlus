import 'dart:async';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/models/app.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/core/logging/app_logger.dart' as core_log;
import 'package:obtainium/providers/logs_provider.dart';
import 'package:obtainium/providers/notifications_provider.dart';

import 'package:obtainium/services/app_download_service.dart';
import 'package:obtainium/services/app_update_service.dart';
import 'package:obtainium/services/offline_service.dart';
import 'package:obtainium/utils/bg_update_guards.dart';
import 'package:obtainium/utils/logger.dart';

class BackgroundUpdateService {
  BackgroundUpdateService._();

  static bool _running = false;
  static AppsProvider? _activeProvider;

  static Future<void> bgUpdateCheck(
    String taskId,
    Map<String, dynamic>? initialParams,
  ) async {
    if (_running) {
      talker.debug('BG task $taskId skipped: previous run still active');
      return;
    }
    _running = true;
    try {
      // A hung run would leave _running set and skip every later run for
      // the life of the process.
      await _bgUpdateCheckImpl(
        taskId,
        initialParams,
      ).timeout(const Duration(minutes: 9));
    } on TimeoutException {
      talker.warning('BG task $taskId timed out');
    } finally {
      try {
        _activeProvider?.dispose();
      } catch (_) {}
      _activeProvider = null;
      _running = false;
    }
  }

  static Future<void> _bgUpdateCheckImpl(
    String taskId,
    Map<String, dynamic>? initialParams,
  ) async {
    talker.debug('BG task started $taskId: ${initialParams.toString()}');
    WidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    await loadTranslations();
    // The background isolate starts without it, so its warnings (and deep
    // logging detail) were dropped. No-op when already running in-app.
    await core_log.AppLogger.init();

    LogsProvider logs = LogsProvider();
    NotificationsProvider notificationsProvider = NotificationsProvider();
    AppsProvider appsProvider = AppsProvider(isBg: true);
    _activeProvider = appsProvider;
    await appsProvider.initializationDone;
    // A background provider doesn't load the app list by itself. Without this
    // the run finds nothing to check and ends without an error.
    await appsProvider.loadAppsWithInstallState();
    await notificationsProvider.initialize();

    Map<String, dynamic>? currentParams = initialParams;
    bool isFirstIteration = true;
    List<MapEntry<String, int>> toCheck = [];
    List<App> updates = [];

    while (true) {
      int maxAttempts = 4; // Immediate retries
      int maxRetryWaitSeconds = 5;

      var netResult = await (Connectivity().checkConnectivity());
      if (netResult.contains(ConnectivityResult.none) ||
          netResult.isEmpty ||
          (netResult.contains(ConnectivityResult.vpn) &&
              netResult.length == 1)) {
        logs.add('BG update task: No network.');
        return;
      }

      currentParams ??= {};

      bool firstEverUpdateTask =
          DateTime.fromMillisecondsSinceEpoch(
            0,
          ).compareTo(appsProvider.updateSettings.lastCompletedBGCheckTime) ==
          0;

      // Load Retry Queue and add due items using OfflineService
      final offlineService = OfflineService();
      List<String> dueRetries = offlineService.getDueRetries(
        appsProvider.updateSettings,
      );

      toCheck = <MapEntry<String, int>>[
        ...(currentParams['toCheck']
                ?.map(
                  (entry) => MapEntry<String, int>(
                    entry['key'] as String,
                    entry['value'] as int,
                  ),
                )
                .toList() ??
            (isFirstIteration
                ? AppUpdateService.getAppsSortedByUpdateCheckTime(
                    appsProvider.apps,
                    ignoreAppsCheckedAfter: currentParams['toCheck'] == null
                        ? firstEverUpdateTask
                              ? null
                              : appsProvider
                                    .updateSettings
                                    .lastCompletedBGCheckTime
                        : null,
                    onlyCheckInstalledOrTrackOnlyApps: appsProvider
                        .updateSettings
                        .onlyCheckInstalledOrTrackOnlyApps,
                    excludedCategories: appsProvider
                        .settingsProvider
                        .categoriesExcludedFromChecks,
                    checkSystemDisabledApps:
                        appsProvider.updateSettings.checkSystemDisabledApps,
                  ).map((e) => MapEntry(e, 0))
                : <MapEntry<String, int>>[])),
      ];

      // Add due retries if not already in toCheck (only on first iteration)
      if (isFirstIteration) {
        for (var appId in dueRetries) {
          if (!toCheck.any((e) => e.key == appId) &&
              appsProvider.apps.containsKey(appId)) {
            toCheck.add(MapEntry(appId, 0));
            logs.add('BG update task: Including queued retry for $appId');
          }
        }
      }

      toCheck.removeWhere((entry) {
        final app = appsProvider.apps[entry.key]?.app;
        if (app == null) return false;

        if (AppUpdateService.shouldSkipAppUpdate(
          app: app,
          updateSettings: appsProvider.updateSettings,
          plusSettings: appsProvider.plusSettings,
          netResult: netResult,
        )) {
          logs.add('BG update task: Skipping ${app.id} based on rules');
          return true;
        }
        return false;
      });
      // ------------------------------------------

      List<MapEntry<String, int>> toInstall = <MapEntry<String, int>>[
        ...(currentParams['toInstall']
                ?.map(
                  (entry) => MapEntry<String, int>(
                    entry['key'] as String,
                    entry['value'] as int,
                  ),
                )
                .toList() ??
            (<List<MapEntry<String, int>>>[])),
      ];

      final guard = evaluateBgGuards(
        wifiMode: appsProvider.updateSettings.bgGuardOnWiFi,
        chargingMode: appsProvider.updateSettings.bgGuardWhileCharging,
        onUnmeteredNetwork:
            netResult.contains(ConnectivityResult.wifi) ||
            netResult.contains(ConnectivityResult.ethernet),
        charging: (await Battery().batteryState) == BatteryState.charging,
      );
      // "Check only" guards let checks and notifications run but block
      // silent installs; "nothing" skips the run.
      final installsBlocked = !guard.allowInstalls;

      var scheduleRestricted =
          appsProvider.plusSettings.plusEnableUpdateSchedule &&
          appsProvider.updateSettings.useUpdateSchedule &&
          !appsProvider.updateSettings.isWithinUpdateSchedule();

      if (isFirstIteration) {
        if (guard.skipChecks) {
          logs.add('BG update task: Network/charging guard skips this run.');
        } else if (installsBlocked) {
          logs.add('BG update task: Checks only, no installs (guards).');
        }
        if (scheduleRestricted) {
          logs.add('BG update task: Outside scheduled update window.');
        }
      }

      // Skip update if any restriction is active (except for forced retries)
      if (isFirstIteration &&
          (guard.skipChecks || scheduleRestricted) &&
          currentParams['toCheck'] == null &&
          dueRetries.isEmpty) {
        logs.add('BG update task: Skipped due to restrictions.');
        return;
      }

      if (toCheck.isNotEmpty) {
        if (isFirstIteration) {
          var enoughTimePassed =
              appsProvider.updateSettings.updateInterval != 0 &&
              appsProvider.updateSettings.lastCompletedBGCheckTime
                  .add(
                    Duration(
                      minutes: appsProvider.updateSettings.updateInterval,
                    ),
                  )
                  .isBefore(DateTime.now());

          if (!enoughTimePassed &&
              currentParams['toCheck'] == null &&
              dueRetries.isEmpty) {
            talker.debug('BG update task: Too early for another check.');
            return;
          }
        }

        logs.add('BG update task: Started (${toCheck.length}).');

        updates = [];
        List<MapEntry<String, int>> toRetry = [];
        var retryAfterXSeconds = 0;
        MultiAppMultiError? errors;
        MultiAppMultiError toThrow = MultiAppMultiError();
        CheckingUpdatesNotification notif = CheckingUpdatesNotification(() {
          try {
            return plural('apps', toCheck.length);
          } catch (_) {
            return '${toCheck.length} apps';
          }
        }());

        final total = toCheck.length;
        int lastNotifiedProgPercent = 0;
        void onRefreshProgress() {
          final progress = appsProvider.refreshProgress.value;
          if (progress == null ||
              progress.isNaN ||
              progress.isInfinite ||
              progress <= 0 ||
              total == 0)
            return;
          final checked = (progress * total).round().clamp(0, total);
          final progPercent = ((checked / total) * 100).round().clamp(1, 100);
          if ((progPercent - lastNotifiedProgPercent).abs() < 5 &&
              progPercent < 99)
            return;
          lastNotifiedProgPercent = progPercent;
          notif.message = '$checked / $total';
          notif.progPercent = progPercent;
          notif.onlyAlertOnce = true;
          notificationsProvider.notify(notif);
        }

        appsProvider.refreshProgress.addListener(onRefreshProgress);
        try {
          notificationsProvider.notify(notif, cancelExisting: true);
          updates = await appsProvider.checkUpdates(
            specificIds: toCheck.map((e) => e.key).toList(),
          );

          for (var update in updates) {
            offlineService.clearAppFromRetryQueue(
              update.id,
              appsProvider.updateSettings,
            );
          }
          for (var entry in toCheck) {
            if (!updates.any((u) => u.id == entry.key)) {
              offlineService.clearAppFromRetryQueue(
                entry.key,
                appsProvider.updateSettings,
              );
            }
          }
        } catch (e) {
          if (e is Map) {
            updates = List<App>.from(e['updates'] ?? <App>[]);
            errors = e['errors'] as MultiAppMultiError?;

            for (var entry
                in (errors?.rawErrors.entries ??
                    <MapEntry<String, dynamic>>[])) {
              var key = entry.key;
              var err = entry.value;
              logs.add(
                'BG update task: Got error on checking for $key "${err.toString()}"',
              );

              var toCheckAppMatch = toCheck.where(
                (element) => element.key == key,
              );
              if (toCheckAppMatch.isEmpty) continue;
              var toCheckApp = toCheckAppMatch.first;

              // Rate-limit errors don't benefit from immediate in-session
              // retries — the source won't respond differently in 5s. Skip
              // straight to user notification so we don't burn 4 × 5s
              // requests against an already-exhausted quota.
              if (err is RateLimitError) {
                toThrow.add(key, err, appName: errors?.appIdNames[key]);
              } else if (toCheckApp.value < maxAttempts) {
                toRetry.add(MapEntry(toCheckApp.key, toCheckApp.value + 1));
                const retryDelaySeconds = 15 * 60;
                if (retryDelaySeconds > maxRetryWaitSeconds) {
                  // capped at maxRetryWaitSeconds for in-session retries
                }
                final waitSeconds = retryDelaySeconds.clamp(
                  0,
                  maxRetryWaitSeconds,
                );
                if (waitSeconds > retryAfterXSeconds) {
                  retryAfterXSeconds = waitSeconds;
                }
              } else {
                offlineService.addAppToRetryQueue(
                  key,
                  appsProvider.updateSettings,
                  reason: err.toString(),
                );
                logs.add('BG update task: Queued $key for persistent retry');
              }
            }
          } else {
            logs.add('Fatal error in BG update task: ${e.toString()}');
            rethrow;
          }
        } finally {
          appsProvider.refreshProgress.removeListener(onRefreshProgress);
          notificationsProvider.cancel(notif.id);
        }

        // One failing probe must not abort the whole background run.
        final silentFlags = await Future.wait(
          updates.map(
            (App app) =>
                appsProvider.canInstallSilently(app).catchError((_) => false),
          ),
        );
        List<App> toNotify = [];
        List<App> trackOnlyToNotify = [];
        List<App> exemptToNotify = [];
        for (var i = 0; i < updates.length; i++) {
          if (installsBlocked || !silentFlags[i]) {
            if (updates[i].additionalSettings['skipUpdateNotifications'] !=
                true) {
              if (updates[i].additionalSettings['trackOnly'] == true) {
                trackOnlyToNotify.add(updates[i]);
              } else if (updates[i]
                      .additionalSettings['exemptFromBackgroundUpdates'] ==
                  true) {
                exemptToNotify.add(updates[i]);
              } else {
                toNotify.add(updates[i]);
              }
            }
          }
        }

        // Sent as separate notifications so cancelling one type doesn't
        // cancel the others.
        if (toNotify.isNotEmpty) {
          if (appsProvider.plusSettings.plusEnableNotificationDigest) {
            notificationsProvider.notify(UpdateNotification(toNotify));
          } else {
            for (var app in toNotify) {
              notificationsProvider.notify(
                UpdateNotification([app], id: app.id.hashCode),
              );
            }
          }
        }
        if (trackOnlyToNotify.isNotEmpty) {
          notificationsProvider.notify(
            TrackOnlyUpdateNotification(trackOnlyToNotify),
          );
        }
        if (exemptToNotify.isNotEmpty) {
          notificationsProvider.notify(
            TrackOnlyUpdateNotification(exemptToNotify),
          );
        }
        if (toThrow.rawErrors.isNotEmpty) {
          notificationsProvider.notify(
            ErrorCheckingUpdatesNotification(toThrow.notificationErrorString()),
          );
        }

        if (toRetry.isNotEmpty) {
          logs.add(
            'BG update task: Will retry in $retryAfterXSeconds seconds.',
          );
          await Future.delayed(Duration(seconds: retryAfterXSeconds));
          currentParams = {
            'toCheck': toRetry
                .map((entry) => {'key': entry.key, 'value': entry.value})
                .toList(),
            'toInstall': toInstall
                .map((entry) => {'key': entry.key, 'value': entry.value})
                .toList(),
          };
          isFirstIteration = false;
          continue; // Loop for retries
        } else {
          currentParams = {
            'toCheck': [],
            'toInstall': toInstall
                .map((entry) => {'key': entry.key, 'value': entry.value})
                .toList(),
          };
          isFirstIteration = false;
          continue; // Loop for installs
        }
      } else {
        // Installation Phase
        logs.add('BG install task: Started (${toInstall.length}).');
        if (toInstall.isEmpty && !installsBlocked) {
          var temp = appsProvider.findExistingUpdates(
            installedOnly: true,
            includeAmbiguous: false,
          );
          final canInstallFlags = await Future.wait(
            temp.map(
              (id) => appsProvider
                  .canInstallSilently(appsProvider.apps[id]!.app)
                  .catchError((_) => false),
            ),
          );
          for (var i = 0; i < temp.length; i++) {
            if (canInstallFlags[i]) toInstall.add(MapEntry(temp[i], 0));
          }
        }
        if (toInstall.isNotEmpty) {
          try {
            await AppDownloadService.downloadAndInstallLatestApps(
              appIds: toInstall.map((e) => e.key).toList(),
              apps: appsProvider.apps,
              settingsProvider: appsProvider.settingsProvider,
              behaviorSettings: appsProvider.behaviorSettings,
              plusSettings: appsProvider.plusSettings,
              updateSettings: appsProvider.updateSettings,
              logs: logs,
              APKDir: appsProvider.apkDir,
              notifyListeners: appsProvider.forceNotifyListeners,
              saveApps: appsProvider.saveApps,
              removeApps: appsProvider.removeApps,
              checkUpdate: appsProvider.checkUpdate,
              confirmAppFileUrl: appsProvider.confirmAppFileUrl,
              canInstallSilently: appsProvider.canInstallSilently,
              waitForUserToReturnToForeground:
                  appsProvider.waitForUserToReturnToForeground,
              notificationsProvider: notificationsProvider,
              forceParallelDownloads: true,
            );
          } catch (e, stack) {
            logs.add('BG install task error: $e');
            talker.handle(e, stack, 'BG install task');
          }
          logs.add('BG install task: Done.');
        }
        break; // Finished both phases
      }
    }
    appsProvider.updateSettings.lastCompletedBGCheckTime = DateTime.now();
  }
}

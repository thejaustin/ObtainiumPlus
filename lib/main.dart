import 'dart:async';
import 'dart:io';
// TextDirection must be prefix-qualified: easy_localization re-exports
// intl's TextDirection, which shadows the Flutter one.
import 'dart:ui' as ui;

import 'package:background_fetch/background_fetch.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/utils/human_first_asset_loader.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/utils/dynamic_color_utils.dart';
import 'package:obtainium/utils/crash_reporting.dart';
import 'package:obtainium/utils/crash_analytics.dart';
import 'package:obtainium/utils/crash_file_handler.dart';
import 'package:obtainium/components/error_app.dart';
import 'package:obtainium/utils/app_utils.dart' show sanitizeJsonValue;
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/pages/home.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/services/app_file_service.dart';
import 'package:obtainium/services/background_update_service.dart';
import 'package:obtainium/providers/logs_provider.dart' hide AppLogger;
import 'package:obtainium/core/logging/app_logger.dart';
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/theme_settings_provider.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/providers/tag_provider.dart';
import 'package:obtainium/providers/source_config_provider.dart';
import 'package:obtainium/providers/plugin_provider.dart';
import 'package:obtainium/providers/auth_provider.dart';
import 'package:obtainium/providers/native_provider.dart';
import 'package:obtainium/utils/device_utils.dart';
import 'package:obtainium/utils/material_ui_bridge.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/theme_builder.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/theme_style.dart';
import 'package:obtainium/utils/upstream_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
// ignore: implementation_imports
import 'package:easy_localization/src/easy_localization_controller.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:obtainium/utils/app_localizations_delegates.dart';

List<MapEntry<Locale, String>> supportedLocales = const [
  MapEntry(Locale('en'), 'English'),
  MapEntry(Locale('bn'), 'বাংলা'),
  MapEntry(Locale('zh', 'Hant_TW'), '臺灣話'),
  MapEntry(Locale('zh'), '简体中文'),
  MapEntry(Locale('it'), 'Italiano'),
  MapEntry(Locale('ja'), '日本語'),
  MapEntry(Locale('hu'), 'Magyar'),
  MapEntry(Locale('de'), 'Deutsch'),
  MapEntry(Locale('fa'), 'فارسی'),
  MapEntry(Locale('fr'), 'Français'),
  MapEntry(Locale('he'), 'עברית'),
  MapEntry(Locale('es'), 'Español'),
  MapEntry(Locale('pl'), 'Polski'),
  MapEntry(Locale('ru'), 'Русский'),
  MapEntry(Locale('bs'), 'Bosanski'),
  MapEntry(Locale('pt', 'BR'), 'Brasileiro'),
  MapEntry(Locale('pt'), 'Português'),
  MapEntry(Locale('cs'), 'Česky'),
  MapEntry(Locale('sv'), 'Svenska'),
  MapEntry(Locale('nl'), 'Nederlands'),
  MapEntry(Locale('vi'), 'Tiếng Việt'),
  MapEntry(Locale('tr'), 'Türkçe'),
  MapEntry(Locale('uk'), 'Українська'),
  MapEntry(Locale('da'), 'Dansk'),
  MapEntry(Locale('en', 'EO'), 'Esperanto'),
  MapEntry(Locale('id'), 'Bahasa Indonesia'),
  MapEntry(Locale('ko'), '한국어'),
  MapEntry(Locale('ca'), 'Català'),
  MapEntry(Locale('ar'), 'العربية'),
  MapEntry(Locale('ml'), 'മലയാളം'),
  MapEntry(Locale('gl'), 'Galego'),
];
const fallbackLocale = Locale('en');
final Set<Locale> supportedLocaleSet = supportedLocales
    .map((e) => e.key)
    .toSet();
const localeDir = 'assets/translations';
bool isFdroidBuild = false;

/// Global navigator key, used to navigate from outside the widget tree
/// (e.g. tapping a notification).
final globalNavigatorKey = GlobalKey<NavigatorState>();

/// Alias for [globalNavigatorKey] used by components that reference the
/// upstream name.
final appNavigatorKey = globalNavigatorKey;

/// Loads translations outside of the widget tree (e.g. in a background
/// isolate that never builds the EasyLocalization widget).
/// See easy_localization/issues/210
Future<void> loadTranslations() async {
  await EasyLocalizationController.initEasyLocation();
  var s = SettingsProvider();
  await s.initializeSettings();
  var forceLocale = s.forcedLocale;
  final controller = EasyLocalizationController(
    saveLocale: true,
    forceLocale: forceLocale,
    fallbackLocale: fallbackLocale,
    supportedLocales: supportedLocales.map((e) => e.key).toList(),
    assetLoader: const HumanFirstAssetLoader(),
    useOnlyLangCode: false,
    useFallbackTranslations: true,
    path: localeDir,
    onLoadError: (FlutterError e) {
      throw e;
    },
  );
  await controller.loadTranslations();
  Localization.load(
    controller.locale,
    translations: controller.translations,
    fallbackTranslations: controller.fallbackTranslations,
  );
}

@pragma('vm:entry-point')
void backgroundFetchHeadlessTask(HeadlessTask task) async {
  String taskId = task.taskId;
  bool isTimeout = task.timeout;
  if (isTimeout) {
    print('BG update task timed out.');
    try {
      BackgroundFetch.finish(taskId);
    } catch (e) {
      print('BackgroundFetch.finish failed: $e');
    }
    return;
  }
  try {
    await BackgroundUpdateService.bgUpdateCheck(taskId, null);
  } catch (e) {
    print('Headless bgUpdateCheck failed: $e');
  } finally {
    try {
      BackgroundFetch.finish(taskId);
    } catch (e) {
      print('BackgroundFetch.finish failed: $e');
    }
  }
}

@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(MyTaskHandler());
}

class MyTaskHandler extends TaskHandler {
  static const String incrementCountCommand = 'incrementCount';

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    print('onStart(starter: ${starter.name})');
    BackgroundUpdateService.bgUpdateCheck('bg_check', null);
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    BackgroundUpdateService.bgUpdateCheck('bg_check', null);
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    print('Foreground service onDestroy(isTimeout: $isTimeout)');
  }

  @override
  void onReceiveData(Object data) {}
}

/// Filters out expected Shizuku-related exceptions so they don't pollute
/// the Sentry dashboard (binder restarts and pre-grant permission errors
/// are normal operating conditions, not bugs).
@visibleForTesting
SentryEvent? filterShizukuNoise(SentryEvent event, Hint hint) {
  final exceptions = event.exceptions;
  if (exceptions == null || exceptions.isEmpty) return event;

  bool hasShizukuFrame(SentryException ex) => (ex.stackTrace?.frames ?? []).any(
    (f) =>
        (f.package ?? '').toLowerCase().contains('shizuku') ||
        (f.absPath ?? '').toLowerCase().contains('shizuku') ||
        (f.module ?? '').toLowerCase().contains('shizuku'),
  );

  for (final ex in exceptions) {
    final type = ex.type ?? '';
    final value = (ex.value ?? '').toLowerCase();
    if (type.contains('DeadObjectException')) return null;
    if (type.contains('SecurityException') && value.contains('shizuku')) {
      return null;
    }
    if (type.contains('RemoteException') && hasShizukuFrame(ex)) return null;
    if (type.contains('PlatformException') &&
        (value.contains('shizuku') || hasShizukuFrame(ex))) {
      return null;
    }
    // Batch results that only say "app gone" or "Shizuku is installed
    // separately" are user situations, not crashes (OBTAINIUMPLUS-3Y).
    if (type.contains('MultiAppMultiError') &&
        (value.contains('app not found') ||
            value.contains('already installed as a separate build'))) {
      return null;
    }
    // Filter out expected validation/user actions (ObtainiumError and subclasses)
    if (type.contains('ObtainiumError') ||
        type.contains('UnsupportedURLError') ||
        type.contains('DownloadCancelledError') ||
        type.contains('RateLimitError') ||
        type.contains('InvalidURLError') ||
        type.contains('NoReleasesError') ||
        type.contains('NoAPKError') ||
        type.contains('NoVersionError') ||
        type.contains('DowngradeError') ||
        type.contains('InstallError') ||
        type.contains('IDChangedError') ||
        type.contains('RepositoryRenamedError') ||
        type.contains('BadDownloadError') ||
        type.contains('NotImplementedError')) {
      return null;
    }
  }
  if (event.extra != null) {
    event.extra = sanitizeJsonValue(event.extra) as Map<String, dynamic>?;
  }
  return event;
}

(bool, bool)? _lastUsedThemeBuilder;

void main() async {
  // Crash reporting was silently dropped in a May refactor (fb5a91c2) —
  // without it, release-mode build failures like issue #217 are invisible.
  // Reporting is opt-in: off unless the user enabled it in Settings, and
  // only crash reports are sent (no traces, profiles or session tracking).
  const sentryDsn = String.fromEnvironment('SENTRY_DSN');
  WidgetsFlutterBinding.ensureInitialized();
  if (sentryDsn.isEmpty || !await isCrashReportingEnabled()) {
    await _runObtainium();
    return;
  }
  await SentryFlutter.init((options) {
    options.dsn = sentryDsn;
    options.tracesSampleRate = 0;
    options.enableAutoSessionTracking = false;
    options.attachStacktrace = true;
    options.sendDefaultPii = false;
    options.attachScreenshot = false;
    options.environment = kReleaseMode ? 'production' : 'development';
    options.beforeSend = filterShizukuNoise;
  }, appRunner: _runObtainium);
}

Future<void> _runObtainium() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLogger.init();
  // Replace the release-mode ErrorWidget (a bare grey rectangle — see issue
  // #217) with a card that names the failure, so a broken widget is
  // reportable instead of an anonymous blank page.
  String? lastBuildError;
  ErrorWidget.builder = (FlutterErrorDetails details) {
    AppLogger.error(
      details.exception,
      stackTrace: details.stack,
      message: 'Widget build error',
    );
    // Leave a crash log so the next launch can tell the user whether a newer
    // build fixes this error (known_issues.json errorPatterns). Builders rerun
    // on every rebuild, so write each distinct message once.
    final message = details.exception.toString();
    if (message != lastBuildError) {
      lastBuildError = message;
      CrashFileHandler.writeCrashLog(
        errorType: details.exception.runtimeType.toString(),
        message: message,
        stackTrace: (details.stack ?? StackTrace.empty).toString(),
      );
    }
    return Directionality(
      textDirection: ui.TextDirection.ltr,
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF442726),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: Color(0xFFFFB4AB),
                size: 32,
              ),
              const SizedBox(height: 8),
              const Text(
                'Something went wrong rendering this part of the app.\nPlease screenshot this and report it on GitHub.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFFFB4AB), fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                details.exception.toString(),
                textAlign: TextAlign.center,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFFFDAD6), fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  };
  // Chain to the handler SentryFlutter.init installed rather than replacing
  // it, or uncaught async errors never reach Sentry.
  final previousOnError = ui.PlatformDispatcher.instance.onError;
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.error(
      error,
      stackTrace: stack,
      message: 'Uncaught platform error',
    );
    CrashFileHandler.writeCrashLog(
      errorType: error.runtimeType.toString(),
      message: error.toString(),
      stackTrace: stack.toString(),
    );
    return previousOnError?.call(error, stack) ?? true;
  };
  try {
    await _startObtainium();
  } catch (e, stackTrace) {
    // A startup failure would otherwise leave a blank screen; show a crash
    // screen with repair options instead (removed in 7ca61415, restored).
    // Each step is isolated: the failure may be broken storage, and the
    // crash screen must still appear.
    String? eventId;
    try {
      AppLogger.error(e, stackTrace: stackTrace, message: 'Startup failed');
    } catch (_) {}
    try {
      eventId = (await Sentry.captureException(
        e,
        stackTrace: stackTrace,
      )).toString();
    } catch (_) {}
    try {
      await CrashAnalytics.recordCrash(
        errorType: e.runtimeType.toString(),
        errorMessage: e.toString(),
        eventId: eventId,
      );
    } catch (_) {}
    await CrashFileHandler.writeCrashLog(
      errorType: e.runtimeType.toString(),
      message: e.toString(),
      stackTrace: stackTrace.toString(),
      sentryEventId: eventId,
    );
    runApp(ErrorApp(error: e.toString(), stackTrace: stackTrace.toString()));
  }
}

Future<void> _startObtainium() async {
  // The installed-package query is the slowest part of app sync and does not
  // depend on anything below; start it now so phase 2 of loadApps() finds the
  // result cached (or in flight) instead of beginning it after the tracked
  // apps have been read.
  unawaited(
    AppInstallService.getAllInstalledInfo().then((_) {}, onError: (_) {}),
  );

  // Fire non-critical platform & certificate setup asynchronously so it never
  // delays the first frame.
  unawaited(() async {
    try {
      ByteData data = await PlatformAssetBundle().load(
        'assets/ca/lets-encrypt-r3.pem',
      );
      SecurityContext.defaultContext.setTrustedCertificatesBytes(
        data.buffer.asUint8List(),
      );
    } catch (_) {}
  }());

  unawaited(initializeDateFormatting());

  final np = NotificationsProvider();
  unawaited(np.initialize());

  unawaited(() async {
    try {
      final androidInfo = await DeviceUtils.getAndroidInfo();
      if (androidInfo.version.sdkInt >= 29) {
        SystemChrome.setSystemUIOverlayStyle(
          const SystemUiOverlayStyle(
            systemNavigationBarColor: Colors.transparent,
            statusBarColor: Colors.transparent,
            systemStatusBarContrastEnforced: false,
          ),
        );
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      }
    } catch (_) {}
  }());

  // Warm up app directories and OS dynamic color palette in parallel with
  // SharedPreferences and EasyLocalization initialization.
  unawaited(
    AppFileService.initAppDirectories().catchError(
      (_) => <String, Directory>{},
    ),
  );
  final dynamicColorWarmup = ObtainiumDynamicColorBuilder.warmUp();
  final prefsFuture = SharedPreferences.getInstance();
  final easyLocalizationFuture = EasyLocalization.ensureInitialized();

  final SharedPreferences prefs = await prefsFuture;

  final sp = SettingsProvider();
  final plusSettings = PlusSettingsProvider();
  final themeSettings = ThemeSettingsProvider();
  final behaviorSettings = BehaviorSettingsProvider();
  final viewSettings = ViewSettingsProvider();
  final updateSettings = UpdateSettingsProvider();
  final pluginProvider = PluginProvider();
  final sourceConfigProvider = SourceConfigProvider();
  final authProvider = AuthProvider();

  // Start loading tracked apps from disk immediately so Phase 1 overlaps with
  // provider initialization and the initial widget tree mount instead of
  // waiting for lazy provider lookup.
  final appsProvider = AppsProvider(
    settingsProvider: sp,
    plusSettingsProvider: plusSettings,
    themeSettingsProvider: themeSettings,
    behaviorSettingsProvider: behaviorSettings,
    viewSettingsProvider: viewSettings,
    updateSettingsProvider: updateSettings,
  );

  // Overlap Phase 1 disk scanning with provider initialization so the
  // first frame renders the real app grid directly with zero skeleton flicker.
  final appsInitFuture = appsProvider.initializationDone.catchError((_) {});

  await Future.wait([
    easyLocalizationFuture,
    dynamicColorWarmup,
    appsInitFuture,
    sp.initializeSettings(prefs, true),
    plusSettings.initializeSettings(prefs),
    themeSettings.initializeSettings(prefs),
    behaviorSettings.initializeSettings(prefs),
    viewSettings.initializeSettings(prefs),
    updateSettings.initializeSettings(prefs),
    pluginProvider.initialize(prefs),
    sourceConfigProvider.initializeSettings(prefs),
    authProvider.initialize(prefs, deferSecureStorage: true),
  ]);

  plusSettings.addListener(() {
    sp.notifyPlusSettingsChanged();
  });

  // Scale Flutter decoded image cache for high-resolution displays (e.g. 1440x3120).
  // Default is 1000 images and 100MB, which can thrash on high-DPI grids with 100+ app icons.
  // Expanding to 2500 entries and 256MB keeps all app icons decoded in GPU texture memory.
  PaintingBinding.instance.imageCache.maximumSize = 2500;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 256 * 1024 * 1024;

  FlutterForegroundTask.initCommunicationPort();
  // Without this, background checks silently do nothing once the app is closed.
  unawaited(BackgroundFetch.registerHeadlessTask(backgroundFetchHeadlessTask));
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (context) => appsProvider),
        ChangeNotifierProvider(create: (context) => sp),
        ChangeNotifierProvider(create: (context) => plusSettings),
        ChangeNotifierProvider(create: (context) => themeSettings),
        ChangeNotifierProvider(create: (context) => behaviorSettings),
        ChangeNotifierProvider(create: (context) => viewSettings),
        ChangeNotifierProvider(create: (context) => updateSettings),
        ChangeNotifierProxyProvider<AppsProvider, TagProvider>(
          create: (context) => TagProvider(context.read<AppsProvider>()),
          update: (context, appsProvider, tagProvider) =>
              TagProvider(appsProvider),
        ),
        ChangeNotifierProvider(create: (context) => sourceConfigProvider),
        ChangeNotifierProvider(create: (context) => pluginProvider),
        ChangeNotifierProvider(create: (context) => authProvider),
        Provider(create: (context) => np),
        Provider(create: (context) => LogsProvider()),
        Provider(create: (context) => SourceProvider()),
      ],
      child: EasyLocalization(
        supportedLocales: supportedLocales.map((e) => e.key).toList(),
        path: localeDir,
        assetLoader: const HumanFirstAssetLoader(),
        fallbackLocale: fallbackLocale,
        useOnlyLangCode: false,
        useFallbackTranslations: true,
        child: const Obtainium(),
      ),
    ),
  );
}

class Obtainium extends StatefulWidget {
  const Obtainium({super.key});

  @override
  State<Obtainium> createState() => _ObtainiumState();
}

class _ObtainiumState extends State<Obtainium> {
  var _firstRunHandled = false;
  var _launchByNotifChecked = false;
  var _fontLoaded = false;
  var _lastUpdateInterval = -1;
  var _lastUseFGService = false;
  var existingUpdateInterval = -1;
  Locale? _lastLocale;
  SettingsProvider? _settingsProvider;
  int? _lastSyncedUpdateInterval;

  void _manageServices(
    UpdateSettingsProvider updateSettings,
    LogsProvider logs,
  ) {
    var interval = updateSettings.updateInterval;
    var useFG = updateSettings.useFGService;
    if (interval == _lastUpdateInterval && useFG == _lastUseFGService) return;
    _lastUpdateInterval = interval;
    _lastUseFGService = useFG;
    try {
      if (interval == 0) {
        stopForegroundService();
        try {
          BackgroundFetch.stop().catchError((_) => false);
        } catch (_) {}
      } else if (useFG) {
        try {
          BackgroundFetch.stop().catchError((_) => false);
        } catch (_) {}
        startForegroundService(false);
      } else {
        stopForegroundService();
        try {
          BackgroundFetch.start().catchError((_) => 0);
        } catch (_) {}
      }
    } catch (e) {
      AppLogger.warn('BackgroundFetch operation failed: $e');
    }
  }

  Future<void> _syncWorkManager() async {
    // BackgroundFetch is used for background updates in this fork.
    // This method is kept for compatibility with _onSettingsChanged.
  }

  void _onSettingsChanged() {
    final settingsProvider = _settingsProvider;
    if (settingsProvider != null &&
        settingsProvider.updateInterval != _lastSyncedUpdateInterval) {
      _lastSyncedUpdateInterval = settingsProvider.updateInterval;
      unawaited(_syncWorkManager());
    }
  }

  void _handleFirstRun(
    SettingsProvider settings,
    AppsProvider apps,
    BuildContext context,
  ) {
    if (_firstRunHandled) return;
    _firstRunHandled = true;
    final isFirstRun = settings.checkAndFlipFirstRun();
    if (isFirstRun) {
      AppLogger.info('This is the first ever run of Obtainium.');
      if (!settings.isTV) {
        unawaited(Permission.notification.request());
      }
      if (!isFdroidBuild) {
        getInstalledInfo(obtainiumId)
            .then((value) {
              if (value?.versionName != null) {
                unawaited(
                  apps.saveApps([
                    App(
                      obtainiumId,
                      obtainiumUrl,
                      'thejaustin',
                      'Obtainium+',
                      value!.versionName,
                      value.versionName!,
                      [],
                      0,
                      {
                        'versionDetection': true,
                        'apkFilterRegEx': 'fdroid',
                        'invertAPKFilter': true,
                      },
                      null,
                      false,
                    ),
                  ], onlyIfExists: false),
                );
              }
            })
            .catchError((err, stack) {
              AppLogger.error(
                err,
                stackTrace: stack,
                message: 'Failed to add Obtainium on first run',
              );
            });
      }
    }
    final currentLang = context.locale.languageCode;
    final deviceLang = context.deviceLocale.languageCode;
    if (!supportedLocaleSet.contains(context.locale) ||
        (settings.forcedLocale == null && deviceLang != currentLang)) {
      settings.resetLocaleSafe(context);
    } else if (settings.forcedLocale != null) {
      context.setLocale(settings.forcedLocale!);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final settingsProvider = context.read<SettingsProvider>();
      if (!mounted) return;
      _settingsProvider = settingsProvider;
      if (settingsProvider.isTV) {
        // TV remotes are the primary input, so focus highlights must always be
        // painted. The default automatic strategy can get stuck in "touch"
        // mode and leave the user with no visible focus position at all.
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
      }
      settingsProvider.addListener(_onSettingsChanged);
      final appsProvider = context.read<AppsProvider>();
      final notifs = context.read<NotificationsProvider>();

      unawaited(_syncWorkManager());
      _handleFirstRun(settingsProvider, appsProvider, context);

      if (!_launchByNotifChecked) {
        _launchByNotifChecked = true;
        unawaited(notifs.checkLaunchByNotif());
      }
    });
  }

  Future<void> requestNonOptionalPermissions() async {
    final NotificationPermission notificationPermission =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notificationPermission != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      var settingsProvider = context.read<SettingsProvider>();
      if (settingsProvider.showBatteryOptimizationPrompt) {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
    }
  }

  void initForegroundService() {
    // ignore: invalid_use_of_visible_for_testing_member
    if (!FlutterForegroundTask.isInitialized) {
      FlutterForegroundTask.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'bg_update',
          channelName: tr('foregroundService'),
          channelDescription: tr('foregroundService'),
          onlyAlertOnce: true,
        ),
        iosNotificationOptions: const IOSNotificationOptions(
          showNotification: false,
          playSound: false,
        ),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(900000),
          autoRunOnBoot: true,
          autoRunOnMyPackageReplaced: true,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
    }
  }

  Future<ServiceRequestResult?> startForegroundService(bool restart) async {
    initForegroundService();
    if (await FlutterForegroundTask.isRunningService) {
      if (restart) {
        return FlutterForegroundTask.restartService();
      }
    } else {
      return FlutterForegroundTask.startService(
        serviceTypes: [ForegroundServiceTypes.specialUse],
        serviceId: 666,
        notificationTitle: tr('foregroundService'),
        notificationText: tr('fgServiceNotice'),
        notificationIcon: NotificationIcon(
          metaDataName:
              'dev.thejaustin.obtainiumplus.service.NOTIFICATION_ICON',
        ),
        callback: startCallback,
      );
    }
    return null;
  }

  stopForegroundService() async {
    if (await FlutterForegroundTask.isRunningService) {
      return FlutterForegroundTask.stopService();
    }
  }

  @override
  void dispose() {
    _settingsProvider?.removeListener(_onSettingsChanged);
    super.dispose();
  }

  Future<void> initPlatformState([int? fetchInterval]) async {
    final updateSettings = context.read<UpdateSettingsProvider>();
    final finalInterval = fetchInterval == null || fetchInterval < 15
        ? 15
        : fetchInterval;
    try {
      await BackgroundFetch.configure(
        BackgroundFetchConfig(
          minimumFetchInterval: finalInterval,
          stopOnTerminate: false,
          startOnBoot: true,
          enableHeadless: true,
          requiresBatteryNotLow: false,
          requiresCharging: updateSettings.bgUpdateRequiresCharging,
          requiresStorageNotLow: false,
          requiresDeviceIdle: false,
          requiredNetworkType: updateSettings.bgUpdateRequiresWifi
              ? NetworkType.UNMETERED
              : NetworkType.ANY,
        ),
        (String taskId) async {
          try {
            await BackgroundUpdateService.bgUpdateCheck(taskId, null);
          } catch (e) {
            print('bgUpdateCheck failed: $e');
          } finally {
            try {
              BackgroundFetch.finish(taskId);
            } catch (e) {
              print('BackgroundFetch.finish failed: $e');
            }
          }
        },
        (String taskId) async {
          try {
            if (mounted) {
              context.read<LogsProvider>().add('BG update task timed out.');
            }
          } catch (e) {
            print('Timeout log failed: $e');
          } finally {
            try {
              BackgroundFetch.finish(taskId);
            } catch (e) {
              print('BackgroundFetch.finish failed: $e');
            }
          }
        },
      );
    } catch (e) {
      print('BackgroundFetch.configure failed: $e');
    }
    if (!mounted) return;
  }

  @override
  Widget build(BuildContext context) {
    // Select only the specific fields that affect MaterialApp/ThemeData or
    // background service lifecycle so unrelated setting toggles (haptics, grid
    // columns, animations, etc.) do not trigger a full root MaterialApp rebuild.
    final isTV = context.select<SettingsProvider, bool>((s) => s.isTV);
    final (updateInterval, _) = context
        .select<UpdateSettingsProvider, (int, bool)>(
          (u) => (u.updateInterval, u.useFGService),
        );
    final (
      plusEnableMaterialExpressive,
      plusGlobalCornerRadius,
      buttonStyleMode,
      animateButtons,
      buttonMorphDepth,
    ) = context
        .select<
          PlusSettingsProvider,
          (bool, double, ButtonStyleMode, bool, double)
        >(
          (p) => (
            p.plusEnableMaterialExpressive,
            p.plusGlobalCornerRadius,
            p.plusButtonStyleMode,
            p.plusEnableEnhancedAnimations,
            p.plusButtonMorphDepth,
          ),
        );
    final (appShapes, customShapes) = context
        .select<PlusSettingsProvider, (AppShapes, bool)>(
          (p) => (p.appShapes, p.plusOverrideIndividualCornerRadius),
        );
    final themeSettings = context.watch<ThemeSettingsProvider>();
    final updateSettings = context.read<UpdateSettingsProvider>();
    final logs = context.read<LogsProvider>();

    if (updateInterval != existingUpdateInterval) {
      existingUpdateInterval = updateInterval;
      if (existingUpdateInterval > 0) {
        final intervalToConfigure = existingUpdateInterval;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) initPlatformState(intervalToConfigure);
        });
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _manageServices(updateSettings, logs);
    });

    return WithForegroundTask(
      child: ObtainiumDynamicColorBuilder(
        builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
          if (context.locale != _lastLocale) {
            _lastLocale = context.locale;
            setAppLocale(context.locale);
          }
          // Decide on a colour/brightness scheme based on OS and user settings
          ColorScheme lightColorScheme;
          ColorScheme darkColorScheme;
          // "Match system Material style" only has meaning when the system
          // dynamic colour scheme is actually in use
          final bool matchSystemStyle =
              themeSettings.useMaterialYou &&
              themeSettings.matchSystemMaterialStyle &&
              lightDynamic != null &&
              darkDynamic != null;
          if (lightDynamic != null &&
              darkDynamic != null &&
              themeSettings.useMaterialYou) {
            // When matching system style or using standard tonalSpot (the default Material You variant),
            // keep the OS-provided dynamic tonal palettes directly so surfaces, containers, and accents
            // harmonize naturally with Android without hue distortion.
            if (matchSystemStyle ||
                themeSettings.themeVariant == DynamicSchemeVariant.tonalSpot) {
              lightColorScheme = lightDynamic;
              darkColorScheme = darkDynamic;
            } else {
              lightColorScheme = ColorScheme.fromSeed(
                seedColor: lightDynamic.primary,
                dynamicSchemeVariant: themeSettings.themeVariant,
              );
              darkColorScheme = ColorScheme.fromSeed(
                seedColor: darkDynamic.primary,
                brightness: Brightness.dark,
                dynamicSchemeVariant: themeSettings.themeVariant,
              );
            }
          } else {
            lightColorScheme = ColorScheme.fromSeed(
              seedColor: themeSettings.themeColor,
              dynamicSchemeVariant: themeSettings.themeVariant,
            );
            darkColorScheme = ColorScheme.fromSeed(
              seedColor: themeSettings.themeColor,
              brightness: Brightness.dark,
              dynamicSchemeVariant: themeSettings.themeVariant,
            );
          }

          // Rebuild the whole dark surface ladder near-black in the amoled
          // theme (cards, dialogs, nav bar etc. use the container steps, not
          // just `surface`), keeping the relative ordering so the M3 tonal
          // hierarchy survives
          if (themeSettings.useBlackTheme) {
            darkColorScheme = darkColorScheme
                .copyWith(
                  surface: Colors.black,
                  surfaceDim: Colors.black,
                  surfaceContainerLowest: Colors.black,
                  surfaceContainerLow: const Color(0xFF0A0A0A),
                  surfaceContainer: const Color(0xFF121212),
                  surfaceContainerHigh: const Color(0xFF1A1A1A),
                  surfaceContainerHighest: const Color(0xFF212121),
                )
                .harmonized();
          }

          // Plus styles swap the tertiary roles for a gold tonal palette. Skipped
          // for Material You so the system palette stays untouched.
          if (!(themeSettings.useMaterialYou &&
              lightDynamic != null &&
              darkDynamic != null)) {
            lightColorScheme = applyPlusAccent(
              lightColorScheme,
              themeSettings.themeStyle,
            );
            darkColorScheme = applyPlusAccent(
              darkColorScheme,
              themeSettings.themeStyle,
            );
          }

          // The system font is also needed when matching the system style
          if ((themeSettings.useSystemFont || matchSystemStyle) &&
              !_fontLoaded) {
            _fontLoaded = true;
            NativeFeatures.loadSystemFont();
          }

          final ThemeMode themeMode =
              themeSettings.theme == ThemeSettings.system
              ? ThemeMode.system
              : themeSettings.theme == ThemeSettings.dark
              ? ThemeMode.dark
              : ThemeMode.light;

          final themeStyle = themeSettings.themeStyle;
          // Non-expressive styles use the upstream-shaped theme; Obtainium+
          // tightens its corners. Expressive styles and "match system style"
          // keep the full ThemeBuilder.
          final usesThemeBuilder = themeStyle.isExpressive || matchSystemStyle;
          // The two builders emit TextStyles with different `inherit` values,
          // so fading between them throws in TextStyle.lerp. Snap instead.
          // "Match system style" also swaps in a stock ThemeData, even when
          // both sides use ThemeBuilder, so it counts as a builder change.
          final builderKey = (usesThemeBuilder, matchSystemStyle);
          final snapTheme =
              _lastUsedThemeBuilder != null &&
              _lastUsedThemeBuilder != builderKey;
          _lastUsedThemeBuilder = builderKey;
          // Plain Obtainium stays pixel-faithful to upstream unless the user
          // opts into custom shapes.
          final applyShapes =
              themeStyle != AppThemeStyle.obtainium || customShapes;
          ThemeData buildBaseTheme(ColorScheme scheme) => usesThemeBuilder
              ? ThemeBuilder.buildTheme(
                  colorScheme: scheme,
                  useSystemFont: themeSettings.useSystemFont,
                  plusEnableMaterialExpressive: plusEnableMaterialExpressive,
                  cornerRadius: plusGlobalCornerRadius,
                  matchSystemMaterialStyle: matchSystemStyle,
                  isTV: isTV,
                  buttonStyleMode: buttonStyleMode,
                  animateButtons: animateButtons,
                  buttonMorphDepth: buttonMorphDepth,
                )
              : buildUpstreamTheme(
                  scheme,
                  useSystemFont: themeSettings.useSystemFont,
                  isTV: isTV,
                  radiusScale: themeStyle == AppThemeStyle.obtainium
                      ? 1
                      : plusGlobalCornerRadius / 24,
                );

          CardMetrics.activeFamily = applyShapes ? appShapes.family : null;
          ThemeData buildStyledTheme(ColorScheme scheme) {
            final t = buildBaseTheme(scheme);
            if (!applyShapes) return t;
            return applyAppShapes(
              t,
              appShapes,
              // "Match system style" uses a stock theme without the morph.
              pressedButtonScale: ThemeBuilder.pressedButtonScale(
                expressive:
                    usesThemeBuilder &&
                    !matchSystemStyle &&
                    plusEnableMaterialExpressive,
                mode: buttonStyleMode,
                depth: buttonMorphDepth,
              ),
            );
          }

          return MaterialApp(
            title: 'Obtainium',
            localizationsDelegates: appLocalizationsDelegates(
              context.localizationDelegates,
            ),
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            navigatorKey: appNavigatorKey,
            debugShowCheckedModeBanner: false,
            themeMode: themeMode,
            themeAnimationDuration: snapTheme
                ? Duration.zero
                : kThemeAnimationDuration,
            theme: buildStyledTheme(lightColorScheme),
            darkTheme: buildStyledTheme(darkColorScheme),
            builder: (context, child) =>
                MaterialUiThemeBridge(child: child ?? const SizedBox.shrink()),
            home: Shortcuts(
              shortcuts: <LogicalKeySet, Intent>{
                LogicalKeySet(LogicalKeyboardKey.select):
                    const ActivateIntent(),
              },
              child: const HomePage(),
            ),
          );
        },
      ),
    );
  }
}

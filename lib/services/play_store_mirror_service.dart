import 'dart:async';
import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:android_package_manager/android_package_manager.dart'
    hide LaunchMode;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/services/http_client_factory.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:obtainium/utils/version_utils.dart';
import 'package:url_launcher/url_launcher.dart';

class ExternalAppUpdate {
  final String appId;
  final String name;
  final String currentVersion;
  final String latestVersion;
  final String? author;
  final DateTime? releaseDate;
  final String? changeLog;
  final int? currentVersionCode;
  final int? latestVersionCode;

  ExternalAppUpdate({
    required this.appId,
    required this.name,
    required this.currentVersion,
    required this.latestVersion,
    this.author,
    this.releaseDate,
    this.changeLog,
    this.currentVersionCode,
    this.latestVersionCode,
  });
}

class PlayStoreMirrorService {
  PlayStoreMirrorService._();

  static const String _batchUpdateUrl =
      'https://tapi.pureapk.com/v3/get_app_update';
  static const String _appDetailUrl =
      'https://tapi.pureapk.com/v3/get_app_detail';
  static const String _apiUserAgent = 'APKPure/3.19.39 (Aegon)';

  static const int _flagSystem = 1;
  static const int _flagUpdatedSystemApp = 128;

  /// Number of packages sent per batch request to `get_app_update`.
  static const int batchSize = 40;

  /// Maximum concurrent batch requests.
  static const int _maxConcurrentBatches = 3;

  /// Maximum concurrent fallback per-app detail requests if a batch fails.
  static const int _maxConcurrentFallbacks = 6;

  static Future<({int sdkInt, List<String> abis})>? _cachedDeviceInfo;

  @visibleForTesting
  static Future<http.Response> Function(
    Uri url,
    Map<String, String> headers,
    String body,
  )?
  batchRequestOverride;

  @visibleForTesting
  static Future<http.Response> Function(Uri url, Map<String, String> headers)?
  detailRequestOverride;

  static Future<({int sdkInt, List<String> abis})> _getDeviceInfo() {
    final future = _cachedDeviceInfo ??= () async {
      try {
        final info = await DeviceInfoPlugin().androidInfo;
        return (sdkInt: info.version.sdkInt, abis: info.supportedAbis);
      } catch (_) {
        return (sdkInt: 34, abis: const <String>[]);
      }
    }();
    return future;
  }

  static Map<String, String> _buildApiHeaders({
    required int sdkInt,
    required List<String> abis,
    bool isJsonPost = false,
  }) {
    final deviceInfo = <String, dynamic>{
      'os_ver': sdkInt.toString(),
      if (abis.isNotEmpty) 'abis': abis,
    };
    return {
      'User-Agent': _apiUserAgent,
      'Ual-Access-Businessid': 'projecta',
      'Ual-Access-ProjectA': jsonEncode({'device_info': deviceInfo}),
      if (isJsonPost) 'Content-Type': 'application/json',
    };
  }

  /// Whether an installed package should be scanned for external store updates.
  ///
  /// Includes user-installed apps and updated system apps (e.g. Chrome, Gmail,
  /// YouTube) while excluding already-tracked Obtainium apps, un-updated OEM
  /// system stubs, and core Android/GMS/overlay internals.
  @visibleForTesting
  static bool isScannablePackage({
    required String? packageName,
    required int flags,
    required Set<String> trackedAppIds,
  }) {
    if (packageName == null || packageName.isEmpty) return false;
    if (trackedAppIds.contains(packageName)) return false;

    final isSystem = (flags & _flagSystem) != 0;
    final isUpdatedSystem = (flags & _flagUpdatedSystemApp) != 0;
    if (isSystem && !isUpdatedSystem) return false;

    if (packageName == 'android' ||
        packageName.startsWith('com.android.providers.') ||
        packageName == 'com.android.systemui' ||
        packageName == 'com.android.settings' ||
        packageName == 'com.android.shell' ||
        packageName.startsWith('com.google.android.gms') ||
        packageName.startsWith('com.google.android.gsf') ||
        packageName == 'com.google.android.webview' ||
        packageName.contains('.overlay') ||
        packageName.contains('.auto_generated_rro')) {
      return false;
    }

    return true;
  }

  /// Returns true when the remote release is genuinely newer than what is
  /// currently installed.
  ///
  /// Prefers numeric `versionCode` when both are known (still guarding against
  /// ABI-split versionCode bumps with identical or older `versionName`), and
  /// falls back to semantic version string comparison otherwise.
  @visibleForTesting
  static bool isNewerVersion({
    required String currentVersion,
    required String latestVersion,
    int? currentVersionCode,
    int? latestVersionCode,
  }) {
    final current = currentVersion.trim();
    final latest = latestVersion.trim();
    if (latest.isEmpty) return false;

    final cmp = compareVersionStrings(current, latest);

    if (currentVersionCode != null &&
        currentVersionCode > 0 &&
        latestVersionCode != null &&
        latestVersionCode > 0) {
      if (latestVersionCode <= currentVersionCode) {
        return false;
      }
      // Guard against split-APK ABI versionCode differences for the exact same
      // (or older) versionName (e.g. "9.2.8" -> "9.2.8").
      if (cmp != null && cmp >= 0) {
        return false;
      }
      if (current.isNotEmpty && current == latest) {
        return false;
      }
      return true;
    }

    if (current == latest) return false;
    // Without versionCode we only report an update when semantic comparison
    // proves the remote version is strictly newer.
    return cmp != null && cmp < 0;
  }

  static bool _isAbiCompatible(
    dynamic rawNativeCode,
    List<String> supportedAbis,
  ) {
    if (supportedAbis.isEmpty || rawNativeCode is! List || rawNativeCode.isEmpty) {
      return true;
    }
    final nativeAbis = rawNativeCode.map((e) => e.toString()).toList();
    if (nativeAbis.contains('universal') || nativeAbis.contains('unlimited')) {
      return true;
    }
    return nativeAbis.any(supportedAbis.contains);
  }

  static ExternalAppUpdate? _parseUpdateItem(
    Map<String, dynamic> item,
    PackageInfo installedPkg,
    List<String> supportedAbis,
  ) {
    final pkgName = installedPkg.packageName;
    if (pkgName == null) return null;
    if (!_isAbiCompatible(item['native_code'], supportedAbis)) {
      return null;
    }

    final latestVersion = item['version_name']?.toString().trim() ?? '';
    final latestVersionCode = int.tryParse(
      item['version_code']?.toString() ?? '',
    );
    final currentVersion =
        installedPkg.versionName?.trim().isNotEmpty == true
        ? installedPkg.versionName!.trim()
        : (installedPkg.versionCode?.toString() ?? '');

    if (!isNewerVersion(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      currentVersionCode: installedPkg.versionCode,
      latestVersionCode: latestVersionCode,
    )) {
      return null;
    }

    final title = item['title']?.toString().trim();
    final label = item['label']?.toString().trim();
    final displayName = (title != null && title.isNotEmpty)
        ? title
        : (label != null && label.isNotEmpty ? label : pkgName);
    final author = item['developer']?.toString().trim();
    final whatsNew = item['whatsnew']?.toString().trim();
    final updateDateRaw = item['update_date']?.toString();

    return ExternalAppUpdate(
      appId: pkgName,
      name: displayName,
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      author: (author != null && author.isNotEmpty) ? author : null,
      releaseDate: updateDateRaw != null
          ? DateTime.tryParse(updateDateRaw)
          : null,
      changeLog: (whatsNew != null && whatsNew.isNotEmpty) ? whatsNew : null,
      currentVersionCode: installedPkg.versionCode,
      latestVersionCode: latestVersionCode,
    );
  }

  static Future<List<ExternalAppUpdate>?> _checkBatch(
    List<PackageInfo> batch, {
    required int sdkInt,
    required List<String> abis,
  }) async {
    final uri = Uri.parse(_batchUpdateUrl);
    final headers = _buildApiHeaders(
      sdkInt: sdkInt,
      abis: abis,
      isJsonPost: true,
    );
    final payload = jsonEncode({
      'app_info_for_update': [
        for (final pkg in batch)
          {
            'package_name': pkg.packageName,
            'version_code': pkg.versionCode ?? 0,
            'cached_size': 0,
            'is_system': ((pkg.applicationInfo?.flags ?? 0) & _flagSystem) != 0,
          },
      ],
    });

    final http.Response response;
    if (batchRequestOverride != null) {
      response = await batchRequestOverride!(uri, headers, payload);
    } else {
      final client = await HttpClientFactory.clientFor(uri);
      response = await client
          .post(uri, headers: headers, body: payload)
          .timeout(const Duration(seconds: 12));
    }

    if (response.statusCode != 200) {
      return null;
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['retcode'] != 0) {
      return null;
    }

    final rawList = decoded['app_update_response'];
    if (rawList is! List) return const [];

    final byPkg = {
      for (final pkg in batch)
        if (pkg.packageName != null) pkg.packageName!: pkg,
    };
    final found = <ExternalAppUpdate>[];
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final pkgName = map['package_name']?.toString();
      final installed = pkgName != null ? byPkg[pkgName] : null;
      if (installed == null) continue;
      final update = _parseUpdateItem(map, installed, abis);
      if (update != null) {
        found.add(update);
      }
    }
    return found;
  }

  static Future<ExternalAppUpdate?> _checkSingleAppDetail(
    PackageInfo pkg, {
    required int sdkInt,
    required List<String> abis,
  }) async {
    final pkgName = pkg.packageName;
    if (pkgName == null) return null;
    final uri = Uri.parse(
      '$_appDetailUrl?package_name=${Uri.encodeQueryComponent(pkgName)}&hl=en',
    );
    final headers = _buildApiHeaders(sdkInt: sdkInt, abis: abis);
    final http.Response response;
    if (detailRequestOverride != null) {
      response = await detailRequestOverride!(uri, headers);
    } else {
      final client = await HttpClientFactory.clientFor(uri);
      response = await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
    }
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['retcode'] != 0) {
      return null;
    }
    final detail = decoded['app_detail'];
    if (detail is! Map) return null;
    return _parseUpdateItem(Map<String, dynamic>.from(detail), pkg, abis);
  }

  static Future<List<ExternalAppUpdate>> scanForUpdates({
    required Map<String, AppInMemory> trackedApps,
    Function(int current, int total)? onProgress,
    void Function(ExternalAppUpdate update)? onUpdateFound,
    bool Function()? isCancelled,
    @visibleForTesting List<PackageInfo>? installedPackagesOverride,
    @visibleForTesting ({int sdkInt, List<String> abis})? deviceInfoOverride,
  }) async {
    final List<PackageInfo> installed =
        installedPackagesOverride ??
        await AppInstallService.getAllInstalledInfo(forceRefresh: true);
    final trackedIds = trackedApps.keys.toSet();

    final List<PackageInfo> candidates = installed.where((pkg) {
      return isScannablePackage(
        packageName: pkg.packageName,
        flags: pkg.applicationInfo?.flags ?? 0,
        trackedAppIds: trackedIds,
      );
    }).toList();

    final total = candidates.length;
    onProgress?.call(0, total);
    if (total == 0) return const [];

    final deviceInfo = deviceInfoOverride ?? await _getDeviceInfo();
    final List<ExternalAppUpdate> updates = [];
    final Set<String> seenUpdateIds = {};
    int scanned = 0;

    // Split into batches for APKPure's batch update API.
    final batches = <List<PackageInfo>>[];
    for (int i = 0; i < candidates.length; i += batchSize) {
      batches.add(
        candidates.sublist(i, (i + batchSize).clamp(0, candidates.length)),
      );
    }

    int nextBatchIndex = 0;
    Future<void> runBatchWorker() async {
      while (true) {
        if (isCancelled?.call() == true) return;
        final idx = nextBatchIndex++;
        if (idx >= batches.length) return;
        final batch = batches[idx];

        List<ExternalAppUpdate>? batchUpdates;
        try {
          batchUpdates = await _checkBatch(
            batch,
            sdkInt: deviceInfo.sdkInt,
            abis: deviceInfo.abis,
          );
        } catch (e) {
          talker.warning('System scan batch failed, falling back: $e');
          batchUpdates = null;
        }

        if (isCancelled?.call() == true) return;

        if (batchUpdates != null) {
          for (final update in batchUpdates) {
            if (seenUpdateIds.add(update.appId)) {
              updates.add(update);
              onUpdateFound?.call(update);
            }
          }
          scanned += batch.length;
          onProgress?.call(scanned.clamp(0, total), total);
        } else {
          // Fallback: check failed batch concurrently with lightweight app_detail
          int nextItem = 0;
          Future<void> runFallbackWorker() async {
            while (true) {
              if (isCancelled?.call() == true) return;
              final itemIdx = nextItem++;
              if (itemIdx >= batch.length) return;
              final pkg = batch[itemIdx];
              try {
                final update = await _checkSingleAppDetail(
                  pkg,
                  sdkInt: deviceInfo.sdkInt,
                  abis: deviceInfo.abis,
                );
                if (update != null &&
                    isCancelled?.call() != true &&
                    seenUpdateIds.add(update.appId)) {
                  updates.add(update);
                  onUpdateFound?.call(update);
                }
              } catch (_) {
                // Skip packages unavailable on the mirror.
              } finally {
                scanned++;
                if (isCancelled?.call() != true) {
                  onProgress?.call(scanned.clamp(0, total), total);
                }
              }
            }
          }

          final workerCount = batch.length < _maxConcurrentFallbacks
              ? batch.length
              : _maxConcurrentFallbacks;
          await Future.wait(
            List.generate(workerCount, (_) => runFallbackWorker()),
          );
        }
      }
    }

    final workerCount = batches.length < _maxConcurrentBatches
        ? batches.length
        : _maxConcurrentBatches;
    await Future.wait(List.generate(workerCount, (_) => runBatchWorker()));

    updates.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return updates;
  }

  static Future<void> openInAuroraStore(String appId) async {
    final intent = AndroidIntent(
      action: 'android.intent.action.VIEW',
      data: 'market://details?id=$appId',
      package: 'com.aurora.store', // Force Aurora Store if installed
    );
    try {
      await intent.launch();
    } catch (e) {
      // Fallback to any market handler
      final fallback = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: 'market://details?id=$appId',
      );
      await fallback.launch();
    }
  }

  static Future<void> openInPlayStore(
    String appId, {
    bool useAppLinks = true,
  }) async {
    if (useAppLinks) {
      // Try using app links (https URL) first
      final playStoreUri = Uri.parse(
        'https://play.google.com/store/apps/details?id=$appId',
      );
      if (await canLaunchUrl(playStoreUri)) {
        try {
          await launchUrl(
            playStoreUri,
            mode: LaunchMode.externalNonBrowserApplication,
          );
          return;
        } catch (e) {
          // Fall through to intent-based approach
        }
      }
    }

    // Fallback to Android Intent with market:// scheme
    final intent = AndroidIntent(
      action: 'android.intent.action.VIEW',
      data: 'https://play.google.com/store/apps/details?id=$appId',
      package: 'com.android.vending',
    );
    try {
      await intent.launch();
    } catch (e) {
      // Try market:// scheme as final fallback
      final marketIntent = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: 'market://details?id=$appId',
      );
      await marketIntent.launch();
    }
  }

  /// Open app in a specific store or source
  static Future<void> openInSource({
    required String appId,
    required String source,
    String? packageName,
  }) async {
    switch (source) {
      case 'play_store':
        await openInPlayStore(appId);
        break;
      case 'aurora':
        await openInAuroraStore(appId);
        break;
      case 'github':
        if (packageName != null) {
          final uri = Uri.parse('https://github.com/search?q=$packageName');
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        }
        break;
      case 'apkpure':
        if (packageName != null) {
          final uri = Uri.parse('https://apkpure.com/any/$packageName');
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        }
        break;
      default:
        // Default to Play Store
        await openInPlayStore(appId);
    }
  }
}

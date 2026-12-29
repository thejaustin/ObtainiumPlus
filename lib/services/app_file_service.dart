import 'dart:async';
import 'package:obtainium/utils/logger.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart';
import 'package:http/io_client.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/providers/logs_provider.dart';
import 'package:obtainium/providers/source_provider.dart' hide createHttpClient;
import 'package:obtainium/utils/source_utils.dart'
    hide sourceRequestStreamResponse;
import 'package:obtainium/utils/cache_dir_utils.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_archive/flutter_archive.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

Directory? selectPrimaryExternalCache(
  List<Directory>? cacheDirs,
  Directory? primaryExternal,
) => AppFileService.selectPrimaryExternalCache(cacheDirs, primaryExternal);

class AppFileService {
  AppFileService._();

  static Directory? selectPrimaryExternalCache(
    List<Directory>? cacheDirs,
    Directory? primaryExternal,
  ) {
    if (cacheDirs == null || cacheDirs.isEmpty || primaryExternal == null) {
      return null;
    }
    final primaryDataDir = primaryExternal.absolute.parent.parent.path;
    for (final dir in cacheDirs) {
      if (dir.absolute.parent.parent.path == primaryDataDir) {
        return dir;
      }
    }
    return null;
  }

  static final Set<String> _activeDownloadPaths = <String>{};
  static Directory? _cachedAppStorageDir;
  static Directory? _cachedAppsDir;
  static Map<String, Directory>? _cachedAppDirectories;
  static Future<Map<String, Directory>>? _initDirectoriesFuture;

  static Future<Directory> getAppStorageDir() async {
    if (_cachedAppStorageDir != null) return _cachedAppStorageDir!;
    final dir =
        await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    _cachedAppStorageDir = dir;
    return dir;
  }

  static Future<Directory> getAppsDir() async {
    if (_cachedAppsDir != null && _cachedAppsDir!.existsSync()) {
      return _cachedAppsDir!;
    }
    Directory appsDir = Directory(
      '${(await getAppStorageDir()).path}/app_data',
    );
    if (!appsDir.existsSync()) {
      try {
        appsDir.createSync(recursive: true);
      } catch (_) {
        // External storage creation failed (e.g. Android scoped storage
        // restriction). Fall back to internal app documents directory.
        final fallback = await getApplicationDocumentsDirectory();
        appsDir = Directory('${fallback.path}/app_data');
        if (!appsDir.existsSync()) {
          appsDir.createSync(recursive: true);
        }
      }
    }
    _cachedAppsDir = appsDir;
    return appsDir;
  }

  static Future<String> getStorageRootPath() async {
    return '/${(await getAppStorageDir()).uri.pathSegments.sublist(0, 3).join('/')}';
  }

  static void deleteFile(File file) {
    if (!file.existsSync()) return;
    try {
      file.deleteSync(recursive: true);
    } on PathAccessException catch (e) {
      throw ObtainiumError(
        tr('fileDeletionError', args: [e.path ?? tr('unknown')]),
      );
    }
  }

  static Future<void> unzipFile(String filePath, String destinationPath) async {
    try {
      await ZipFile.extractToDirectory(
        zipFile: File(filePath),
        destinationDir: Directory(destinationPath),
      );
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == 28 ||
          e.message.toLowerCase().contains('no space')) {
        throw ObtainiumError(tr('installFailedStorage'));
      }
      rethrow;
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('no space') || errStr.contains('enospc')) {
        throw ObtainiumError(tr('installFailedStorage'));
      }
      rethrow;
    }
  }

  static Future<Map<String, Directory>> initAppDirectories() {
    if (_cachedAppDirectories != null) {
      return Future.value(_cachedAppDirectories!);
    }
    return _initDirectoriesFuture ??= _doInitAppDirectories();
  }

  static Future<Map<String, Directory>> _doInitAppDirectories() async {
    try {
      late Directory APKDir;
      late Directory iconsCacheDir;

      Directory? cacheRoot;
      try {
        final results = await Future.wait<Object?>([
          getExternalCacheDirectories(),
          getExternalStorageDirectory(),
        ]);
        final extStorage = results[1] as Directory?;
        if (extStorage != null) {
          _cachedAppStorageDir ??= extStorage;
        }
        cacheRoot = selectPrimaryExternalCache(
          results[0] as List<Directory>?,
          extStorage,
        );
      } catch (_) {}

      if (cacheRoot != null) {
        Sentry.addBreadcrumb(
          Breadcrumb(
            message:
                'initAppDirectories: using primary external cache path ${cacheRoot.path}',
          ),
        );
        APKDir = cacheRoot;
        iconsCacheDir = Directory('${cacheRoot.path}/icons');
        // Probe writability (not just existence): external storage can exist
        // yet be read-only/unwritable, which must fall back to internal cache.
        if (prepareWritableDirectory(APKDir) == null ||
            prepareWritableDirectory(iconsCacheDir) == null) {
          cacheRoot = null;
        }
      }

      if (cacheRoot == null) {
        Sentry.addBreadcrumb(
          Breadcrumb(
            message:
                'initAppDirectories: external cache unavailable, falling back to internal cache/app storage',
          ),
        );
        try {
          final internalCache = await getApplicationCacheDirectory();
          APKDir = Directory('${internalCache.path}/apks');
          iconsCacheDir = Directory('${internalCache.path}/icons');
          if (!APKDir.existsSync()) {
            APKDir.createSync(recursive: true);
          }
          if (!iconsCacheDir.existsSync()) {
            iconsCacheDir.createSync(recursive: true);
          }
        } catch (_) {
          var baseDir = await getAppStorageDir();
          APKDir = Directory('${baseDir.path}/apks');
          iconsCacheDir = Directory('${baseDir.path}/icons');
        }

        try {
          if (!APKDir.existsSync()) {
            APKDir.createSync(recursive: true);
          }
          if (!iconsCacheDir.existsSync()) {
            iconsCacheDir.createSync(recursive: true);
          }
        } catch (e) {
          // External storage creation failed, fall back to internal app documents directory
          Sentry.addBreadcrumb(
            Breadcrumb(
              message:
                  'initAppDirectories: external storage creation failed, falling back to internal storage',
            ),
          );
          final fallback = await getApplicationDocumentsDirectory();
          APKDir = Directory('${fallback.path}/apks');
          iconsCacheDir = Directory('${fallback.path}/icons');

          if (!APKDir.existsSync()) {
            try {
              APKDir.createSync(recursive: true);
            } catch (fallbackErr, fallbackSt) {
              Sentry.captureException(
                fallbackErr,
                stackTrace: fallbackSt,
                withScope: (scope) {
                  scope.setTag('storage_path', APKDir.path);
                  scope.setTag(
                    'error_code',
                    (fallbackErr is FileSystemException)
                        ? (fallbackErr.osError?.errorCode.toString() ??
                              'unknown')
                        : 'unknown',
                  );
                },
              );
              rethrow;
            }
          }
          if (!iconsCacheDir.existsSync()) {
            try {
              iconsCacheDir.createSync(recursive: true);
            } catch (_) {}
          }
        }
      }

      final result = {'APKDir': APKDir, 'iconsCacheDir': iconsCacheDir};
      _cachedAppDirectories = result;
      return result;
    } finally {
      _initDirectoriesFuture = null;
    }
  }

  static void clearAppCache(String appId, Directory APKDir) {
    var apkFiles = APKDir.listSync();
    apkFiles
        .where((element) => element.path.split('/').last.startsWith('$appId-'))
        .forEach((element) {
          try {
            element.deleteSync(recursive: true);
          } catch (e) {
            // Ignore
          }
        });
  }

  static void cleanupPartialApks(Directory APKDir, bool areDownloadsRunning) {
    var cutoff = DateTime.now().subtract(const Duration(days: 7));
    try {
      APKDir.listSync()
          .where((element) => element.statSync().modified.isBefore(cutoff))
          .forEach((partialApk) {
            if (!areDownloadsRunning) {
              try {
                partialApk.deleteSync(recursive: true);
              } catch (e) {
                // Ignore errors deleting individual files
              }
            }
          });
    } catch (e) {
      // Ignore errors listing directory
    }
  }

  static String hashListOfLists(List<List<int>> data) {
    final builder = BytesBuilder(copy: false);
    for (var chunk in data) {
      builder.add(chunk);
    }
    var digest = sha256.convert(builder.takeBytes());
    return digest.toString().hashCode.toString();
  }

  static Future<String> checkPartialDownloadHashDynamic(
    String url, {
    int startingSize = 1024,
    int lowerLimit = 128,
    Map<String, String>? headers,
    bool allowInsecure = false,
  }) async {
    for (int i = startingSize; i >= lowerLimit; i -= 256) {
      List<String> ab = await Future.wait([
        checkPartialDownloadHash(
          url,
          i,
          headers: headers,
          allowInsecure: allowInsecure,
        ),
        checkPartialDownloadHash(
          url,
          i,
          headers: headers,
          allowInsecure: allowInsecure,
        ),
      ]);
      if (ab[0] == ab[1]) {
        return ab[0];
      }
    }
    throw NoVersionError();
  }

  static Future<String> checkPartialDownloadHash(
    String url,
    int bytesToGrab, {
    Map<String, String>? headers,
    bool allowInsecure = false,
  }) async {
    var req = Request('GET', Uri.parse(url));
    if (headers != null) {
      req.headers.addAll(headers);
    }
    req.headers[HttpHeaders.rangeHeader] = 'bytes=0-$bytesToGrab';
    var client = IOClient(createHttpClient(allowInsecure: allowInsecure));
    try {
      var response = await client.send(req);
      if (response.statusCode < 200 || response.statusCode > 299) {
        throw ObtainiumError(response.reasonPhrase ?? tr('unexpectedError'));
      }
      final builder = BytesBuilder(copy: false);
      await for (var chunk in response.stream) {
        final remaining = bytesToGrab - builder.length;
        if (remaining <= 0) break;
        if (chunk.length <= remaining) {
          builder.add(chunk);
        } else {
          builder.add(chunk.sublist(0, remaining));
          break;
        }
      }
      var digest = sha256.convert(builder.takeBytes());
      return digest.toString().hashCode.toString();
    } finally {
      client.close();
    }
  }

  static Future<String?> checkETagHeader(
    String url, {
    Map<String, String>? headers,
    bool allowInsecure = false,
  }) async {
    var reqHeaders = headers ?? {};
    var req = Request('GET', Uri.parse(url));
    req.headers.addAll(reqHeaders);
    var client = IOClient(createHttpClient(allowInsecure: allowInsecure));
    try {
      StreamedResponse response = await client.send(req);
      var resHeaders = response.headers;
      return resHeaders[HttpHeaders.etagHeader]
          ?.replaceAll('"', '')
          .hashCode
          .toString();
    } finally {
      client.close();
    }
  }

  static Future<File> downloadFileWithRetry(
    String url,
    String fileName,
    bool fileNameHasExt,
    Function? onProgress,
    String destDir, {
    bool useExisting = true,
    Map<String, String>? headers,
    int retries = 3,
    bool allowInsecure = false,
    LogsProvider? logs,
    bool Function()? isCancelled,
    bool useSmartRetries = true,
  }) async {
    try {
      return await downloadFile(
        url,
        fileName,
        fileNameHasExt,
        onProgress,
        destDir,
        useExisting: useExisting,
        headers: headers,
        allowInsecure: allowInsecure,
        logs: logs,
        isCancelled: isCancelled,
      );
    } catch (e) {
      if (e is DownloadCancelledError) rethrow;
      if (retries > 0 &&
          (e is ClientException ||
              e is SocketException ||
              e is HandshakeException ||
              e is TimeoutException ||
              (e is HttpException &&
                  !e.message.contains('404') &&
                  !e.message.contains('403') &&
                  !e.message.contains('401')))) {
        // Exponential backoff: 2^retry_count * 5 seconds
        // retry_count starts at 3, so we use (4 - retries)
        int attempt = 4 - retries;
        int delaySeconds = useSmartRetries
            ? (5 * (1 << (attempt - 1))) // 5, 10, 20
            : 5;

        if (e is HttpException && e.message.contains('429')) {
          final match = RegExp(r'Retry-After:\s*(\d+)').firstMatch(e.message);
          if (match != null) {
            delaySeconds = int.tryParse(match.group(1)!) ?? delaySeconds;
          } else {
            delaySeconds = delaySeconds < 30 ? 30 : delaySeconds;
          }
        }

        logs?.add(
          'Download failed ($e). Retrying in $delaySeconds seconds... (Attempt $attempt)',
        );
        await Future.delayed(Duration(seconds: delaySeconds));

        if (isCancelled?.call() == true) throw DownloadCancelledError();
        return await downloadFileWithRetry(
          url,
          fileName,
          fileNameHasExt,
          onProgress,
          destDir,
          useExisting: useExisting,
          headers: headers,
          retries: (retries - 1),
          allowInsecure: allowInsecure,
          logs: logs,
          isCancelled: isCancelled,
          useSmartRetries: useSmartRetries,
        );
      } else {
        rethrow;
      }
    }
  }

  static Future<File> downloadFile(
    String url,
    String fileName,
    bool fileNameHasExt,
    Function? onProgress,
    String destDir, {
    bool useExisting = true,
    Map<String, String>? headers,
    bool allowInsecure = false,
    LogsProvider? logs,
    bool Function()? isCancelled,
  }) async {
    var reqHeaders = Map<String, String>.from(headers ?? {});

    String ext = 'apk';
    final urlPath = Uri.tryParse(url)?.path ?? url;
    if (AppSource.isApkOrContainerFile(
      urlPath,
      includeArchives: true,
      includeTarballs: true,
    )) {
      ext = urlPath.split('.').last.toLowerCase();
    }
    fileName = fileNameHasExt ? fileName : fileName.split('/').last;
    File downloadedFile = File('$destDir/$fileName.$ext');
    if (fileNameHasExt) {
      downloadedFile = File('$destDir/$fileName');
    }

    // If existing completed file is present, check if we can reuse it
    if (useExisting && downloadedFile.existsSync()) {
      final existingSize = downloadedFile.lengthSync();
      if (existingSize > 0) {
        try {
          final probeResponse = await sourceRequestStreamResponse(
            'HEAD',
            reqHeaders,
            {'allowInsecure': allowInsecure, 'url': url},
          );
          final probeClient = probeResponse.value.key;
          final probeRes = probeResponse.value.value;
          final remoteLength = probeRes.contentLength;
          probeClient.close();
          // Only reuse when the remote length is known and matches; an unknown
          // length can't rule out a stale file from a mutable URL.
          if (remoteLength > 0 && remoteLength == existingSize) {
            logs?.add(
              'Reusing existing valid file: ${downloadedFile.uri.pathSegments.last}',
            );
            return downloadedFile;
          }
        } catch (_) {
          // If HEAD is not supported by host, proceed to standard download
        }
      }
    }

    File tempDownloadedFile = File('${downloadedFile.path}.part');

    // Wait if another in-process worker is actively writing to this exact file
    if (_activeDownloadPaths.contains(tempDownloadedFile.path)) {
      logs?.add(
        'Download actively running in concurrent worker: ${tempDownloadedFile.uri.pathSegments.last}',
      );
      while (_activeDownloadPaths.contains(tempDownloadedFile.path)) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (downloadedFile.existsSync()) {
          return downloadedFile;
        }
      }
      if (downloadedFile.existsSync()) {
        return downloadedFile;
      }
    }

    int rangeStart = 0;
    if (useExisting && tempDownloadedFile.existsSync()) {
      rangeStart = tempDownloadedFile.lengthSync();
      if (rangeStart > 0) {
        reqHeaders['range'] = 'bytes=$rangeStart-';
        logs?.add(
          'Instant resumption: continuing from byte $rangeStart (${tempDownloadedFile.uri.pathSegments.last})',
        );
      }
    }

    _activeDownloadPaths.add(tempDownloadedFile.path);

    HttpClient? responseClient;
    IOSink? sink;
    int received = rangeStart;
    try {
      var responseWithClient = await sourceRequestStreamResponse(
        'GET',
        reqHeaders,
        {'allowInsecure': allowInsecure, 'url': url},
      );
      responseClient = responseWithClient.value.key;
      HttpClientResponse response = responseWithClient.value.value;

      // Handle 416 Range Not Satisfiable (e.g. remote file changed)
      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
          rangeStart > 0) {
        responseClient.close();
        deleteFile(tempDownloadedFile);
        rangeStart = 0;
        received = 0;
        reqHeaders.remove('range');
        responseWithClient = await sourceRequestStreamResponse(
          'GET',
          reqHeaders,
          {'allowInsecure': allowInsecure, 'url': url},
        );
        responseClient = responseWithClient.value.key;
        response = responseWithClient.value.value;
      }

      if (response.statusCode < 200 || response.statusCode > 299) {
        final retryAfter = response.headers.value('retry-after');
        responseClient.close();
        if (tempDownloadedFile.existsSync() && rangeStart == 0) {
          deleteFile(tempDownloadedFile);
        }
        throw HttpException(
          'Server returned status code ${response.statusCode}: ${response.reasonPhrase}${retryAfter != null ? ' (Retry-After: $retryAfter)' : ''}',
        );
      }

      // Check Content-Disposition for proper filename/extension
      final contentDisposition = response.headers.value('content-disposition');
      if (contentDisposition != null && !fileNameHasExt) {
        var parsedExt = '';
        final cdMatch = RegExp(
          r'''filename\*?=(?:UTF-8'')?"?([^";]+)''',
          caseSensitive: false,
        ).firstMatch(contentDisposition);
        if (cdMatch != null) {
          final cdName = cdMatch.group(1)!.trim().split('/').last;
          if (cdName.contains('.') &&
              AppSource.isApkOrContainerFile(cdName, includeArchives: true)) {
            parsedExt = cdName.split('.').last;
          }
        }
        if (parsedExt.isNotEmpty && parsedExt != 'attachment') {
          final newTarget = File('$destDir/$fileName.$parsedExt');
          if (newTarget.path != downloadedFile.path) {
            downloadedFile = newTarget;
            final newPart = File('${downloadedFile.path}.part');
            if (tempDownloadedFile.path != newPart.path &&
                tempDownloadedFile.existsSync()) {
              tempDownloadedFile.renameSync(newPart.path);
            }
            tempDownloadedFile = newPart;
          }
        }
      }

      final isPartial = response.statusCode == HttpStatus.partialContent;
      int? fullContentLength;
      if (response.contentLength > 0) {
        fullContentLength = isPartial
            ? rangeStart + response.contentLength
            : response.contentLength;
      }

      if (!isPartial) {
        rangeStart = 0;
        received = 0;
        sink = tempDownloadedFile.openWrite(mode: FileMode.writeOnly);
      } else {
        sink = tempDownloadedFile.openWrite(mode: FileMode.writeOnlyAppend);
      }

      double? progress;
      DateTime? lastProgressUpdate;
      int lastReceived = received;
      double? smoothedSpeed;
      const downloadUIUpdateInterval = Duration(milliseconds: 400);
      const downloadBufferSize =
          256 * 1024; // 256KB buffer for max I/O throughput
      final downloadBuffer = BytesBuilder();

      await response
          .timeout(
            const Duration(seconds: 45),
            onTimeout: (s) {
              s.addError(
                TimeoutException('Download stalled: no data received for 45s'),
              );
            },
          )
          .map((chunk) {
            if (isCancelled?.call() == true) {
              throw DownloadCancelledError();
            }
            received += chunk.length;
            final now = DateTime.now();
            if (onProgress != null &&
                (lastProgressUpdate == null ||
                    now.difference(lastProgressUpdate!) >=
                        downloadUIUpdateInterval)) {
              if (lastProgressUpdate != null) {
                final deltaMs = now
                    .difference(lastProgressUpdate!)
                    .inMilliseconds;
                final deltaBytes = received - lastReceived;
                if (deltaMs > 0) {
                  final instantSpeed = (deltaBytes * 1000.0) / deltaMs;
                  smoothedSpeed = smoothedSpeed == null
                      ? instantSpeed
                      : (0.7 * smoothedSpeed! + 0.3 * instantSpeed);
                }
              }
              lastReceived = received;
              lastProgressUpdate = now;

              progress = fullContentLength != null && fullContentLength > 0
                  ? clampDouble((received / fullContentLength) * 100, 0, 100)
                  : null;
              try {
                onProgress(
                  progress,
                  received,
                  fullContentLength,
                  smoothedSpeed,
                );
              } catch (_) {
                try {
                  onProgress(progress, received, fullContentLength);
                } catch (_) {
                  onProgress(progress);
                }
              }
            }
            return chunk;
          })
          .transform(
            StreamTransformer<List<int>, List<int>>.fromHandlers(
              handleData: (List<int> data, EventSink<List<int>> s) {
                downloadBuffer.add(data);
                if (downloadBuffer.length >= downloadBufferSize) {
                  s.add(downloadBuffer.takeBytes());
                }
              },
              handleDone: (EventSink<List<int>> s) {
                if (downloadBuffer.isNotEmpty) {
                  s.add(downloadBuffer.takeBytes());
                }
                s.close();
              },
            ),
          )
          .pipe(sink);

      await sink.close();
      sink = null;
      // A stream can end without an error yet be short (a server that sends
      // Content-Length but closes early). Keep the .part file so the retry
      // resumes via Range, instead of handing a truncated APK to the
      // installer ("package parsing error").
      if (fullContentLength != null &&
          fullContentLength > 0 &&
          received < fullContentLength) {
        throw ClientException(
          'Incomplete download: received $received of $fullContentLength bytes',
          Uri.tryParse(url),
        );
      }
    } on FileSystemException catch (e) {
      if (tempDownloadedFile.existsSync() && rangeStart == 0) {
        try {
          tempDownloadedFile.deleteSync();
        } catch (_) {}
      }
      if (e.osError?.errorCode == 28 ||
          e.message.toLowerCase().contains('no space')) {
        throw ObtainiumError(tr('insufficientStorage'));
      }
      rethrow;
    } finally {
      responseClient?.close();
      _activeDownloadPaths.remove(tempDownloadedFile.path);
      try {
        await sink?.close();
      } catch (_) {}
    }

    if (onProgress != null) {
      try {
        onProgress(100.0, received, received, null);
      } catch (_) {
        try {
          onProgress(100.0, received, received);
        } catch (_) {
          onProgress(100.0);
        }
      }
    }

    if (tempDownloadedFile.existsSync()) {
      if (downloadedFile.existsSync()) {
        try {
          downloadedFile.deleteSync();
        } catch (_) {}
      }
      tempDownloadedFile.renameSync(downloadedFile.path);
    }
    return downloadedFile;
  }

  static Future<int> clearAllDownloadedApks() async {
    int clearedCount = 0;
    try {
      final dirs = await initAppDirectories();
      final apkDir = dirs['APKDir'];
      if (apkDir != null && apkDir.existsSync()) {
        final files = apkDir.listSync(recursive: true);
        for (final file in files) {
          if (file is File &&
              (file.path.endsWith('.apk') || file.path.endsWith('.part'))) {
            file.deleteSync();
            clearedCount++;
          }
        }
      }
    } catch (e) {
      talker.error('Failed to clear APKs: $e');
    }
    return clearedCount;
  }

  /// Resolves the expected SHA-256 digest for an asset from [additionalSettings].
  ///
  /// Only matches exact URLs ([downloadUrl] or pre-prefetch [originalUrl]) in
  /// `assetSha256s` — never bare filenames like `app-release.apk`, which can
  /// collide with stale hashes saved from earlier releases. Falls back to an
  /// explicit `expectedSha256` override when set.
  static String? resolveExpectedSha256(
    Map<String, dynamic> additionalSettings, {
    required String downloadUrl,
    String? originalUrl,
  }) {
    final dynamic rawShaMap = additionalSettings['assetSha256s'];
    final Map<dynamic, dynamic>? shaMap = rawShaMap is Map ? rawShaMap : null;
    String? candidate = shaMap?[downloadUrl]?.toString();
    if ((candidate == null || candidate.trim().isEmpty) &&
        originalUrl != null &&
        originalUrl != downloadUrl) {
      candidate = shaMap?[originalUrl]?.toString();
    }
    if (candidate == null || candidate.trim().isEmpty) {
      candidate = additionalSettings['expectedSha256']?.toString();
    }
    final trimmed = candidate?.trim();
    return (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  /// Computes the SHA-256 hash of a file as a lowercase hexadecimal string.
  static Future<String> computeFileSha256(File file) async {
    final stream = file.openRead();
    final digest = await sha256.bind(stream).first;
    return digest.toString().toLowerCase();
  }

  /// Verifies that [file] matches the [expectedSha256] digest.
  /// Deletes [file] (and any `.part` companion) on mismatch when
  /// [deleteOnMismatch] is true so corrupted downloads aren't reused from cache.
  /// Throws [ObtainiumError] if the hash does not match.
  static Future<void> verifyFileSha256(
    File file,
    String expectedSha256, {
    bool deleteOnMismatch = true,
  }) async {
    final cleanExpected = expectedSha256
        .toLowerCase()
        .replaceAll('sha256:', '')
        .trim();
    if (cleanExpected.isEmpty) return;
    final actual = await computeFileSha256(file);
    if (actual != cleanExpected) {
      talker.error(
        'SHA-256 mismatch for ${file.path}: expected $cleanExpected, got $actual',
      );
      if (deleteOnMismatch) {
        deleteFile(file);
        deleteFile(File('${file.path}.part'));
      }
      throw ObtainiumError(
        'Integrity check failed: SHA-256 digest mismatch. The downloaded file may be incomplete or corrupted.',
      );
    }
    talker.info('SHA-256 verified successfully for ${file.path}: $actual');
  }

  /// Verifies [downloadedFile] against [expectedSha256]. When [usedExisting] is
  /// true and verification fails (e.g. a corrupted or stale cached file),
  /// [verifyFileSha256] deletes the bad file and [redownloadFresh] is called
  /// once to fetch a clean copy before re-verifying.
  static Future<File> verifyDownloadedFileSha256({
    required File downloadedFile,
    required String? expectedSha256,
    required bool usedExisting,
    required Future<File> Function() redownloadFresh,
    LogsProvider? logs,
  }) async {
    if (expectedSha256 == null || expectedSha256.trim().isEmpty) {
      return downloadedFile;
    }
    try {
      await verifyFileSha256(downloadedFile, expectedSha256);
      return downloadedFile;
    } on ObtainiumError {
      if (!usedExisting) rethrow;
      unawaited(
        logs?.add(
          'Cached file failed SHA-256 verification; re-downloading fresh copy.',
        ),
      );
      final freshFile = await redownloadFresh();
      await verifyFileSha256(freshFile, expectedSha256);
      return freshFile;
    }
  }
}

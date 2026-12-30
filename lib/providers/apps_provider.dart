import 'package:obtainium/utils/safe_prefs.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/utils/app_utils.dart'
    show safeJsonEncode, safeJsonEncoderWithIndent, sanitizeJsonValue;
import 'package:obtainium/utils/url_validator.dart';
import 'package:obtainium/utils/locale_utils.dart';
import 'package:obtainium/core/logging/app_logger.dart';
import 'package:obtainium/utils/app_id_utils.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/services/version_ordering.dart';
import 'package:obtainium/services/privileged_ops_service.dart';
import 'package:home_widget/home_widget.dart';
// Manages state related to the list of Apps tracked by Obtainium,
// Exposes related functions such as those used to add, remove, download, and install Apps.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:android_package_manager/android_package_manager.dart';
import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart';
import 'package:obtainium/utils/backup_crypto.dart';
import 'package:flutter/services.dart';
import 'package:obtainium/app_sources/direct_apk_link.dart';
import 'package:obtainium/app_sources/html.dart';
import 'package:obtainium/components/generated_form.dart';
import 'package:obtainium/components/generated_form_modal.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/models/app_in_memory.dart';
import 'package:obtainium/models/install_history_entry.dart';
import 'package:obtainium/services/app_update_service.dart';
import 'package:obtainium/services/app_file_service.dart';
import 'package:obtainium/services/apps_cache_index.dart';
import 'package:obtainium/services/app_download_service.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/services/offline_service.dart';
export 'package:obtainium/models/app_in_memory.dart';
import 'package:obtainium/providers/logs_provider.dart' hide AppLogger;
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:provider/provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_fgbg/flutter_fgbg.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/keyed_work_queue.dart';
import 'package:obtainium/utils/update_health.dart' show shouldCountFailedCheck;
import 'package:http/http.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:flutter_archive/flutter_archive.dart';
import 'package:archive/archive.dart' as archive;
import 'package:shared_storage/shared_storage.dart' as saf;
import 'package:obtainium/models/downloaded_artifact.dart';
export 'package:obtainium/models/downloaded_artifact.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/theme_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/utils/version_utils.dart' as version_utils;
import 'package:obtainium/utils/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:obtainium/providers/apps_provider_lifecycle.dart';
import 'package:obtainium/providers/apps_provider_updates.dart';
import 'package:obtainium/components/ui_widgets.dart';

export 'apps_provider_import_export.dart';
export 'apps_provider_install.dart';
export 'apps_provider_lifecycle.dart';
export 'apps_provider_updates.dart';

// Named constants for magic numbers and hardcoded values
const int _defaultRetries = 3;
const int _retryDelaySeconds = 5;
const int _progressUpdateIntervalMs = 500;
const int _downloadBufferSize = 32 * 1024;
const int _downloadProgressFallback = 30;
const int _maxDownloadPolls = 60;
const int _downloadPollIntervalSeconds = 5;
const int _partialHashCheckStartingSize = 1024;
const int _partialHashCheckLowerLimit = 128;
const int _partialHashCheckDecrement = 256;

final packageManager = AndroidPackageManager();
final packageInfoFlags = PackageInfoFlags({PMFlag.getSigningCertificates});

/// Removes all matching elements and appends the last match to the end.
/// This is intentionally deduplicating — only one instance is re-added.
List<T> _moveToEnd<T extends Object>(List<T> arr, bool Function(T) match) {
  T? temp;
  arr.removeWhere((element) {
    if (match(element)) {
      temp = element;
      return true;
    }
    return false;
  });
  if (temp != null) {
    arr.add(temp as T);
  }
  return arr;
}

List<String> moveStrToEnd(List<String> arr, String str, {String? strB}) =>
    _moveToEnd(arr, (e) => e == str || e == strB);

/// See [_moveToEnd] for semantic details.
List<MapEntry<String, int>> moveStrToEndMapEntryWithCount(
  List<MapEntry<String, int>> arr,
  MapEntry<String, int> str, {
  MapEntry<String, int>? strB,
}) => _moveToEnd(arr, (e) => e.key == str.key || e.key == strB?.key);

class CancellationException implements Exception {}

class CancellationToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (_cancelled) throw CancellationException();
  }
}

Future<File> downloadFileWithRetry(
  String fileName,
  bool fileNameHasExt,
  Function? onProgress,
  String destDir,
  Map<String, dynamic> additionalSettings, {
  bool useExisting = true,
  Map<String, String>? headers,
  int retries = _defaultRetries,
  CancellationToken? cancellationToken,
  bool Function()? isCancelled,
  Future<bool> Function()? holdRetry,
}) async {
  try {
    return await downloadFile(
      fileName,
      fileNameHasExt,
      onProgress,
      destDir,
      additionalSettings,
      useExisting: useExisting,
      headers: headers,
      cancellationToken: cancellationToken,
    );
  } catch (e) {
    // A cancellation is not one of the retryable error types, so it naturally
    // falls through to rethrow below. 429/5xx responses are transient and
    // should be retried like transport failures.
    final bool retryableHTTPError =
        e is HTTPStatusError && (e.statusCode == 429 || e.statusCode >= 500);
    // dart:io HTTP/2 throws HttpException for 4xx responses instead of
    // returning a response with a non-2xx status code.  Parse the status
    // from the message and apply the same retry policy as retryableHTTPError.
    final bool retryableHttpException = () {
      if (e is! HttpException) return false;
      final match = RegExp(r'status code (\d+)').firstMatch(e.message);
      if (match == null) return true; // no status code → network error, retry
      final code = int.tryParse(match.group(1) ?? '');
      if (code == null) return true;
      return code == 429 || code >= 500;
    }();
    if (retries > 0 &&
        (e is ClientException ||
            e is SocketException ||
            e is TimeoutException ||
            retryableHttpException ||
            retryableHTTPError)) {
      // The hook may hold the retry back (see AppsProviderInstall) and returns
      // false when retrying is pointless, so the original error is reported.
      if (holdRetry != null && !await holdRetry()) {
        rethrow;
      }
      await Future.delayed(const Duration(seconds: _retryDelaySeconds));
      return await downloadFileWithRetry(
        fileName,
        fileNameHasExt,
        onProgress,
        destDir,
        additionalSettings,
        useExisting: useExisting,
        headers: headers,
        retries: (retries - 1),
        cancellationToken: cancellationToken,
        isCancelled: isCancelled,
        holdRetry: holdRetry,
      );
    } else {
      rethrow;
    }
  }
}

String _hashListOfLists(List<List<int>> data) {
  final bytes = utf8.encode(safeJsonEncode(data));
  return sha256.convert(bytes).toString().substring(0, 8);
}

Future<String> checkPartialDownloadHashDynamic(
  Map<String, dynamic> additionalSettings, {
  int startingSize = _partialHashCheckStartingSize,
  int lowerLimit = _partialHashCheckLowerLimit,
  Map<String, String>? headers,
}) async {
  for (int i = startingSize; i >= lowerLimit; i -= _partialHashCheckDecrement) {
    // Both requests fetch the same byte range to confirm the hash is
    // stable. The loop decrements on mismatch; when two consecutive
    // requests agree, the hash is considered valid.
    final List<String> ab = await Future.wait([
      checkPartialDownloadHash(additionalSettings, i, headers: headers),
      checkPartialDownloadHash(additionalSettings, i, headers: headers),
    ]);
    if (ab[0] == ab[1]) {
      return ab[0];
    }
  }
  throw NoVersionError();
}

Future<String> checkPartialDownloadHash(
  Map<String, dynamic> additionalSettings,
  int bytesToGrab, {
  Map<String, String>? headers,
}) async {
  final url = additionalSettings['url'] as String;
  final reqHeaders = <String, String>{...?headers};
  reqHeaders[HttpHeaders.rangeHeader] = 'bytes=0-$bytesToGrab';
  final responseWithClient = await sourceRequestStreamResponse(
    'GET',
    reqHeaders,
    additionalSettings,
  );
  final client = responseWithClient.value.key;
  final response = responseWithClient.value.value;
  try {
    if (response.statusCode < 200 || response.statusCode > 299) {
      throw ObtainiumError(
        response.reasonPhrase.isNotEmpty
            ? response.reasonPhrase
            : tr('unexpectedError'),
      )..url = url;
    }
    final List<List<int>> bytes = await response.take(bytesToGrab).toList();
    return _hashListOfLists(bytes);
  } finally {
    // The body is never read: force the close, or the connection stays open.
    client.close(force: true);
  }
}

Future<String?> checkETagHeader(
  Map<String, dynamic> additionalSettings, {
  Map<String, String>? headers,
}) async {
  final responseWithClient = await sourceRequestStreamResponse(
    'GET',
    headers ?? {},
    additionalSettings,
  );
  final client = responseWithClient.value.key;
  final response = responseWithClient.value.value;
  try {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }
    final etag = response.headers
        .value(HttpHeaders.etagHeader)
        ?.replaceAll('"', '');
    return etag != null
        ? sha256.convert(utf8.encode(etag)).toString().substring(0, 12)
        : null;
  } finally {
    // The body is never read: force the close, or the connection stays open.
    client.close(force: true);
  }
}

void deleteFile(File file) {
  try {
    file.deleteSync();
  } on PathAccessException catch (e) {
    throw ObtainiumError(
      tr('fileDeletionError', args: [e.path ?? tr('unknown')]),
    );
  }
}

/// Waits for a concurrent download to finish by polling the temp file size.
/// Returns the completed file if one is available, or null if a fresh download is needed.
Future<File?> _waitForConcurrentDownload(
  File tempDownloadedFile,
  File downloadedFile,
) async {
  AppLogger.info(
    'Partial download exists - will wait: ${tempDownloadedFile.uri.pathSegments.last}',
  );
  int currentTempFileSize = await tempDownloadedFile.length();
  int pollCount = 0;
  while (pollCount < _maxDownloadPolls) {
    pollCount++;
    await Future.delayed(const Duration(seconds: _downloadPollIntervalSeconds));
    if (tempDownloadedFile.existsSync()) {
      final int newTempFileSize;
      try {
        newTempFileSize = await tempDownloadedFile.length();
      } on FileSystemException {
        return downloadedFile.existsSync() ? downloadedFile : null;
      }
      if (newTempFileSize > currentTempFileSize) {
        currentTempFileSize = newTempFileSize;
        AppLogger.info(
          'Existing partial download still in progress: ${tempDownloadedFile.uri.pathSegments.last}',
        );
      } else {
        AppLogger.info(
          'Ignoring existing partial download: ${tempDownloadedFile.uri.pathSegments.last}',
        );
        break;
      }
    } else {
      return downloadedFile.existsSync() ? downloadedFile : null;
    }
  }
  if (downloadedFile.existsSync()) {
    AppLogger.info(
      'Existing partial download completed - not repeating: ${tempDownloadedFile.uri.pathSegments.last}',
    );
    return downloadedFile;
  }
  AppLogger.info(
    'Existing partial download not in progress: ${tempDownloadedFile.uri.pathSegments.last}',
  );
  return null;
}

/// Downloads a file to [destDir] with progress reporting, resuming partial downloads when supported.
Future<File> downloadFile(
  String fileName,
  bool fileNameHasExt,
  Function? onProgress,
  String destDir,
  Map<String, dynamic> additionalSettings, {
  bool useExisting = true,
  Map<String, String>? headers,
  CancellationToken? cancellationToken,
  bool Function()? isCancelled,
}) async {
  // Copy the caller's map: a resume adds a Range header below, and the same
  // map instance is reused by downloadFileWithRetry on every attempt, so
  // mutating it would send a stale Range on later probes.
  final reqHeaders = headers == null
      ? <String, String>{}
      : Map<String, String>.of(headers);
  final url = additionalSettings['url'] as String;
  // Probe through the shared redirect handler so caller-supplied headers are
  // not forwarded to a different origin by the underlying HTTP client.
  final probeResponse = await sourceRequestStreamResponse(
    'GET',
    reqHeaders,
    additionalSettings,
  );
  final headersClient = probeResponse.value.key;
  final HttpClientResponse headersResponse = probeResponse.value.value;
  if (headersResponse.statusCode < 200 || headersResponse.statusCode > 299) {
    await headersResponse.drain<void>().catchError((_) {});
    headersClient.close(force: true);
    throw HTTPStatusError(
      headersResponse.statusCode,
      headersResponse.reasonPhrase.isNotEmpty
          ? headersResponse.reasonPhrase
          : tr(
              'errorWithHttpStatusCode',
              args: [headersResponse.statusCode.toString()],
            ),
    )..url = url;
  }
  final resHeaders = headersResponse.headers;
  // Only the headers are needed: force the close so the unread body doesn't
  // keep the connection open (#3413).
  headersClient.close(force: true);

  // Use the headers to decide what the file extension is, and
  // whether it supports partial downloads (range request), and
  // what the total size of the file is (if provided)
  String ext =
      resHeaders.value('content-disposition')?.split('.').last ?? 'apk';
  if (ext.endsWith('"')) {
    ext = ext.substring(0, ext.length - 1);
  }
  final urlPath = Uri.tryParse(url)?.path ?? url;
  if (AppSource.isApkOrContainerFile(
    urlPath,
    includeArchives: true,
    includeTarballs: true,
  )) {
    // Preserve the real extension (.apk/.xapk/.apkm/.apks) so XAPK/APKS
    // bundles are still detected and extracted downstream rather than forced
    // to .apk and handed to the APK parser.
    ext = urlPath.split('.').last.toLowerCase();
  } else if (ext == 'attachment') {
    ext = 'apk';
  }
  // Never trust a source-provided fileName: always reduce it to a plain
  // basename so it cannot escape destDir, whatever the caller passed.
  fileName = fileName.replaceAll('\\', '/').split('/').last;
  if (fileName.isEmpty || fileName == '.' || fileName == '..') {
    throw ObtainiumError(tr('unexpectedError'));
  }
  File downloadedFile = File('$destDir/$fileName.$ext');
  if (fileNameHasExt) {
    // If the user says the filename already has an ext, ignore whatever you inferred from above
    downloadedFile = File('$destDir/$fileName');
  }

  bool rangeFeatureEnabled = false;
  final acceptRanges = resHeaders.value('accept-ranges');
  if (acceptRanges?.isNotEmpty == true) {
    rangeFeatureEnabled = acceptRanges?.trim().toLowerCase() == 'bytes';
  }

  // If you have an existing file that is usable,
  // decide whether you can use it (either return full or resume partial)
  // HttpClientResponse reports -1 for an unknown length; normalize to null.
  final int? fullContentLength = headersResponse.contentLength > 0
      ? headersResponse.contentLength
      : null;
  if (useExisting && downloadedFile.existsSync()) {
    final length = downloadedFile.lengthSync();
    if (fullContentLength == null || !rangeFeatureEnabled) {
      return downloadedFile;
    } else {
      if (length == fullContentLength) {
        return downloadedFile;
      }
      if (length > fullContentLength) {
        useExisting = false;
      }
    }
  }

  final File tempDownloadedFile = File('${downloadedFile.path}.part');

  // If there is already a temp file, a download may already be in progress - account for this (see #2073)
  final bool tempFileExists = tempDownloadedFile.existsSync();
  if (tempFileExists && useExisting) {
    final result = await _waitForConcurrentDownload(
      tempDownloadedFile,
      downloadedFile,
    );
    if (result != null) return result;
  }

  // If the range feature is not available (or you need to start a ranged req from 0),
  // complete the already-started request, else cancel it and start a ranged request,
  // and open the file for writing in the appropriate mode
  final targetFileLength = () {
    if (!useExisting) return null;
    try {
      if (tempDownloadedFile.existsSync()) {
        return tempDownloadedFile.lengthSync();
      }
    } on FileSystemException {
      // File disappeared between existsSync and lengthSync
    }
    return null;
  }();
  int rangeStart = targetFileLength ?? 0;
  IOSink? sink;
  bool sentRangeRequest = false;
  if (rangeFeatureEnabled && fullContentLength != null && rangeStart > 0) {
    reqHeaders.addAll({'range': 'bytes=$rangeStart-${fullContentLength - 1}'});
    sink = tempDownloadedFile.openWrite(mode: FileMode.writeOnlyAppend);
    sentRangeRequest = true;
  } else if (tempDownloadedFile.existsSync()) {
    deleteFile(tempDownloadedFile);
  }
  final responseWithClient = await sourceRequestStreamResponse(
    'GET',
    reqHeaders,
    additionalSettings,
  );
  final HttpClient responseClient = responseWithClient.value.key;
  final HttpClientResponse response = responseWithClient.value.value;
  try {
    // If we requested a byte range to resume a partial download but the server
    // ignored it and returned the full file (200 instead of 206 Partial
    // Content), appending would corrupt the file - discard the partial data and
    // start the download over from the beginning.
    if (sentRangeRequest && response.statusCode == HttpStatus.ok) {
      await sink?.close();
      sink = null;
      rangeStart = 0;
      if (tempDownloadedFile.existsSync()) {
        deleteFile(tempDownloadedFile);
      }
    }
    sink ??= tempDownloadedFile.openWrite(mode: FileMode.writeOnly);

    var received = 0;
    double? progress;
    DateTime? lastProgressUpdate; // Track last progress update time
    if (rangeStart > 0 && fullContentLength != null) {
      received = rangeStart;
    }

    const downloadUIUpdateInterval = Duration(
      milliseconds: _progressUpdateIntervalMs,
    );
    const downloadBufferSizeLocal = _downloadBufferSize;

    // Check status code BEFORE finishing the download stream so we can
    // abort early on errors and avoid wasting bandwidth reading a body
    // the server already rejected.
    if (response.statusCode < 200 || response.statusCode > 299) {
      await sink.close();
      sink = null;
      await response.drain<void>().catchError((_) {
        AppLogger.warn('Failed to drain response body');
      });
      if (tempDownloadedFile.existsSync()) {
        deleteFile(tempDownloadedFile);
      }
      throw HTTPStatusError(
        response.statusCode,
        response.reasonPhrase.isNotEmpty
            ? response.reasonPhrase
            : tr(
                'errorWithHttpStatusCode',
                args: [response.statusCode.toString()],
              ),
      )..url = url;
    }

    final downloadBuffer = BytesBuilder();
    try {
      await response
          .map((chunk) {
            cancellationToken?.throwIfCancelled();
            received += chunk.length;
            final now = DateTime.now();
            if (onProgress != null &&
                (lastProgressUpdate == null ||
                    now.difference(lastProgressUpdate!) >=
                        downloadUIUpdateInterval)) {
              progress = fullContentLength != null
                  ? (received / fullContentLength * 100).clamp(0, 100)
                  : _downloadProgressFallback.toDouble();
              onProgress(progress, received, fullContentLength);
              lastProgressUpdate = now;
            }
            return chunk;
          })
          .transform(
            StreamTransformer<List<int>, List<int>>.fromHandlers(
              handleData: (List<int> data, EventSink<List<int>> s) {
                downloadBuffer.add(data);
                if (downloadBuffer.length >= downloadBufferSizeLocal) {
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
    } catch (e) {
      // Release the file handle, ignoring "file already closed" races that can
      // happen when the stream is torn down mid-write. The .part file is kept so
      // the download can be resumed later.
      try {
        await sink.close();
      } catch (_) {
        sink = null;
      }
      // Surface a cancellation as such (even if the underlying stream error was
      // a file/socket error caused by the abort) so callers handle it silently.
      if (e is CancellationException ||
          (cancellationToken?.isCancelled ?? false)) {
        throw CancellationException();
      }
      rethrow;
    }
    await sink.close();
    sink = null;
    progress = null;
    if (onProgress != null) {
      onProgress(progress, null, null);
    }
    // A stream can end without an error yet still be short (e.g. a server that
    // reports Content-Length but closes early). Keep the .part file so the
    // retry can resume via Range instead of accepting a truncated download.
    if (fullContentLength != null &&
        received < fullContentLength &&
        !(cancellationToken?.isCancelled ?? false)) {
      throw ClientException(
        'Incomplete download: received $received of $fullContentLength bytes',
      );
    }
    try {
      if (tempDownloadedFile.existsSync()) {
        if (downloadedFile.existsSync()) {
          try {
            tempDownloadedFile.renameSync(downloadedFile.path);
          } catch (firstErr) {
            try {
              downloadedFile.deleteSync();
              tempDownloadedFile.renameSync(downloadedFile.path);
            } catch (secondErr) {
              AppLogger.warn(
                'Rename of temp download failed: $firstErr / $secondErr. Temp file left at ${tempDownloadedFile.path}',
              );
            }
          }
        } else {
          tempDownloadedFile.renameSync(downloadedFile.path);
        }
      }
    } on FileSystemException {
      // File disappeared between existence check and operation.
      // The temp file may have been cleaned up by another process.
      // Return the downloaded file if it still exists; otherwise the
      // caller will re-download.
      if (!downloadedFile.existsSync() && !tempDownloadedFile.existsSync()) {
        rethrow;
      }
    }
    return downloadedFile;
  } finally {
    responseClient.close();
    unawaited(
      sink?.close().catchError(
        (_) => AppLogger.warn('Failed to close download sink'),
      ),
    );
  }
}

/// Best-effort probe of a download's size via its Content-Length header. Returns
/// null when the server doesn't report it (or the request fails), so callers can
/// treat the size as unknown ("when possible").
Future<int?> getDownloadSize(
  String url, {
  Map<String, String>? headers,
  bool allowInsecure = false,
  bool? enableCertificatePinning,
}) async {
  final reqHeaders = headers ?? {};
  final Map<String, dynamic> additionalSettings = {
    'allowInsecure': allowInsecure,
    'url': url,
    if (enableCertificatePinning != null)
      'enableCertificatePinning': enableCertificatePinning,
  };
  final responseWithClient = await sourceRequestStreamResponse(
    'GET',
    reqHeaders,
    additionalSettings,
  );
  final client = responseWithClient.value.key;
  final response = responseWithClient.value.value;
  try {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return null;
    }
    // HttpClientResponse reports -1 for an unknown length.
    final length = response.contentLength;
    return length > 0 ? length : null;
  } on SocketException {
    return null;
  } on TimeoutException {
    return null;
  } on ClientException {
    return null;
  } on HandshakeException {
    return null;
  } catch (e) {
    AppLogger.error(e, message: 'Unexpected error in getDownloadSize');
    return null;
  } finally {
    // The body is never read: force the close, or the connection stays open.
    client.close(force: true);
  }
}

/// Formats a byte count as a short human-readable string (e.g. "5.0 MB").
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = bytes.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final value = unit == 0 ? size.toStringAsFixed(0) : size.toStringAsFixed(1);
  return '$value ${units[unit]}';
}

/// Formats download progress as "received / total" (e.g. "5.0 MB / 20.0 MB"),
/// or just the received amount when the total is unknown. Returns null when no
/// bytes have been received yet.
String? formatDownloadSize(int? receivedBytes, int? totalBytes) {
  if (receivedBytes == null) return null;
  if (totalBytes != null && totalBytes > 0) {
    return '${formatBytes(receivedBytes)} / ${formatBytes(totalBytes)}';
  }
  return formatBytes(receivedBytes);
}

/// Formats download transfer rate as a human-readable string (e.g. "4.2 MB/s").
String? formatSpeed(double? bytesPerSec) {
  if (bytesPerSec == null ||
      bytesPerSec.isNaN ||
      bytesPerSec.isInfinite ||
      bytesPerSec <= 0) {
    return null;
  }
  return '${formatBytes(bytesPerSec.round())}/s';
}

/// Formats estimated time remaining for a download (e.g. "15s", "1m 30s").
String? formatEta(int? remainingBytes, double? bytesPerSec) {
  if (remainingBytes == null ||
      remainingBytes <= 0 ||
      bytesPerSec == null ||
      bytesPerSec.isNaN ||
      bytesPerSec.isInfinite ||
      bytesPerSec <= 1024) {
    return null;
  }
  final seconds = (remainingBytes / bytesPerSec).round();
  if (seconds < 1) return null;
  if (seconds < 60) return '${seconds}s';
  final minutes = seconds ~/ 60;
  final remSeconds = seconds % 60;
  if (minutes < 60) {
    return remSeconds > 0 ? '${minutes}m ${remSeconds}s' : '${minutes}m';
  }
  final hours = minutes ~/ 60;
  final remMinutes = minutes % 60;
  return '${hours}h ${remMinutes}m';
}

Future<List<PackageInfo>> getAllInstalledInfo() =>
    AppInstallService.getAllInstalledInfo();

Future<PackageInfo?> getInstalledInfo(String? packageName) async {
  if (packageName != null) {
    try {
      final info = await packageManager
          .getPackageInfo(
            packageName: packageName,
            flags: PackageInfoFlags(const {}),
          )
          .timeout(const Duration(seconds: 15));
      if (info != null) return info;
    } catch (_) {}
    // Check known aliases if direct lookup fails (e.g. ShizukuPlus drop-in vs standalone)
    final aliases = AppConstants.getAliasesFor(packageName);
    for (final alias in aliases) {
      try {
        final info = await packageManager
            .getPackageInfo(
              packageName: alias,
              flags: PackageInfoFlags(const {}),
            )
            .timeout(const Duration(seconds: 5));
        if (info != null) return info;
      } catch (_) {}
    }
  }
  return null;
}

/// The on-device version of [app], as either its version code or version name
/// depending on the app's `useVersionCodeAsOSVersion` setting. Null when the
/// app is not installed.
String? realInstalledVersionOf(App app, PackageInfo? installedInfo) {
  if (installedInfo == null) return null;
  return app.settings.getBool('useVersionCodeAsOSVersion')
      ? installedInfo.versionCode?.toString()
      : installedInfo.versionName;
}

Future<Directory> getAppStorageDir() async {
  try {
    final extDir = await getExternalStorageDirectory();
    if (extDir != null) {
      if (!extDir.existsSync()) {
        extDir.createSync(recursive: true);
      }
      return extDir;
    }
  } catch (_) {}
  return await getApplicationDocumentsDirectory();
}

Directory? selectPrimaryExternalCache(
  List<Directory>? cacheDirs,
  Directory? primaryExternal,
) => AppFileService.selectPrimaryExternalCache(cacheDirs, primaryExternal);

class AppsProvider with ChangeNotifier {
  // Static, app-lifetime cross-instance save-notification bus; intentionally
  // never closed. The foreground instance subscribes so it can detect saves
  // made by background tasks and reload as needed.
  // ignore: close_sinks
  static final StreamController<void> _eventsController =
      StreamController<void>.broadcast();

  // In memory App state (should always be kept in sync with local storage versions)
  Map<String, AppInMemory> apps = {};
  bool loadingApps = false;

  // Active per-app download cancellation tokens, keyed by app ID.
  final Map<String, CancellationToken> _downloadCancellations = {};

  /// Non-null when the provider failed to initialize. Callers can check this
  /// before assuming the provider is in a usable state.
  String? initError;

  /// Non-null while a [checkUpdates] batch is in flight. Serves as both an
  /// atomic guard (preventing concurrent batches) and a deduplication
  /// mechanism: subsequent callers receive the existing completer's future.
  Completer<List<App>>? updateCheckCompleter;

  /// Update-check progress (0..1), or null when no check is running. Exposed as
  /// a [ValueNotifier] so the progress bar can rebuild on frequent ticks
  /// WITHOUT triggering a full [notify] (which would rerun the expensive app
  /// list pipeline on every listener each tick and stutter the UI).
  final ValueNotifier<double?> refreshProgress = ValueNotifier<double?>(null);
  final ValueNotifier<int> refreshTotal = ValueNotifier<int>(0);

  /// Token of the running batch check, or null when none is running.
  CancellationToken? updateCheckCancellation;

  /// Stops the running batch check: apps already being checked finish and the
  /// rest are left for the next check.
  void cancelUpdateCheck() => updateCheckCancellation?.cancel();

  /// Updates found so far by the running batch check.
  final ValueNotifier<int> refreshFound = ValueNotifier<int>(0);
  LogsProvider logs = LogsProvider();

  bool isSelectionMode = false;
  Set<String> selectedAppIds = {};
  Set<String> checkingUpdateIds = {};
  Set<String> get selectedApps => selectedAppIds;

  void toggleAppSelection(String appId) {
    if (selectedAppIds.contains(appId)) {
      selectedAppIds.remove(appId);
      if (selectedAppIds.isEmpty) {
        isSelectionMode = false;
      }
    } else {
      selectedAppIds.add(appId);
      isSelectionMode = true;
    }
    _notifyUiOnly();
  }

  void selectApps(Iterable<String> appIds) {
    selectedAppIds = appIds.toSet();
    isSelectionMode = selectedAppIds.isNotEmpty;
    _notifyUiOnly();
  }

  void selectAll() {
    selectedAppIds = apps.keys.toSet();
    isSelectionMode = true;
    _notifyUiOnly();
  }

  void deselectAll() {
    selectedAppIds.clear();
    isSelectionMode = false;
    _notifyUiOnly();
  }

  void clearSelection() {
    selectedAppIds.clear();
    isSelectionMode = false;
    _notifyUiOnly();
  }

  // Serializes concurrent loadApps() calls without busy-waiting.
  Completer<void>? appsLoadingCompleter;

  // Coalesces bursts of saveApps()/removeApps() into a single auto-export.
  Timer? _autoExportDebounce;

  // Set in dispose() to guard against deferred callbacks running post-disposal.
  bool _disposed = false;

  final Completer<void> _readyCompleter = Completer<void>();

  // Tracks whether a background save occurred since the last load.
  bool _needsBgReload = false;
  // When Phase 1 last completed — used to suppress redundant FGBG reloads.
  DateTime? _lastLoadCompleted;
  // Debounce timer for home-widget updates so rapid notifyListeners() bursts
  // (e.g. download progress ticks) don't each trigger a full app-map scan.
  Timer? _widgetUpdateDebounce;
  StreamSubscription<void>? _eventSubscription;
  bool gettingUpdates = false;

  // Variables to keep track of the app foreground status (installs can't run in the background)
  bool isForeground = true;
  bool _isBg = false;

  /// Whether this provider runs in the background (WorkManager) isolate rather
  /// than the main UI isolate.
  bool get isBg => _isBg;
  Stream<FGBGType>? foregroundStream;
  StreamSubscription<FGBGType>? foregroundSubscription;
  late final SettingsProvider settingsProvider;
  Directory? _apkDir;
  Directory? _iconsCacheDir;
  late ThemeSettingsProvider themeSettings = ThemeSettingsProvider();
  late UpdateSettingsProvider updateSettings = UpdateSettingsProvider();
  late BehaviorSettingsProvider behaviorSettings = BehaviorSettingsProvider();
  late ViewSettingsProvider viewSettings = ViewSettingsProvider();
  late PlusSettingsProvider plusSettings = PlusSettingsProvider();
  final Completer<void> _initCompleter = Completer<void>();
  Future<void> get initializationDone => _initCompleter.future;
  Directory? cachedAppsDir;

  Iterable<AppInMemory> getAppValues({bool deepCopy = true}) {
    _reloadIfBgSaved();
    return deepCopy ? apps.values.map((a) => a.deepCopy()) : apps.values;
  }

  Directory get apkDir {
    if (_apkDir == null) {
      throw StateError(
        'apkDir not initialized - wait for async init to complete',
      );
    }
    return _apkDir!;
  }

  Directory get iconsCacheDir {
    if (_iconsCacheDir == null) {
      throw StateError(
        'iconsCacheDir not initialized - wait for async init to complete',
      );
    }
    return _iconsCacheDir!;
  }

  void _reloadIfBgSaved() {
    if (!_needsBgReload) return;
    _needsBgReload = false;
    loadApps().catchError((e) {
      AppLogger.error(e, message: 'Reload after background save failed');
    });
  }

  /// Public wrapper around the protected [notifyListeners] so the provider's
  /// part-file extensions can request listeners to rebuild.
  void notify() => notifyListeners();

  /// Registers a cancellation token for an in-flight download of [appId].
  CancellationToken registerDownloadCancellation(String appId) {
    final token = CancellationToken();
    _downloadCancellations[appId] = token;
    return token;
  }

  /// Clears the cancellation token once a download of [appId] finishes.
  void clearDownloadCancellation(String appId) {
    _downloadCancellations.remove(appId);
  }

  /// Bulk update progress, shown by the active operations banner.
  int bulkUpdateTotal = 0;
  int bulkUpdateDone = 0;
  bool _bulkCancelRequested = false;

  /// Cancels every in-flight download and prevents not-yet-started apps of
  /// the current bulk run from starting.
  void cancelAllDownloads() {
    if (_disposed) return;
    _bulkCancelRequested = true;
    final ids = apps.entries
        .where((e) => (e.value.downloadProgress ?? -1) >= 0)
        .map((e) => e.key)
        .toList();
    for (final id in ids) {
      cancelDownload(id);
    }
    notify();
  }

  /// Cache file name stem for a downloaded asset; includes the target version
  /// so a same-URL new release cannot reuse an older cache entry.
  String _cacheFileStem(App app, String downloadUrl) {
    final v = (app.latestVersion).replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return '${app.id}-$v-${downloadUrl.hashCode}';
  }

  /// Requests cancellation of an ongoing download for [appId], if any.
  void cancelDownload(String appId) {
    if (_disposed) return;
    _downloadCancellations[appId]?.cancel();
    final entry = apps[appId];
    if (entry != null && entry.downloadProgress != null) {
      entry.downloadProgress = null;
    }
    notify();
  }

  /// Waits for any in-flight [loadApps] to finish, so concurrent callers
  /// serialize instead of busy-waiting on a polling loop.
  Future<void> waitForAppsToLoad() async {
    final completer = appsLoadingCompleter;
    if (completer != null) {
      await completer.future;
      await waitForAppsToLoad();
    }
  }

  /// Schedules a debounced automatic export. Coalesces the many per-app
  /// save/remove operations that happen in bursts into a single export.
  /// No-op (cheaply returns) if auto-export is disabled inside [export].
  void scheduleAutoExport() {
    _autoExportDebounce?.cancel();
    _autoExportDebounce = Timer(const Duration(seconds: 2), () {
      if (!_disposed) {
        export(isAuto: true).catchError((e) {
          AppLogger.warn('Auto-export failed: $e');
          return null;
        });
      }
    });
  }

  AppsProvider({
    bool isBg = false,
    SettingsProvider? settingsProvider,
    PlusSettingsProvider? plusSettingsProvider,
    ThemeSettingsProvider? themeSettingsProvider,
    UpdateSettingsProvider? updateSettingsProvider,
    BehaviorSettingsProvider? behaviorSettingsProvider,
    ViewSettingsProvider? viewSettingsProvider,
    LogsProvider? logsProvider,
  }) {
    _isBg = isBg;
    // Report "loading" from construction so the UI shows skeletons instead of
    // flashing the "No apps" empty state before the first loadApps() starts.
    loadingApps = !isBg;
    this.settingsProvider = settingsProvider ?? SettingsProvider();
    if (plusSettingsProvider != null) plusSettings = plusSettingsProvider;
    if (themeSettingsProvider != null) themeSettings = themeSettingsProvider;
    if (updateSettingsProvider != null) updateSettings = updateSettingsProvider;
    if (behaviorSettingsProvider != null) {
      behaviorSettings = behaviorSettingsProvider;
    }
    if (viewSettingsProvider != null) viewSettings = viewSettingsProvider;
    logs = logsProvider ?? LogsProvider();
    installedVersionCodeOf = (id) => apps[id]?.installedInfo?.versionCode;
    // Subscribe to changes in the app foreground status
    foregroundStream = FGBGEvents.instance.stream.asBroadcastStream();
    foregroundSubscription = foregroundStream?.listen((event) async {
      isForeground = event == FGBGType.foreground;
      if (isForeground) {
        // If an initial load has not finished or is already in flight, don't trigger a duplicate
        if (_lastLoadCompleted == null || appsLoadingCompleter != null) return;
        // Only reload when there's a reason to: a background
        // task wrote new data, or it's been >30 s since the last load.
        // Suppresses redundant disk+IPC work on rapid app switches.
        final stale =
            DateTime.now().difference(_lastLoadCompleted!).inSeconds > 30;
        if (_needsBgReload) {
          _needsBgReload = false;
          await loadApps();
        } else if (stale) {
          await _refreshOnResume();
        }
      }
    });
    if (!_isBg) {
      _eventSubscription = _eventsController.stream.listen((_) {
        _needsBgReload = true;
      });
      // Let the download notification's Cancel action reach this provider,
      // including taps routed through the FLN background isolate.
      NotificationsProvider.onDownloadCancelRequested = cancelDownload;
      NotificationsProvider.listenForDownloadCancelFromMain();
    }
    () async {
      final List<Future<void>> initList = [];
      if (settingsProvider == null) {
        initList.add(this.settingsProvider.initializeSettings());
      }
      if (plusSettingsProvider == null ||
          themeSettingsProvider == null ||
          updateSettingsProvider == null ||
          behaviorSettingsProvider == null ||
          viewSettingsProvider == null) {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        if (themeSettingsProvider == null) {
          initList.add(themeSettings.initializeSettings(prefs));
        }
        if (updateSettingsProvider == null) {
          initList.add(updateSettings.initializeSettings(prefs));
        }
        if (behaviorSettingsProvider == null) {
          initList.add(behaviorSettings.initializeSettings(prefs));
        }
        if (viewSettingsProvider == null) {
          initList.add(viewSettings.initializeSettings(prefs));
        }
        if (plusSettingsProvider == null) {
          initList.add(plusSettings.initializeSettings(prefs));
        }
      }

      final dirsFuture = AppFileService.initAppDirectories();

      if (initList.isNotEmpty) {
        await Future.wait(initList);
      }
      final dirs = await dirsFuture;

      _apkDir = dirs['APKDir']!;
      _iconsCacheDir = dirs['iconsCacheDir']!;
      if (!isBg) {
        await loadApps();
        // Delete any partial APKs asynchronously off the critical launch path
        unawaited(
          Future(() async {
            try {
              var cutoff = DateTime.now().subtract(const Duration(days: 7));
              final apkList = await apkDir.list().toList();
              for (final partialApk in apkList) {
                if (areDownloadsRunning()) break;
                final stat = await partialApk.stat();
                if (stat.modified.isBefore(cutoff)) {
                  await partialApk.delete(recursive: true);
                }
              }
            } catch (_) {}
          }),
        );
      }
      _initCompleter.complete();
    }().catchError((e) {
      _readyCompleter.future.ignore();
      if (!_readyCompleter.isCompleted) _readyCompleter.completeError(e);
      // Fail (rather than hang) anyone awaiting initializationDone.
      _initCompleter.future.ignore();
      if (!_initCompleter.isCompleted) _initCompleter.completeError(e);
      initError = e.toString();
      if (loadingApps && appsLoadingCompleter == null) {
        loadingApps = false;
        if (!_disposed) _notifyUiOnly();
      }
      AppLogger.error(e, message: 'AppsProvider async init error');
    });
  }

  Future<File> handleAPKIDChange(
    App app,
    PackageInfo newInfo,
    File downloadedFile,
    String downloadUrl,
  ) async {
    // If the APK package ID is different from the App ID, it is either new (using a placeholder ID) or the ID has changed
    // The former case should be handled (give the App its real ID), the latter is a security issue
    var isTempIdBool = isTempId(app);
    if (app.id != newInfo.packageName) {
      final areAliases =
          newInfo.packageName != null &&
          AppConstants.arePackageAliases(app.id, newInfo.packageName!);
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
        '${downloadedFile.parent.path}/${_cacheFileStem(app, downloadUrl)}.${downloadedFile.path.split('.').last}',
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

  Future<void> updatePendingRepoRename(String appId, String? newUrl) async {
    if (apps.containsKey(appId)) {
      apps[appId]!.app.pendingRepoRenameUrl = newUrl;
      await saveApps([apps[appId]!.app]);
    }
  }

  Future<void> acceptRepoRename(String appId, String newUrl) async {
    if (apps.containsKey(appId)) {
      apps[appId]!.app.url = newUrl;
      apps[appId]!.app.pendingRepoRenameUrl = null;
      await saveApps([apps[appId]!.app]);
    }
  }

  Future<Object> downloadApp(
    App app,
    BuildContext? context, {
    NotificationsProvider? notificationsProvider,
    bool useExisting = true,
  }) async {
    var notifId = DownloadNotification(app.finalName, 0, appId: app.id).id;
    registerDownloadCancellation(app.id);
    if (apps[app.id] != null) {
      apps[app.id]!.downloadProgress = 0;
      notifyListeners();
    }
    try {
      if (app.apkUrls.isEmpty) throw NoAPKError();
      if (app.preferredApkIndex >= app.apkUrls.length) {
        app.preferredApkIndex = app.apkUrls.length - 1;
      }
      if (app.preferredApkIndex < 0) app.preferredApkIndex = 0;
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
      String downloadUrl = await source.assetUrlPrefetchModifier(
        await source.generalReqPrefetchModifier(
          app.apkUrls[app.preferredApkIndex].value,
          additionalSettingsPlusSourceConfig,
        ),
        app.url,
        additionalSettingsPlusSourceConfig,
      );
      var notif = DownloadNotification(app.finalName, 100, appId: app.id);
      notificationsProvider?.cancel(notif.id);
      int? prevProg;
      DateTime? lastNotificationTime;
      var fileNameNoExt = _cacheFileStem(app, downloadUrl);
      if (source.urlsAlwaysHaveExtension) {
        fileNameNoExt =
            '$fileNameNoExt.${app.apkUrls[app.preferredApkIndex].key.split('.').last}';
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
            apkDir.path,
            useExisting: reuseExisting,
            headers: headers,
            allowInsecure:
                app.additionalSettings['allowInsecure'] == true ||
                source.allowInsecureRedirects,
            logs: logs,
            isCancelled: () =>
                _downloadCancellations[app.id]?.isCancelled ?? false,
            useSmartRetries: settingsProvider.plusEnableSmartRetries,
          );

      var downloadedFile = await runDownload(reuseExisting: useExisting);

      // Verify SHA-256 digest if available; if a cached/resumed file fails,
      // delete it and re-download fresh once before failing.
      final expectedSha = AppFileService.resolveExpectedSha256(
        app.additionalSettings,
        downloadUrl: downloadUrl,
        originalUrl: app.apkUrls[app.preferredApkIndex].value,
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

      if (!downloadedFile.existsSync() || downloadedFile.lengthSync() == 0) {
        AppFileService.deleteFile(downloadedFile);
        throw ObtainiumError('Downloaded file is missing or empty');
      }

      // Set to 90 for remaining steps, will make null in 'finally'
      if (apps[app.id] != null) {
        apps[app.id]!.downloadProgress = -1;
        notifyListeners();
        notif = DownloadNotification(
          app.finalName,
          -1,
          appId: app.id,
          totalBytes: apps[app.id]!.downloadTotalBytes,
        );
        notificationsProvider?.notify(notif);
      }
      PackageInfo? newInfo;
      var originalAssetName = app.apkUrls[app.preferredApkIndex].key
          .toLowerCase();
      var isAPK = downloadedFile.path.toLowerCase().endsWith('.apk');
      var isXAPK = downloadedFile.path.toLowerCase().endsWith('.xapk');
      var isTarball =
          originalAssetName.endsWith('.tar.gz') ||
          originalAssetName.endsWith('.tgz') ||
          originalAssetName.endsWith('.tar.bz2') ||
          originalAssetName.endsWith('.tar.xz');
      Directory? extractedApkDir;
      if (isAPK) {
        newInfo = await packageManager.getPackageArchiveInfo(
          archiveFilePath: downloadedFile.path,
        );
      } else {
        // Assume XAPK, ZIP, or tarball
        String apkDirPath = '${downloadedFile.path}-dir';
        if (isTarball) {
          await extractTarballFile(downloadedFile.path, apkDirPath);
        } else {
          await unzipFile(downloadedFile.path, apkDirPath);
        }
        extractedApkDir = Directory(apkDirPath);
        var apks = extractedApkDir
            .listSync(recursive: true)
            .where((e) => e.path.toLowerCase().endsWith('.apk'))
            .toList();

        FileSystemEntity? temp;
        apks.removeWhere((element) {
          bool res = element.uri.pathSegments.last.startsWith(app.id);
          if (res) {
            temp = element;
          }
          return res;
        });
        if (temp != null) {
          apks = [temp!, ...apks];
        }

        String? filterRegEx;
        if (isTarball &&
            app.additionalSettings['tarballedApkFilterRegEx']?.isNotEmpty ==
                true) {
          filterRegEx = app.additionalSettings['tarballedApkFilterRegEx'];
        } else if (!isTarball &&
            app.additionalSettings['zippedApkFilterRegEx']?.isNotEmpty ==
                true) {
          filterRegEx = app.additionalSettings['zippedApkFilterRegEx'];
        }
        if (filterRegEx != null) {
          var reg = RegExp(filterRegEx);
          apks.removeWhere((apk) {
            var relativePath = apk.path.substring(
              extractedApkDir!.path.length + 1,
            );
            var shouldDelete = !reg.hasMatch(relativePath);
            if (shouldDelete) {
              apk.delete();
            }
            return shouldDelete;
          });
        }

        if (apks.isEmpty) {
          throw NoAPKError();
        }

        for (var i = 0; i < apks.length; i++) {
          try {
            newInfo = await packageManager.getPackageArchiveInfo(
              archiveFilePath: apks[i].path,
            );
            if (newInfo != null) {
              break;
            }
          } catch (e) {
            if (i == apks.length - 1) {
              rethrow;
            }
          }
        }
      }
      if (newInfo == null) {
        downloadedFile.delete();
        throw ObtainiumError('Could not get ID from APK');
      }
      downloadedFile = await handleAPKIDChange(
        app,
        newInfo,
        downloadedFile,
        downloadUrl,
      );
      // Delete older versions of the file if any
      for (var file in downloadedFile.parent.listSync()) {
        var fn = file.path.split('/').last;
        if (fn.startsWith('${app.id}-') &&
            FileSystemEntity.isFileSync(file.path) &&
            file.path != downloadedFile.path) {
          file.delete(recursive: true);
        }
      }
      if (isAPK) {
        return DownloadedApk(app.id, downloadedFile);
      } else {
        DownloadedDirType dirType;
        if (isXAPK) {
          dirType = DownloadedDirType.XAPK;
        } else if (isTarball) {
          dirType = DownloadedDirType.TARBALL;
        } else {
          dirType = DownloadedDirType.ZIP;
        }
        return DownloadedDir(app.id, downloadedFile, extractedApkDir!, dirType);
      }
    } finally {
      clearDownloadCancellation(app.id);
      notificationsProvider?.cancel(notifId);
      if (apps[app.id] != null) {
        apps[app.id]!.downloadProgress = null;
        notifyListeners();
      }
    }
  }

  bool areDownloadsRunning() => apps.values
      .where((element) => element.downloadProgress != null)
      .isNotEmpty;

  Future<bool> canInstallSilently(App app) =>
      AppInstallService.canInstallSilently(
        app,
        behaviorSettings,
        plusSettings,
        updateSettings,
        logs,
      );

  Future<void> waitForUserToReturnToForeground(BuildContext context) async {
    NotificationsProvider notificationsProvider = context
        .read<NotificationsProvider>();
    if (!isForeground) {
      // Subscribe before notifying so a foreground event emitted during the
      // notify await (or between loop iterations) is not missed.
      final returned = Completer<void>();
      final sub = FGBGEvents.instance.stream.listen((event) {
        if (event == FGBGType.foreground && !returned.isCompleted) {
          returned.complete();
        }
      });
      try {
        await notificationsProvider.notify(
          completeInstallationNotification,
          cancelExisting: true,
        );
        if (!isForeground) {
          await returned.future;
        }
      } finally {
        await sub.cancel();
      }
      await notificationsProvider.cancel(completeInstallationNotification.id);
    }
  }

  Future<bool> canDowngradeApps() async =>
      (await getInstalledInfo('com.berdik.letmedowngrade')) != null;

  Future<void> unzipFile(String filePath, String destinationPath) async {
    await ZipFile.extractToDirectory(
      zipFile: File(filePath),
      destinationDir: Directory(destinationPath),
    );
  }

  Future<void> extractTarballFile(
    String filePath,
    String destinationPath,
  ) async {
    final bytes = await File(filePath).readAsBytes();
    List<int> decompressed;

    // Detect compression by magic bytes (file extension may be wrong after download)
    if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
      // gzip
      decompressed = archive.GZipDecoder().decodeBytes(bytes);
    } else if (bytes.length >= 3 &&
        bytes[0] == 0x42 &&
        bytes[1] == 0x5a &&
        bytes[2] == 0x68) {
      // bzip2 ('BZh')
      decompressed = archive.BZip2Decoder().decodeBytes(bytes);
    } else if (bytes.length >= 6 &&
        bytes[0] == 0xfd &&
        bytes[1] == 0x37 &&
        bytes[2] == 0x7a &&
        bytes[3] == 0x58 &&
        bytes[4] == 0x5a &&
        bytes[5] == 0x00) {
      // xz
      decompressed = archive.XZDecoder().decodeBytes(bytes);
    } else {
      // Assume uncompressed tar
      decompressed = bytes;
    }

    final tarArchive = archive.TarDecoder().decodeBytes(decompressed);
    final destDir = Directory(destinationPath);
    if (!destDir.existsSync()) {
      destDir.createSync(recursive: true);
    }
    for (final file in tarArchive.files) {
      if (file.isFile) {
        final content = file.content;
        final outPath = '${destDir.path}/${file.name}';
        final outFile = File(outPath);
        outFile.createSync(recursive: true);
        outFile.writeAsBytesSync(content);
      }
    }
  }

  Future<bool> installApkDir(
    DownloadedDir dir,
    BuildContext? firstTimeWithContext, {
    bool needsBGWorkaround = false,
    bool shizukuPretendToBeGooglePlay = false,
  }) => AppInstallService.installApkDir(
    dir,
    firstTimeWithContext,
    behaviorSettings,
    plusSettings,
    updateSettings,
    logs,
    apps,
    needsBGWorkaround: needsBGWorkaround,
    shizukuPretendToBeGooglePlay: shizukuPretendToBeGooglePlay,
    saveApps: saveApps,
  );

  Future<bool> installApk(
    DownloadedApk file,
    BuildContext? firstTimeWithContext, {
    bool needsBGWorkaround = false,
    bool shizukuPretendToBeGooglePlay = false,
    List<DownloadedApk> additionalAPKs = const [],
  }) => AppInstallService.installApk(
    file,
    firstTimeWithContext,
    behaviorSettings,
    plusSettings,
    updateSettings,
    logs,
    apps,
    needsBGWorkaround: needsBGWorkaround,
    shizukuPretendToBeGooglePlay: shizukuPretendToBeGooglePlay,
    additionalAPKs: additionalAPKs,
    saveApps: saveApps,
  );

  Future<String> getStorageRootPath() async {
    return '/${(await getAppStorageDir()).uri.pathSegments.sublist(0, 3).join('/')}';
  }

  Future<void> moveObbFile(File file, String appId) async {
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

  Future<void> uninstallApp(String appId) async {
    // Honours the per-operation backend setting; any failure falls through
    // to the system uninstall dialog so the user is never stuck.
    if (await PrivilegedOps.run(
      PrivilegedOp.uninstall,
      appId,
      settingsProvider.privilegedBackendFor(PrivilegedOp.uninstall),
    )) {
      return;
    }
    var intent = AndroidIntent(
      action: 'android.intent.action.DELETE',
      data: 'package:$appId',
      flags: <int>[Flag.FLAG_ACTIVITY_NEW_TASK],
      package: 'vnd.android.package-archive',
    );
    await intent.launch();
  }

  Future<MapEntry<String, String>?> confirmAppFileUrl(
    App app,
    BuildContext? context,
    bool pickAnyAsset, {
    bool evenIfSingleChoice = false,
  }) async {
    var urlsToSelectFrom = app.apkUrls;
    if (pickAnyAsset) {
      urlsToSelectFrom = [...urlsToSelectFrom, ...app.otherAssetUrls];
    }
    // If the App has more than one APK, the user should pick one (if context provided)
    MapEntry<String, String>? appFileUrl =
        urlsToSelectFrom[app.preferredApkIndex >= 0
            ? app.preferredApkIndex
            : 0];
    // When picking any asset, use the APK filter regex to pre-select the best matching
    // asset by default, without hiding other assets from the user.
    if (pickAnyAsset &&
        app.additionalSettings['apkFilterRegEx'] is String &&
        (app.additionalSettings['apkFilterRegEx'] as String).isNotEmpty) {
      var matching = filterApks(
        urlsToSelectFrom,
        app.additionalSettings['apkFilterRegEx'],
        app.additionalSettings['invertAPKFilter'] == true,
      );
      if (matching.isNotEmpty) {
        appFileUrl = matching.first;
      }
    }
    // get device supported architecture
    List<String> archs = (await DeviceInfoPlugin().androidInfo).supportedAbis;
    // Label each APK with the architectures it supports when the source knows
    // (F-Droid repos), so a multi-APK release isn't a guessing game.
    var apkAbis = const <String, List<String>>{};
    if (!pickAnyAsset && urlsToSelectFrom.length > 1 && context != null) {
      try {
        apkAbis = await SourceProvider()
            .getSource(app.url, overrideSource: app.overrideSource)
            .getApkAbisByUrl(app);
      } catch (e) {
        AppLogger.info('Failed to get APK ABI metadata: $e');
      }
    }

    if ((urlsToSelectFrom.length > 1 || evenIfSingleChoice) &&
        context != null &&
        context.mounted) {
      appFileUrl = await showDialog(
        // ignore: use_build_context_synchronously
        context: context,
        builder: (BuildContext ctx) {
          return AppFilePicker(
            app: app,
            initVal: appFileUrl,
            archs: archs,
            pickAnyAsset: pickAnyAsset,
            apkAbis: apkAbis,
          );
        },
      );
    }
    getHost(String url) {
      if (url == 'placeholder') {
        return null;
      }
      var temp = Uri.parse(url).host.split('.');
      return temp.sublist(temp.length - 2).join('.');
    }

    // If the picked APK comes from an origin different from the source, get user confirmation (if context provided)
    if (appFileUrl != null &&
        ![
          getHost(app.url),
          'placeholder',
        ].contains(getHost(appFileUrl.value)) &&
        context != null) {
      if (!(settingsProvider.hideAPKOriginWarning) &&
          await showDialog(
                // ignore: use_build_context_synchronously
                context: context,
                builder: (BuildContext ctx) {
                  return APKOriginWarningDialog(
                    sourceUrl: app.url,
                    apkUrl: appFileUrl!.value,
                  );
                },
              ) !=
              true) {
        appFileUrl = null;
      }
    }
    return appFileUrl;
  }

  // Given a list of AppIds, uses stored info about the apps to download APKs and install them
  // If the APKs can be installed silently, they are
  // If no BuildContext is provided, apps that require user interaction are ignored
  // If user input is needed and the App is in the background, a notification is sent to get the user's attention
  // Returns an array of Ids for Apps that were successfully downloaded, regardless of installation result
  Future<List<String>> downloadAndInstallLatestApps(
    List<String> appIds,
    BuildContext? context, {
    NotificationsProvider? notificationsProvider,
    bool forceParallelDownloads = false,
    bool useExisting = true,
  }) async {
    for (var id in appIds) {
      registerDownloadCancellation(id);
    }
    final isBulk = appIds.length > 1;
    final startedIds = <String>{};
    final finishedIds = <String>{};
    if (isBulk) {
      _bulkCancelRequested = false;
      bulkUpdateTotal = appIds.length;
      bulkUpdateDone = 0;
      notifyListeners();
    }
    // Per-app completion is detected from downloadProgress transitions
    // (non-null while an app is working, back to null when it finishes or fails).
    void notifyAndTrack() {
      if (isBulk) {
        for (final id in appIds) {
          final p = apps[id]?.downloadProgress;
          if (p != null) {
            startedIds.add(id);
          } else if (startedIds.contains(id)) {
            finishedIds.add(id);
          }
        }
        if (finishedIds.length != bulkUpdateDone) {
          bulkUpdateDone = finishedIds.length;
        }
      }
      forceNotifyListeners();
    }

    try {
      final installedIds =
          await AppDownloadService.downloadAndInstallLatestApps(
            appIds: appIds,
            apps: apps,
            settingsProvider: settingsProvider,
            behaviorSettings: behaviorSettings,
            plusSettings: plusSettings,
            updateSettings: updateSettings,
            logs: logs,
            APKDir: apkDir,
            notifyListeners: notifyAndTrack,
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
            isCancelled: (appId) =>
                (isBulk && _bulkCancelRequested) ||
                (_downloadCancellations[appId]?.isCancelled ?? false),
          );
      if (context != null && installedIds.isNotEmpty) {
        AppHaptics.installSuccess();
      }
      return installedIds;
    } catch (errors) {
      if (context != null && context.mounted) {
        AppHaptics.failure();
        showError(errors, context);
        if (errors is MultiAppMultiError &&
            errors.successfulAppIds.isNotEmpty) {
          return errors.successfulAppIds;
        }
        return [];
      } else {
        rethrow;
      }
    } finally {
      for (var id in appIds) {
        clearDownloadCancellation(id);
      }
      if (isBulk) {
        _bulkCancelRequested = false;
        bulkUpdateTotal = 0;
        bulkUpdateDone = 0;
        if (!_disposed) notifyListeners();
      }
    }
  }

  Future<List<String>> downloadAppAssets(
    List<String> appIds,
    BuildContext context, {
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
        await checkUpdate(apps[id]!.app.id);
        if (apps[id] == null) throw ObtainiumError(tr('appNotFound'));
      }
      if (apps[id]!.app.apkUrls.isNotEmpty ||
          apps[id]!.app.otherAssetUrls.isNotEmpty) {
        MapEntry<String, String>? tempFileUrl = await confirmAppFileUrl(
          apps[id]!.app,
          context.mounted == true ? context : null,
          true,
          evenIfSingleChoice: true,
        );
        // The confirmAppFileUrl dialog above can stay open long enough for
        // the app to be removed/untracked elsewhere in the meantime (#227-class race).
        if (apps[id] == null) throw ObtainiumError(tr('appNotFound'));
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
          if (apps[id] == null) throw ObtainiumError(tr('appNotFound'));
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

    // Prepare to download+install Apps
    MultiAppMultiError errors = MultiAppMultiError();
    List<String> downloadedIds = [];

    Future<void> downloadFn(MapEntry<String, String> fileUrl, App app) async {
      try {
        String downloadPath = '${await getStorageRootPath()}/Download';
        await AppFileService.downloadFile(
          fileUrl.value,
          fileUrl.key,
          true,
          (double? progress) {
            notificationsProvider.notify(
              DownloadNotification(fileUrl.key, progress?.ceil() ?? 0),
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
        downloadedIds.add(fileUrl.key);
      } catch (e) {
        errors.add(fileUrl.key, e);
      } finally {
        notificationsProvider.cancel(DownloadNotification(fileUrl.key, 0).id);
      }
    }

    if (!forceParallelDownloads && !behaviorSettings.parallelDownloads) {
      for (var urlWithApp in filesToDownload) {
        await downloadFn(urlWithApp.key, urlWithApp.value);
      }
    } else {
      await _runWithConcurrencyLimit<MapEntry<MapEntry<String, String>, App>>(
        filesToDownload,
        settingsProvider.updateDownloadConcurrencyLimit,
        (urlWithApp) => downloadFn(urlWithApp.key, urlWithApp.value),
      );
    }
    if (errors.idsByErrorString.isNotEmpty) {
      throw errors;
    }
    return downloadedIds;
  }

  Future<Directory> getAppsDir() async {
    if (cachedAppsDir != null) return cachedAppsDir!;
    Directory appsDir = Directory(
      '${(await getAppStorageDir()).path}/app_data',
    );
    if (!appsDir.existsSync()) {
      // recursive: true — the parent external-storage dir can be transiently
      // missing on disk right after a storage clear/remount even though
      // path_provider still returns its path (#226).
      appsDir.createSync(recursive: true);
    }
    return cachedAppsDir = appsDir;
  }

  bool isVersionDetectionPossible(AppInMemory? app) {
    if (app?.app == null) {
      return false;
    }
    var source = SourceProvider().getSource(
      app!.app.url,
      overrideSource: app.app.overrideSource,
    );
    var naiveStandardVersionDetection =
        app.app.additionalSettings['naiveStandardVersionDetection'] == true ||
        source.naiveStandardVersionDetection;
    String? realInstalledVersion =
        app.app.additionalSettings['useVersionCodeAsOSVersion'] == true
        ? app.installedInfo?.versionCode.toString()
        : app.installedInfo?.versionName;
    bool isHTMLWithNoVersionDetection =
        (source.runtimeType == HTML().runtimeType &&
        (app.app.additionalSettings['versionExtractionRegEx'] as String?)
                ?.isNotEmpty !=
            true);
    bool isDirectAPKLink = source.runtimeType == DirectAPKLink().runtimeType;
    return app.app.additionalSettings['trackOnly'] != true &&
        app.app.additionalSettings['releaseDateAsVersion'] != true &&
        !isHTMLWithNoVersionDetection &&
        !isDirectAPKLink &&
        realInstalledVersion != null &&
        app.app.installedVersion != null &&
        (reconcileVersionDifferences(
                  realInstalledVersion,
                  app.app.installedVersion!,
                ) !=
                null ||
            naiveStandardVersionDetection);
  }

  // Given an App and it's on-device info...
  // Reconcile unexpected differences between its reported installed version, real installed version, and reported latest version
  App? getCorrectedInstallStatusAppIfPossible(
    App app,
    PackageInfo? installedInfo,
  ) {
    var modded = false;
    var trackOnly = app.additionalSettings['trackOnly'] == true;
    var versionDetectionIsStandard =
        app.additionalSettings['versionDetection'] == true;
    // Evaluated eagerly if the additionalSettings flag is set; otherwise
    // lazily inside the one branch that needs it, avoiding a SourceProvider
    // getSource() call (which calls _buildSources() for overrideSource apps)
    // on every save/load for apps that never hit that code path.
    final naiveExplicit =
        app.additionalSettings['naiveStandardVersionDetection'] == true;
    String? realInstalledVersion =
        app.additionalSettings['useVersionCodeAsOSVersion'] == true
        ? installedInfo?.versionCode.toString()
        : (installedInfo?.versionName?.trim().isNotEmpty == true
              ? installedInfo!.versionName
              : installedInfo?.versionCode.toString());
    // FIRST, COMPARE THE APP'S REPORTED AND REAL INSTALLED VERSIONS, WHERE ONE IS NULL
    if (shouldClearInstalledVersion(
      installedInfoMissing: installedInfo == null,
      trackOnly: trackOnly,
      isBackground: _isBg,
      versionDetectionIsStandard: versionDetectionIsStandard,
      installedVersion: app.installedVersion,
      latestVersion: app.latestVersion,
    )) {
      // App says it's installed but isn't really (and isn't track only) - set to not installed
      app.installedVersion = null;
      modded = true;
    } else if (realInstalledVersion != null && app.installedVersion == null) {
      // App says it's not installed but really is - set to installed and use real package versionName (or versionCode if chosen)
      app.installedVersion = realInstalledVersion;
      modded = true;
    }
    // SECOND, RECONCILE DIFFERENCES BETWEEN THE APP'S REPORTED AND REAL INSTALLED VERSIONS, WHERE NEITHER IS NULL
    if (realInstalledVersion != null &&
        realInstalledVersion != app.installedVersion &&
        versionDetectionIsStandard) {
      // App's reported version and real version don't match (and it uses standard version detection)
      // If they share a standard format (and are still different under it), update the reported version accordingly
      var correctedInstalledVersion = reconcileVersionDifferences(
        realInstalledVersion,
        app.installedVersion!,
      );
      if (correctedInstalledVersion?.key == false) {
        app.installedVersion = correctedInstalledVersion!.value;
        modded = true;
      } else if (naiveExplicit ||
          SourceProvider()
              .getSource(app.url, overrideSource: app.overrideSource)
              .naiveStandardVersionDetection) {
        app.installedVersion = realInstalledVersion;
        modded = true;
      }
    }
    // THIRD, RECONCILE THE APP'S REPORTED INSTALLED AND LATEST VERSIONS
    if (app.installedVersion != null &&
        AppUpdateService.areVersionsDifferent(
          app,
          app.installedVersion,
          app.latestVersion,
          // This is a "do the version strings mismatch at all" check for
          // format reconciliation, not an "is an update available" check
          ignoreOrdering: true,
        ) &&
        versionDetectionIsStandard) {
      // App's reported installed and latest versions don't match (and it uses standard version detection)
      // If they share a standard format, make sure the App's reported installed version uses that format
      var correctedInstalledVersion = reconcileVersionDifferences(
        app.installedVersion!,
        app.latestVersion,
      );
      if (correctedInstalledVersion?.key == true) {
        app.installedVersion = correctedInstalledVersion!.value;
        modded = true;
      }
    }
    // FOURTH, DISABLE VERSION DETECTION IF ENABLED AND THE REPORTED/REAL INSTALLED VERSIONS ARE NOT STANDARDIZED
    // Not in versionCode mode, where the formats differ on purpose
    // (upstream #3215).
    if (shouldDisableVersionDetection(
      installed: installedInfo != null,
      versionDetectionIsStandard: versionDetectionIsStandard,
      useVersionCodeAsOSVersion:
          app.additionalSettings['useVersionCodeAsOSVersion'] == true,
      versionDetectionPossible:
          installedInfo != null &&
          isVersionDetectionPossible(
            AppInMemory(app, null, installedInfo, null),
          ),
    )) {
      app.additionalSettings['versionDetection'] = false;
      app.installedVersion = app.latestVersion;
      logs.add('Could not reconcile version formats for: ${app.id}');
      modded = true;
    }
    // FIFTH, EVEN WITHOUT VERSION DETECTION, IF THE OS SAYS THE INSTALLED
    // BUILD IS THE LATEST VERSION, RECORD THAT — otherwise an app updated
    // outside the normal flow keeps prompting to update forever (issue #218)
    if (!versionDetectionIsStandard &&
        !trackOnly &&
        realInstalledVersion != null &&
        app.installedVersion != null &&
        app.installedVersion != app.latestVersion &&
        reconcileVersionDifferences(
              realInstalledVersion,
              app.latestVersion,
            )?.key ==
            true) {
      app.installedVersion = app.latestVersion;
      modded = true;
    }

    // SIXTH, TRACK FIRST INSTALL & UPDATE DATES FROM PACKAGE INFO
    if (installedInfo != null && !trackOnly) {
      if (installedInfo.firstInstallTime != null &&
          installedInfo.firstInstallTime! > 0) {
        final pkgFirst = DateTime.fromMillisecondsSinceEpoch(
          installedInfo.firstInstallTime!,
        );
        if (app.firstInstalledAt == null ||
            pkgFirst.isBefore(app.firstInstalledAt!)) {
          app.firstInstalledAt = pkgFirst;
          modded = true;
        }
      }
      if (installedInfo.lastUpdateTime != null &&
          installedInfo.lastUpdateTime! > 0) {
        final pkgUpdate = DateTime.fromMillisecondsSinceEpoch(
          installedInfo.lastUpdateTime!,
        );
        if (app.lastInstalledAt == null ||
            pkgUpdate.isAfter(app.lastInstalledAt!)) {
          app.lastInstalledAt = pkgUpdate;
          modded = true;
        }
      }
      if (app.installHistory.isEmpty && app.installedVersion != null) {
        app.installHistory.add(
          InstallHistoryEntry(
            version: app.installedVersion!,
            timestamp:
                app.lastInstalledAt ?? app.firstInstalledAt ?? DateTime.now(),
            installerMethod: 'OS/System',
            versionCode: installedInfo.versionCode,
          ),
        );
        modded = true;
      }
    }

    return modded ? app : null;
  }

  // Thin wrappers over version_utils. These used to be private copies whose
  // match step compared raw substrings without normalizeVersion, so an OS
  // version "1.7.3-p15" never matched a tag "v1.7.3-p15" and the FIFTH step
  // in getCorrectedInstallStatusAppIfPossible could not record the real
  // install (self entry stuck on an old pseudo-version, "update available").
  MapEntry<bool, String>? reconcileVersionDifferences(
    String templateVersion,
    String comparisonVersion,
  ) => version_utils.reconcileVersionDifferences(
    templateVersion,
    comparisonVersion,
  );

  bool doStringsMatchUnderRegEx(String pattern, String value1, String value2) =>
      version_utils.doStringsMatchUnderRegEx(pattern, value1, value2);

  Future<void> loadApps({String? singleId}) async {
    // Serialize concurrent loadApps() calls without busy-waiting.
    final completer = appsLoadingCompleter;
    if (completer != null) {
      await completer.future;
      // If a full load was requested, or the single app is now loaded, return
      if (singleId == null || apps.containsKey(singleId)) {
        return;
      }
      return loadApps(singleId: singleId);
    }
    appsLoadingCompleter = Completer<void>();
    loadingApps = true;
    _notifyUiOnly();
    try {
      await _loadAppsPhase1(singleId);
    } finally {
      // Phase 1 complete — release the lock so the UI can render the list
      // immediately, then run the slow PackageManager reconciliation phase
      // in the background without blocking the frame.
      loadingApps = false;
      _lastLoadCompleted = DateTime.now();
      appsLoadingCompleter?.complete();
      appsLoadingCompleter = null;
      notifyListeners();
    }
    // Phase 2 runs detached so the app list is immediately interactive.
    unawaited(_installStateLoad = _loadAppsPhase2(singleId));
  }

  Future<void>? _installStateLoad;

  /// [loadApps], then waits until installed versions are known too. For the
  /// background check, which has no UI to keep responsive and decides what to
  /// update from the installed versions.
  Future<void> loadAppsWithInstallState() async {
    await loadApps();
    await _installStateLoad;
  }

  /// Resume after >30 s in the background: app data only changes on disk if
  /// another isolate (background update task) or an import wrote it, so
  /// compare the per-app files' signature first and only refresh installed
  /// package info (phase 2) when it is unchanged.
  Future<void> _refreshOnResume() async {
    final known = _lastAppsDirSignature;
    if (known != null) {
      try {
        final current = await AppsCacheIndex.dirSignature(
          (await getAppsDir()).path,
        );
        if (current == known && appsLoadingCompleter == null) {
          _lastLoadCompleted = DateTime.now();
          await _loadAppsPhase2(null);
          return;
        }
      } catch (_) {}
    }
    await loadApps();
  }

  /// Phase 1: read app JSON files from disk and populate the in-memory map.
  ///
  /// This is intentionally fast (~10–50 ms) — no PackageManager IPC here.
  /// It preserves any already-loaded [installedInfo] and [icon] so that a
  /// foreground-triggered reload (e.g. returning from background) doesn't
  /// temporarily wipe installed status from the list while phase 2 runs.
  static const _quarantineSuffix = '.unsupported';

  /// Apps whose source no longer resolves (source removed/renamed, override
  /// pointing at a source missing from this build) used to be deleted along
  /// with their APKs. Set them aside instead so they come back by themselves
  /// once the source exists again ([_restoreQuarantinedApps]).
  Future<void> _quarantineUnsupportedApps(List<String> appIds) async {
    final appsDir = await getAppsDir();
    for (final id in appIds) {
      try {
        final file = File('${appsDir.path}/$id.json');
        if (await file.exists()) {
          await file.rename('${file.path}$_quarantineSuffix');
        }
      } catch (e) {
        logs.add('Could not set aside unsupported app $id: $e');
      }
      apps.remove(id);
    }
    notifyListeners();
    unawaited(_saveAppsCacheIndex(appsDir.path));
  }

  /// Renames set-aside apps whose source resolves again back to `<id>.json`
  /// and returns them so the caller can show them right away.
  Future<List<App>> _restoreQuarantinedApps(
    Directory appsDir,
    SourceProvider sp,
  ) async {
    final restored = <App>[];
    try {
      await for (final entity in appsDir.list()) {
        if (entity is! File) continue;
        // Leftovers of interrupted saves (process killed between write and
        // rename); recent ones may belong to a save still in flight.
        if (entity.path.endsWith('.tmp')) {
          try {
            final age = DateTime.now().difference(await entity.lastModified());
            if (age > const Duration(minutes: 10)) await entity.delete();
          } catch (_) {}
          continue;
        }
        if (!entity.path.endsWith('.json$_quarantineSuffix')) continue;
        try {
          final app = App.fromJson(jsonDecode(await entity.readAsString()));
          sp.getSource(app.url, overrideSource: app.overrideSource);
          await entity.rename(
            entity.path.substring(
              0,
              entity.path.length - _quarantineSuffix.length,
            ),
          );
          restored.add(app);
          logs.add('Restored previously unsupported app ${app.id}');
        } catch (_) {
          // Source still unavailable; leave it set aside.
        }
      }
    } catch (_) {}
    return restored;
  }

  /// Adds apps brought back by [_restoreQuarantinedApps] to the in-memory list
  /// (with their installed info) and refreshes the index, so they show up now
  /// instead of only after the next full scan.
  Future<void> _addRestoredApps(List<App> restored, String appsDirPath) async {
    if (restored.isEmpty) return;
    final sp = SourceProvider();
    for (final app in restored) {
      if (apps.containsKey(app.id)) continue;
      String? sourceType;
      try {
        sourceType = sp
            .getSource(app.url, overrideSource: app.overrideSource)
            .sourceIdentifier;
      } catch (_) {}
      PackageInfo? info;
      try {
        info = await getInstalledInfo(app.id);
      } catch (_) {}
      apps[app.id] = AppInMemory(
        getCorrectedInstallStatusAppIfPossible(app, info) ?? app,
        null,
        info,
        _iconMemoryCache[app.id],
        sourceType: sourceType,
      );
    }
    unawaited(_saveAppsCacheIndex(appsDirPath));
  }

  Future<void> _loadAppsPhase1(String? singleId) async {
    final sp = SourceProvider();
    final List<List<String>> errors = [];
    final appsDir = await getAppsDir();
    final iconsDir =
        _iconsCacheDir ??
        (await AppFileService.initAppDirectories())['iconsCacheDir']!;

    int preloadedIcons = 0;

    // Reading + JSON-decoding hundreds of files (or the aggregated index) is
    // pure I/O, so it runs off the UI isolate. The index is only used when it
    // still matches the per-app files on disk ([AppsCacheIndex.scanSync]).
    final scan = await AppsCacheIndex.scan(
      appsDir.path,
      singleId: singleId,
      clearDirty: !_isBg,
    );
    for (final line in scan.logs) {
      logs.add(line);
    }
    if (singleId == null && scan.signature != null) {
      _lastAppsDirSignature = scan.signature;
    }

    for (final raw in scan.apps) {
      App app;
      try {
        app = App.fromJson(raw);
      } catch (err) {
        logs.add('Skipped unreadable app data: $err', level: LogLevel.warning);
        continue;
      }
      if (!isValidAppId(app.id)) {
        logs.add(
          'Skipped app data with unsafe ID: ${app.id}',
          level: LogLevel.warning,
        );
        continue;
      }
      String? sourceType;
      try {
        sourceType = sp
            .getSource(app.url, overrideSource: app.overrideSource)
            .sourceIdentifier;
      } catch (e) {
        // Same as before the index existed: unresolvable sources found by a
        // per-app scan are set aside; index entries are kept as they are.
        if (!scan.fromCache) {
          errors.add([app.id, app.finalName, e.toString()]);
          continue;
        }
      }
      Uint8List? iconBytes = apps[app.id]?.icon ?? _iconMemoryCache[app.id];
      if (iconBytes == null && (singleId != null || preloadedIcons < 48)) {
        final iconFile = File('${iconsDir.path}/${app.id}.png');
        if (iconFile.existsSync()) {
          preloadedIcons++;
          try {
            iconBytes = iconFile.readAsBytesSync();
            _putIconMemory(
              app.id,
              iconBytes,
              maxEntries: plusSettings.plusMaxIconMemoryEntries,
            );
          } catch (_) {}
        }
      }
      apps.update(
        app.id,
        (value) => AppInMemory(
          app,
          value.downloadProgress,
          value.installedInfo,
          value.icon ?? iconBytes,
          download: value.download,
          sourceType: sourceType,
        ),
        ifAbsent: () =>
            AppInMemory(app, null, null, iconBytes, sourceType: sourceType),
      );
    }

    if (singleId == null && !scan.fromCache && apps.isNotEmpty) {
      unawaited(_saveAppsCacheIndex(appsDir.path));
    }

    if (errors.isNotEmpty) {
      await _quarantineUnsupportedApps(errors.map((e) => e[0]).toList());
      NotificationsProvider().notify(
        AppsRemovedNotification(errors.map((e) => [e[1], e[2]]).toList()),
      );
    }
  }

  /// Signature of the per-app files as of the last full phase-1 load; lets a
  /// resume skip re-reading app data when nothing changed on disk.
  String? _lastAppsDirSignature;

  final AppsCacheWriter _appsCacheWriter = AppsCacheWriter();

  /// Schedules a (debounced, serialised) rewrite of `apps_cache.json` from
  /// the current in-memory apps. Only the foreground provider writes it; the
  /// background-update provider's per-app writes make the index stale, which
  /// the loader detects ([AppsCacheIndex.scanSync]).
  Future<void> _saveAppsCacheIndex(String appsDirPath) {
    if (_isBg || _disposed) return Future.value();
    return _appsCacheWriter.schedule(
      appsDirPath,
      () => [for (final aim in apps.values.toList()) aim.app.toJson()],
    );
  }

  /// Phase 2: query PackageManager for all installed packages, then reconcile
  /// each tracked app's install status and update the in-memory list.
  ///
  /// Runs detached from [loadApps] so the UI is already showing the app list
  /// before this potentially slow (~1–5 s) IPC call completes.
  Future<void> _loadAppsPhase2(String? singleId) async {
    List<List<String>> errors = [];
    List<String> removedAppIds = [];
    List<App> corrections = [];
    try {
      // AppInstallService.getAllInstalledInfo() uses lightweight flags (no
      // signing certs) and has its own 15 s timeout with error logging.
      final installedAppsData = await getAllInstalledInfo();
      // A real device always reports at least its system packages, so an
      // empty result means the query timed out or failed. Reconciling against
      // it would clear every app's install state (and delete apps when
      // removeOnExternalUninstall is on), so leave state untouched instead.
      if (installedAppsData.isEmpty && apps.isNotEmpty) {
        logs.add(
          'Installed-package query returned nothing; skipping install-state reconciliation',
          level: LogLevel.warning,
        );
        notifyListeners();
        return;
      }
      final Map<String, PackageInfo> installedAppsMap = {
        for (var i in installedAppsData)
          if (i.packageName != null) i.packageName!: i,
      };

      // Work over a snapshot of current IDs so concurrent edits don't race.
      final appIds = apps.keys.toList();
      for (final appId in appIds) {
        // Skip apps that were added/removed while phase 2 was running.
        if (singleId != null && appId != singleId) continue;
        final aim = apps[appId];
        if (aim == null) continue;
        var app = aim.app;
        PackageInfo? installedInfo = installedAppsMap[appId];
        if (installedInfo == null) {
          for (final alias in AppConstants.getAliasesFor(appId)) {
            if (installedAppsMap.containsKey(alias)) {
              installedInfo = installedAppsMap[alias];
              break;
            }
          }
        }
        // The bulk list can be incomplete (a truncated Binder transaction),
        // so confirm a recorded install with a per-app lookup before
        // treating it as uninstalled (upstream #3215).
        if (installedInfo == null &&
            app.installedVersion != null &&
            app.additionalSettings['trackOnly'] != true) {
          installedInfo = await getInstalledInfo(appId);
          if (!apps.containsKey(appId)) continue;
          app = apps[appId]!.app;
        }
        final moddedApp = getCorrectedInstallStatusAppIfPossible(
          app,
          installedInfo,
        );
        if (moddedApp != null) {
          app = moddedApp;
          if (moddedApp.installedVersion == null) {
            removedAppIds.add(moddedApp.id);
          }
          corrections.add(moddedApp);
        }
        apps.update(
          appId,
          (value) => AppInMemory(
            app,
            value.downloadProgress,
            installedInfo,
            value.icon,
            download: value.download,
            sourceType: value.sourceType,
          ),
          ifAbsent: () => AppInMemory(
            app,
            null,
            installedInfo,
            null,
            sourceType: aim.sourceType,
          ),
        );
      }
    } catch (e) {
      logs.add('Phase-2 reconciliation error: $e', level: LogLevel.error);
    }

    // Start fetching missing icons now, ahead of the (possibly slow) save and
    // restore steps below, so icons past the first screen don't wait on them.
    // A concurrency limit keeps the fetches from flooding the UI thread with
    // notifications; apps about to be removed are left out.
    final doomedIds = {...removedAppIds, ...errors.map((e) => e[0])};
    final missingIconIds = [
      for (final id in apps.keys)
        if (apps[id]?.icon == null && !doomedIds.contains(id)) id,
    ];
    if (missingIconIds.isNotEmpty) {
      unawaited(
        _runWithConcurrencyLimit(missingIconIds, 4, (id) => updateAppIcon(id)),
      );
    }

    // Persist any corrections so they aren't recomputed on the next load.
    if (corrections.isNotEmpty) {
      try {
        await saveApps(
          corrections,
          attemptToCorrectInstallStatus: false,
          reuseInstalledInfo: true,
        );
      } catch (e) {
        logs.add(
          'Failed to persist phase-2 corrections: $e',
          level: LogLevel.warning,
        );
      }
    }

    if (errors.isNotEmpty) {
      await _quarantineUnsupportedApps(errors.map((e) => e[0]).toList());
      NotificationsProvider().notify(
        AppsRemovedNotification(errors.map((e) => [e[1], e[2]]).toList()),
      );
    }
    // Delete externally uninstalled apps if configured.
    if (removedAppIds.isNotEmpty &&
        behaviorSettings.removeOnExternalUninstall) {
      await removeApps(removedAppIds);
    }
    // Restore quarantined apps in the background off the critical launch path
    try {
      final sp = SourceProvider();
      final appsDir = await getAppsDir();
      final restored = await _restoreQuarantinedApps(appsDir, sp);
      await _addRestoredApps(restored, appsDir.path);
    } catch (_) {}

    notifyListeners();
  }

  final Set<String> _failedIconAppIds = {};
  final Set<String> _pendingIconFetches = {};

  /// Fast in-memory L1 cache of decoded app icon bytes to eliminate repeated
  /// filesystem stat/read overhead when navigating between app cards (<0.1ms).
  static final Map<String, Uint8List> _iconMemoryCache = {};
  static const int _maxIconMemoryEntries = 500;

  /// Number of active icon textures cached in RAM.
  static int get iconMemoryCacheCount => _iconMemoryCache.length;

  static void _putIconMemory(
    String appId,
    Uint8List bytes, {
    int maxEntries = _maxIconMemoryEntries,
  }) {
    if (_iconMemoryCache.length >= maxEntries) {
      _iconMemoryCache.remove(_iconMemoryCache.keys.first);
    }
    _iconMemoryCache[appId] = bytes;
  }

  /// Clears the in-memory icon cache.
  static void clearIconMemoryCache() {
    _iconMemoryCache.clear();
  }

  Future<void> updateAppIcon(String? appId, {bool ignoreCache = false}) async {
    if (appId == null) return;
    if (_failedIconAppIds.contains(appId) && !ignoreCache) return;
    if (_pendingIconFetches.contains(appId)) return;
    if (apps[appId]?.icon != null && !ignoreCache) return;

    if (!ignoreCache && _iconMemoryCache.containsKey(appId)) {
      final cachedBytes = _iconMemoryCache[appId]!;
      final currentApp = apps[appId];
      if (currentApp != null && currentApp.icon == null) {
        apps.update(
          currentApp.app.id,
          (value) => AppInMemory(
            currentApp.app,
            value.downloadProgress,
            value.installedInfo,
            cachedBytes,
            download: value.download,
            sourceType: value.sourceType,
          ),
          ifAbsent: () => AppInMemory(
            currentApp.app,
            null,
            currentApp.installedInfo,
            cachedBytes,
            sourceType: currentApp.sourceType,
          ),
        );
        _scheduleIconBatchNotification(appId);
        return;
      }
    } else if (ignoreCache) {
      _iconMemoryCache.remove(appId);
    }

    _pendingIconFetches.add(appId);
    try {
      var cachedIcon = File('${iconsCacheDir.path}/$appId.png');
      // An icon only changes when its app is updated, so the cached PNG is
      // stale once the package was updated after it was written (#3306).
      final cacheStat = ignoreCache ? null : await cachedIcon.stat();
      final cacheExists =
          cacheStat != null && cacheStat.type != FileSystemEntityType.notFound;
      var alreadyCached = isIconCacheUsable(
        ignoreCache: ignoreCache,
        cacheExists: cacheExists,
        cacheModified: cacheExists ? cacheStat.modified : null,
        packageLastUpdateTime: apps[appId]?.installedInfo?.lastUpdateTime,
      );
      Uint8List? icon;
      if (alreadyCached) {
        try {
          icon = await cachedIcon.readAsBytes();
        } catch (e) {
          // The cache file can vanish between the exists check above
          // and this read (concurrent cache clear / low-storage cleanup) —
          // fall back to re-fetching from the installed package (#235).
          alreadyCached = false;
          LogsProvider().add('Failed to read cached icon for $appId: $e');
        }
      }
      if (icon == null) {
        try {
          final batch = await AppInstallService.getLabelsAndIcons([appId]);
          icon = batch[appId]?.icon;
        } catch (_) {}
      }
      try {
        icon ??= await apps[appId]?.installedInfo?.applicationInfo
            ?.getAppIcon();
      } catch (e) {
        LogsProvider().add('Failed to load live icon for $appId: $e');
      }
      if (icon != null && !alreadyCached) {
        try {
          if (!await iconsCacheDir.exists()) {
            await iconsCacheDir.create(recursive: true);
          }
          await cachedIcon.writeAsBytes(icon.toList());
        } catch (e) {
          LogsProvider().add('Failed to write cached icon for $appId: $e');
        }
      }
      if (icon != null) {
        _putIconMemory(appId, icon);
        final currentApp = apps[appId];
        if (currentApp == null) return;
        apps.update(
          currentApp.app.id,
          (value) => AppInMemory(
            currentApp.app,
            value.downloadProgress,
            value.installedInfo,
            icon,
            download: value.download,
            sourceType: value.sourceType,
          ),
          ifAbsent: () => AppInMemory(
            currentApp.app,
            null,
            currentApp.installedInfo,
            icon,
            sourceType: currentApp.sourceType,
          ),
        );
        _scheduleIconBatchNotification(appId);
      } else if (apps[appId]?.installedInfo != null) {
        // Only a real attempt counts as a failure. A tile can ask before the
        // phase-2 package scan has filled installedInfo; marking that as
        // failed made phase 2's retry skip the app, leaving the placeholder
        // icon for the whole session.
        _failedIconAppIds.add(appId);
      }
    } finally {
      _pendingIconFetches.remove(appId);
    }
  }

  Timer? _iconBatchTimer;

  final Map<String, ValueNotifier<AppInMemory?>> _iconNotifiers = {};

  /// The latest in-memory state of [appId], fired when its icon arrives.
  /// Tiles listen to this for their icon instead of rebuilding the whole page.
  ValueListenable<AppInMemory?> iconListenable(String appId) => _iconNotifiers
      .putIfAbsent(appId, () => ValueNotifier<AppInMemory?>(apps[appId]));

  /// Keeps the per-tile notifiers in step with [apps] after any change (an
  /// app replaced, reinstalled, removed), and forgets removed apps.
  void _syncIconNotifiers() {
    _iconNotifiers.removeWhere((id, n) {
      final current = apps[id];
      // Not disposed: a tile that is animating out may still listen to it.
      if (current == null) return true;
      n.value = current;
      return false;
    });
  }

  // Each icon load finishes in its own event-loop turn. The tile showing it
  // is updated directly; everything else that reads icons (detail page,
  // search, widgets) gets one page-wide notification once the burst settles,
  // instead of a full-page rebuild every few hundred ms while ~160 icons load.
  void _scheduleIconBatchNotification([String? appId]) {
    if (appId != null) _iconNotifiers[appId]?.value = apps[appId];
    _iconBatchTimer?.cancel();
    _iconBatchTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!_disposed) _notifyUiOnly();
    });
  }

  PackageInfo? _findInBulkInstalledMap(
    Map<String, PackageInfo> map,
    String appId,
  ) {
    for (final alias in AppConstants.getAliasesFor(appId)) {
      if (map.containsKey(alias)) return map[alias];
    }
    return null;
  }

  int _saveTmpCounter = 0;

  Future<void> saveApps(
    List<App> apps, {
    bool attemptToCorrectInstallStatus = true,
    bool onlyIfExists = true,
    bool reuseInstalledInfo = false,
    bool throttleNotify = false,
  }) async {
    // Resolve the apps directory once instead of once per app in Future.wait.
    final appsDirPath = (await getAppsDir()).path;
    if (_isBg) {
      // The foreground's apps_cache.json may now hold older copies of these
      // apps; make it rescan instead of trusting it (AppsCacheIndex docs).
      try {
        AppsCacheIndex.markDirtySync(appsDirPath);
      } catch (_) {}
    }
    // When not reusing cached info for a batch, one bulk query is faster than
    // N individual getInstalledInfo() Binder IPC calls inside Future.wait.
    Map<String, PackageInfo>? bulkInstalledMap;
    if (!reuseInstalledInfo && apps.length > 1) {
      final all = await getAllInstalledInfo();
      // Empty means the bulk query failed; fall back to per-app lookups
      // rather than treating every app as uninstalled.
      if (all.isNotEmpty) {
        bulkInstalledMap = {
          for (final p in all)
            if (p.packageName != null) p.packageName!: p,
        };
      }
    }
    await Future.wait(
      apps.map((a) async {
        var app = a.deepCopy();
        final bool canReuse =
            reuseInstalledInfo && this.apps.containsKey(app.id);
        PackageInfo? info = canReuse
            ? this.apps[app.id]!.installedInfo
            : bulkInstalledMap != null
            ? (bulkInstalledMap[app.id] ??
                  _findInBulkInstalledMap(bulkInstalledMap, app.id))
            : await getInstalledInfo(app.id);
        Uint8List? icon = canReuse ? this.apps[app.id]!.icon : null;
        if (!canReuse && info != null) {
          final details = await AppInstallService.getLabelAndIcon(info);
          icon = details.icon;
          final label = details.label;
          if (label != null && label.isNotEmpty) app.name = label;
        }
        if (attemptToCorrectInstallStatus) {
          app = getCorrectedInstallStatusAppIfPossible(app, info) ?? app;
        }
        if (!isValidAppId(app.id)) {
          AppLogger.warn(
            'Refusing to write app JSON with unsafe ID: ${app.id}',
          );
          throw ObtainiumError(tr('invalidInput'));
        }
        if (!onlyIfExists || this.apps.containsKey(app.id)) {
          String filePath = '$appsDirPath/${app.id}.json';
          // Unique tmp name so concurrent saves of one app can't clobber
          // each other's tmp file.
          final tmpFile = File('$filePath.${_saveTmpCounter++}.tmp');
          try {
            await tmpFile.writeAsString(
              safeJsonEncode(app.toJson()),
              flush: true,
            );
            await tmpFile.rename(filePath);
            if (_isBg) {
              // Again after the write: a foreground scan that ran while this
              // save awaited package info deleted the earlier marker and may
              // have read the old file.
              try {
                AppsCacheIndex.markDirtySync(appsDirPath);
              } catch (_) {}
            }
          } catch (_) {
            try {
              await tmpFile.delete();
            } catch (_) {}
            rethrow;
          }
        }
        try {
          this.apps.update(
            app.id,
            // Preserve download (ValueListenableBuilder subscriptions) and
            // sourceType (expensive to recompute; loadApps re-sets it if the
            // URL actually changes).
            (value) => AppInMemory(
              app,
              null,
              info,
              icon,
              download: value.download,
              sourceType: value.sourceType,
            ),
            ifAbsent: onlyIfExists
                ? null
                : () => AppInMemory(app, null, info, icon),
          );
        } catch (e) {
          if (e is! ArgumentError || e.name != 'key') {
            rethrow;
          }
        }
      }),
    );
    if (throttleNotify) {
      _throttledNotify();
    } else {
      notifyListeners();
    }
    scheduleAutoExport();
    unawaited(_saveAppsCacheIndex(appsDirPath));
  }

  Timer? _throttledNotifyTimer;
  bool _throttledNeedsFull = false;

  /// At most one notify per interval during a batch update check. It saved
  /// and notified once per app (plus two spinner ticks), so every check
  /// re-filtered, re-sorted and rebuilt the whole app list (#330). [full]
  /// marks that app data changed, not just spinner state.
  void _throttledNotify({bool full = true}) {
    _throttledNeedsFull |= full;
    if (_throttledNotifyTimer?.isActive ?? false) return;
    _throttledNotifyTimer = Timer(const Duration(milliseconds: 600), () {
      final needsFull = _throttledNeedsFull;
      _throttledNeedsFull = false;
      if (_disposed) return;
      needsFull ? notifyListeners() : _notifyUiOnly();
    });
  }

  Future<void> removeApps(List<String> appIds) async {
    var apkFiles = apkDir.listSync();
    final appsDirPath = (await getAppsDir()).path;
    try {
      await Future.wait(
        appIds.map((appId) async {
          if (!isValidAppId(appId)) {
            AppLogger.warn(
              'Refusing to delete files for unsafe app ID: $appId',
            );
            apps.remove(appId);
            return;
          }
          try {
            File file = File('$appsDirPath/$appId.json');
            if (file.existsSync()) {
              deleteFile(file);
            }
            await Future.wait(
              apkFiles
                  .where(
                    (element) =>
                        element.path.split('/').last.startsWith('$appId-'),
                  )
                  .map(
                    (element) => element
                        .delete(recursive: true)
                        .then<void>((_) {})
                        .catchError((_) {}),
                  ),
            );
          } finally {
            // Drop from memory even if file cleanup failed, so UI stays in
            // sync with what the user removed.
            apps.remove(appId);
          }
        }),
      );
    } finally {
      OfflineService().clearAppsFromRetryQueue(appIds, updateSettings);
      if (appIds.isNotEmpty) {
        notifyListeners();
        scheduleAutoExport();
        unawaited(_saveAppsCacheIndex(appsDirPath));
      }
    }
  }

  Future<bool> removeAppsWithModal(BuildContext context, List<App> apps) async {
    var showUninstallOption = apps
        .where(
          (a) =>
              a.installedVersion != null &&
              a.additionalSettings['trackOnly'] != true,
        )
        .isNotEmpty;
    var values = await showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return GeneratedFormModal(
          primaryActionColour: Theme.of(context).colorScheme.error,
          title: plural('removeAppQuestion', apps.length),
          items: !showUninstallOption
              ? []
              : [
                  [
                    GeneratedFormSwitch(
                      'rmAppEntry',
                      label: tr('removeFromObtainium'),
                      defaultValue: true,
                    ),
                  ],
                  [
                    GeneratedFormSwitch(
                      'uninstallApp',
                      label: tr('uninstallFromDevice'),
                    ),
                  ],
                ],
          initValid: true,
        );
      },
    );
    if (values != null) {
      bool uninstall = values['uninstallApp'] == true && showUninstallOption;
      bool remove = values['rmAppEntry'] == true || !showUninstallOption;
      if (uninstall) {
        for (var i = 0; i < apps.length; i++) {
          if (apps[i].installedVersion != null) {
            uninstallApp(apps[i].id);
            apps[i].installedVersion = null;
          }
        }
        await saveApps(apps, attemptToCorrectInstallStatus: false);
      }
      if (remove) {
        final removed = apps.map((a) => a.deepCopy()).toList();
        await removeApps(apps.map((e) => e.id).toList());
        // Undo restores tracking (not an uninstall); APKs re-download.
        if (context.mounted && behaviorSettings.enableUndoForAppRemoval) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(tr('appsRemoved')),
                duration: const Duration(seconds: 6),
                action: SnackBarAction(
                  label: tr('undo'),
                  onPressed: () => saveApps(removed, onlyIfExists: false),
                ),
              ),
            );
        }
      }
      return uninstall || remove;
    }
    return false;
  }

  Future<void> openAppSettings(String appId) async {
    final AndroidIntent intent = AndroidIntent(
      action: 'action_application_details_settings',
      data: 'package:$appId',
    );
    await intent.launch();
  }

  void addMissingCategories(ViewSettingsProvider viewSettings) {
    var cats = viewSettings.categories;
    apps.forEach((key, value) {
      for (var c in value.app.categories) {
        if (!cats.containsKey(c)) {
          cats[c] = generateRandomLightColor().value;
        }
      }
    });
    viewSettings.setCategories(cats, appsProvider: this);
  }

  /// Sets the persisted `disabled` flag on every tracked app in [appIds]
  /// (unknown IDs are ignored). Disabled apps are skipped by update checks.
  Future<void> setAppsDisabled(Iterable<String> appIds, bool disabled) async {
    final current = appIds
        .map((id) => apps[id]?.app)
        .whereType<App>()
        .where((a) => a.disabled != disabled)
        .toList();
    if (current.isEmpty) return;
    await saveApps(current.map((a) => a.copyWith(disabled: disabled)).toList());
  }

  /// Flips the `disabled` flag of one app; returns the new state.
  Future<bool> toggleAppDisabled(String appId) async {
    final app = apps[appId]?.app;
    if (app == null) return false;
    final next = !app.disabled;
    await setAppsDisabled([appId], next);
    return next;
  }

  Future<App?> checkUpdate(String appId, {bool ignoreCache = false}) async {
    // apps[appId] can go missing if the app was removed/untracked while
    // this check was queued (e.g. the detail page's own auto-check racing a
    // removal elsewhere) (#227).
    final App? currentApp = apps[appId]?.app;
    if (currentApp == null) {
      return null;
    }
    // Spinner state only: _notifyUiOnly avoids invalidating the apps memo,
    // which made every per-app tick re-filter/sort the whole list (#330).
    checkingUpdateIds.add(appId);
    _notifyUiOnly();
    try {
      final App? newApp = await fetchUpdateWithHandshakeRetry(
        appId,
        includeDisabled: true,
      ).timeout(_updateCheckTimeout);
      if (newApp == null) return null;
      // Reuse cached PackageInfo/icon: installed version doesn't change during
      // a sync, and re-querying it per app is an expensive platform-channel
      // call. loadApps() and the FGBG refresh keep the cached info fresh.
      await saveApps([newApp], reuseInstalledInfo: true);
      return AppUpdateService.isNewlyFoundUpdate(currentApp, newApp)
          ? newApp
          : null;
    } finally {
      checkingUpdateIds.remove(appId);
      _notifyUiOnly();
    }
  }

  /// Resolves the hosts the next update check will talk to, so DNS lookups
  /// (slow on a cold radio) are done by the time the check starts. Plain
  /// lookups only: no request is sent, so nothing counts against a rate limit.
  void prewarmUpdateHosts() {
    final hosts = <String>{};
    for (final aim in apps.values) {
      if (aim.app.disabled) continue;
      final host = Uri.tryParse(aim.app.url)?.host.toLowerCase();
      if (host == null || host.isEmpty) continue;
      hosts.add(host);
      if (host == 'github.com') hosts.add('api.github.com');
    }
    for (final host in hosts) {
      unawaited(
        InternetAddress.lookup(
          host,
        ).timeout(const Duration(seconds: 5)).then((_) {}, onError: (_) {}),
      );
    }
  }

  /// A source that stalls mid-response must not hold a worker slot (and the
  /// whole check) forever.
  static const Duration _updateCheckTimeout = Duration(seconds: 90);

  /// Most checks sent to one host at a time, whatever the overall concurrency
  /// setting. Keeps big lists (often mostly GitHub) from bursting one host and
  /// lets apps on other hosts proceed meanwhile.
  static const int _maxUpdateChecksPerHost = 4;

  /// How often a batch check persists finished results. Saving per app made
  /// every check rewrite and re-render the list.
  static const Duration _updateCheckSaveInterval = Duration(seconds: 3);

  /// Returns the IDs of apps that update checks cover (not disabled, not in a
  /// category excluded from checks), least recently checked first.
  List<String> getAppsSortedByUpdateCheckTime({
    DateTime? ignoreAppsCheckedAfter,
    bool onlyCheckInstalledOrTrackOnlyApps = false,
    bool checkSystemDisabledApps = true,
  }) {
    final excludedCategories = settingsProvider.categoriesExcludedFromChecks;
    List<String> appIds = apps.values
        .where((app) => !app.app.disabled)
        .where((app) => checkSystemDisabledApps || !app.isSystemDisabled)
        .where(
          (app) =>
              excludedCategories.isEmpty ||
              !app.app.categories.any(excludedCategories.contains),
        )
        .where(
          (app) =>
              app.app.lastUpdateCheck == null ||
              ignoreAppsCheckedAfter == null ||
              app.app.lastUpdateCheck!.isBefore(ignoreAppsCheckedAfter),
        )
        .where((app) {
          if (!onlyCheckInstalledOrTrackOnlyApps) {
            return true;
          } else {
            return app.app.installedVersion != null ||
                app.app.additionalSettings['trackOnly'] == true;
          }
        })
        .map((e) => e.app.id)
        .toList();
    appIds.sort(
      (a, b) =>
          (apps[a]!.app.lastUpdateCheck ??
                  DateTime.fromMicrosecondsSinceEpoch(0))
              .compareTo(
                apps[b]!.app.lastUpdateCheck ??
                    DateTime.fromMicrosecondsSinceEpoch(0),
              ),
    );
    return appIds;
  }

  /// Re-reads installed package info so the system-disabled state is current
  /// before filtering (it can change while Obtainium is in the foreground).
  Future<void> refreshInstalledInfoForChecks({
    Future<List<PackageInfo>> Function()? fetchInstalledInfo,
  }) async {
    try {
      final installed = await (fetchInstalledInfo ?? getAllInstalledInfo)();
      final Map<String, PackageInfo> installedMap = {
        for (final info in installed)
          if (info.packageName != null) info.packageName!: info,
      };
      for (final entry in apps.entries.toList()) {
        final fresh = installedMap[entry.key];
        if (fresh != null) {
          apps[entry.key] = entry.value.copyWith(installedInfo: fresh);
        }
      }
    } catch (e) {
      AppLogger.warn('Failed to refresh installed package info: $e');
    }
  }

  Future<List<App>> checkUpdates({
    DateTime? ignoreAppsCheckedAfter,
    bool throwErrorsForRetry = false,
    List<String>? specificIds,
    UpdateSettingsProvider? usp,
  }) async {
    UpdateSettingsProvider updateSettings = usp ?? this.updateSettings;
    List<App> updates = [];
    MultiAppMultiError errors = MultiAppMultiError();
    if (!gettingUpdates) {
      gettingUpdates = true;
      final cancellation = updateCheckCancellation = CancellationToken();
      refreshFound.value = 0;
      notify();
      // Finished results waiting for the next periodic save.
      final List<App> fetched = [];
      // Real failures and rate limits still advance the app's check time so
      // background runs don't retry them every 15 minutes; they become due
      // again after one full update interval. Value: whether the failure
      // counts toward the Update Health failed-checks threshold.
      final Map<String, bool> failedIds = {};
      try {
        if (specificIds == null && !updateSettings.checkSystemDisabledApps) {
          await refreshInstalledInfoForChecks();
        }
        List<String> appIds = getAppsSortedByUpdateCheckTime(
          ignoreAppsCheckedAfter: ignoreAppsCheckedAfter,
          onlyCheckInstalledOrTrackOnlyApps:
              updateSettings.onlyCheckInstalledOrTrackOnlyApps,
          checkSystemDisabledApps:
              specificIds != null || updateSettings.checkSystemDisabledApps,
        );
        if (specificIds != null) {
          final wanted = specificIds.toSet();
          appIds = appIds.where(wanted.contains).toList();
        }

        final int totalToProcess = appIds.length;
        int completedCount = 0;
        refreshTotal.value = totalToProcess;
        refreshProgress.value = totalToProcess > 0 ? 0.0 : null;

        // Trigger dispenser ban warning if enabled and a large query (exceeding custom threshold) is run
        try {
          final SharedPreferences prefs = await SharedPreferences.getInstance();
          final bool enableBanWarnings =
              prefs.safeBool('plusEnableBanWarnings') ?? false;
          final int threshold = prefs.safeInt('plusBanWarningThreshold') ?? 5;
          if (enableBanWarnings && appIds.length > threshold) {
            NotificationsProvider().notify(
              DispenserBanWarningNotification(appIds.length),
            );
          }
        } catch (_) {}

        // Group by source so sources that support it (APKMirror) can fetch
        // shared data once for the whole batch instead of once per app.
        final sourceProvider = SourceProvider();
        final prefetchGroups = <AppSource, List<App>>{};
        final hostOf = <String, String>{};
        for (final appId in appIds) {
          final app = apps[appId]?.app;
          if (app == null) continue;
          hostOf[appId] = Uri.tryParse(app.url)?.host.toLowerCase() ?? '';
          try {
            final source = sourceProvider.getSource(
              app.url,
              overrideSource: app.overrideSource,
            );
            prefetchGroups.putIfAbsent(source, () => []).add(app);
          } on ObtainiumError {
            // The per-app check surfaces unsupported URLs.
          }
        }
        await Future.wait(
          prefetchGroups.entries.map((group) async {
            try {
              await group.key.prefetchUpdateInfo(group.value);
            } catch (e) {
              AppLogger.info('Update prefetch failed: $e');
            }
          }),
        );

        final queue = KeyedWorkQueue<String>(
          appIds,
          (id) => hostOf[id] ?? '',
          perKeyLimit: _maxUpdateChecksPerHost,
        );
        var lastSaveTime = DateTime.now();

        Future<void> checkOne(String appId) async {
          final currentApp = apps[appId]?.app;
          if (currentApp == null) return;
          checkingUpdateIds.add(appId);
          _throttledNotify(full: false);
          try {
            final newApp = await fetchUpdateWithHandshakeRetry(
              appId,
            ).timeout(_updateCheckTimeout);
            if (newApp == null) return;
            AppLogger.trace(
              'Update check for ${currentApp.name}: '
              'installed ${currentApp.installedVersion ?? '-'}, '
              'latest ${newApp.latestVersion}',
            );
            fetched.add(newApp);
            if (AppUpdateService.isNewlyFoundUpdate(currentApp, newApp)) {
              updates.add(newApp);
              refreshFound.value = updates.length;
            }
          } catch (e) {
            if ((e is RateLimitError || e is SocketException) &&
                throwErrorsForRetry) {
              // The caller retries the whole run later; stop spending
              // requests on the rest of this one.
              queue.clear();
              rethrow;
            }
            if (e is RepositoryRenamedError) {
              await updatePendingRepoRename(appId, e.newUrl);
            } else {
              errors.add(appId, e, appName: apps[appId]?.name);
              // Network blips leave the check time alone so the next run (and
              // the offline retry queue) picks the app up again.
              final counts = shouldCountFailedCheck(e);
              if (counts || e is RateLimitError) failedIds[appId] = counts;
            }
          } finally {
            checkingUpdateIds.remove(appId);
            _throttledNotify(full: false);
          }
        }

        Future<void> worker() async {
          while (!cancellation.isCancelled) {
            final appId = await queue.take();
            if (appId == null) return;
            if (cancellation.isCancelled) {
              queue.done(appId);
              return;
            }
            try {
              await checkOne(appId);
            } finally {
              queue.done(appId);
              completedCount++;
              refreshProgress.value = completedCount / totalToProcess;
            }
            if (fetched.isNotEmpty &&
                DateTime.now().difference(lastSaveTime) >=
                    _updateCheckSaveInterval) {
              final batch = List<App>.from(fetched);
              fetched.clear();
              lastSaveTime = DateTime.now();
              await saveApps(
                batch,
                reuseInstalledInfo: true,
                throttleNotify: true,
              );
            }
            // Yield so synchronous HTML/JSON parsing across many apps can't
            // starve frame rendering (ANRs on lower-end devices).
            await Future<void>.delayed(Duration.zero);
          }
        }

        if (appIds.isNotEmpty) {
          final workers = settingsProvider.updateCheckConcurrencyLimit.clamp(
            1,
            appIds.length,
          );
          await Future.wait(List.generate(workers, (_) => worker()));
        }
      } finally {
        try {
          if (fetched.isNotEmpty) {
            await saveApps(fetched, reuseInstalledInfo: true);
          }
          final now = DateTime.now();
          final failedApps = [
            for (final entry in failedIds.entries)
              if (apps[entry.key]?.app case final app?)
                app.copyWith(
                  lastUpdateCheck: now,
                  consecutiveFailedChecks: entry.value
                      ? app.consecutiveFailedChecks + 1
                      : app.consecutiveFailedChecks,
                ),
          ];
          if (failedApps.isNotEmpty) {
            await saveApps(
              failedApps,
              attemptToCorrectInstallStatus: false,
              reuseInstalledInfo: true,
            );
          }
        } finally {
          gettingUpdates = false;
          updateCheckCancellation = null;
          refreshProgress.value = null;
          refreshTotal.value = 0;
          checkingUpdateIds.clear();
          notify();
        }
      }
    }
    if (errors.idsByErrorString.isNotEmpty) {
      var res = <String, dynamic>{};
      res['errors'] = errors;
      res['updates'] = updates;
      throw res;
    }
    return updates;
  }

  List<String> findExistingUpdates({
    bool installedOnly = false,
    bool nonInstalledOnly = false,
    bool includeAmbiguous = true,
  }) {
    return AppUpdateService.findExistingUpdates(
      apps,
      installedOnly: installedOnly,
      nonInstalledOnly: nonInstalledOnly,
      includeAmbiguous: includeAmbiguous,
    );
  }

  int _appsRevision = 0;
  int get appsRevision => _appsRevision;

  ({Set<String> updates, List<String> newInstalls})? _cachedPendingUpdates;

  /// Single-pass: returns pending installed-app updates as a [Set] (O(1) lookup)
  /// and not-yet-installed apps as a [List]. Avoids two separate O(n) passes.
  /// Memoized until apps collection changes to eliminate regex re-evaluation during builds.
  ({Set<String> updates, List<String> newInstalls}) findAllPendingUpdates() =>
      _cachedPendingUpdates ??= AppUpdateService.findAllPendingUpdates(apps);

  Map<String, dynamic> generateExportJSON({
    List<String>? appIds,
    int? overrideExportSettings,
  }) {
    Map<String, dynamic> finalExport = {};
    int shouldExportSettings = behaviorSettings.exportSettings;
    if (overrideExportSettings != null) {
      shouldExportSettings = overrideExportSettings;
    }
    finalExport['apps'] = apps.values
        .where((e) {
          if (appIds == null) {
            return true;
          } else {
            return appIds.contains(e.app.id);
          }
        })
        .map((e) {
          final json = e.app.toJson();
          final additionalSettings = e.app.additionalSettings;
          if (shouldExportSettings < 2 &&
              additionalSettings.keys.any((k) => k.endsWith('-creds'))) {
            // Per-app credentials (a token for a custom GitHub/GitLab host)
            // live in the app's own settings, not prefs, so strip them here
            // too when the export is not meant to include secrets.
            json['additionalSettings'] = safeJsonEncode(
              Map<String, dynamic>.of(additionalSettings)
                ..removeWhere((k, _) => k.endsWith('-creds')),
            );
          }
          return json;
        })
        .toList();
    if (shouldExportSettings > 0) {
      var settingsValueKeys = settingsProvider.prefs?.getKeys().toSet();
      if (shouldExportSettings < 2) {
        settingsValueKeys?.removeWhere((k) => k.endsWith('-creds'));
      }
      final settingsExport = Map<String, Object?>.fromEntries(
        (settingsValueKeys
                ?.map((key) => MapEntry(key, settingsProvider.prefs?.get(key)))
                .toList()) ??
            [],
      );
      // Credentials live in secure storage, not prefs; include them only for
      // the "export including credentials" level.
      if (shouldExportSettings >= 2) {
        for (final k in SettingsProvider.secureKeys) {
          final v = settingsProvider.getSettingString(k);
          if (v != null) settingsExport[k] = v;
        }
      }
      finalExport['settings'] = settingsExport;
    }
    return finalExport;
  }

  Future<String?> export({
    bool pickOnly = false,
    isAuto = false,
    BehaviorSettingsProvider? bsp,
  }) async {
    BehaviorSettingsProvider behaviorSettings = bsp ?? this.behaviorSettings;
    var exportDir = await behaviorSettings.getExportDir();
    var oldAutoFiles = <saf.DocumentFile>[];
    if (isAuto) {
      if (behaviorSettings.autoExportOnChanges != true) {
        return null;
      }
      if (exportDir == null) {
        return null;
      }
      // Old auto backups are deleted only after the new one is written.
      try {
        oldAutoFiles = await saf
            .listFiles(exportDir, columns: [saf.DocumentFileColumn.id])
            .where((f) => f.uri.pathSegments.last.endsWith('-auto.json'))
            .toList();
      } catch (_) {}
    }
    if (exportDir == null || pickOnly) {
      await behaviorSettings.pickExportDir();
      exportDir = await behaviorSettings.getExportDir();
    }
    if (exportDir == null) {
      return null;
    }
    String? returnPath;
    if (!pickOnly) {
      var encoder = safeJsonEncoderWithIndent("    ");
      Map<String, dynamic> finalExport = generateExportJSON();
      var result = await saf.createFile(
        exportDir,
        displayName:
            '${tr('obtainiumExportHyphenatedLowercase')}-${DateTime.now().toIso8601String().replaceAll(':', '-')}${isAuto ? '-auto' : ''}.json',
        mimeType: 'application/json',
        bytes: Uint8List.fromList(
          utf8.encode(
            await _maybeEncryptExport(
              encoder.convert(sanitizeJsonValue(finalExport)),
            ),
          ),
        ),
      );
      if (result == null) {
        throw ObtainiumError(tr('unexpectedError'));
      }
      for (final f in oldAutoFiles) {
        if (f.uri == result.uri) continue;
        try {
          await saf.delete(f.uri);
        } catch (_) {}
      }
      returnPath = exportDir.pathSegments
          .join('/')
          .replaceFirst('tree/primary:', '/');
    }
    return returnPath;
  }

  /// Encrypts an export when backup encryption is on (password kept in
  /// secure storage when the setting was enabled, so auto-exports work too).
  Future<String> _maybeEncryptExport(String json) async {
    if (!plusSettings.backupEncryptionEnabled) return json;
    final password = await BackupCrypto.storedPassword();
    if (password == null || password.isEmpty) {
      // Enabled before the toggle asked for a password (it used to do
      // nothing): switch it off so the UI no longer claims encryption.
      AppLogger.warn('Backup encryption had no password; turning it off');
      plusSettings.backupEncryptionEnabled = false;
      return json;
    }
    return BackupCrypto.encrypt(json, password);
  }

  Future<MapEntry<List<App>, bool>> import(String appsJSON) async {
    var decodedJSON = jsonDecode(appsJSON);
    var newFormat = decodedJSON is! List;
    List<App> importedApps =
        ((newFormat ? decodedJSON['apps'] : decodedJSON) as List<dynamic>)
            .map((e) => App.fromJson(e))
            .toList();
    await waitForAppsToLoad();
    for (App a in importedApps) {
      var installedInfo = await getInstalledInfo(a.id);
      a.installedVersion =
          a.additionalSettings['useVersionCodeAsOSVersion'] == true
          ? installedInfo?.versionCode.toString()
          : installedInfo?.versionName;
    }
    await saveApps(importedApps, onlyIfExists: false);
    notifyListeners();
    if (newFormat && decodedJSON['settings'] != null) {
      var settingsMap = decodedJSON['settings'] as Map<String, Object?>;
      final pending = <Future<dynamic>>[];
      settingsMap.forEach((key, value) {
        if (value == null) return;
        if (SettingsProvider.secureKeys.contains(key)) {
          // Secure-storage keys must not be written to plain prefs.
          if (value is String) settingsProvider.setSettingString(key, value);
          return;
        }
        try {
          if (value is int) {
            pending.add(settingsProvider.prefs!.setInt(key, value));
          } else if (value is double) {
            pending.add(settingsProvider.prefs!.setDouble(key, value));
          } else if (value is bool) {
            pending.add(settingsProvider.prefs!.setBool(key, value));
          } else if (value is List) {
            pending.add(
              settingsProvider.prefs!.setStringList(
                key,
                value.map((e) => e.toString()).toList(),
              ),
            );
          } else if (value is String) {
            pending.add(settingsProvider.prefs!.setString(key, value));
          }
        } catch (e) {
          AppLogger.error(e, message: 'Skipped invalid imported setting $key');
        }
      });
      await Future.wait(pending);
      // Drop stale cached values so imported settings take effect now.
      plusSettings.clearCache();
    }
    return MapEntry<List<App>, bool>(
      importedApps,
      newFormat && decodedJSON['settings'] != null,
    );
  }

  @override
  void dispose() {
    if (NotificationsProvider.onDownloadCancelRequested == cancelDownload) {
      NotificationsProvider.onDownloadCancelRequested = null;
    }
    for (final token in _downloadCancellations.values) {
      token.cancel();
    }
    _downloadCancellations.clear();
    _throttledNotifyTimer?.cancel();
    // Write the latest index now rather than dropping a debounced write.
    if (!_isBg) unawaited(_appsCacheWriter.flush());
    _disposed = true;
    foregroundSubscription?.cancel();
    _autoExportDebounce?.cancel();
    _iconBatchTimer?.cancel();
    _widgetUpdateDebounce?.cancel();
    _eventSubscription?.cancel();
    refreshProgress.dispose();
    refreshTotal.dispose();
    refreshFound.dispose();
    super.dispose();
  }

  Future<List<List<String>>> addAppsByURL(
    List<String> urls, {
    AppSource? sourceOverride,
  }) async {
    final List<dynamic> results = await SourceProvider().getAppsByURLNaive(
      urls,
      alreadyAddedUrls: apps.values.map((e) => e.app.url).toSet(),
      sourceOverride: sourceOverride,
    );
    final List<App> pps = results[0];
    final Map<String, dynamic> errorsMap = results[1];
    // One batched save: per-app saves each re-queried PackageManager,
    // rebuilt the list and rewrote apps_cache.json (O(N²) on big imports).
    final toAdd = <String, App>{};
    for (var app in pps) {
      if (apps.containsKey(app.id) || toAdd.containsKey(app.id)) {
        errorsMap.addAll({
          app.id:
              '${tr('appAlreadyAdded')}: '
              '${apps[app.id]?.app.name ?? toAdd[app.id]?.name ?? app.id}',
        });
      } else {
        toAdd[app.id] = app;
      }
    }
    // Chunked so a large import doesn't queue hundreds of icon/label
    // platform calls (main-thread PNG encodes) at once.
    final newApps = toAdd.values.toList();
    for (var i = 0; i < newApps.length; i += 25) {
      await saveApps(
        newApps.sublist(i, (i + 25).clamp(0, newApps.length)),
        onlyIfExists: false,
      );
    }
    final List<List<String>> errors = errorsMap.keys
        .map((e) => [e, errorsMap[e].toString()])
        .toList();
    return errors;
  }

  /// Notify listeners without bumping [appsRevision] or invalidating the
  /// pending-update cache.  Use this for high-frequency, non-structural
  /// changes that don't affect filter/sort order (selection state, icon loads,
  /// loadingApps flag).  All other callers should use [notifyListeners].
  void _notifyUiOnly() => super.notifyListeners();

  @override
  void notifyListeners() {
    _appsRevision++;
    _cachedPendingUpdates = null;
    _syncIconNotifiers();
    super.notifyListeners();
    // Debounce: coalesce rapid bursts (download progress, icon loads) into a
    // single widget update 500 ms after the last notification settles.
    _widgetUpdateDebounce?.cancel();
    _widgetUpdateDebounce = Timer(
      const Duration(milliseconds: 500),
      _updateWidgetData,
    );
  }

  Future<void> _updateWidgetData() async {
    try {
      final count = findAllPendingUpdates().updates.length;
      await HomeWidget.saveWidgetData<int>('pending_updates_count', count);
      await HomeWidget.updateWidget(androidName: 'HomeWidgetProvider');
    } catch (e) {
      // Ignore widget update errors
    }
  }

  void forceNotifyListeners() => notifyListeners();

  Future<void> _runWithConcurrencyLimit<T>(
    List<T> items,
    int limit,
    Future<void> Function(T) action,
  ) async {
    if (items.isEmpty) return;
    // 0 would run nothing and a negative count throws; both can come from a
    // restored/imported settings file.
    limit = limit.clamp(1, items.length);
    int index = 0;
    Future<void> worker() async {
      while (index < items.length) {
        final current = index;
        index++;
        if (current >= items.length) break;
        await action(items[current]);
        // Yield to the event loop so the UI can process frames between checks.
        // Without this, synchronous HTML/JSON parsing across many apps starves
        // the main thread and triggers ANR on lower-end devices.
        await Future.delayed(Duration.zero);
      }
    }

    final actualLimit = limit < items.length ? limit : items.length;
    final workers = List.generate(actualLimit, (_) => worker());
    await Future.wait(workers);
  }
}

class AppFilePicker extends StatefulWidget {
  const AppFilePicker({
    super.key,
    required this.app,
    this.initVal,
    this.archs,
    this.pickAnyAsset = false,
    this.apkAbis = const {},
  });

  final App app;
  final MapEntry<String, String>? initVal;
  final List<String>? archs;
  final bool pickAnyAsset;

  /// Supported ABIs per APK URL, when the source provides them. An empty
  /// list marks a universal APK.
  final Map<String, List<String>> apkAbis;

  @override
  State<AppFilePicker> createState() => _AppFilePickerState();
}

class _AppFilePickerState extends State<AppFilePicker> {
  MapEntry<String, String>? fileUrl;

  @override
  Widget build(BuildContext context) {
    fileUrl ??= widget.initVal;
    var urlsToSelectFrom = widget.app.apkUrls;
    if (widget.pickAnyAsset) {
      urlsToSelectFrom = [...urlsToSelectFrom, ...widget.app.otherAssetUrls];
    }
    return GlassDialog(
      title: widget.pickAnyAsset
          ? tr('selectX', args: [lowerCaseIfEnglish(tr('releaseAsset'))])
          : tr('pickAnAPK'),
      icon: widget.pickAnyAsset
          ? Icons.file_present_rounded
          : Icons.android_rounded,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          urlsToSelectFrom.length > 1
              ? Text(
                  tr('appHasMoreThanOnePackage', args: [widget.app.finalName]),
                )
              : const SizedBox.shrink(),
          const SizedBox(height: 16),
          ...urlsToSelectFrom.map(
            (u) => RadioListTile<String>(
              title: Text(u.key),
              subtitle: switch (widget.apkAbis[u.value]) {
                null => null,
                final abis when abis.isEmpty => Text(tr('universalApk')),
                final abis => Text(
                  tr('apkAbi', args: [list2FriendlyString(abis)]),
                ),
              },
              value: u.value,
              groupValue: fileUrl!.value,
              onChanged: (String? val) {
                setState(() {
                  fileUrl = urlsToSelectFrom.where((e) => e.value == val).first;
                });
              },
            ),
          ),
          if (widget.archs != null) const SizedBox(height: 16),
          if (widget.archs != null)
            Text(
              widget.archs!.length == 1
                  ? tr('deviceSupportsXArch', args: [widget.archs![0]])
                  : tr('deviceSupportsFollowingArchs') +
                        list2FriendlyString(
                          widget.archs!.map((e) => '\'$e\'').toList(),
                        ),
              style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 12),
            ),
        ],
      ),
      actions: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () {
              Navigator.of(context).pop(null);
            },
            child: Text(tr('cancel')),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () {
              AppHaptics.selectionClick();
              Navigator.of(context).pop(fileUrl);
            },
            child: Text(tr('continue')),
          ),
        ),
      ],
    );
  }
}

class APKOriginWarningDialog extends StatefulWidget {
  const APKOriginWarningDialog({
    super.key,
    required this.sourceUrl,
    required this.apkUrl,
  });

  final String sourceUrl;
  final String apkUrl;

  @override
  State<APKOriginWarningDialog> createState() => _APKOriginWarningDialogState();
}

class _APKOriginWarningDialogState extends State<APKOriginWarningDialog> {
  @override
  Widget build(BuildContext context) {
    return GlassDialog(
      title: tr('warning'),
      icon: Icons.warning_amber_rounded,
      content: Text(
        tr(
          'sourceIsXButPackageFromYPrompt',
          args: [
            Uri.parse(widget.sourceUrl).host,
            Uri.parse(widget.apkUrl).host,
          ],
        ),
      ),
      actions: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () {
              Navigator.of(context).pop(null);
            },
            child: Text(tr('cancel')),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () {
              AppHaptics.selectionClick();
              Navigator.of(context).pop(true);
            },
            child: Text(tr('continue')),
          ),
        ),
      ],
    );
  }
}

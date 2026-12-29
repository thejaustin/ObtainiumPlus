import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:obtainium/utils/app_utils.dart';
import 'package:obtainium/utils/min_update_age.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:crypto/crypto.dart';
import 'package:http/http.dart';
import 'package:obtainium/models/app.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:obtainium/utils/string_compare.dart';
import 'package:obtainium/components/generated_form_model.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/core/logging/app_logger.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/github_etag_cache.dart';
import 'package:obtainium/models/app_source_helpers.dart';
import 'package:obtainium/models/release_note.dart';
import 'package:obtainium/utils/string_utils.dart';
import 'package:obtainium/utils/update_health.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:obtainium/utils/version_utils.dart';

DateTime? newestAssetDateFromRelease(dynamic release) {
  if (release is! Map) return null;
  final allAssets = release['assets'] as List<dynamic>?;
  final filteredAssets = release['filteredAssets'] as List<dynamic>?;
  final assets = filteredAssets?.isNotEmpty == true
      ? filteredAssets
      : allAssets;
  final dates = assets
      ?.map((asset) {
        final updated = asset?['updated_at'] ?? asset?['created_at'];
        return updated is String ? DateTime.tryParse(updated) : null;
      })
      .whereType<DateTime>()
      .toList();
  if (dates == null || dates.isEmpty) return null;
  dates.sort((a, b) => b.compareTo(a));
  return dates.first;
}

bool isReleaseExcluded(
  dynamic release, {
  required bool includePrereleases,
  required bool includeDrafts,
}) =>
    (!includePrereleases && release['prerelease'] == true) ||
    (!includeDrafts && release['draft'] == true);

class GitHub extends AppSource {
  static const int _fallbackCacheSeconds = 3600;

  /// When the GitHub API last reported an exhausted quota, keyed by whether
  /// the request was authenticated (anonymous and token quotas are separate).
  /// While set, release lookups skip the API and go straight to the Atom
  /// feed, so a large update check doesn't spend one doomed request per app.
  static final Map<bool, DateTime> _apiBlockedUntil = {};

  static int? _apiBlockedMinutes(bool authenticated) {
    final until = _apiBlockedUntil[authenticated];
    if (until == null) return null;
    final remaining = until.difference(DateTime.now());
    if (remaining.isNegative) {
      _apiBlockedUntil.remove(authenticated);
      return null;
    }
    return (remaining.inSeconds / 60).ceil().clamp(1, 9999);
  }

  GitHub({bool hostChanged = false}) {
    name = 'GitHub';
    hosts = ['github.com'];
    appIdInferIsOptional = true;
    showReleaseDateAsVersionToggle = true;
    this.hostChanged = hostChanged;
    allowIncludeZips = true;
    allowIncludeTarballs = true;
    canSearch = true;
  }

  @override
  List<GeneratedFormItem> get sourceConfigSettingFormItems => [
    GeneratedFormTextField(
      'github-creds',
      label: tr('githubPATLabel'),
      password: true,
      required: false,
      helpUrl:
          'https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens#creating-a-fine-grained-personal-access-token',
    ),
    GeneratedFormTextField(
      'GHReqPrefix',
      label: tr('GHReqPrefix'),
      hint: 'gh-proxy.com',
      required: false,
      additionalValidators: [
        (value) {
          try {
            if (value != null && Uri.parse(value).scheme.isNotEmpty) {
              throw true;
            }
            if (value != null) {
              Uri.parse('https://$value/api.github.com');
            }
          } catch (e) {
            return tr('invalidInput');
          }
          return null;
        },
      ],
      helpUrl: 'https://github.com/sky22333/hubproxy',
    ),
    GeneratedFormSwitch(
      'checkRepoRename',
      label: tr('repoRenamedCheck'),
      value: false,
    ),
  ];

  @override
  List<List<GeneratedFormItem>>
  get additionalSourceAppSpecificSettingFormItems => [
    [
      GeneratedFormSwitch(
        'includePrereleases',
        label: tr('includePrereleases'),
        value: false,
      ),
    ],
    [
      GeneratedFormSwitch(
        'includeDrafts',
        label: tr('includeDrafts'),
        value: false,
      ),
    ],
    AppSource.fallbackToOlderReleasesFormItem,
    [
      GeneratedFormTextField(
        'filterReleaseTitlesByRegEx',
        label: tr('filterReleaseTitlesByRegEx'),
        required: false,
        additionalValidators: [
          (value) {
            return regExValidator(value);
          },
        ],
      ),
    ],
    [
      GeneratedFormSwitch(
        'invertReleaseTitlesFilter',
        label: '${tr('invertRegEx')} (${tr('filterReleaseTitlesByRegEx')})',
        value: false,
      ),
    ],
    [
      GeneratedFormTextField(
        'filterReleaseNotesByRegEx',
        label: tr('filterReleaseNotesByRegEx'),
        required: false,
        additionalValidators: [
          (value) {
            return regExValidator(value);
          },
        ],
      ),
    ],
    [
      GeneratedFormSwitch(
        'invertReleaseNotesFilter',
        label: '${tr('invertRegEx')} (${tr('filterReleaseNotesByRegEx')})',
        value: false,
      ),
    ],
    [GeneratedFormSwitch('verifyLatestTag', label: tr('verifyLatestTag'))],
    [
      GeneratedFormDropdown(
        'sortMethodChoice',
        [
          MapEntry('date', tr('releaseDate')),
          MapEntry('smartname', tr('smartname')),
          MapEntry('none', tr('none')),
          MapEntry(
            'smartname-datefallback',
            '${tr('smartname')} x ${tr('releaseDate')}',
          ),
          MapEntry('name', tr('name')),
        ],
        label: tr('sortMethod'),
        value: 'date',
      ),
    ],
    [
      GeneratedFormSwitch(
        'useLatestAssetDateAsReleaseDate',
        label: tr('useLatestAssetDateAsReleaseDate'),
        value: false,
      ),
    ],
    [
      GeneratedFormSwitch(
        'releaseTitleAsVersion',
        label: tr('releaseTitleAsVersion'),
        value: false,
      ),
    ],
  ];

  @override
  List<GeneratedFormItem> get searchQuerySettingFormItems => [
    GeneratedFormTextField(
      'minStarCount',
      label: tr('minStarCount'),
      value: '0',
      additionalValidators: [
        (value) {
          try {
            int.parse(value ?? '0');
          } catch (e) {
            return tr('invalidInput');
          }
          return null;
        },
      ],
    ),
  ];

  @override
  Future<String?> tryInferringAppId(
    String standardUrl, {
    Map<String, dynamic> additionalSettings = const {},
  }) async {
    const possibleBuildGradleLocations = [
      '/app/build.gradle',
      '/app/build.gradle.kts',
      'android/app/build.gradle',
      'android/app/build.gradle.kts',
      'manager/build.gradle',
      'manager/build.gradle.kts',
      'src/app/build.gradle',
    ];
    for (var path in possibleBuildGradleLocations) {
      try {
        final res = await sourceRequest(
          '${await convertStandardUrlToAPIUrl(standardUrl, additionalSettings)}/contents/$path',
          additionalSettings,
        );
        if (res.statusCode == 200) {
          try {
            final body = jsonDecode(res.body);
            final trimmedLines = utf8
                .decode(
                  base64.decode(
                    body['content'].toString().split('\n').join(''),
                  ),
                )
                .split('\n')
                .map((e) => e.trim());
            final appIdRegex = RegExp(
              r'applicationId\s*=?\s*["\x27]([^"\x27]+)["\x27]',
            );
            var appIds = <String>[];
            for (final line in trimmedLines) {
              final m = appIdRegex.firstMatch(line);
              if (m != null && m.group(1) != null) {
                appIds.add(m.group(1)!);
              }
            }
            appIds = appIds
                .map((appId) {
                  if (appId.startsWith('\${') && appId.endsWith('}')) {
                    final varName = appId.substring(2, appId.length - 1);
                    final varLine = trimmedLines
                        .where(
                          (l) =>
                              l.startsWith('def $varName') ||
                              l.startsWith('val $varName'),
                        )
                        .firstOrNull;
                    if (varLine == null) return '';
                    final parts = varLine.split(
                      varLine.contains('"') ? '"' : '\'',
                    );
                    appId = parts.length > 1 ? parts[1] : '';
                  }
                  return appId;
                })
                .where((appId) => appId.isNotEmpty && appId.contains('.'))
                .toList();
            if (appIds.isNotEmpty) {
              return appIds.first;
            }
          } catch (err) {
            AppLogger.info(
              'Error parsing build.gradle from ${res.request?.url.toString() ?? standardUrl}: ${err.toString()}',
            );
          }
        }
      } catch (err) {
        AppLogger.info(
          'Failed to extract ID from build.gradle or APK: ${err.toString()}',
        );
      }
    }
    return null;
  }

  @override
  String sourceSpecificStandardizeURL(
    String url, {
    bool forSelection = false,
  }) => standardizeUrlWithRegex(
    url,
    subdomainPrefix: r'(www\.)?',
    pathPattern: r'/[^/]+/[^/]+',
  );

  /// The API, plus the Atom feed and expanded-asset pages the no-quota
  /// fallback reads: those answer conditional requests with a cheap 304 too.
  @visibleForTesting
  static bool isEtagCacheableForTest(String url) => _isEtagCacheable(url);

  static bool _isEtagCacheable(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.host == 'api.github.com') return true;
    return uri.host == 'github.com' &&
        (uri.path.endsWith('/releases.atom') ||
            uri.path.contains('/releases/expanded_assets/'));
  }

  /// API GETs go through [GitHubEtagCache]: unchanged resources come back
  /// as a bodyless 304 that is answered from the cache.
  @override
  Future<Response> sourceRequest(
    String url,
    Map<String, dynamic> additionalSettings, {
    bool followRedirects = true,
    Object? postBody,
    Map<String, String>? extraHeaders,
  }) async {
    if (postBody != null || !_isEtagCacheable(url)) {
      return super.sourceRequest(
        url,
        additionalSettings,
        followRedirects: followRedirects,
        postBody: postBody,
        extraHeaders: extraHeaders,
      );
    }
    final cache = GitHubEtagCache.instance;
    final cached = await cache.lookup(url);
    final response = await super.sourceRequest(
      url,
      additionalSettings,
      followRedirects: followRedirects,
      extraHeaders: {
        ...?extraHeaders,
        if (cached != null) HttpHeaders.ifNoneMatchHeader: cached.etag,
      },
    );
    _noteQuota(response);
    return cache.resolve(url, response, cached);
  }

  /// Quota left at or below this switches release lookups to the Atom feed
  /// before GitHub starts refusing requests.
  static const int _quotaReserve = 3;

  /// Reads the rate-limit headers of an API response and, when the quota is
  /// nearly gone, blocks the API (as an actual 403 would) until it resets.
  @visibleForTesting
  static void noteQuotaForTest(Response res) => _noteQuota(res);

  @visibleForTesting
  static int? apiBlockedMinutesForTest(bool authenticated) =>
      _apiBlockedMinutes(authenticated);

  @visibleForTesting
  static void clearApiBlockForTest() => _apiBlockedUntil.clear();

  @visibleForTesting
  static Future<bool> repoProbeDueForTest(String url) => _repoProbeDue(url);

  static void _noteQuota(Response res) {
    final request = res.request;
    if (request?.url.host != 'api.github.com') return;
    final remaining = int.tryParse(res.headers['x-ratelimit-remaining'] ?? '');
    final reset = int.tryParse(res.headers['x-ratelimit-reset'] ?? '');
    if (remaining == null || reset == null || remaining > _quotaReserve) {
      return;
    }
    final authenticated = request!.headers.keys.any(
      (k) => k.toLowerCase() == HttpHeaders.authorizationHeader,
    );
    _apiBlockedUntil[authenticated] = DateTime.fromMillisecondsSinceEpoch(
      reset * 1000,
    );
  }

  static const Duration _unchangedMaxAge = Duration(hours: 24);
  static const String _atomStatePrefsKey = 'ghAtomState';

  /// Atom ETags seen by [unchangedSinceLastCheck], waiting to be stored once
  /// the full check that follows succeeds (so a release published in between
  /// is never skipped).
  static final Map<String, String> _pendingAtomEtags = {};

  static String _settingsHash(Map<String, dynamic> settings) =>
      sha1.convert(utf8.encode(safeJsonEncode(settings))).toString();

  @visibleForTesting
  static Future<Response> Function(String url, Map<String, String> headers)?
  atomRequestOverride;

  Future<Response> _rawRequest(
    String url,
    Map<String, dynamic> additionalSettings,
    Map<String, String> extraHeaders,
  ) => atomRequestOverride != null
      ? atomRequestOverride!(url, extraHeaders)
      : super.sourceRequest(
          url,
          additionalSettings,
          extraHeaders: extraHeaders,
        );

  /// A 304 for the repo's release feed means nothing was published or edited
  /// since the last full check, which costs neither API quota nor the asset
  /// page. Falls through to a full check whenever that could hide something:
  /// no stored state, changed settings, a failed last check, a minimum update
  /// age (a held release becomes eligible while the feed stays identical), or
  /// a state older than a day (assets can be attached to a release after its
  /// feed entry last changed).
  @override
  Future<bool> unchangedSinceLastCheck(App app) async {
    try {
      final uri = Uri.tryParse(app.url);
      if (uri == null ||
          uri.host != hosts[0] ||
          uri.pathSegments.length < 2 ||
          app.consecutiveFailedChecks != 0 ||
          app.latestVersion.isEmpty) {
        return false;
      }
      final settings = Map<String, dynamic>.from(app.additionalSettings)
        ..['skipAuth'] = true;
      if (await effectiveMinUpdateAgeDays(settings) > 0) return false;
      final atomUrl =
          'https://github.com/${uri.pathSegments[0]}/${uri.pathSegments[1]}'
          '/releases.atom';
      final prefs = await SharedPreferences.getInstance();
      final state = _atomState(prefs)[app.url];
      final now = DateTime.now().millisecondsSinceEpoch;
      final canSkip =
          state != null &&
          state['hash'] == _settingsHash(app.additionalSettings) &&
          state['etag'] is String &&
          state['at'] is int &&
          now >= (state['at'] as int) &&
          now - (state['at'] as int) < _unchangedMaxAge.inMilliseconds;
      final res = await _rawRequest(atomUrl, settings, {
        if (canSkip) HttpHeaders.ifNoneMatchHeader: state['etag'] as String,
      }).timeout(const Duration(seconds: 15));
      if (res.statusCode == 304) return canSkip;
      final etag = res.headers['etag'];
      if (res.statusCode == 200 && etag != null && etag.isNotEmpty) {
        _pendingAtomEtags[app.url] = etag;
      }
    } catch (_) {}
    return false;
  }

  @override
  Future<void> recordCheckSucceeded(App app) async {
    final etag = _pendingAtomEtags.remove(app.url);
    if (etag == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _atomState(prefs);
      final now = DateTime.now().millisecondsSinceEpoch;
      map[app.url] = {
        'etag': etag,
        'hash': _settingsHash(app.additionalSettings),
        'at': now,
      };
      map.removeWhere(
        (_, v) => v['at'] is! int || now - (v['at'] as int) > 3 * 86400000,
      );
      await prefs.setString(_atomStatePrefsKey, jsonEncode(map));
    } catch (_) {}
  }

  static Map<String, Map<String, dynamic>> _atomState(SharedPreferences p) {
    try {
      final raw = p.getString(_atomStatePrefsKey);
      if (raw == null) return {};
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
          if (e.value is Map) e.key: Map<String, dynamic>.from(e.value as Map),
      };
    } catch (_) {
      return {};
    }
  }

  @visibleForTesting
  static void clearAtomStateForTest() => _pendingAtomEtags.clear();

  static const Duration _repoProbeInterval = Duration(hours: 24);
  static const String _repoProbePrefsKey = 'ghRepoProbeAt';

  /// Whether the repository-info request (rename / archived signals) is due.
  /// It is a second API request per app, and those signals barely change, so
  /// it runs at most once per [_repoProbeInterval] per repository and never
  /// while the API quota is exhausted.
  static Future<bool> _repoProbeDue(String standardUrl) async {
    if (_apiBlockedUntil.isNotEmpty) {
      for (final authenticated in _apiBlockedUntil.keys.toList()) {
        if (_apiBlockedMinutes(authenticated) != null) return false;
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = _repoProbeTimes(prefs);
      final last = map[standardUrl];
      final now = DateTime.now().millisecondsSinceEpoch;
      if (last != null &&
          now - last < _repoProbeInterval.inMilliseconds &&
          now >= last) {
        return false;
      }
      map[standardUrl] = now;
      map.removeWhere(
        (_, t) => now - t > _repoProbeInterval.inMilliseconds * 2,
      );
      await prefs.setString(_repoProbePrefsKey, jsonEncode(map));
    } catch (_) {}
    return true;
  }

  /// Parses [body], off the UI isolate when it is big: a 100-release list is
  /// hundreds of KB, and a library-wide check parses one per app.
  static Future<dynamic> _decodeJson(String body) => body.length > 48 * 1024
      ? Isolate.run(() => jsonDecode(body))
      : Future.value(jsonDecode(body));

  static Map<String, int> _repoProbeTimes(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_repoProbePrefsKey);
      if (raw == null) return {};
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
          if (e.value is int) e.key: e.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  @override
  Future<Map<String, String>?> getRequestHeaders(
    Map<String, dynamic> additionalSettings,
    String url, {
    bool forAPKDownload = false,
  }) async {
    final token = additionalSettings['skipAuth'] == true
        ? null
        : await getTokenIfAny(additionalSettings);
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers[HttpHeaders.authorizationHeader] = 'Token $token';
    }
    if (forAPKDownload == true) {
      headers[HttpHeaders.acceptHeader] = 'application/octet-stream';
    }
    if (headers.isNotEmpty) {
      return headers;
    } else {
      return null;
    }
  }

  Future<String?> getTokenIfAny(Map<String, dynamic> additionalSettings) async {
    final SettingsProvider settingsProvider = SettingsProvider();
    await settingsProvider.initializeSettings();
    final sourceConfig = await getSourceConfigValues(
      additionalSettings,
      settingsProvider,
    );
    String? creds = sourceConfig['github-creds'];
    if ((additionalSettings['GHReqPrefix'] as String? ?? '').isNotEmpty) {
      creds = null;
    }
    if (creds != null) {
      final userNameEndIndex = creds.indexOf(':');
      if (userNameEndIndex > 0) {
        creds = creds.substring(
          userNameEndIndex + 1,
        ); // For old username-included token inputs
      }
      return creds;
    } else {
      return null;
    }
  }

  @override
  Future<String?> getSourceNote() async {
    if (!hostChanged && (await getTokenIfAny({})) == null) {
      return '${tr('githubSourceNote')} ${hostChanged ? tr('addInfoBelow') : tr('addInfoInSettings')}';
    }
    return null;
  }

  @override
  Future<String> generalReqPrefetchModifier(
    String reqUrl,
    Map<String, dynamic> additionalSettings,
  ) async {
    if ((additionalSettings['GHReqPrefix'] as String? ?? '').isNotEmpty) {
      final uri = Uri.parse(reqUrl);
      return 'https://${additionalSettings['GHReqPrefix']}/${uri.toString().substring('https://'.length)}';
    }
    return reqUrl;
  }

  Future<String> getAPIHost(Map<String, dynamic> additionalSettings) async {
    final host = hosts.isNotEmpty ? hosts[0] : 'github.com';
    if (host == 'github.com' || host == 'www.github.com') {
      return 'https://api.github.com';
    }
    return 'https://$host/api/v3';
  }

  /// Whether [res] is a 401/403 whose JSON body says the configured token is
  /// the problem (e.g. "Resource not accessible by personal access token").
  static bool _isAuthRejection(Response res) {
    if (res.statusCode != 401 && res.statusCode != 403) return false;
    try {
      final message = (jsonDecode(res.body)['message'] as String? ?? '')
          .toLowerCase();
      return message.contains('access token') ||
          message.contains('bad credentials');
    } catch (_) {
      return false;
    }
  }

  /// Runs [url] through [sourceRequest], retrying without the configured
  /// token when GitHub rejects the authenticated request (a token that is not
  /// authorized for this repository must not block updates of public repos).
  Future<Response> _sourceRequestWithAuthFallback(
    String url,
    Map<String, dynamic> additionalSettings,
  ) async {
    var res = await sourceRequest(url, additionalSettings);
    if (_isAuthRejection(res)) {
      AppLogger.info(
        'GitHub request for $url rejected due to token access, retrying without token.',
      );
      res = await sourceRequest(
        url,
        Map<String, dynamic>.from(additionalSettings)..['skipAuth'] = true,
      );
    }
    return res;
  }

  Future<String> convertStandardUrlToAPIUrl(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
  ) async =>
      '${await getAPIHost(additionalSettings)}/repos${Uri.parse(standardUrl).path}';

  @override
  bool get supportsReleaseNotes => true;

  @override
  Future<List<ReleaseNote>> getReleaseNotes(
    String standardUrl,
    Map<String, dynamic> additionalSettings, {
    int limit = 20,
  }) async {
    final url =
        '${await convertStandardUrlToAPIUrl(standardUrl, additionalSettings)}'
        '/releases?per_page=${limit.clamp(1, 100)}';
    if (Uri.tryParse(url)?.host == 'api.github.com') {
      // Don't spend a doomed request while the quota is known to be gone.
      final authenticated =
          additionalSettings['skipAuth'] != true &&
          (await getTokenIfAny(additionalSettings))?.isNotEmpty == true;
      final blockedMinutes = _apiBlockedMinutes(authenticated);
      if (blockedMinutes != null) throw RateLimitError(blockedMinutes);
    }
    final res = await _sourceRequestWithAuthFallback(url, additionalSettings);
    if (res.statusCode != 200) {
      githubErrorCheck(res); // throws RateLimitError / auth errors
      throw getObtainiumHttpError(res);
    }
    return releaseNotesFromGitHubLikeJson(
      jsonDecode(res.body),
      source: name,
      includePrereleases: additionalSettings['includePrereleases'] == true,
      isMarkdown: changeLogIfAnyIsMarkDown,
      limit: limit,
    );
  }

  /// Maps a GitHub or Gitea/Forgejo `/releases` response to notes, skipping
  /// drafts and (unless [includePrereleases]) pre-releases.
  static List<ReleaseNote> releaseNotesFromGitHubLikeJson(
    Object? decoded, {
    required String source,
    required bool includePrereleases,
    bool isMarkdown = true,
    int? limit,
  }) {
    if (decoded is! List) return const [];
    final notes = decoded
        .map(
          (r) => ReleaseNote.fromGitHubLike(
            r,
            source: source,
            includePrereleases: includePrereleases,
            isMarkdown: isMarkdown,
          ),
        )
        .whereType<ReleaseNote>();
    return (limit == null ? notes : notes.take(limit)).toList();
  }

  /// Checks if the repository has been renamed or transferred.
  ///
  /// This method explicitly disables automatic redirect following to detect when
  /// GitHub returns a redirect (indicating the repository has moved). A redirect
  /// from the GitHub API for a repository endpoint definitively indicates that
  /// the repository has been renamed or transferred to a different owner.
  ///
  /// Throws [RepositoryRenamedError] if a redirect is detected. Returns the
  /// repository JSON when the request succeeds, so callers can reuse it.
  Future<Map<String, dynamic>?> checkForRepositoryRename(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
    Map<String, String> sourceConfigSettingValues,
  ) async {
    if (sourceConfigSettingValues['checkRepoRename'] != 'true') {
      return null;
    }
    final uri = Uri.tryParse(standardUrl);
    final host = uri?.host.toLowerCase() ?? '';
    // Guard against non-GitHub URLs
    if (host != hosts[0] && host != 'www.${hosts[0]}') {
      return null;
    }
    final apiUrl = await convertStandardUrlToAPIUrl(
      standardUrl,
      additionalSettings,
    );
    final Response res = await sourceRequest(
      apiUrl,
      additionalSettings,
      followRedirects: false,
    );
    if (res.statusCode >= 300 && res.statusCode < 400) {
      final String? location =
          res.headers[HttpHeaders.locationHeader.toLowerCase()];
      if (location != null) {
        final Response res2 = await sourceRequest(
          location,
          additionalSettings,
          followRedirects: false,
        );
        String? newUrl;
        try {
          newUrl = jsonDecode(res2.body)['html_url'];
        } catch (e) {
          AppLogger.info(
            'Failed to parse redirect response for repo rename: ${e.toString()}',
          );
        }
        if (newUrl != null) {
          throw RepositoryRenamedError(standardUrl, newUrl);
        }
      }
      return null;
    }
    return _decodeRepoInfo(res);
  }

  static Map<String, dynamic>? _decodeRepoInfo(Response res) {
    if (res.statusCode != 200) return null;
    try {
      final dynamic decoded = jsonDecode(res.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      return null;
    }
  }

  /// Fetches the repository JSON for the archived-source health signal.
  /// Never throws: a failed lookup just means no signal this time.
  Future<Map<String, dynamic>?> _fetchRepoInfoQuietly(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
  ) async {
    try {
      final Response res = await _sourceRequestWithAuthFallback(
        await convertStandardUrlToAPIUrl(standardUrl, additionalSettings),
        additionalSettings,
      );
      return _decodeRepoInfo(res);
    } catch (e) {
      AppLogger.info('Failed to fetch repo info: ${e.toString()}');
      return null;
    }
  }

  @override
  String? changeLogPageFromStandardUrl(String standardUrl) =>
      '$standardUrl/releases';

  static final RegExp _sha256DigestRegex = RegExp(
    r'^(?:sha256:)?([a-fA-F0-9]{64})$',
  );

  /// Extracts a normalized lowercase 64-char SHA-256 hex digest from a GitHub
  /// release asset `digest` field (e.g. `"sha256:abcd..."`), or null if absent
  /// or not a SHA-256 digest.
  @visibleForTesting
  static String? parseAssetSha256(dynamic rawDigest) {
    if (rawDigest is! String) return null;
    final match = _sha256DigestRegex.firstMatch(rawDigest.trim());
    return match?.group(1)?.toLowerCase();
  }

  List<dynamic> _findReleaseAssetUrls(
    dynamic release,
    bool includeZips,
    bool includeTarballs,
    Map<String, String> sourceConfigSettingValues,
  ) =>
      (release['assets'] as List<dynamic>?)?.map((e) {
        final name = e['name'].toString();
        var url =
            !AppSource.isApkOrContainerFile(
              name,
              includeArchives: includeZips,
              includeTarballs: includeTarballs,
            )
            ? (e['browser_download_url'] ?? e['url'])
            : (e['url'] ?? e['browser_download_url']);
        url = undoGHProxyMod(url, sourceConfigSettingValues);
        e['final_url'] = (e['name'] != null) && (url != null)
            ? MapEntry(e['name'] as String, url as String)
            : const MapEntry('', '');
        return e;
      }).toList() ??
      [];

  DateTime? _getPublishDateFromRelease(dynamic rel) {
    final pub = rel?['published_at'];
    if (pub is String) return DateTime.tryParse(pub);
    final commitCreated = rel?['commit']?['created'];
    if (commitCreated is String) return DateTime.tryParse(commitCreated);
    return null;
  }

  DateTime? _getNewestAssetDateFromRelease(dynamic rel) =>
      newestAssetDateFromRelease(rel);

  DateTime? _getReleaseDateFromRelease(dynamic rel, bool useAssetDate) =>
      !useAssetDate
      ? _getPublishDateFromRelease(rel)
      : _getNewestAssetDateFromRelease(rel);

  void _sortGitHubReleases(
    List<dynamic> releases,
    String sortMethod,
    bool useLatestAssetDateAsReleaseDate,
  ) {
    if (sortMethod == 'none') return;

    // Precompute dates and (for smartname/name sorts) per-release format
    // sets once. Memoization in findStandardFormatsForVersion already handles
    // the per-version cache; we still precompute here so the sort comparator
    // only performs O(1) lookups instead of O(n) per comparison.
    final isDateOnly = sortMethod == 'date';
    final Map<dynamic, DateTime?> dates = {};
    final Map<dynamic, Set<String>> formats = {};
    if (!isDateOnly) {
      for (final r in releases) {
        if (r == null) continue;
        final name = (r['tag_name'] ?? r['name'])?.toString() ?? '';
        formats[r] = findStandardFormatsForVersion(name, false);
      }
    }

    releases.sort((a, b) {
      if (a == null) return -1;
      if (b == null) return 1;

      if (isDateOnly) {
        final dateA = dates.putIfAbsent(
          a,
          () => _getReleaseDateFromRelease(a, useLatestAssetDateAsReleaseDate),
        );
        final dateB = dates.putIfAbsent(
          b,
          () => _getReleaseDateFromRelease(b, useLatestAssetDateAsReleaseDate),
        );
        return (dateA ?? DateTime(1)).compareTo(dateB ?? DateTime(0));
      }

      final nameA = a['tag_name'] ?? a['name'];
      final nameB = b['tag_name'] ?? b['name'];
      final stdFormats = formats[a]!.intersection(formats[b]!);

      if (sortMethod == 'smartname-datefallback' && stdFormats.isEmpty) {
        final dateA = _getReleaseDateFromRelease(
          a,
          useLatestAssetDateAsReleaseDate,
        );
        final dateB = _getReleaseDateFromRelease(
          b,
          useLatestAssetDateAsReleaseDate,
        );
        return (dateA ?? DateTime(1)).compareTo(dateB ?? DateTime(0));
      }

      if (sortMethod != 'name' && stdFormats.isNotEmpty) {
        final sortedFormats = stdFormats.toList()
          ..sort((x, y) => y.length.compareTo(x.length));
        final regCache = <String, RegExp>{};
        final reg = regCache.putIfAbsent(
          sortedFormats.first,
          () => RegExp(sortedFormats.first),
        );
        final matchA = reg.firstMatch(nameA);
        final matchB = reg.firstMatch(nameB);
        if (matchA == null || matchB == null) {
          return compareAlphaNumeric(nameA as String, nameB as String);
        }
        return compareAlphaNumeric(
          (nameA as String).substring(matchA.start, matchA.end),
          (nameB as String).substring(matchB.start, matchB.end),
        );
      }

      return compareAlphaNumeric(nameA as String, nameB as String);
    });
  }

  void _positionLatestRelease(List<dynamic> releases, dynamic latestRelease) {
    if (latestRelease == null ||
        (latestRelease['tag_name'] ?? latestRelease['name']) == null ||
        releases.isEmpty ||
        (latestRelease['tag_name'] ?? latestRelease['name']) ==
            (releases[releases.length - 1]['tag_name'] ??
                releases[releases.length - 1]['name'])) {
      return;
    }
    final ind = releases.indexWhere(
      (element) =>
          (latestRelease['tag_name'] ?? latestRelease['name']) ==
          (element['tag_name'] ?? element['name']),
    );
    if (ind >= 0) {
      releases.add(releases.removeAt(ind));
    }
  }

  @visibleForTesting
  dynamic selectGitHubTargetRelease({
    required List<dynamic> releases,
    required bool fallbackToOlderReleases,
    required bool includePrereleases,
    required String? regexFilter,
    required String? regexNotesFilter,
    required bool includeZips,
    required bool includeTarballs,
    required bool useLatestAssetDateAsReleaseDate,
    required int minAgeDays,
    required Map<String, dynamic> additionalSettings,
    required Map<String, String> sourceConfigSettingValues,
  }) {
    var releaseSkipped = 0;
    // Releases newer than the selected one that the user's filters removed
    // (feeds the Update health "hidden newer releases" signal).
    var userFilteredOut = 0;
    final titleRegex = regexFilter != null ? RegExp(regexFilter) : null;
    final notesRegex = regexNotesFilter != null
        ? RegExp(regexNotesFilter)
        : null;
    final bool invertTitleFilter =
        additionalSettings['invertReleaseTitlesFilter'] == true;
    final bool invertNotesFilter =
        additionalSettings['invertReleaseNotesFilter'] == true;
    for (int i = 0; i < releases.length; i++) {
      if (!fallbackToOlderReleases && i > releaseSkipped) break;
      if (isReleaseExcluded(
        releases[i],
        includePrereleases: includePrereleases,
        includeDrafts: additionalSettings['includeDrafts'] == true,
      )) {
        releaseSkipped++;
        if (releases[i]['draft'] != true) userFilteredOut++;
        continue;
      }
      var nameToFilter = releases[i]['name'] as String?;
      if (nameToFilter == null || nameToFilter.trim().isEmpty) {
        nameToFilter = releases[i]['tag_name']?.toString() ?? '';
      }
      if (titleRegex != null &&
          !passesRegExFilter(
            titleRegex,
            nameToFilter.trim(),
            invert: invertTitleFilter,
          )) {
        userFilteredOut++;
        continue;
      }
      if (notesRegex != null &&
          !passesRegExFilter(
            notesRegex,
            ((releases[i]['body'] as String?) ?? '').trim(),
            invert: invertNotesFilter,
          )) {
        userFilteredOut++;
        continue;
      }
      if (isReleaseTooYoung(
        _getReleaseDateFromRelease(
          releases[i],
          useLatestAssetDateAsReleaseDate,
        ),
        minAgeDays,
      )) {
        releaseSkipped++;
        continue;
      }
      final allAssetsWithUrls = _findReleaseAssetUrls(
        releases[i],
        includeZips,
        includeTarballs,
        sourceConfigSettingValues,
      );
      final List<MapEntry<String, String>> allAssetUrls = allAssetsWithUrls
          .map((e) => e['final_url'] as MapEntry<String, String>)
          .toList();
      final apkAssetsWithUrls = allAssetsWithUrls.where((element) {
        final name = (element['final_url'] as MapEntry<String, String>).key;
        return AppSource.isApkOrContainerFile(
          name,
          includeArchives: includeZips,
          includeTarballs: includeTarballs,
        );
      }).toList();

      final filteredApkUrls = filterApks(
        apkAssetsWithUrls
            .map((e) => e['final_url'] as MapEntry<String, String>)
            .toList(),
        additionalSettings['apkFilterRegEx'],
        additionalSettings['invertAPKFilter'],
      );
      final filteredApks = apkAssetsWithUrls
          .where(
            (e) => filteredApkUrls
                .where(
                  (e2) =>
                      e2.key ==
                      (e['final_url'] as MapEntry<String, String>).key,
                )
                .isNotEmpty,
          )
          .toList();

      if (filteredApks.isEmpty && additionalSettings['trackOnly'] != true) {
        userFilteredOut++;
        continue;
      }
      final targetRelease = releases[i];
      targetRelease['apkUrls'] = filteredApkUrls;
      targetRelease['filteredAssets'] = filteredApks;
      targetRelease['version'] =
          additionalSettings['releaseTitleAsVersion'] == true
          ? nameToFilter
          : targetRelease['tag_name'] ?? targetRelease['name'];
      if (targetRelease['tarball_url'] != null) {
        allAssetUrls.add(
          MapEntry(
            (targetRelease['version'] ?? 'source') + '.tar.gz',
            undoGHProxyMod(
              targetRelease['tarball_url'],
              sourceConfigSettingValues,
            ),
          ),
        );
      }
      if (targetRelease['zipball_url'] != null) {
        allAssetUrls.add(
          MapEntry(
            (targetRelease['version'] ?? 'source') + '.zip',
            undoGHProxyMod(
              targetRelease['zipball_url'],
              sourceConfigSettingValues,
            ),
          ),
        );
      }
      final Map<String, String> assetSha256s = {};
      for (final asset in allAssetsWithUrls) {
        final hash = parseAssetSha256(asset['digest']);
        if (hash == null) continue;
        final finalUrl = (asset['final_url'] as MapEntry<String, String>).value;
        if (finalUrl.isNotEmpty) {
          assetSha256s[finalUrl] = hash;
        }
        final browserUrlRaw = asset['browser_download_url'];
        if (browserUrlRaw is String && browserUrlRaw.isNotEmpty) {
          final browserUrl = undoGHProxyMod(
            browserUrlRaw,
            sourceConfigSettingValues,
          );
          if (browserUrl.isNotEmpty) {
            assetSha256s[browserUrl] = hash;
          }
        }
      }
      if (assetSha256s.isNotEmpty) {
        targetRelease['assetSha256s'] = assetSha256s;
      }
      targetRelease['allAssetUrls'] = allAssetUrls;
      targetRelease['newerReleasesFilteredOut'] = userFilteredOut;
      return targetRelease;
    }
    return null;
  }

  /// Fetches and parses GitHub releases, applying sort/filter/prelease settings,
  /// then resolves the best matching release to an [APKDetails] result.
  Future<APKDetails> _fetchReleaseDetails(
    String requestUrl,
    String standardUrl,
    Map<String, dynamic> additionalSettings, {
    Function(Response)? onHttpErrorCode,
    Future<List<dynamic>> Function(String requestUrl)? releaseListLoader,
  }) async {
    final SettingsProvider settingsProvider = SettingsProvider();
    await settingsProvider.initializeSettings();
    final sourceConfigSettingValues = await getSourceConfigValues(
      additionalSettings,
      settingsProvider,
    );
    final probeDue = await _repoProbeDue(standardUrl);
    Map<String, dynamic>? repoInfo = probeDue
        ? await checkForRepositoryRename(
            standardUrl,
            additionalSettings,
            sourceConfigSettingValues,
          )
        : null;
    if (probeDue &&
        repoInfo == null &&
        !hostChanged &&
        resolveUpdateHealthConfig(
          additionalSettings,
          settingsProvider,
        ).archivedEnabled) {
      repoInfo = await _fetchRepoInfoQuietly(standardUrl, additionalSettings);
    }
    final bool? isArchived = repoInfo == null
        ? null
        : (repoInfo['archived'] == true || repoInfo['disabled'] == true);
    final bool includePrereleases =
        additionalSettings['includePrereleases'] == true;
    final bool fallbackToOlderReleases =
        additionalSettings['fallbackToOlderReleases'] == true;
    final String? regexFilter =
        (additionalSettings['filterReleaseTitlesByRegEx'] as String?)
                ?.isNotEmpty ==
            true
        ? additionalSettings['filterReleaseTitlesByRegEx']
        : null;
    final String? regexNotesFilter =
        (additionalSettings['filterReleaseNotesByRegEx'] as String?)
                ?.isNotEmpty ==
            true
        ? additionalSettings['filterReleaseNotesByRegEx']
        : null;
    final bool verifyLatestTag = additionalSettings['verifyLatestTag'] == true;
    final bool useLatestAssetDateAsReleaseDate =
        additionalSettings['useLatestAssetDateAsReleaseDate'] == true;
    final String sortMethod =
        additionalSettings['sortMethodChoice'] ?? 'smartname-datefallback';
    final bool includeZips = additionalSettings['includeZips'] == true;
    final bool includeTarballs = additionalSettings['includeTarballs'] == true;
    final int minAgeDays = await effectiveMinUpdateAgeDays(additionalSettings);
    dynamic latestRelease;
    if (verifyLatestTag) {
      final uri = Uri.parse(requestUrl);
      final latestUrl = uri.replace(query: null, path: '${uri.path}/latest');
      final Response res = await _sourceRequestWithAuthFallback(
        latestUrl.toString(),
        additionalSettings,
      );
      if (res.statusCode == 200) {
        latestRelease = jsonDecode(res.body);
      } else if (res.statusCode == 403 || res.statusCode == 429) {
        // Rate limited on /latest; fall through so releases or atom fallback handles it
      } else {
        if (onHttpErrorCode != null) {
          onHttpErrorCode(res);
        }
        throw getObtainiumHttpError(res);
      }
    }
    final Response? res = releaseListLoader == null
        ? await _sourceRequestWithAuthFallback(requestUrl, additionalSettings)
        : null;
    if (releaseListLoader != null || res!.statusCode == 200) {
      final dynamic decoded = releaseListLoader != null
          ? await releaseListLoader(requestUrl)
          : await _decodeJson(res!.body);
      if (decoded is! List) {
        throw NoReleasesError();
      }
      var releases = decoded;
      if (latestRelease != null) {
        final latestTag = latestRelease['tag_name'] ?? latestRelease['name'];
        if (releases
            .where(
              (element) =>
                  (element['tag_name'] ?? element['name']) == latestTag,
            )
            .isEmpty) {
          releases = [latestRelease, ...releases];
        }
      }

      if (sortMethod == 'none') {
        releases = releases.reversed.toList();
      } else {
        _sortGitHubReleases(
          releases,
          sortMethod,
          useLatestAssetDateAsReleaseDate,
        );
      }
      _positionLatestRelease(releases, latestRelease);
      releases = releases.reversed.toList();
      dynamic targetRelease;
      // Prefer an eligible release; if none is old enough, fall back to the
      // newest so the caller can suppress it until it ages.
      for (final int age in minAgeDays > 0 ? [minAgeDays, 0] : [0]) {
        targetRelease = selectGitHubTargetRelease(
          releases: releases,
          fallbackToOlderReleases: fallbackToOlderReleases,
          includePrereleases: includePrereleases,
          regexFilter: regexFilter,
          regexNotesFilter: regexNotesFilter,
          includeZips: includeZips,
          includeTarballs: includeTarballs,
          useLatestAssetDateAsReleaseDate: useLatestAssetDateAsReleaseDate,
          minAgeDays: age,
          additionalSettings: additionalSettings,
          sourceConfigSettingValues: sourceConfigSettingValues,
        );
        if (targetRelease != null) break;
      }
      // The list holds at most 100 releases. A repo that ships many pre-releases can push its
      // latest stable release off that page, so with pre-releases excluded nothing qualified
      // and the app couldn't be added ("Could not find a suitable release"). Ask GitHub for the
      // latest stable release directly and run it through the same filters.
      if (targetRelease == null &&
          !includePrereleases &&
          latestRelease == null &&
          Uri.parse(requestUrl).path.endsWith('/releases')) {
        final uri = Uri.parse(requestUrl);
        final Response latestRes = await _sourceRequestWithAuthFallback(
          uri.replace(query: null, path: '${uri.path}/latest').toString(),
          additionalSettings,
        );
        if (latestRes.statusCode == 200) {
          final latest = jsonDecode(latestRes.body);
          if (latest is Map<String, dynamic>) {
            for (final int age in minAgeDays > 0 ? [minAgeDays, 0] : [0]) {
              targetRelease = selectGitHubTargetRelease(
                releases: [latest],
                fallbackToOlderReleases: fallbackToOlderReleases,
                includePrereleases: includePrereleases,
                regexFilter: regexFilter,
                regexNotesFilter: regexNotesFilter,
                includeZips: includeZips,
                includeTarballs: includeTarballs,
                useLatestAssetDateAsReleaseDate:
                    useLatestAssetDateAsReleaseDate,
                minAgeDays: age,
                additionalSettings: additionalSettings,
                sourceConfigSettingValues: sourceConfigSettingValues,
              );
              if (targetRelease != null) break;
            }
          }
        }
      }
      if (targetRelease == null) {
        throw NoReleasesError();
      }
      final String? version = targetRelease['version'];
      final DateTime? releaseDate = _getReleaseDateFromRelease(
        targetRelease,
        useLatestAssetDateAsReleaseDate,
      );
      if (version == null || version.isEmpty) {
        throw NoVersionError();
      }
      final changeLog = (targetRelease['body'] ?? '').toString();
      final rawAssetSha256s = targetRelease['assetSha256s'];
      final Map<String, String>? assetSha256s =
          rawAssetSha256s is Map<String, String> && rawAssetSha256s.isNotEmpty
          ? rawAssetSha256s
          : null;
      return APKDetails(
        version,
        targetRelease['apkUrls'] as List<MapEntry<String, String>>,
        getAppNames(standardUrl),
        releaseDate: releaseDate,
        changeLog: changeLog.isEmpty ? null : changeLog,
        releaseUrl: targetRelease['html_url'] as String?,
        allAssetUrls:
            targetRelease['allAssetUrls'] as List<MapEntry<String, String>>,
        assetSha256s: assetSha256s,
        isArchived: isArchived,
        newerReleasesFilteredOut:
            targetRelease['newerReleasesFilteredOut'] as int?,
      );
    } else {
      if (res.statusCode == 403 || res.statusCode == 429) {
        try {
          return await _fallbackScrapeReleases(standardUrl, additionalSettings);
        } catch (scrapeErr) {
          talker.warning('GitHub Atom fallback scrape failed: $scrapeErr');
        }
      }
      if (onHttpErrorCode != null) {
        onHttpErrorCode(res);
      }
      throw getObtainiumHttpError(res);
    }
  }

  /// Web scraper fallback inspired by Komi Store when GitHub REST API rate limits (HTTP 403 / 429).
  /// Parses public Atom feed (/releases.atom) and expanded assets HTML (/releases/expanded_assets/{tag}).
  Future<APKDetails> _fallbackScrapeReleases(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
  ) async {
    final uri = Uri.tryParse(standardUrl);
    if (uri == null || uri.pathSegments.length < 2) {
      throw NoReleasesError();
    }
    // This scraper only knows github.com; never send other hosts' tokens there.
    if (uri.host != hosts[0] && uri.host != 'www.${hosts[0]}') {
      throw NoReleasesError();
    }
    additionalSettings = Map<String, dynamic>.from(additionalSettings)
      ..['skipAuth'] = true;
    final owner = uri.pathSegments[0];
    final repo = uri.pathSegments[1];
    final atomUrl = 'https://github.com/$owner/$repo/releases.atom';

    talker.info(
      'GitHub API rate limited; attempting Atom feed scraper for $owner/$repo',
    );

    Response atomRes;
    try {
      atomRes = await _sourceRequestWithAuthFallback(
        atomUrl,
        additionalSettings,
      ).timeout(const Duration(seconds: 15));
    } catch (e) {
      talker.warning('Atom feed request failed: $e');
      throw NoReleasesError();
    }

    if (atomRes.statusCode != 200) {
      talker.warning('Atom feed returned status ${atomRes.statusCode}');
      throw NoReleasesError();
    }

    final entryRegex = RegExp(r'<entry>([\s\S]*?)<\/entry>', multiLine: true);
    final titleRegex = RegExp(r'<title[^>]*>([\s\S]*?)<\/title>');
    final updatedRegex = RegExp(r'<updated[^>]*>([\s\S]*?)<\/updated>');
    final tagRegex = RegExp(r'/releases/tag/([^"/?#\s]+)');
    final contentRegex = RegExp(r'<content[^>]*>([\s\S]*?)<\/content>');

    final entries = entryRegex.allMatches(atomRes.body);
    if (entries.isEmpty) {
      throw NoReleasesError();
    }

    final String? regexFilter =
        (additionalSettings['filterReleaseTitlesByRegEx'] as String?)
                ?.isNotEmpty ==
            true
        ? additionalSettings['filterReleaseTitlesByRegEx']
        : null;
    final String? regexNotesFilter =
        (additionalSettings['filterReleaseNotesByRegEx'] as String?)
                ?.isNotEmpty ==
            true
        ? additionalSettings['filterReleaseNotesByRegEx']
        : null;
    final bool includeZips = additionalSettings['includeZips'] == true;
    final bool includeTarballs = additionalSettings['includeTarballs'] == true;

    for (final match in entries) {
      final entryBlock = match.group(1) ?? '';
      final titleMatch = titleRegex.firstMatch(entryBlock);
      final rawTitle = titleMatch?.group(1)?.trim() ?? '';

      final tagMatch = tagRegex.firstMatch(entryBlock);
      final tag = tagMatch?.group(1)?.trim() ?? rawTitle;
      if (tag.isEmpty) continue;

      final updatedMatch = updatedRegex.firstMatch(entryBlock);
      DateTime? releaseDate;
      if (updatedMatch != null) {
        releaseDate = DateTime.tryParse(updatedMatch.group(1)?.trim() ?? '');
      }

      final contentMatch = contentRegex.firstMatch(entryBlock);
      final rawBody = contentMatch?.group(1)?.trim() ?? '';
      final body = rawBody
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&')
          .replaceAll('&quot;', '"')
          .replaceAll('&#39;', "'");

      if (regexFilter != null) {
        try {
          if (!RegExp(regexFilter).hasMatch(rawTitle) &&
              !RegExp(regexFilter).hasMatch(tag)) {
            continue;
          }
        } catch (_) {}
      }

      if (regexNotesFilter != null) {
        try {
          if (!RegExp(regexNotesFilter).hasMatch(body)) {
            continue;
          }
        } catch (_) {}
      }

      // Fetch expanded assets HTML for this tag
      final assetsUrl =
          'https://github.com/$owner/$repo/releases/expanded_assets/$tag';
      Response assetsRes;
      try {
        assetsRes = await _sourceRequestWithAuthFallback(
          assetsUrl,
          additionalSettings,
        ).timeout(const Duration(seconds: 15));
      } catch (e) {
        talker.warning('Expanded assets request failed: $e');
        continue;
      }

      if (assetsRes.statusCode != 200) {
        continue;
      }

      final List<MapEntry<String, String>> apkUrls = [];
      final List<MapEntry<String, String>> allAssetUrls = [];
      final Map<String, String> assetSha256s = {};

      // Split by item blocks to associate download link with SHA-256
      final itemBlocks = assetsRes.body.split(
        RegExp(
          r'<(?:li|div)[^>]*class=["\x27][^"\x27]*(?:Box-row|d-flex flex-justify-between)[^"\x27]*["\x27]',
        ),
      );

      for (final block in itemBlocks) {
        final linkMatch = RegExp(
          r'href=["\x27](/[^"\x27]+/releases/download/[^"\x27]+)["\x27]',
          caseSensitive: false,
        ).firstMatch(block);
        if (linkMatch == null) continue;

        var path = linkMatch.group(1) ?? '';
        if (path.isEmpty) continue;
        final downloadUrl = path.startsWith('http')
            ? path
            : 'https://github.com$path';
        final fileName = Uri.decodeComponent(path.split('/').last);
        final entry = MapEntry(fileName, downloadUrl);

        if (!allAssetUrls.any((e) => e.value == downloadUrl)) {
          allAssetUrls.add(entry);
        }

        final shaMatch = RegExp(
          r'sha256:([a-fA-F0-9]{64})',
          caseSensitive: false,
        ).firstMatch(block);
        if (shaMatch != null) {
          final hash = shaMatch.group(1)!.toLowerCase();
          assetSha256s[downloadUrl] = hash;
        }

        final lower = fileName.toLowerCase();
        if (lower.endsWith('.apk') ||
            (includeZips && lower.endsWith('.zip')) ||
            (includeTarballs &&
                (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')))) {
          if (!apkUrls.any((e) => e.value == downloadUrl)) {
            apkUrls.add(entry);
          }
        }
      }

      final bool hasMatchingApk = filterApks(
        apkUrls,
        additionalSettings['apkFilterRegEx'] as String?,
        additionalSettings['invertAPKFilter'] as bool?,
      ).isNotEmpty;
      if (hasMatchingApk || additionalSettings['trackOnly'] == true) {
        talker.info(
          'GitHub Atom fallback scraper succeeded for $owner/$repo (tag: $tag, ${apkUrls.length} APKs)',
        );
        return APKDetails(
          tag,
          apkUrls,
          getAppNames(standardUrl),
          releaseDate: releaseDate,
          changeLog: body.isEmpty ? null : body,
          releaseUrl: 'https://github.com/$owner/$repo/releases/tag/$tag',
          allAssetUrls: allAssetUrls,
          assetSha256s: assetSha256s.isNotEmpty ? assetSha256s : null,
        );
      }
    }

    throw NoReleasesError();
  }

  Future<APKDetails> fetchReleaseDetailsWithTagFallback(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
    Future<String> Function(bool) reqUrlGenerator,
    dynamic Function(Response)? onHttpErrorCode, {
    Future<List<dynamic>> Function(String requestUrl)? releaseListLoader,
  }) async {
    final apiUrl = await reqUrlGenerator(false);
    if (Uri.tryParse(apiUrl)?.host == 'api.github.com') {
      final authenticated =
          additionalSettings['skipAuth'] != true &&
          (await getTokenIfAny(additionalSettings))?.isNotEmpty == true;
      final blockedMinutes = _apiBlockedMinutes(authenticated);
      if (blockedMinutes != null) {
        try {
          return await _fallbackScrapeReleases(standardUrl, additionalSettings);
        } catch (fallbackErr) {
          talker.warning('GitHub Atom fallback scraper failed: $fallbackErr');
          throw RateLimitError(blockedMinutes);
        }
      }
    }
    try {
      return await _fetchReleaseDetails(
        apiUrl,
        standardUrl,
        additionalSettings,
        onHttpErrorCode: onHttpErrorCode,
        releaseListLoader: releaseListLoader,
      );
    } catch (err) {
      if (err is RateLimitError ||
          (err is ObtainiumHttpError &&
              (err.statusCode == 403 || err.statusCode == 429))) {
        try {
          return await _fallbackScrapeReleases(standardUrl, additionalSettings);
        } catch (fallbackErr) {
          talker.warning('GitHub Atom fallback scraper failed: $fallbackErr');
          rethrowOrWrapError(err);
        }
      }
      if (err is NoReleasesError && additionalSettings['trackOnly'] == true) {
        try {
          return await _fetchReleaseDetails(
            await reqUrlGenerator(true),
            standardUrl,
            additionalSettings,
            onHttpErrorCode: onHttpErrorCode,
            releaseListLoader: releaseListLoader,
          );
        } catch (err2) {
          if (err2 is RateLimitError ||
              (err2 is ObtainiumHttpError &&
                  (err2.statusCode == 403 || err2.statusCode == 429))) {
            try {
              return await _fallbackScrapeReleases(
                standardUrl,
                additionalSettings,
              );
            } catch (fallbackErr) {
              talker.warning(
                'GitHub Atom fallback scraper failed: $fallbackErr',
              );
              rethrowOrWrapError(err2);
            }
          }
          rethrowOrWrapError(err2);
        }
      } else {
        rethrowOrWrapError(err);
      }
    }
  }

  @override
  Future<APKDetails> getLatestAPKDetails(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
  ) async {
    try {
      return await fetchReleaseDetailsWithTagFallback(
        standardUrl,
        additionalSettings,
        (bool useTagUrl) async {
          return '${await convertStandardUrlToAPIUrl(standardUrl, additionalSettings)}/${useTagUrl ? 'tags' : 'releases'}?per_page=100';
        },
        (Response res) {
          githubErrorCheck(res);
        },
      );
    } catch (e) {
      rethrowOrWrapError(e);
    }
  }

  /// Public entry point for GitHub-API-compatible sources (e.g. Gitea) that
  /// need the tag-fallback release-fetching logic but build their own request
  /// URL instead of GitHub.com's.
  Future<APKDetails> getLatestAPKDetailsCommon2(
    String standardUrl,
    Map<String, dynamic> additionalSettings,
    Future<String> Function(bool) reqUrlGenerator,
    dynamic Function(Response)? onHttpErrorCode,
  ) async {
    try {
      return await fetchReleaseDetailsWithTagFallback(
        standardUrl,
        additionalSettings,
        reqUrlGenerator,
        onHttpErrorCode,
      );
    } catch (e) {
      rethrowOrWrapError(e);
    }
  }

  AppNames getAppNames(String standardUrl) {
    final String temp = standardUrl.substring(standardUrl.indexOf('://') + 3);
    final pathStart = temp.indexOf('/');
    if (pathStart < 0) throw InvalidURLError(name);
    final List<String> names = temp.substring(pathStart + 1).split('/');
    if (names.isEmpty || names[0].isEmpty) throw InvalidURLError(name);
    return AppNames(names[0], names.sublist(1).join('/'));
  }

  Future<Map<String, List<String>>> searchCommon(
    String query,
    String requestUrl,
    String rootProp, {
    Function(Response)? onHttpErrorCode,
    Map<String, dynamic> querySettings = const {},
    Map<String, dynamic> additionalSettings = const {},
  }) async {
    final Response res = await sourceRequest(requestUrl, additionalSettings);
    if (res.statusCode == 200) {
      final int minStarCount =
          int.tryParse(querySettings['minStarCount']?.toString() ?? '') ?? 0;
      final Map<String, List<String>> urlsWithDescriptions = {};
      for (var e in (jsonDecode(res.body)[rootProp] as List<dynamic>)) {
        if ((e['stargazers_count'] ?? e['stars_count'] ?? 0) >= minStarCount) {
          urlsWithDescriptions.addAll({
            e['html_url'] as String: [
              e['full_name'] as String,
              ((e['archived'] == true ? '[ARCHIVED] ' : '') +
                  (e['description'] != null
                      ? e['description'] as String
                      : tr('noDescription'))),
            ],
          });
        }
      }
      return urlsWithDescriptions;
    } else {
      if (onHttpErrorCode != null) {
        onHttpErrorCode(res);
      }
      throw getObtainiumHttpError(res);
    }
  }

  String undoGHProxyMod(
    String reqUrl,
    Map<String, String> sourceConfigSettingValues,
  ) {
    final ghReqPrefix = sourceConfigSettingValues['GHReqPrefix'];
    if (ghReqPrefix == null || ghReqPrefix.isEmpty) return reqUrl;
    final prefix = 'https://$ghReqPrefix/';
    return reqUrl.startsWith(prefix) ? reqUrl.substring(prefix.length) : reqUrl;
  }

  @override
  Future<Map<String, List<String>>> search(
    String query, {
    Map<String, dynamic> querySettings = const {},
  }) async {
    final sp = SettingsProvider();
    await sp.initializeSettings();
    final sourceConfigSettingValues = await getSourceConfigValues({}, sp);

    // Check for user profile URLs or @username
    String apiQuery = query;
    final RegExp userProfileRegEx = RegExp(
      r'^https?://(?:www\.)?github\.com/([^/]+)/?$',
      caseSensitive: false,
    );
    if (userProfileRegEx.hasMatch(query)) {
      apiQuery = 'user:${userProfileRegEx.firstMatch(query)!.group(1)}';
    } else if (query.startsWith('@')) {
      apiQuery = 'user:${query.substring(1)}';
    }

    final results = await searchCommon(
      query,
      '${await getAPIHost({})}/search/repositories?q=${Uri.encodeQueryComponent(apiQuery)}&per_page=100',
      'items',
      onHttpErrorCode: (Response res) {
        githubErrorCheck(res);
      },
      querySettings: querySettings,
    );
    if ((sourceConfigSettingValues['GHReqPrefix'] ?? '').isNotEmpty) {
      final Map<String, List<String>> results2 = {};
      results.forEach((k, v) {
        results2[undoGHProxyMod(k, sourceConfigSettingValues)] = v;
      });
      return results2;
    } else {
      return results;
    }
  }

  void rateLimitErrorCheck(Response res) {
    bool isRateLimited = res.headers['x-ratelimit-remaining'] == '0';
    if (!isRateLimited && res.statusCode == 403) {
      try {
        final message = (jsonDecode(res.body)['message'] as String? ?? '')
            .toLowerCase();
        if (message.contains('rate limit')) {
          isRateLimited = true;
        }
      } catch (_) {}
    }
    if (isRateLimited) {
      final now = DateTime.now();
      final resetEpochSeconds =
          int.tryParse(res.headers['x-ratelimit-reset'] ?? '') ??
          now.millisecondsSinceEpoch ~/ 1000 + _fallbackCacheSeconds;
      final nowSeconds = now.millisecondsSinceEpoch ~/ 1000;
      final remainingMinutes = ((resetEpochSeconds - nowSeconds) / 60)
          .ceil()
          .clamp(1, 9999);
      final request = res.request;
      if (request?.url.host == 'api.github.com') {
        final authenticated = request!.headers.keys.any(
          (k) => k.toLowerCase() == HttpHeaders.authorizationHeader,
        );
        _apiBlockedUntil[authenticated] = DateTime.fromMillisecondsSinceEpoch(
          resetEpochSeconds * 1000,
        );
      }
      throw RateLimitError(remainingMinutes);
    }
  }

  /// Throws the actual GitHub error for failed API responses: rate limits
  /// (when the headers say so) and auth problems (e.g. a token that is not
  /// authorized for this repository), which the generic handler would
  /// otherwise mislabel as a rate limit (see #3211).
  void githubErrorCheck(Response res) {
    rateLimitErrorCheck(res);
    if (res.statusCode == 401 || res.statusCode == 403) {
      try {
        final message = (jsonDecode(res.body)['message'] as String?)?.trim();
        if (message != null &&
            message.isNotEmpty &&
            !message.toLowerCase().contains('rate limit')) {
          throw ObtainiumError(message);
        }
      } on ObtainiumError {
        rethrow;
      } catch (_) {
        // Not a JSON error body; fall through to the generic handler.
      }
    }
  }
}

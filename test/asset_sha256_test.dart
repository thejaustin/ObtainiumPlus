import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/app_sources/github.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/services/app_file_service.dart';

void main() {
  group('GitHub.parseAssetSha256', () {
    const validHex =
        '3a7d8605131f19c5434f007f953614464ed23e1a4a4232796a259e8cfa30fe7f';

    test('parses sha256-prefixed and raw 64-char hex digests', () {
      expect(GitHub.parseAssetSha256('sha256:$validHex'), validHex);
      expect(
        GitHub.parseAssetSha256('sha256:${validHex.toUpperCase()}'),
        validHex,
      );
      expect(GitHub.parseAssetSha256('  $validHex  '), validHex);
    });

    test('rejects missing, non-string, or unsupported digests', () {
      expect(GitHub.parseAssetSha256(null), isNull);
      expect(GitHub.parseAssetSha256(123), isNull);
      expect(GitHub.parseAssetSha256(''), isNull);
      expect(GitHub.parseAssetSha256('sha256:abcd'), isNull);
      expect(GitHub.parseAssetSha256('sha512:$validHex$validHex'), isNull);
    });
  });

  group('GitHub.selectGitHubTargetRelease assetSha256s', () {
    test('extracts API asset digests keyed by URLs and never bare filename', () {
      const digestHex =
          '3a7d8605131f19c5434f007f953614464ed23e1a4a4232796a259e8cfa30fe7f';
      const apiUrl =
          'https://api.github.com/repos/BugeStudioTeam/Buge-Files/releases/assets/835052671';
      const browserUrl =
          'https://github.com/BugeStudioTeam/Buge-Files/releases/download/2.60.86/app-release.apk';

      final gh = GitHub();
      final selected = gh.selectGitHubTargetRelease(
        releases: [
          {
            'tag_name': '2.60.86',
            'name': 'Buge Files 2.60.86',
            'prerelease': false,
            'draft': false,
            'published_at': '2026-12-05T03:19:49Z',
            'assets': [
              <String, dynamic>{
                'name': 'app-release.apk',
                'url': apiUrl,
                'browser_download_url': browserUrl,
                'digest': 'sha256:$digestHex',
              },
            ],
          },
        ],
        fallbackToOlderReleases: true,
        includePrereleases: false,
        regexFilter: null,
        regexNotesFilter: null,
        includeZips: false,
        includeTarballs: false,
        useLatestAssetDateAsReleaseDate: false,
        minAgeDays: 0,
        additionalSettings: const {},
        sourceConfigSettingValues: const {},
      );

      expect(selected, isNotNull);
      final shaMap = selected['assetSha256s'] as Map<String, String>;
      expect(shaMap[apiUrl], digestHex);
      expect(shaMap[browserUrl], digestHex);
      expect(shaMap.containsKey('app-release.apk'), isFalse);
    });
  });

  group('AppFileService.resolveExpectedSha256', () {
    const newHash =
        '3a7d8605131f19c5434f007f953614464ed23e1a4a4232796a259e8cfa30fe7f';
    const oldHash =
        '21ba0ca77885e62432876b79b8ec362192d559706892edf680cc5c6fd1c1cecd';

    test('ignores stale bare-filename keys from earlier releases', () {
      // Simulates saved settings on an existing device where an older release
      // (1.16.18) stored "app-release.apk" in assetSha256s and the app later
      // updated to 2.60.86 (which shares the same asset filename).
      final settings = <String, dynamic>{
        'assetSha256s': {
          'https://github.com/BugeStudioTeam/Buge-Files/releases/download/1.16.18/app-release.apk':
              oldHash,
          'app-release.apk': oldHash,
        },
      };

      final resolved = AppFileService.resolveExpectedSha256(
        settings,
        downloadUrl:
            'https://api.github.com/repos/BugeStudioTeam/Buge-Files/releases/assets/835052671',
        originalUrl:
            'https://github.com/BugeStudioTeam/Buge-Files/releases/download/2.60.86/app-release.apk',
      );
      expect(resolved, isNull);
    });

    test('matches exact downloadUrl and pre-prefetch originalUrl', () {
      const original =
          'https://github.com/BugeStudioTeam/Buge-Files/releases/download/2.60.86/app-release.apk';
      const proxied =
          'https://gh-proxy.com/github.com/BugeStudioTeam/Buge-Files/releases/download/2.60.86/app-release.apk';
      final settings = <String, dynamic>{
        'assetSha256s': {original: newHash},
      };

      expect(
        AppFileService.resolveExpectedSha256(
          settings,
          downloadUrl: original,
        ),
        newHash,
      );
      expect(
        AppFileService.resolveExpectedSha256(
          settings,
          downloadUrl: proxied,
          originalUrl: original,
        ),
        newHash,
      );
    });

    test('falls back to explicit expectedSha256 override', () {
      expect(
        AppFileService.resolveExpectedSha256(
          {'expectedSha256': 'sha256:$newHash'},
          downloadUrl: 'https://example.com/app.apk',
        ),
        'sha256:$newHash',
      );
    });
  });

  group('AppFileService SHA-256 verification and cache recovery', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('sha256_verify_test');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('deletes corrupted file and .part companion on mismatch', () async {
      final apk = File('${tempDir.path}/app.apk')
        ..writeAsBytesSync(utf8.encode('corrupted-bytes'));
      final part = File('${apk.path}.part')
        ..writeAsBytesSync(utf8.encode('partial'));
      final expected = sha256.convert(utf8.encode('valid-bytes')).toString();

      await expectLater(
        AppFileService.verifyFileSha256(apk, expected),
        throwsA(isA<ObtainiumError>()),
      );
      expect(apk.existsSync(), isFalse);
      expect(part.existsSync(), isFalse);
    });

    test('re-downloads fresh once when cached file fails SHA-256', () async {
      final goodBytes = utf8.encode('fresh-valid-apk');
      final expected = sha256.convert(goodBytes).toString();
      final cachedFile = File('${tempDir.path}/app.apk')
        ..writeAsBytesSync(utf8.encode('stale-cached-apk'));

      var redownloads = 0;
      final verified = await AppFileService.verifyDownloadedFileSha256(
        downloadedFile: cachedFile,
        expectedSha256: expected,
        usedExisting: true,
        redownloadFresh: () async {
          redownloads++;
          expect(cachedFile.existsSync(), isFalse);
          return File('${tempDir.path}/app.apk')..writeAsBytesSync(goodBytes);
        },
      );

      expect(redownloads, 1);
      expect(verified.existsSync(), isTrue);
      expect(verified.readAsBytesSync(), goodBytes);
    });

    test('does not re-download when usedExisting is false', () async {
      final badFile = File('${tempDir.path}/app.apk')
        ..writeAsBytesSync(utf8.encode('bad-fresh-download'));
      final expected = sha256.convert(utf8.encode('valid-bytes')).toString();

      var redownloads = 0;
      await expectLater(
        AppFileService.verifyDownloadedFileSha256(
          downloadedFile: badFile,
          expectedSha256: expected,
          usedExisting: false,
          redownloadFresh: () async {
            redownloads++;
            return badFile;
          },
        ),
        throwsA(isA<ObtainiumError>()),
      );
      expect(redownloads, 0);
      expect(badFile.existsSync(), isFalse);
    });
  });
}

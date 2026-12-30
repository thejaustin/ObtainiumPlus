import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/models/app.dart';
import 'package:obtainium/models/version_history_entry.dart';
import 'package:obtainium/services/app_update_service.dart';
import 'package:obtainium/services/version_ordering.dart';

final _d = DateTime(2026, 10, 1);

VersionHistoryEntry _entry(String v, {int? releasedDay, int detectedDay = 0}) =>
    VersionHistoryEntry(
      version: v,
      releaseDate: releasedDay == null
          ? null
          : _d.add(Duration(days: releasedDay)),
      detectedAt: _d.add(Duration(days: detectedDay)),
    );

App _app(
  String installed,
  String latest, {
  List<VersionHistoryEntry> history = const [],
  int? latestReleasedDay,
  Map<String, dynamic>? settings,
}) => App(
  'com.example.app',
  'https://github.com/example/app',
  'example',
  'Example',
  installed,
  latest,
  const [],
  0,
  settings ?? <String, dynamic>{},
  null,
  false,
  releaseDate: latestReleasedDay == null
      ? null
      : _d.add(Duration(days: latestReleasedDay)),
  versionHistory: history,
);

void main() {
  final cases = <(String, App, int?, VersionOrderBasis)>[
    // Version strings decide when they can.
    ('plain newer', _app('1.2.2', '1.2.3'), -1, VersionOrderBasis.version),
    ('plain older', _app('1.2.3', '1.2.2'), 1, VersionOrderBasis.version),
    // Suffix on one side only: numeric core.
    (
      'gplay suffix, older tag',
      _app('1.4.0-gplay', '1.3.9'),
      1,
      VersionOrderBasis.numericCore,
    ),
    (
      'build suffix, newer tag',
      _app('2.0.1 (201)', '2.0.2'),
      -1,
      VersionOrderBasis.numericCore,
    ),
    // Same core, different labels: only dates can tell.
    (
      'rc then final, dated',
      _app(
        '1.4.0-rc1',
        '1.4.0',
        latestReleasedDay: 9,
        history: [
          _entry('1.4.0', releasedDay: 9),
          _entry('1.4.0-rc1', releasedDay: 2),
        ],
      ),
      -1,
      VersionOrderBasis.releaseDate,
    ),
    (
      'final then hotfix label, dated older',
      _app(
        '1.4.0-hotfix',
        '1.4.0',
        latestReleasedDay: 2,
        history: [
          _entry('1.4.0', releasedDay: 2),
          _entry('1.4.0-hotfix', releasedDay: 5),
        ],
      ),
      1,
      VersionOrderBasis.releaseDate,
    ),
    (
      'rc then final, no dates',
      _app('1.4.0-rc1', '1.4.0'),
      0,
      VersionOrderBasis.version,
    ),
    // Scheme switch: the numbers say downgrade, the timeline says update.
    (
      'date scheme to semver, dated',
      _app(
        '2024.10.5',
        '3.2.0',
        latestReleasedDay: 20,
        history: [
          _entry('3.2.0', releasedDay: 20),
          _entry('2024.10.5', releasedDay: 3),
        ],
      ),
      -1,
      VersionOrderBasis.releaseDate,
    ),
    (
      'date scheme to semver, undated',
      _app('2024.10.5', '3.2.0'),
      1,
      VersionOrderBasis.version,
    ),
    // Installed version not in history: no date signal.
    (
      'unknown history',
      _app(
        'nightly-abc',
        'nightly-def',
        latestReleasedDay: 9,
        history: [_entry('nightly-def', releasedDay: 9)],
      ),
      null,
      VersionOrderBasis.unknown,
    ),
    // Detection dates are used only when neither side has a release date.
    (
      'detection dates only',
      _app(
        'build-a',
        'build-b',
        history: [
          _entry('build-b', detectedDay: 8),
          _entry('build-a', detectedDay: 1),
        ],
      ),
      -1,
      VersionOrderBasis.releaseDate,
    ),
    // Dates within the margin don't decide.
    (
      'same-day re-tag',
      _app(
        'build-a',
        'build-b',
        history: [
          _entry('build-b', detectedDay: 0),
          _entry('build-a', detectedDay: 0),
        ],
      ),
      null,
      VersionOrderBasis.unknown,
    ),
  ];

  for (final (name, app, order, basis) in cases) {
    test('resolveVersionOrdering: $name', () {
      final result = resolveVersionOrdering(
        app,
        app.installedVersion!,
        app.latestVersion,
      );
      expect(result.order, order, reason: result.toString());
      expect(result.basis, basis, reason: result.toString());
    });
  }

  test('the guard offers the scheme-switch update when dated', () {
    final app = _app(
      '2024.10.5',
      '3.2.0',
      latestReleasedDay: 20,
      history: [
        _entry('3.2.0', releasedDay: 20),
        _entry('2024.10.5', releasedDay: 3),
      ],
    );
    expect(
      AppUpdateService.areVersionsDifferent(app, '2024.10.5', '3.2.0'),
      isTrue,
    );
  });

  test('the guard hides an older hotfix-labelled release by date', () {
    final app = _app(
      '1.4.0-hotfix',
      '1.4.0',
      latestReleasedDay: 2,
      history: [
        _entry('1.4.0', releasedDay: 2),
        _entry('1.4.0-hotfix', releasedDay: 5),
      ],
    );
    expect(
      AppUpdateService.areVersionsDifferent(app, '1.4.0-hotfix', '1.4.0'),
      isFalse,
    );
  });

  group('mirror version codes', () {
    tearDown(() => installedVersionCodeOf = null);

    App mirrorApp(
      String installed,
      String latest,
      List<String> files, {
      String url = 'https://play.google.com/store/apps/details?id=com.example',
    }) => App(
      'com.example',
      url,
      'example',
      'Example',
      installed,
      latest,
      [for (final f in files) MapEntry(f, 'https://data.winudf.com/$f')],
      0,
      <String, dynamic>{},
      null,
      false,
    );

    bool offered(App app) => AppUpdateService.areVersionsDifferent(
      app,
      app.installedVersion,
      app.latestVersion,
    );

    test('an older code is not offered, whatever the name says', () {
      // Termux and MapComplete, as the mirror listed them.
      installedVersionCodeOf = (_) => 1022;
      final termux = mirrorApp('0.119.0-beta.3', 'googleplay.2026.10.09', [
        'com.example-142-arm64-v8a.apk',
      ]);
      expect(offered(termux), isFalse);
      installedVersionCodeOf = (_) => 2396;
      final mapComplete = mirrorApp('0.62.18', 'release', [
        'com.example-2038.xapk',
        'com.example-2031.xapk',
      ]);
      expect(offered(mapComplete), isFalse);
    });

    test('a newer code is still offered', () {
      installedVersionCodeOf = (_) => 80;
      expect(
        offered(
          mirrorApp('3.1.2', '3.2.13', ['com.example-95-arm64-v8a.xapk']),
        ),
        isTrue,
      );
    });

    test('the highest code of several files counts', () {
      installedVersionCodeOf = (_) => 100;
      expect(
        offered(
          mirrorApp('1.0', '1.1', [
            'com.example-90.apk',
            'com.example-101.apk',
          ]),
        ),
        isTrue,
      );
    });

    test('unknown codes and other sources keep the old behaviour', () {
      final app = mirrorApp('0.62.18', 'release', ['com.example-2038.xapk']);
      installedVersionCodeOf = (_) => null;
      expect(offered(app), isTrue);
      installedVersionCodeOf = (_) => 2396;
      final github = mirrorApp('0.62.18', 'release', [
        'com.example-2038.apk',
      ], url: 'https://github.com/example/app');
      expect(offered(github), isTrue);
    });
  });
}

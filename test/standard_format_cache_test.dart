import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/utils/version_utils.dart';

/// The plain definition of [findStandardFormatsForVersion]: every pattern
/// compiled and run against the version itself. Far too slow for the app.
final _patterns = generateStandardVersionRegExStrings().toSet();
final _reference = {
  for (final strict in [true, false])
    strict: {for (final p in _patterns) p: RegExp(strict ? '^$p\$' : p)},
};

Set<String> _bruteForce(String version, bool strict) => {
  for (final e in _reference[strict]!.entries)
    if (e.value.hasMatch(version)) e.key,
};

const _versions = [
  '',
  'release',
  'latest',
  'abcdef',
  'c0ffee1234deadbeef',
  '1',
  '12',
  '123',
  '1234',
  '20261229',
  '1.2',
  '1.2.3',
  '10.20.30',
  '1.2.3.4',
  '1.2.3.4.5',
  '123.4567.89012',
  'v1.2.3',
  'V12',
  'p3',
  'P1.2',
  'dev-963',
  'dev-1.2.3',
  'stable-1.10',
  '1.4.3-p15',
  '1.4.3p15',
  '1.4.3.r15',
  '1.4.3_15',
  '1.2.3+45',
  '1.2.3-45',
  '1.2.3-alpha',
  '1.2.3-beta2',
  '1.2.3beta',
  '2.0.0-rc1',
  '2.0.0-RC12+3',
  '1.2.3-ose',
  '1.2.3-v4',
  '1.2.3-r1234',
  '1.2.3.r12+34',
  '13.6.0.shizukuplus',
  '1.2.3-shizukuplus12',
  '1.2-fork',
  '1.2.3-rc1-plus',
  'googleplay.2026.10.09',
  'App 1.2.3 (456)',
  '1.2.3-foss',
  'v1.2.3-g0a1b2c3',
  '1,2,3',
  '1..2',
  '٣.٤',
  '1.2.3\n4',
];

void main() {
  test('cached formats equal running every pattern on the version', () {
    for (final strict in [true, false]) {
      for (final v in _versions) {
        // Twice: once computed, once from the cache.
        for (var i = 0; i < 2; i++) {
          expect(
            findStandardFormatsForVersion(v, strict).toList(),
            _bruteForce(v, strict).toList(),
            reason: '"$v" strict=$strict',
          );
        }
      }
    }
  });

  test('comparing the versions of a large app list is quick', () {
    final sw = Stopwatch()..start();
    for (var i = 0; i < 500; i++) {
      reconcileVersionDifferences('1.$i.${i * 7}', '1.$i.${i * 7 + 1}');
      reconcileVersionDifferences('v$i.2-beta$i', '$i.3');
    }
    // Uncached this takes over ten seconds; cached a few milliseconds.
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
  });
}

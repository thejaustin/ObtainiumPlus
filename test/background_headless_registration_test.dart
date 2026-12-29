import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// An upstream merge once dropped the registration call. Nothing failed: the
// job still ran on schedule, but did no work while the app was closed.
void main() {
  test('main() registers the headless background task', () {
    final source = File('lib/main.dart').readAsStringSync();
    final mainStart = source.indexOf('void main() async {');
    final call = source.indexOf(
      'BackgroundFetch.registerHeadlessTask(backgroundFetchHeadlessTask)',
    );
    expect(mainStart, isNonNegative);
    expect(call, greaterThan(mainStart));
    expect(source, contains('enableHeadless: true'));
    expect(
      source,
      matches(
        RegExp(
          r"@pragma\('vm:entry-point'\)\s+void backgroundFetchHeadlessTask\(",
        ),
      ),
    );
  });
}

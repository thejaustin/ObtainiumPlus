import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/utils/start_updates.dart';

void main() {
  // A tile's button is replaced by a progress view while its app downloads.
  // An error reported on the button's own context was never shown.
  testWidgets('a failure shows after the button that started it is gone', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final downloading = ValueNotifier(false);
    final install = Completer<List<String>>();
    late BuildContext buttonContext;
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: downloading,
            builder: (_, busy, _) => busy
                ? const SizedBox()
                : Builder(
                    builder: (context) {
                      buttonContext = context;
                      return const Text('Update');
                    },
                  ),
          ),
        ),
      ),
    );

    unawaited(reportFailure(install.future, navigatorKey.currentContext!));
    downloading.value = true;
    await tester.pump();
    expect(buttonContext.mounted, isFalse);

    install.completeError(ObtainiumError('Older version'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Older version'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

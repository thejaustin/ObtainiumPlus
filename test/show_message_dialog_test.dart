import 'dart:convert';
import 'dart:io';

// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // OBTAINIUMPLUS-5A: a tap delivered after the dialog was gone looked up a
  // Navigator from a dead context and crashed.
  testWidgets('OK is harmless once the dialog is already closed', (
    tester,
  ) async {
    Localization.load(
      const Locale('en'),
      translations: Translations(
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    );
    SharedPreferences.setMockInitialValues({});
    final plus = PlusSettingsProvider();
    await plus.initializeSettings(await SharedPreferences.getInstance());

    late BuildContext page;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: plus,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                page = context;
                return const Text('page');
              },
            ),
          ),
        ),
      ),
    );

    showMessage(Exception('boom'), page, isError: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final onPressed = tester
        .widget<FilledButton>(find.byType(FilledButton))
        .onPressed!;

    onPressed();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FilledButton), findsNothing);

    onPressed();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('page'), findsOneWidget);
  });
}

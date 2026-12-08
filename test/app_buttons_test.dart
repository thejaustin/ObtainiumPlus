import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/material_ui_bridge.dart';
import 'package:obtainium/utils/theme_builder.dart';

void main() {
  ThemeData theme(ButtonStyleMode mode, {bool matchSystem = false}) =>
      ThemeBuilder.buildTheme(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useSystemFont: false,
        cornerRadius: 28,
        buttonStyleMode: mode,
        matchSystemMaterialStyle: matchSystem,
        isTV: true,
      );

  Widget app(ThemeData t) {
    final body = Column(
      children: [
        AppFilledButton(onPressed: () {}, child: const Text('f')),
        AppFilledButton.tonal(onPressed: () {}, child: const Text('t')),
        AppFilledButton.icon(
          onPressed: () {},
          icon: const Icon(Icons.add),
          label: const Text('fi'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            shape: const StadiumBorder(),
          ),
        ),
        AppElevatedButton(onPressed: () {}, child: const Text('e')),
        AppOutlinedButton.icon(
          onPressed: () {},
          icon: const Icon(Icons.add),
          label: const Text('o'),
        ),
        AppIconButton(onPressed: () {}, icon: const Icon(Icons.add)),
        AppIconButton.filledTonal(
          onPressed: () {},
          icon: const Icon(Icons.add),
        ),
      ],
    );
    return MaterialApp(
      theme: t,
      builder: (_, child) => MaterialUiThemeBridge(child: child!),
      home: Scaffold(body: body),
    );
  }

  testWidgets('uses Flutter buttons unless the Material UI mode is chosen', (
    tester,
  ) async {
    for (final t in [
      theme(ButtonStyleMode.standard),
      theme(ButtonStyleMode.pressMorph),
      // Match-system builds a stock theme: no leak from the saved mode.
      theme(ButtonStyleMode.expressiveWidgets, matchSystem: true),
    ]) {
      await tester.pumpWidget(app(t));
      expect(find.byType(FilledButton), findsWidgets);
      expect(find.byType(mui.FilledButton), findsNothing);
    }
  });

  testWidgets('Material UI mode builds expressive Material UI buttons', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme(ButtonStyleMode.expressiveWidgets)));
    expect(tester.takeException(), isNull);
    expect(find.byType(mui.FilledButton), findsNWidgets(3));
    expect(find.byType(mui.ElevatedButton), findsOneWidget);
    expect(find.byType(mui.OutlinedButton), findsOneWidget);
    expect(find.byType(mui.IconButton), findsNWidgets(2));
    expect(find.byType(FilledButton), findsNothing);
    final ctx = tester.element(find.byType(mui.FilledButton).first);
    expect(
      mui.FilledButtonTheme.variantOf(ctx),
      mui.StyleVariant.material3Expressive,
    );
  });

  testWidgets('switching modes while buttons are mounted does not throw', (
    tester,
  ) async {
    for (final mode in [
      ButtonStyleMode.standard,
      ButtonStyleMode.expressiveWidgets,
      ButtonStyleMode.pressMorph,
      ButtonStyleMode.expressiveWidgets,
      ButtonStyleMode.standard,
    ]) {
      await tester.pumpWidget(app(theme(mode)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull, reason: '$mode');
    }
  });

  testWidgets('TV focus overlay reaches Material UI buttons', (tester) async {
    await tester.pumpWidget(app(theme(ButtonStyleMode.expressiveWidgets)));
    final ctx = tester.element(find.byType(mui.FilledButton).first);
    final style = mui.FilledButtonTheme.of(ctx).style;
    expect(style?.overlayColor, isNotNull);
  });
}

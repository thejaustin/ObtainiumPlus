import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/material_ui_bridge.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<Widget> app(ButtonStyleMode? mode) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final plus = PlusSettingsProvider();
    await plus.initializeSettings(prefs);
    if (mode != null) plus.plusButtonStyleMode = mode;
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
    final app = MaterialApp(
      builder: (_, child) => MaterialUiThemeBridge(child: child!),
      home: Scaffold(body: body),
    );
    return mode == null
        ? app
        : ChangeNotifierProvider.value(value: plus, child: app);
  }

  testWidgets('uses Flutter buttons unless the Material UI mode is chosen', (
    tester,
  ) async {
    for (final mode in [null, ButtonStyleMode.pressMorph]) {
      await tester.pumpWidget(await app(mode));
      expect(find.byType(FilledButton), findsWidgets);
      expect(find.byType(mui.FilledButton), findsNothing);
    }
  });

  testWidgets('Material UI mode builds expressive Material UI buttons', (
    tester,
  ) async {
    await tester.pumpWidget(await app(ButtonStyleMode.expressiveWidgets));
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
}

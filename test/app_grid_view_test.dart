import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/components/apps/app_grid_view.dart';
import 'package:obtainium/components/app_grid_tile.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAppsProvider extends ChangeNotifier implements AppsProvider {
  _TestAppsProvider({this.liveByApp = const {}});

  /// What the per-tile icon notifiers hold, by app id.
  final Map<String, AppInMemory?> liveByApp;

  @override
  final Set<String> checkingUpdateIds = const {};
  @override
  final Map<String, AppInMemory> apps = const {};
  @override
  ValueListenable<AppInMemory?> iconListenable(String appId) =>
      ValueNotifier<AppInMemory?>(liveByApp[appId] ?? apps[appId]);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    final translations =
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>;
    Localization.load(
      const Locale('en'),
      translations: Translations(translations),
    );
  });

  AppInMemory makeApp(String id, String name, {bool pinned = false}) {
    final app = App(
      id,
      'https://github.com/example/$id',
      'Author',
      name,
      '1.0.0',
      '1.0.0',
      const [MapEntry('https://example.com/app.apk', 'app.apk')],
      0,
      const {},
      null,
      pinned,
    );
    return AppInMemory(app, null, null, null);
  }

  testWidgets('AppGridView groups pinned apps and respects custom drag order', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'plusPinnedAppsOrder': ['app3', 'app1'],
      'tactileFeedbackEnabled': false,
    });
    final prefs = await SharedPreferences.getInstance();
    final plusSettings = PlusSettingsProvider();
    plusSettings.plusPinnedAppsOrder = ['app3', 'app1'];
    final viewSettings = ViewSettingsProvider()..prefs = prefs;

    final apps = [
      makeApp('app1', 'App One', pinned: true),
      makeApp('app2', 'App Two', pinned: false),
      makeApp('app3', 'App Three', pinned: true),
      makeApp('app4', 'App Four', pinned: false),
    ];

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppsProvider>.value(
            value: _TestAppsProvider(),
          ),
          ChangeNotifierProvider<PlusSettingsProvider>.value(
            value: plusSettings,
          ),
          ChangeNotifierProvider<ViewSettingsProvider>.value(
            value: viewSettings,
          ),
          Provider<SourceProvider>.value(value: SourceProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                AppGridView(
                  apps: apps,
                  onAppTap: (_) {},
                  selectedAppIds: const {},
                  onToggleSelected: (_) {},
                  updateAppIds: const {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Verify pinned section header exists with count 2, and unpinned section also has count 2
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Apps'), findsOneWidget);
    expect(find.text('2'), findsNWidgets(2));

    // Verify all 4 app tiles are rendered
    expect(find.byType(AppGridTile), findsNWidgets(4));

    // Verify App Three and App One exist
    expect(find.text('App Three'), findsOneWidget);
    expect(find.text('App One'), findsOneWidget);

    // Verify Reorder button exists for pinned section with > 1 pinned apps
    expect(find.text('Reorder'), findsOneWidget);

    // Tap Reorder button to enter reorder mode
    await tester.tap(find.text('Reorder'));
    await tester.pump(const Duration(milliseconds: 300));

    // Verify button switches to "Done"
    expect(find.text('Done'), findsOneWidget);

    // Tap Done to exit reorder mode
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(milliseconds: 300));

    // Verify button switches back to "Reorder"
    expect(find.text('Reorder'), findsOneWidget);

    // Verify author display when enabled
    viewSettings.displayShowAuthor = true;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppsProvider>.value(
            value: _TestAppsProvider(),
          ),
          ChangeNotifierProvider<PlusSettingsProvider>.value(
            value: plusSettings,
          ),
          ChangeNotifierProvider<ViewSettingsProvider>.value(
            value: viewSettings,
          ),
          Provider<SourceProvider>.value(value: SourceProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                AppGridView(
                  apps: apps,
                  onAppTap: (_) {},
                  selectedAppIds: const {},
                  onToggleSelected: (_) {},
                  updateAppIds: const {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Author'), findsWidgets);
  });

  // 1x1 transparent PNG
  final png = Uint8List.fromList(const [
    0x89,
    0x50,
    0x4e,
    0x47,
    0x0d,
    0x0a,
    0x1a,
    0x0a,
    0x00,
    0x00,
    0x00,
    0x0d,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x06,
    0x00,
    0x00,
    0x00,
    0x1f,
    0x15,
    0xc4,
    0x89,
    0x00,
    0x00,
    0x00,
    0x0d,
    0x49,
    0x44,
    0x41,
    0x54,
    0x78,
    0x9c,
    0x63,
    0x00,
    0x01,
    0x00,
    0x00,
    0x05,
    0x00,
    0x01,
    0x0d,
    0x0a,
    0x2d,
    0xb4,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4e,
    0x44,
    0xae,
    0x42,
    0x60,
    0x82,
  ]);

  Future<void> pumpTile(
    WidgetTester tester,
    AppInMemory shown,
    AppInMemory? live,
  ) async {
    SharedPreferences.setMockInitialValues({'tactileFeedbackEnabled': false});
    final prefs = await SharedPreferences.getInstance();
    final viewSettings = ViewSettingsProvider()..prefs = prefs;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppsProvider>.value(
            value: _TestAppsProvider(liveByApp: {shown.app.id: live}),
          ),
          ChangeNotifierProvider<PlusSettingsProvider>.value(
            value: PlusSettingsProvider(),
          ),
          ChangeNotifierProvider<ViewSettingsProvider>.value(
            value: viewSettings,
          ),
          Provider<SourceProvider>.value(value: SourceProvider()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                AppGridView(
                  apps: [shown],
                  onAppTap: (_) {},
                  selectedAppIds: const {},
                  onToggleSelected: (_) {},
                  updateAppIds: const {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('tile shows an icon that only the notifier has', (tester) async {
    final shown = makeApp('a', 'App A');
    await pumpTile(tester, shown, shown.copyWith(icon: png));
    expect(
      find.descendant(
        of: find.byType(AppGridTile),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tile keeps its own icon when the notifier snapshot is stale', (
    tester,
  ) async {
    final stale = makeApp('a', 'App A');
    await pumpTile(tester, stale.copyWith(icon: png), stale);
    expect(
      find.descendant(
        of: find.byType(AppGridTile),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
  });

  group('update pill on title', () {
    Future<void> pumpTile(
      WidgetTester tester, {
      required bool titlePill,
      required bool hasUpdate,
      String appName = 'Bluetooth Volume Manager',
      int lines = 2,
      double height = 80 + 10.5 * 1.18,
      double textScale = 1,
      double width = 72,
      bool? cardless,
    }) async {
      SharedPreferences.setMockInitialValues({'tactileFeedbackEnabled': false});
      final prefs = await SharedPreferences.getInstance();
      final plusSettings = PlusSettingsProvider();
      await plusSettings.initializeSettings(prefs);
      plusSettings
        ..plusUpdateExpressiveBadge = true
        ..plusUpdateTitlePill = titlePill
        ..plusAppNameLines = lines;
      if (cardless != null) plusSettings.plusGridCardlessStyle = cardless;
      final app = makeApp('app1', appName);
      if (hasUpdate) app.app.latestVersion = '3.6.4-rc0';
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppsProvider>.value(
              value: _TestAppsProvider(),
            ),
            ChangeNotifierProvider<PlusSettingsProvider>.value(
              value: plusSettings,
            ),
            ChangeNotifierProvider<ViewSettingsProvider>.value(
              value: ViewSettingsProvider()..prefs = prefs,
            ),
            Provider<SourceProvider>.value(value: SourceProvider()),
          ],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                // A tile of the five-column phone grid.
                child: SizedBox(
                  width: width,
                  height: height,
                  child: AppGridTile(
                    appInMemory: app,
                    hasUpdate: hasUpdate,
                    isSelected: false,
                    onTap: () {},
                    onLongPress: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    }

    final name = find.text('Bluetooth Volume Manager');
    final arrow = find.byIcon(Icons.arrow_downward_rounded);

    testWidgets('keeps the name readable on a tiny tile', (tester) async {
      await pumpTile(tester, titlePill: true, hasUpdate: true);
      expect(tester.getSize(name).height, greaterThanOrEqualTo(10));
      expect(arrow, findsOneWidget);
      expect(
        tester.getTopLeft(arrow).dy,
        closeTo(tester.getCenter(name).dy, 10),
      );
      expect(find.text('3.6.4-rc0'), findsNothing);
    });

    testWidgets('a long name uses a second line, or one when set to one', (
      tester,
    ) async {
      await pumpTile(
        tester,
        titlePill: true,
        hasUpdate: true,
        appName: 'Blue Moon',
      );
      final two = tester.getSize(find.text('Blue Moon')).height;
      expect(two, greaterThan(20));
      await tester.pumpWidget(const SizedBox());
      await pumpTile(
        tester,
        titlePill: true,
        hasUpdate: true,
        appName: 'Blue Moon',
        lines: 1,
        height: 80,
      );
      expect(tester.getSize(find.text('Blue Moon')).height, lessThan(two));
    });

    test('small tiles grow by the extra lines, roomy ones only past two', () {
      double h(double base, int lines) =>
          AppGridDelegate.tileHeight(base, lines, 12);
      expect([h(80, 1), h(80, 2), h(80, 3)], [80, 92, 104]);
      expect([h(180, 1), h(180, 2), h(180, 3)], [180, 180, 192]);
      // A roomy tile never ends up shorter than the tallest small one.
      expect(h(128, 3), greaterThan(h(127, 3)));
    });

    testWidgets('three lines fit a tiny tile at large text', (tester) async {
      for (final scale in [1.0, 1.3, 1.6]) {
        for (final hasUpdate in [true, false]) {
          await tester.pumpWidget(const SizedBox());
          await pumpTile(
            tester,
            titlePill: true,
            hasUpdate: hasUpdate,
            appName: 'One Two Six Ten',
            lines: 3,
            textScale: scale,
            height: AppGridDelegate.tileHeight(80, 3, 10.5 * scale * 1.18),
          );
        }
      }
    });

    // Five columns with a large display size: tiles this low made the icon
    // size limits cross, and every tile showed an error instead of the app.
    testWidgets('builds on very low tiles', (tester) async {
      for (final cardless in [true, false]) {
        for (final base in [50.0, 56.0, 59.0, 62.0]) {
          for (final lines in [1, 2, 3]) {
            await tester.pumpWidget(const SizedBox());
            await pumpTile(
              tester,
              titlePill: true,
              hasUpdate: true,
              lines: lines,
              width: base,
              height: AppGridDelegate.tileHeight(base, lines, 10.5 * 1.18),
              cardless: cardless,
            );
          }
        }
      }
    });

    // The same tiles used to cut the second name line in half.
    testWidgets('very low tiles show every name line in full', (tester) async {
      final cut = <String>[];
      for (final scale in [0.85, 1.0, 1.3, 1.6]) {
        for (final base in [50.0, 59.0, 66.0, 74.0]) {
          for (final lines in [1, 2, 3]) {
            for (final hasUpdate in [true, false]) {
              await tester.pumpWidget(const SizedBox());
              await pumpTile(
                tester,
                titlePill: true,
                hasUpdate: hasUpdate,
                appName: 'A B C D E F G H',
                lines: lines,
                textScale: scale,
                width: base,
                height: AppGridDelegate.tileHeight(
                  base,
                  lines,
                  AppGridDelegate.lineHeightFor(TextScaler.linear(scale)),
                ),
                cardless: true,
              );
              final text = tester.renderObject<RenderBox>(
                find.text('A B C D E F G H'),
              );
              final missing =
                  text.getMaxIntrinsicHeight(text.size.width) -
                  text.size.height;
              if (missing > 0.5) {
                cut.add('scale $scale base $base lines $lines: $missing');
              }
            }
          }
        }
      }
      expect(cut, isEmpty);
    });

    testWidgets('leaves apps without an update alone', (tester) async {
      await pumpTile(tester, titlePill: true, hasUpdate: false);
      expect(name, findsOneWidget);
      expect(arrow, findsNothing);
    });

    testWidgets('off keeps the version pill', (tester) async {
      await pumpTile(tester, titlePill: false, hasUpdate: true);
      expect(find.text('3.6.4-rc0'), findsOneWidget);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/components/nav/plus_floating_nav_bar.dart';
import 'package:obtainium/pages/home.dart';
import 'package:obtainium/utils/app_shapes.dart';

void main() {
  final pages = [
    NavigationPageItem('one', Icons.apps, const SizedBox()),
    NavigationPageItem('two', Icons.download, const SizedBox()),
    NavigationPageItem('three', Icons.settings, const SizedBox()),
  ];

  Future<void> pump(
    WidgetTester tester, {
    int index = 0,
    bool always = false,
    bool hide = false,
    double radius = 28,
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
    ValueChanged<int>? onSelected,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: applyAppShapes(ThemeData(), AppShapes(radius: radius)),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: PlusFloatingNavBar(
                    pages: pages,
                    currentIndex: index,
                    onDestinationSelected: onSelected ?? (_) {},
                    animationsEnabled: false,
                    alwaysShowLabels: always,
                    hideLabels: hide,
                    badges: const {0: 15},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final bar = find.byType(PlusFloatingNavBar);
  final pill = find.byKey(const ValueKey('nav_pill'));
  double y(WidgetTester t, IconData icon) => t.getCenter(find.byIcon(icon)).dy;

  testWidgets('icons without a visible label are centred in the bar', (
    tester,
  ) async {
    await pump(tester);
    final middle = tester.getCenter(bar).dy;
    expect(y(tester, Icons.download), moreOrLessEquals(middle, epsilon: 0.5));
    expect(y(tester, Icons.settings), moreOrLessEquals(middle, epsilon: 0.5));
    expect(
      y(tester, Icons.apps),
      moreOrLessEquals(tester.getCenter(pill).dy, epsilon: 0.5),
    );

    await pump(tester, index: 1);
    expect(y(tester, Icons.apps), moreOrLessEquals(middle, epsilon: 0.5));
    expect(
      y(tester, Icons.download),
      moreOrLessEquals(tester.getCenter(pill).dy, epsilon: 0.5),
    );
  });

  testWidgets('with labels off, the bar is shorter and everything centred', (
    tester,
  ) async {
    await pump(tester);
    final labelled = tester.getSize(bar).height;
    await pump(tester, hide: true);
    expect(tester.getSize(bar).height, lessThan(labelled));
    expect(tester.getSize(bar).height, greaterThanOrEqualTo(48));
    final middle = tester.getCenter(bar).dy;
    expect(tester.getCenter(pill).dy, moreOrLessEquals(middle, epsilon: 0.5));
    expect(y(tester, Icons.apps), moreOrLessEquals(middle, epsilon: 0.5));
  });

  testWidgets('the selected pill follows the corner radius setting', (
    tester,
  ) async {
    double radiusNow() {
      final shape =
          (tester.widget<Container>(pill).decoration! as ShapeDecoration).shape
              as RoundedRectangleBorder;
      return (shape.borderRadius as BorderRadius).topLeft.x;
    }

    await pump(tester, radius: 0);
    expect(radiusNow(), 0);
    await pump(tester, radius: 12);
    expect(radiusNow(), 6);
    await pump(tester, radius: 28);
    expect(radiusNow(), 18);
  });

  testWidgets('large text grows the bar instead of clipping labels', (
    tester,
  ) async {
    await pump(tester, always: true);
    final normal = tester.getSize(bar).height;
    await pump(tester, always: true, textScale: 2);
    expect(tester.getSize(bar).height, greaterThan(normal));
    expect(
      tester.getBottomLeft(find.text('one')).dy,
      lessThanOrEqualTo(tester.getBottomLeft(bar).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the pill sits on the selected tab in right-to-left layouts', (
    tester,
  ) async {
    await pump(tester, direction: TextDirection.rtl);
    expect(
      tester.getCenter(pill).dx,
      moreOrLessEquals(tester.getCenter(find.byIcon(Icons.apps)).dx),
    );
  });

  testWidgets('each tab is one screen reader stop and can be tapped', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    int? tapped;
    await pump(tester, always: true, onSelected: (i) => tapped = i);
    expect(find.bySemanticsLabel('one'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('one')),
      isSemantics(label: 'one', value: '15', isButton: true, isSelected: true),
    );
    await tester.tap(find.byIcon(Icons.settings));
    expect(tapped, 2);
    handle.dispose();
  });
}

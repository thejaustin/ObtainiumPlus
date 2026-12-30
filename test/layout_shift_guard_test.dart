import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/components/common/layout_shift_guard.dart';

void main() {
  late LayoutShiftController controller;
  late ValueNotifier<double> bannerHeight;
  late ScrollController scroll;
  late List<int> taps;

  Future<void> pumpList(WidgetTester tester) async {
    controller = LayoutShiftController();
    bannerHeight = ValueNotifier<double>(100);
    scroll = ScrollController();
    taps = [];
    addTearDown(controller.dispose);
    addTearDown(bannerHeight.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(
              child: LayoutShiftSource(
                controller: controller,
                child: ValueListenableBuilder<double>(
                  valueListenable: bannerHeight,
                  builder: (_, height, _) => AnimatedContainer(
                    duration: const Duration(milliseconds: 380),
                    height: height,
                  ),
                ),
              ),
            ),
            SliverLayoutShiftGuard(
              controller: controller,
              sliver: SliverList.builder(
                itemCount: 30,
                itemBuilder: (_, i) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps.add(i),
                  child: SizedBox(height: 100, child: Text('item $i')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
  }

  // Item 0 sits at y 100..200 with the banner shown, item 1 once it is gone.
  const target = Offset(400, 150);

  testWidgets('taps work normally before any shift', (tester) async {
    await pumpList(tester);
    await tester.tapAt(target);
    expect(taps, [0]);
  });

  testWidgets('taps are ignored while the list moves and just after', (
    tester,
  ) async {
    await pumpList(tester);
    bannerHeight.value = 0;
    await tester.pump();
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    // Fully collapsed: the same spot now holds item 1.
    expect(tester.getTopLeft(find.text('item 1')).dy, 100);
    await tester.tapAt(target);
    expect(taps, isEmpty);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tapAt(target);
    expect(taps, [1]);
  });

  testWidgets('a press begun before the shift lands on its own item', (
    tester,
  ) async {
    await pumpList(tester);
    final press = await tester.startGesture(target);
    bannerHeight.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await press.up();
    expect(taps, [0]);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('scrolling still works while the list moves', (tester) async {
    await pumpList(tester);
    bannerHeight.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(controller.value, isTrue);
    await tester.dragFrom(const Offset(400, 400), const Offset(0, -200));
    expect(scroll.offset, greaterThan(0));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/theme_builder.dart';

// Press-morph button style: rest on the user's shape, tighten on press.
void main() {
  ThemeData build({
    bool expressive = true,
    double? radius = 28, // the app always passes a radius (default 28)
    ButtonStyleMode mode = ButtonStyleMode.pressMorph,
    double depth = 0.5,
  }) => ThemeBuilder.buildTheme(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
    useSystemFont: false,
    plusEnableMaterialExpressive: expressive,
    cornerRadius: radius,
    buttonStyleMode: mode,
    buttonMorphDepth: depth,
  );

  ButtonStyle? Function(ThemeData)? pick(int i) => [
    (ThemeData t) => t.filledButtonTheme.style,
    (ThemeData t) => t.elevatedButtonTheme.style,
    (ThemeData t) => t.textButtonTheme.style,
    (ThemeData t) => t.outlinedButtonTheme.style,
  ][i];

  RoundedSuperellipseBorder shape(ButtonStyle? s, Set<WidgetState> st) =>
      s!.shape!.resolve(st) as RoundedSuperellipseBorder;

  test(
    'pressMorph tightens the corner on press, with the app default radius',
    () {
      final t = build();
      for (var i = 0; i < 4; i++) {
        final style = pick(i)!(t);
        final rest = shape(style, {});
        final pressed = shape(style, {WidgetState.pressed});
        expect(rest.borderRadius, BorderRadius.circular(24));
        expect(pressed.borderRadius, BorderRadius.circular(12));
      }
    },
  );

  test('depth scales the pressed radius and is clamped', () {
    for (final (depth, expected) in [(0.2, 19.2), (0.9, 2.4), (5.0, 2.4)]) {
      final style = pick(0)!(build(depth: depth));
      final pressed = shape(style, {WidgetState.pressed});
      final radius = pressed.borderRadius as BorderRadius;
      expect(radius.topLeft.x, closeTo(expected, 0.001));
    }
  });

  test('depth only applies in pressMorph, where its slider is shown', () {
    final style = pick(0)!(
      build(mode: ButtonStyleMode.expressiveWidgets, depth: 0.9),
    );
    final pressed = shape(style, {WidgetState.pressed});
    expect(pressed.borderRadius, BorderRadius.circular(12));
  });

  test('morph animates: the midpoint lies between rest and pressed', () {
    final style = build().filledButtonTheme.style;
    final rest = shape(style, {});
    final pressed = shape(style, {WidgetState.pressed});
    final mid =
        ShapeBorder.lerp(rest, pressed, 0.5)! as RoundedSuperellipseBorder;
    final r = (mid.borderRadius as BorderRadius).topLeft.x;
    expect(r, greaterThan(12));
    expect(r, lessThan(24));
  });

  test('standard mode and non-M3E keep a fixed shape', () {
    for (final t in [
      build(mode: ButtonStyleMode.standard),
      build(expressive: false),
    ]) {
      final s = t.filledButtonTheme.style!;
      expect(
        s.shape!.resolve({WidgetState.pressed}),
        s.shape!.resolve(<WidgetState>{}),
      );
    }
  });

  test('animations off removes the morph duration', () {
    final t = ThemeBuilder.buildTheme(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      useSystemFont: false,
      cornerRadius: 28,
      buttonStyleMode: ButtonStyleMode.pressMorph,
      animateButtons: false,
    );
    expect(t.filledButtonTheme.style!.animationDuration, Duration.zero);
  });

  // The app always runs applyAppShapes after the builder; it used to replace
  // the press-morph shape with a fixed one.
  test('press morph survives applyAppShapes, for every shape family', () {
    double radius(OutlinedBorder b) => switch (b) {
      RoundedRectangleBorder(:final BorderRadius borderRadius) ||
      RoundedSuperellipseBorder(:final BorderRadius borderRadius) ||
      BeveledRectangleBorder(
        :final BorderRadius borderRadius,
      ) => borderRadius.topLeft.x,
      _ => throw StateError('unexpected $b'),
    };
    for (final family in ShapeFamily.values) {
      final t = applyAppShapes(
        build(depth: 0.75),
        AppShapes(
          family: family,
          radiusOverrides: const {ShapeRole.button: 20},
        ),
        pressedButtonScale: ThemeBuilder.pressedButtonScale(
          expressive: true,
          mode: ButtonStyleMode.pressMorph,
          depth: 0.75,
        ),
      );
      for (var i = 0; i < 4; i++) {
        final shape = pick(i)!(t)!.shape!;
        final rest = shape.resolve({})!;
        final pressed = shape.resolve({WidgetState.pressed})!;
        expect(radius(rest), 20);
        expect(radius(pressed), closeTo(5, 0.001));
        expect(pressed.runtimeType, rest.runtimeType);
      }
    }
  });

  test('pressedButtonScale is 1 (no morph) in standard and non-M3E', () {
    double scale(bool e, ButtonStyleMode m) =>
        ThemeBuilder.pressedButtonScale(expressive: e, mode: m, depth: 0.9);
    expect(scale(true, ButtonStyleMode.standard), 1);
    expect(scale(false, ButtonStyleMode.pressMorph), 1);
    expect(scale(true, ButtonStyleMode.pressMorph), closeTo(0.1, 0.001));
    expect(scale(true, ButtonStyleMode.expressiveWidgets), 0.5);
  });
}

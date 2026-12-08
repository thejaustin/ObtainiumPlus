import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/theme_builder.dart';

// Press-morph button style: rest on the user's shape, tighten on press.
void main() {
  ThemeData build({
    bool expressive = true,
    double? radius = 28, // the app always passes a radius (default 28)
    ButtonStyleMode mode = ButtonStyleMode.pressMorph,
  }) => ThemeBuilder.buildTheme(
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
    useSystemFont: false,
    plusEnableMaterialExpressive: expressive,
    cornerRadius: radius,
    buttonStyleMode: mode,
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
}

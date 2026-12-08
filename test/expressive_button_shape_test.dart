import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obtainium/utils/theme_builder.dart';

// M3E buttons rest as a stadium and morph to a smaller corner when pressed.
void main() {
  ThemeData build({required bool expressive, double? radius}) =>
      ThemeBuilder.buildTheme(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useSystemFont: false,
        plusEnableMaterialExpressive: expressive,
        cornerRadius: radius,
      );

  ShapeBorder? shape(ButtonStyle? s, Set<WidgetState> states) =>
      s?.shape?.resolve(states);

  test('expressive default buttons morph from stadium on press', () {
    final t = build(expressive: true);
    for (final style in [
      t.filledButtonTheme.style,
      t.elevatedButtonTheme.style,
      t.textButtonTheme.style,
      t.outlinedButtonTheme.style,
    ]) {
      expect(shape(style, {}), isA<StadiumBorder>());
      expect(shape(style, {WidgetState.pressed}), isNot(isA<StadiumBorder>()));
    }
  });

  test('custom corner radius or non-expressive keeps a fixed shape', () {
    for (final t in [
      build(expressive: true, radius: 8),
      build(expressive: false),
    ]) {
      final rest = shape(t.filledButtonTheme.style, {});
      expect(shape(t.filledButtonTheme.style, {WidgetState.pressed}), rest);
    }
  });
}

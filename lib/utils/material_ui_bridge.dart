import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:obtainium/components/common/app_buttons.dart';

/// Some dependencies (animations 3.x, flex_color_picker, cupertino_ui) are
/// built on the decoupled `material_ui` package and read *its* `Theme`, a
/// different InheritedWidget from Flutter's. Without one above them they fall
/// back to the stock light theme — e.g. page transitions filled the System
/// updates tab with a white canvas in dark mode. This mirrors the app's
/// active Flutter theme into a `material_ui` Theme.
class MaterialUiThemeBridge extends StatelessWidget {
  final Widget child;

  const MaterialUiThemeBridge({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return mui.Theme(
      data: materialUiThemeFrom(
        theme,
        expressiveButtons: useMaterialUiButtons(context),
      ),
      child: child,
    );
  }
}

const _expressive = mui.StyleVariant.material3Expressive;

mui.ThemeData materialUiThemeFrom(
  ThemeData theme, {
  bool expressiveButtons = false,
}) {
  final c = theme.colorScheme;
  return mui.ThemeData(
    useMaterial3: true,
    colorScheme: mui.ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      primaryContainer: c.primaryContainer,
      onPrimaryContainer: c.onPrimaryContainer,
      primaryFixed: c.primaryFixed,
      primaryFixedDim: c.primaryFixedDim,
      onPrimaryFixed: c.onPrimaryFixed,
      onPrimaryFixedVariant: c.onPrimaryFixedVariant,
      secondary: c.secondary,
      onSecondary: c.onSecondary,
      secondaryContainer: c.secondaryContainer,
      onSecondaryContainer: c.onSecondaryContainer,
      secondaryFixed: c.secondaryFixed,
      secondaryFixedDim: c.secondaryFixedDim,
      onSecondaryFixed: c.onSecondaryFixed,
      onSecondaryFixedVariant: c.onSecondaryFixedVariant,
      tertiary: c.tertiary,
      onTertiary: c.onTertiary,
      tertiaryContainer: c.tertiaryContainer,
      onTertiaryContainer: c.onTertiaryContainer,
      tertiaryFixed: c.tertiaryFixed,
      tertiaryFixedDim: c.tertiaryFixedDim,
      onTertiaryFixed: c.onTertiaryFixed,
      onTertiaryFixedVariant: c.onTertiaryFixedVariant,
      error: c.error,
      onError: c.onError,
      errorContainer: c.errorContainer,
      onErrorContainer: c.onErrorContainer,
      surface: c.surface,
      onSurface: c.onSurface,
      surfaceDim: c.surfaceDim,
      surfaceBright: c.surfaceBright,
      surfaceContainerLowest: c.surfaceContainerLowest,
      surfaceContainerLow: c.surfaceContainerLow,
      surfaceContainer: c.surfaceContainer,
      surfaceContainerHigh: c.surfaceContainerHigh,
      surfaceContainerHighest: c.surfaceContainerHighest,
      onSurfaceVariant: c.onSurfaceVariant,
      outline: c.outline,
      outlineVariant: c.outlineVariant,
      shadow: c.shadow,
      scrim: c.scrim,
      inverseSurface: c.inverseSurface,
      onInverseSurface: c.onInverseSurface,
      inversePrimary: c.inversePrimary,
      surfaceTint: c.surfaceTint,
    ),
    filledButtonTheme: expressiveButtons
        ? const mui.FilledButtonThemeData(variant: _expressive)
        : null,
    elevatedButtonTheme: expressiveButtons
        ? const mui.ElevatedButtonThemeData(variant: _expressive)
        : null,
    outlinedButtonTheme: expressiveButtons
        ? const mui.OutlinedButtonThemeData(variant: _expressive)
        : null,
    iconButtonTheme: expressiveButtons
        ? const mui.IconButtonThemeData(variant: _expressive)
        : null,
    canvasColor: theme.canvasColor,
    scaffoldBackgroundColor: theme.scaffoldBackgroundColor,
    fontFamily: theme.textTheme.bodyMedium?.fontFamily,
  );
}

import 'package:flutter/material.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:provider/provider.dart';

// Buttons that follow the "Button style" setting. With "Expressive (Material UI
// buttons)" selected they render the material_ui package's expressive variants;
// otherwise they are Flutter's own buttons. Constructors mirror Flutter's, so a
// call site only changes its class name. `style` stays Flutter's ButtonStyle and
// is converted for the Material UI widgets.

/// Whether the Material UI expressive buttons are active. Safe without a
/// provider (tests, error screens): falls back to Flutter's buttons.
bool useMaterialUiButtons(BuildContext context) {
  try {
    return context.select<PlusSettingsProvider, bool>(
      (p) =>
          p.plusEnableMaterialExpressive &&
          p.plusButtonStyleMode == ButtonStyleMode.expressiveWidgets,
    );
  } on ProviderNotFoundException {
    return false;
  }
}

mui.IconAlignment? _muiAlign(IconAlignment? a) =>
    a == null ? null : mui.IconAlignment.values.byName(a.name);

mui.VisualDensity? _muiDensity(VisualDensity? d) => d == null
    ? null
    : mui.VisualDensity(horizontal: d.horizontal, vertical: d.vertical);

mui.ButtonStyle? toMuiButtonStyle(ButtonStyle? s) {
  if (s == null) return null;
  return mui.ButtonStyle(
    textStyle: s.textStyle,
    backgroundColor: s.backgroundColor,
    foregroundColor: s.foregroundColor,
    overlayColor: s.overlayColor,
    shadowColor: s.shadowColor,
    surfaceTintColor: s.surfaceTintColor,
    elevation: s.elevation,
    padding: s.padding,
    minimumSize: s.minimumSize,
    fixedSize: s.fixedSize,
    maximumSize: s.maximumSize,
    iconColor: s.iconColor,
    iconSize: s.iconSize,
    iconAlignment: _muiAlign(s.iconAlignment),
    side: s.side,
    shape: s.shape,
    mouseCursor: s.mouseCursor,
    visualDensity: _muiDensity(s.visualDensity),
    tapTargetSize: s.tapTargetSize == null
        ? null
        : mui.MaterialTapTargetSize.values.byName(s.tapTargetSize!.name),
    animationDuration: s.animationDuration,
    enableFeedback: s.enableFeedback,
    alignment: s.alignment,
    backgroundBuilder: s.backgroundBuilder,
    foregroundBuilder: s.foregroundBuilder,
  );
}

class AppFilledButton extends StatelessWidget {
  const AppFilledButton({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    required Widget this.child,
  }) : icon = null,
       label = null,
       iconAlignment = null,
       _v = 0;

  const AppFilledButton.icon({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.icon,
    required Widget this.label,
    this.iconAlignment,
  }) : child = null,
       _v = 1;

  const AppFilledButton.tonal({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    required Widget this.child,
  }) : icon = null,
       label = null,
       iconAlignment = null,
       _v = 2;

  const AppFilledButton.tonalIcon({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.icon,
    required Widget this.label,
    this.iconAlignment,
  }) : child = null,
       _v = 3;

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHover;
  final ValueChanged<bool>? onFocusChange;
  final ButtonStyle? style;
  final FocusNode? focusNode;
  final bool autofocus;
  final Clip clipBehavior;
  final WidgetStatesController? statesController;
  final Widget? child;
  final Widget? icon;
  final Widget? label;
  final IconAlignment? iconAlignment;
  final int _v;

  @override
  Widget build(BuildContext context) {
    if (useMaterialUiButtons(context)) {
      return switch (_v) {
        0 => mui.FilledButton(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          child: child!,
        ),
        1 => mui.FilledButton.icon(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          icon: icon,
          label: label!,
          iconAlignment: _muiAlign(iconAlignment),
        ),
        2 => mui.FilledButton.tonal(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          child: child!,
        ),
        3 => mui.FilledButton.tonalIcon(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          icon: icon,
          label: label!,
          iconAlignment: _muiAlign(iconAlignment),
        ),
        _ => throw StateError('unreachable'),
      };
    }
    return switch (_v) {
      0 => FilledButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: child!,
      ),
      1 => FilledButton.icon(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: icon,
        label: label!,
        iconAlignment: iconAlignment,
      ),
      2 => FilledButton.tonal(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: child!,
      ),
      3 => FilledButton.tonalIcon(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: icon,
        label: label!,
        iconAlignment: iconAlignment,
      ),
      _ => throw StateError('unreachable'),
    };
  }
}

class AppElevatedButton extends StatelessWidget {
  const AppElevatedButton({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    required Widget this.child,
  }) : icon = null,
       label = null,
       iconAlignment = null,
       _v = 0;

  const AppElevatedButton.icon({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.icon,
    required Widget this.label,
    this.iconAlignment,
  }) : child = null,
       _v = 1;

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHover;
  final ValueChanged<bool>? onFocusChange;
  final ButtonStyle? style;
  final FocusNode? focusNode;
  final bool autofocus;
  final Clip clipBehavior;
  final WidgetStatesController? statesController;
  final Widget? child;
  final Widget? icon;
  final Widget? label;
  final IconAlignment? iconAlignment;
  final int _v;

  @override
  Widget build(BuildContext context) {
    if (useMaterialUiButtons(context)) {
      return switch (_v) {
        0 => mui.ElevatedButton(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          child: child!,
        ),
        1 => mui.ElevatedButton.icon(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          icon: icon,
          label: label!,
          iconAlignment: _muiAlign(iconAlignment),
        ),
        _ => throw StateError('unreachable'),
      };
    }
    return switch (_v) {
      0 => ElevatedButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: child!,
      ),
      1 => ElevatedButton.icon(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: icon,
        label: label!,
        iconAlignment: iconAlignment,
      ),
      _ => throw StateError('unreachable'),
    };
  }
}

class AppOutlinedButton extends StatelessWidget {
  const AppOutlinedButton({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    required Widget this.child,
  }) : icon = null,
       label = null,
       iconAlignment = null,
       _v = 0;

  const AppOutlinedButton.icon({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.onHover,
    this.onFocusChange,
    this.style,
    this.focusNode,
    this.autofocus = false,
    this.clipBehavior = Clip.none,
    this.statesController,
    this.icon,
    required Widget this.label,
    this.iconAlignment,
  }) : child = null,
       _v = 1;

  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHover;
  final ValueChanged<bool>? onFocusChange;
  final ButtonStyle? style;
  final FocusNode? focusNode;
  final bool autofocus;
  final Clip clipBehavior;
  final WidgetStatesController? statesController;
  final Widget? child;
  final Widget? icon;
  final Widget? label;
  final IconAlignment? iconAlignment;
  final int _v;

  @override
  Widget build(BuildContext context) {
    if (useMaterialUiButtons(context)) {
      return switch (_v) {
        0 => mui.OutlinedButton(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          child: child!,
        ),
        1 => mui.OutlinedButton.icon(
          onPressed: onPressed,
          onLongPress: onLongPress,
          onHover: onHover,
          onFocusChange: onFocusChange,
          style: toMuiButtonStyle(style),
          focusNode: focusNode,
          autofocus: autofocus,
          clipBehavior: clipBehavior,
          statesController: statesController,
          icon: icon,
          label: label!,
          iconAlignment: _muiAlign(iconAlignment),
        ),
        _ => throw StateError('unreachable'),
      };
    }
    return switch (_v) {
      0 => OutlinedButton(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        child: child!,
      ),
      1 => OutlinedButton.icon(
        onPressed: onPressed,
        onLongPress: onLongPress,
        onHover: onHover,
        onFocusChange: onFocusChange,
        style: style,
        focusNode: focusNode,
        autofocus: autofocus,
        clipBehavior: clipBehavior,
        statesController: statesController,
        icon: icon,
        label: label!,
        iconAlignment: iconAlignment,
      ),
      _ => throw StateError('unreachable'),
    };
  }
}

class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    this.iconSize,
    this.visualDensity,
    this.padding,
    this.alignment,
    this.splashRadius,
    this.color,
    this.focusColor,
    this.hoverColor,
    this.highlightColor,
    this.splashColor,
    this.disabledColor,
    required this.onPressed,
    this.onHover,
    this.onLongPress,
    this.mouseCursor,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
    this.enableFeedback,
    this.constraints,
    this.style,
    this.isSelected,
    this.selectedIcon,
    this.statesController,
    required this.icon,
  }) : _v = 0;

  const AppIconButton.filled({
    super.key,
    this.iconSize,
    this.visualDensity,
    this.padding,
    this.alignment,
    this.splashRadius,
    this.color,
    this.focusColor,
    this.hoverColor,
    this.highlightColor,
    this.splashColor,
    this.disabledColor,
    required this.onPressed,
    this.onHover,
    this.onLongPress,
    this.mouseCursor,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
    this.enableFeedback,
    this.constraints,
    this.style,
    this.isSelected,
    this.selectedIcon,
    this.statesController,
    required this.icon,
  }) : _v = 1;

  const AppIconButton.filledTonal({
    super.key,
    this.iconSize,
    this.visualDensity,
    this.padding,
    this.alignment,
    this.splashRadius,
    this.color,
    this.focusColor,
    this.hoverColor,
    this.highlightColor,
    this.splashColor,
    this.disabledColor,
    required this.onPressed,
    this.onHover,
    this.onLongPress,
    this.mouseCursor,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
    this.enableFeedback,
    this.constraints,
    this.style,
    this.isSelected,
    this.selectedIcon,
    this.statesController,
    required this.icon,
  }) : _v = 2;

  const AppIconButton.outlined({
    super.key,
    this.iconSize,
    this.visualDensity,
    this.padding,
    this.alignment,
    this.splashRadius,
    this.color,
    this.focusColor,
    this.hoverColor,
    this.highlightColor,
    this.splashColor,
    this.disabledColor,
    required this.onPressed,
    this.onHover,
    this.onLongPress,
    this.mouseCursor,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
    this.enableFeedback,
    this.constraints,
    this.style,
    this.isSelected,
    this.selectedIcon,
    this.statesController,
    required this.icon,
  }) : _v = 3;

  final double? iconSize;
  final VisualDensity? visualDensity;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry? alignment;
  final double? splashRadius;
  final Color? color;
  final Color? focusColor;
  final Color? hoverColor;
  final Color? highlightColor;
  final Color? splashColor;
  final Color? disabledColor;
  final VoidCallback? onPressed;
  final ValueChanged<bool>? onHover;
  final VoidCallback? onLongPress;
  final MouseCursor? mouseCursor;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? tooltip;
  final bool? enableFeedback;
  final BoxConstraints? constraints;
  final ButtonStyle? style;
  final bool? isSelected;
  final Widget? selectedIcon;
  final WidgetStatesController? statesController;
  final Widget icon;
  final int _v;

  @override
  Widget build(BuildContext context) {
    if (useMaterialUiButtons(context)) {
      final ms = toMuiButtonStyle(style);
      return switch (_v) {
        0 => mui.IconButton(
          iconSize: iconSize,
          visualDensity: _muiDensity(visualDensity),
          padding: padding,
          alignment: alignment,
          splashRadius: splashRadius,
          color: color,
          focusColor: focusColor,
          hoverColor: hoverColor,
          highlightColor: highlightColor,
          splashColor: splashColor,
          disabledColor: disabledColor,
          onPressed: onPressed,
          onHover: onHover,
          onLongPress: onLongPress,
          mouseCursor: mouseCursor,
          focusNode: focusNode,
          autofocus: autofocus,
          tooltip: tooltip,
          enableFeedback: enableFeedback,
          constraints: constraints,
          style: ms,
          isSelected: isSelected,
          selectedIcon: selectedIcon,
          statesController: statesController,
          icon: icon,
        ),
        1 => mui.IconButton.filled(
          iconSize: iconSize,
          visualDensity: _muiDensity(visualDensity),
          padding: padding,
          alignment: alignment,
          splashRadius: splashRadius,
          color: color,
          focusColor: focusColor,
          hoverColor: hoverColor,
          highlightColor: highlightColor,
          splashColor: splashColor,
          disabledColor: disabledColor,
          onPressed: onPressed,
          onHover: onHover,
          onLongPress: onLongPress,
          mouseCursor: mouseCursor,
          focusNode: focusNode,
          autofocus: autofocus,
          tooltip: tooltip,
          enableFeedback: enableFeedback,
          constraints: constraints,
          style: ms,
          isSelected: isSelected,
          selectedIcon: selectedIcon,
          statesController: statesController,
          icon: icon,
        ),
        2 => mui.IconButton.filledTonal(
          iconSize: iconSize,
          visualDensity: _muiDensity(visualDensity),
          padding: padding,
          alignment: alignment,
          splashRadius: splashRadius,
          color: color,
          focusColor: focusColor,
          hoverColor: hoverColor,
          highlightColor: highlightColor,
          splashColor: splashColor,
          disabledColor: disabledColor,
          onPressed: onPressed,
          onHover: onHover,
          onLongPress: onLongPress,
          mouseCursor: mouseCursor,
          focusNode: focusNode,
          autofocus: autofocus,
          tooltip: tooltip,
          enableFeedback: enableFeedback,
          constraints: constraints,
          style: ms,
          isSelected: isSelected,
          selectedIcon: selectedIcon,
          statesController: statesController,
          icon: icon,
        ),
        3 => mui.IconButton.outlined(
          iconSize: iconSize,
          visualDensity: _muiDensity(visualDensity),
          padding: padding,
          alignment: alignment,
          splashRadius: splashRadius,
          color: color,
          focusColor: focusColor,
          hoverColor: hoverColor,
          highlightColor: highlightColor,
          splashColor: splashColor,
          disabledColor: disabledColor,
          onPressed: onPressed,
          onHover: onHover,
          onLongPress: onLongPress,
          mouseCursor: mouseCursor,
          focusNode: focusNode,
          autofocus: autofocus,
          tooltip: tooltip,
          enableFeedback: enableFeedback,
          constraints: constraints,
          style: ms,
          isSelected: isSelected,
          selectedIcon: selectedIcon,
          statesController: statesController,
          icon: icon,
        ),
        _ => throw StateError('unreachable'),
      };
    }
    return switch (_v) {
      0 => IconButton(
        iconSize: iconSize,
        visualDensity: visualDensity,
        padding: padding,
        alignment: alignment,
        splashRadius: splashRadius,
        color: color,
        focusColor: focusColor,
        hoverColor: hoverColor,
        highlightColor: highlightColor,
        splashColor: splashColor,
        disabledColor: disabledColor,
        onPressed: onPressed,
        onHover: onHover,
        onLongPress: onLongPress,
        mouseCursor: mouseCursor,
        focusNode: focusNode,
        autofocus: autofocus,
        tooltip: tooltip,
        enableFeedback: enableFeedback,
        constraints: constraints,
        style: style,
        isSelected: isSelected,
        selectedIcon: selectedIcon,
        statesController: statesController,
        icon: icon,
      ),
      1 => IconButton.filled(
        iconSize: iconSize,
        visualDensity: visualDensity,
        padding: padding,
        alignment: alignment,
        splashRadius: splashRadius,
        color: color,
        focusColor: focusColor,
        hoverColor: hoverColor,
        highlightColor: highlightColor,
        splashColor: splashColor,
        disabledColor: disabledColor,
        onPressed: onPressed,
        onHover: onHover,
        onLongPress: onLongPress,
        mouseCursor: mouseCursor,
        focusNode: focusNode,
        autofocus: autofocus,
        tooltip: tooltip,
        enableFeedback: enableFeedback,
        constraints: constraints,
        style: style,
        isSelected: isSelected,
        selectedIcon: selectedIcon,
        statesController: statesController,
        icon: icon,
      ),
      2 => IconButton.filledTonal(
        iconSize: iconSize,
        visualDensity: visualDensity,
        padding: padding,
        alignment: alignment,
        splashRadius: splashRadius,
        color: color,
        focusColor: focusColor,
        hoverColor: hoverColor,
        highlightColor: highlightColor,
        splashColor: splashColor,
        disabledColor: disabledColor,
        onPressed: onPressed,
        onHover: onHover,
        onLongPress: onLongPress,
        mouseCursor: mouseCursor,
        focusNode: focusNode,
        autofocus: autofocus,
        tooltip: tooltip,
        enableFeedback: enableFeedback,
        constraints: constraints,
        style: style,
        isSelected: isSelected,
        selectedIcon: selectedIcon,
        statesController: statesController,
        icon: icon,
      ),
      3 => IconButton.outlined(
        iconSize: iconSize,
        visualDensity: visualDensity,
        padding: padding,
        alignment: alignment,
        splashRadius: splashRadius,
        color: color,
        focusColor: focusColor,
        hoverColor: hoverColor,
        highlightColor: highlightColor,
        splashColor: splashColor,
        disabledColor: disabledColor,
        onPressed: onPressed,
        onHover: onHover,
        onLongPress: onLongPress,
        mouseCursor: mouseCursor,
        focusNode: focusNode,
        autofocus: autofocus,
        tooltip: tooltip,
        enableFeedback: enableFeedback,
        constraints: constraints,
        style: style,
        isSelected: isSelected,
        selectedIcon: selectedIcon,
        statesController: statesController,
        icon: icon,
      ),
      _ => throw StateError('unreachable'),
    };
  }
}

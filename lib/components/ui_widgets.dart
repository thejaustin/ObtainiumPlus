import 'dart:async';

import 'package:obtainium/utils/app_shapes.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialUiCompatibilityBridge;
import 'package:flutter/services.dart';
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/theme.dart';
import 'package:obtainium/components/generated_form_renderer.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/core/logging/app_logger.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';

Future<void> copyToClipboard(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('copiedToClipboard'))));
  }
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  Widget? content,
  String? confirmText,
  String? cancelText,
  bool autofocusConfirm = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => GlassDialog(
      title: title,
      icon: Icons.help_outline_rounded,
      content: content ?? const SizedBox.shrink(),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelText ?? tr('no')),
        ),
        AppFilledButton(
          autofocus: autofocusConfirm,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmText ?? tr('yes')),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

Future<bool> showContinueCancelDialog(
  BuildContext context, {
  required String title,
  String? message,
}) async {
  final result = await showDialog<Map<String, dynamic>?>(
    context: context,
    builder: (ctx) => GeneratedFormModal(
      title: title,
      items: const [],
      initValid: true,
      message: message ?? '',
    ),
  );
  return result != null;
}

/// Closes the dialog that owns [ctx]. A second tap on its button can arrive
/// after the dialog is gone, where Navigator.of throws (OBTAINIUMPLUS-5A).
void _closeDialog(BuildContext ctx) {
  if (ctx.mounted) Navigator.maybeOf(ctx)?.pop();
}

void showMessage(dynamic e, BuildContext context, {bool isError = false}) {
  if (isError) AppHaptics.heavyImpact();
  if (isError) {
    AppLogger.error(e, message: e.toString());
  } else {
    AppLogger.info(e.toString());
  }
  final isSimple = e is String || (e is ObtainiumError && !e.unexpected);
  // A snackbar lands on the scaffold underneath a bottom sheet or dialog,
  // where the sheet hides it (adding an app that already exists from the
  // Add sheet looked like nothing happened). Use a dialog there instead.
  if (isSimple && isError && ModalRoute.of(context) is PopupRoute) {
    showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        title: tr('error'),
        icon: Icons.error_outline_rounded,
        content: Text(e.toString()),
        actions: [
          AppFilledButton.tonal(
            onPressed: () => _closeDialog(ctx),
            child: Text(tr('ok')),
          ),
        ],
      ),
    );
    return;
  }
  if (isSimple) {
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          e.toString(),
          style: TextStyle(
            color: isError ? cs.onErrorContainer : cs.onInverseSurface,
            fontWeight: isError ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
        backgroundColor: isError ? cs.errorContainer : cs.inverseSurface,
        behavior: SnackBarBehavior.floating,
      ),
    );
  } else {
    // Read before the dialog builds: a lookup from the builder's context could
    // fail if the route outlives its provider scope.
    bool isTV = false;
    try {
      isTV = context.read<SettingsProvider>().isTV;
    } catch (_) {}
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return GlassDialog(
          title: e is MultiAppMultiError
              ? tr(isError ? 'someErrors' : 'updates')
              : tr(isError ? 'unexpectedError' : 'unknown'),
          icon: isError
              ? Icons.error_outline_rounded
              : Icons.info_outline_rounded,
          content: GestureDetector(
            onLongPress: () {
              unawaited(copyToClipboard(ctx, e.toString()));
            },
            child: Text(e.toString()),
          ),
          actions: [
            AppFilledButton.tonal(
              autofocus: isTV,
              onPressed: () => _closeDialog(ctx),
              child: Text(tr('ok')),
            ),
          ],
        );
      },
    );
  }
}

void showError(dynamic e, BuildContext context) {
  showMessage(e, context, isError: true);
}

/// Dropdown menu that is operable with a TV remote.
///
/// Material's [DropdownMenu] makes its field non-focusable on Android
/// (`requestFocusOnTap` defaults to false), which leaves remote users unable to
/// reach or open it. On TV this wrapper owns focus, opens the menu with the
/// select button, and draws a focus ring; the menu items are then navigable
/// with the D-pad as usual. On touch devices it renders the plain
/// [DropdownMenu].
class TvDropdownMenu<T> extends StatefulWidget {
  const TvDropdownMenu({
    super.key,
    required this.initialSelection,
    required this.dropdownMenuEntries,
    this.onSelected,
    this.label,
    this.expandedInsets,
    this.width,
    this.leadingIcon,
    this.menuHeight,
    this.enabled = true,
  });

  final T? initialSelection;
  final List<DropdownMenuEntry<T>> dropdownMenuEntries;
  final ValueChanged<T?>? onSelected;
  final Widget? label;
  final EdgeInsetsGeometry? expandedInsets;
  final double? width;
  final Widget? leadingIcon;
  final double? menuHeight;
  final bool enabled;

  @override
  State<TvDropdownMenu<T>> createState() => _TvDropdownMenuState<T>();
}

class _TvDropdownMenuState<T> extends State<TvDropdownMenu<T>> {
  final MenuController _menuController = MenuController();
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _openMenu() {
    AppHaptics.selectionClick();
    _menuController.open();
  }

  @override
  Widget build(BuildContext context) {
    final isTV = context.select<SettingsProvider, bool>((p) => p.isTV);
    final dropdown = DropdownMenu<T>(
      menuController: _menuController,
      initialSelection: widget.initialSelection,
      dropdownMenuEntries: widget.dropdownMenuEntries,
      onSelected: widget.onSelected,
      label: widget.label,
      expandedInsets: widget.expandedInsets,
      width: widget.width,
      leadingIcon: widget.leadingIcon,
      menuHeight: widget.menuHeight,
      enabled: widget.enabled,
      // Focus is owned by this wrapper on TV. On other platforms keep the
      // widget's own default (keyboard-focusable on desktop).
      requestFocusOnTap: isTV ? false : null,
    );
    if (!isTV || !widget.enabled) return dropdown;
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter)) {
          _openMenu();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ListenableBuilder(
        listenable: _focusNode,
        builder: (context, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: _focusNode.hasFocus
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  )
                : null,
            borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.input),
          ),
          child: child,
        ),
        child: dropdown,
      ),
    );
  }
}

class AppIcon extends StatelessWidget {
  final Uint8List? bytes;
  final double size;
  final double radius;

  final double glyphSize;

  final bool dimmed;

  const AppIcon({
    super.key,
    required this.bytes,
    required this.size,
    this.radius = 12,
    this.glyphSize = 24,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isM3E = context.select<PlusSettingsProvider?, bool>(
      (p) => p?.plusEnableMaterialExpressive ?? true,
    );
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cacheDim = (size * devicePixelRatio).round();
    final inner = SizedBox(
      width: size,
      height: size,
      child: bytes != null
          ? Image.memory(
              bytes!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              cacheWidth: cacheDim,
              cacheHeight: cacheDim,
              opacity: dimmed ? const AlwaysStoppedAnimation(0.6) : null,
            )
          : ColoredBox(
              color: colorScheme.surfaceContainerHighest,
              child: Center(
                child: Image(
                  image: const AssetImage('assets/graphics/icon_small.png'),
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  colorBlendMode: BlendMode.modulate,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  width: glyphSize,
                  height: glyphSize,
                ),
              ),
            ),
    );
    return isM3E
        ? ClipRSuperellipse(
            borderRadius: BorderRadius.circular(radius),
            child: inner,
          )
        : ClipRRect(borderRadius: BorderRadius.circular(radius), child: inner);
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String? message;

  const EmptyState({super.key, required this.icon, this.message});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                icon,
                size: 56,
                color: colorScheme.onSurfaceVariant,
                // The message is rendered below (announced once by the Text).
                semanticLabel: message,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 16),
              Text(
                message!,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact "X" button used to cancel an in-progress download.
class DownloadCancelButton extends StatelessWidget {
  final VoidCallback onPressed;

  const DownloadCancelButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: const Icon(Icons.close),
      iconSize: 20,
      visualDensity: VisualDensity.compact,
      tooltip: tr('cancel'),
      onPressed: () {
        AppHaptics.lightImpact();
        onPressed();
      },
    );
  }
}

/// Draws a high-contrast ring around whatever is focused inside [child].
///
/// Material's default focus treatment is a barely-visible overlay intended for
/// mouse/keyboard desktop use. On a TV the focus position is the only cursor,
/// so tiles/rows wrapped in this widget get a bright border whenever focus is
/// anywhere in their subtree. Does nothing on non-TV devices.
class TvFocusRing extends StatefulWidget {
  final Widget child;
  final double borderRadius;
  final ShapeBorder? shape;
  final double width;
  final Color? color;

  const TvFocusRing({
    super.key,
    required this.child,
    this.borderRadius = connectedTileBigRadius,
    this.shape,
    this.width = 3,
    this.color,
  });

  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final isTV = context.select<SettingsProvider, bool>((p) => p.isTV);
    if (!isTV) return widget.child;
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    final baseShape =
        widget.shape ??
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(widget.borderRadius),
        );
    final ringShape = _focused && baseShape is OutlinedBorder
        ? baseShape.copyWith(
            side: BorderSide(color: color, width: widget.width),
          )
        : baseShape;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (focused) {
        if (focused != _focused) setState(() => _focused = focused);
      },
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(shape: ringShape),
        child: widget.child,
      ),
    );
  }
}

class TvInitialFocus extends StatefulWidget {
  final Widget child;

  const TvInitialFocus({super.key, required this.child});

  @override
  State<TvInitialFocus> createState() => _TvInitialFocusState();
}

class _TvInitialFocusState extends State<TvInitialFocus> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !context.read<SettingsProvider>().isTV) return;
      final scope = FocusScope.of(context);
      if (scope.hasFocus) return;
      final policy = FocusTraversalGroup.maybeOf(context);
      if (policy == null) return;
      FocusNode? first = policy.findFirstFocus(scope, ignoreCurrentFocus: true);
      // Skip leading app-bar buttons (e.g. Back) so the first content
      // control gets the ring.
      for (var i = 0; i < 4 && first != null; i++) {
        final ctx = first.context;
        final inAppBar =
            ctx?.findAncestorWidgetOfExactType<CustomAppBar>() != null ||
            ctx?.findAncestorWidgetOfExactType<SliverAppBar>() != null ||
            ctx?.findAncestorWidgetOfExactType<AppBar>() != null;
        if (!inAppBar) break;
        if (!first.nextFocus()) return;
        first = FocusManager.instance.primaryFocus;
      }
      first?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A tappable app icon with a single, explicit accessibility node.
///
/// Wrapping the visual [InkWell] in a container semantics node with
/// `excludeSemantics` prevents TalkBack from stopping on a second, unlabeled
/// node at the same bounds. Callers pass an action-oriented label such as
/// "Open Obtainium" rather than only the app name.
class AppIconAction extends StatelessWidget {
  final Widget child;
  final String semanticLabel;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double borderRadius;

  const AppIconAction({
    super.key,
    required this.child,
    required this.semanticLabel,
    this.enabled = true,
    this.onTap,
    this.onLongPress,
    this.borderRadius = 12,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: enabled,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onTap : null,
      onLongPress: onLongPress,
      child: TvFocusRing(
        borderRadius: borderRadius,
        child: InkWell(
          borderRadius: BorderRadius.circular(borderRadius),
          onTap: enabled ? onTap : null,
          onLongPress: onLongPress,
          child: child,
        ),
      ),
    );
  }
}

class ConnectedCard extends StatelessWidget {
  final Widget child;
  final bool isFirst;
  final bool isLast;
  final Color? color;
  final EdgeInsetsGeometry? padding;

  const ConnectedCard({
    super.key,
    required this.child,
    this.isFirst = true,
    this.isLast = true,
    this.color,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return CardTile(
      color: color,
      padding: padding ?? EdgeInsets.zero,
      borderRadius: positionalTileRadius(isFirst: isFirst, isLast: isLast),
      child: child,
    );
  }
}

class LinkText extends StatelessWidget {
  final String text;
  final String url;
  final TextStyle? style;

  const LinkText({
    super.key,
    required this.text,
    required this.url,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      child: ScaleTouchWrapper(
        hapticOnPressDown: true,
        scaleDownFactor: 0.93,
        child: TvFocusRing(
          borderRadius: 4,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => unawaited(
              launchUrlString(url, mode: LaunchMode.externalApplication),
            ),
            child: Text(
              text,
              style: (style ?? const TextStyle()).copyWith(
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ActionListTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool autoPop;
  final BorderRadius? borderRadius;

  const ActionListTile({
    super.key,
    required this.icon,
    required this.label,
    this.trailing,
    this.onTap,
    this.autoPop = false,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final tileShape = borderRadius != null
        ? RoundedRectangleBorder(borderRadius: borderRadius!)
        : Theme.of(context).listTileTheme.shape;
    return TvFocusRing(
      borderRadius: borderRadius?.topLeft.x ?? connectedTileBigRadius,
      shape: tileShape,
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: trailing,
        enabled: onTap != null,
        shape: tileShape,
        onTap: onTap == null
            ? null
            : () {
                if (autoPop) Navigator.of(context).pop();
                onTap?.call();
              },
      ),
    );
  }
}

class _TileClipper extends CustomClipper<Path> {
  final ShapeBorder shape;
  const _TileClipper(this.shape);

  @override
  Path getClip(Size size) => shape.getOuterPath(Offset.zero & size);

  @override
  bool shouldReclip(_TileClipper oldClipper) => oldClipper.shape != shape;
}

Future<void> showHelpDialog(
  BuildContext context, {
  required String title,
  required List<Widget> content,
}) {
  return showDialog(
    context: context,
    builder: (ctx) => GlassDialog(
      title: title,
      icon: Icons.help_outline_rounded,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: content,
      ),
      actions: [
        TextButton(
          autofocus: context.read<SettingsProvider>().isTV,
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('ok')),
        ),
      ],
    ),
  );
}

ValueChanged<bool> hapticSwitchOnChanged(
  BuildContext context,
  ValueChanged<bool> onChanged,
) => (v) {
  AppHaptics.selectionClick();
  onChanged(v);
};

bool _isTile(Widget w) =>
    w is CardTile || w is ToggleTile || w is ConnectedCard;

Widget _wrapChildWithRadius(Widget w, BorderRadius radius) {
  if (w is CardTile) {
    return CardTile(
      key: w.key,
      padding: w.padding,
      borderRadius: radius,
      color: w.color,
      child: w.child,
    );
  }
  if (w is ToggleTile) {
    final r = radius;
    final isFirst = r.topLeft.x == connectedTileBigRadius;
    final isLast = r.bottomLeft.x == connectedTileBigRadius;
    return ConnectedCard(isFirst: isFirst, isLast: isLast, child: w);
  }
  if (w is ConnectedCard) {
    final r = radius;
    final isFirst = r.topLeft.x == connectedTileBigRadius;
    final isLast = r.bottomLeft.x == connectedTileBigRadius;
    return ConnectedCard(
      key: w.key,
      isFirst: isFirst,
      isLast: isLast,
      color: w.color,
      padding: w.padding,
      child: w.child,
    );
  }
  return w;
}

List<Widget> shapeCardTiles(List<Widget> children) {
  final result = <Widget>[];
  for (var i = 0; i < children.length; i++) {
    final w = children[i];
    if (!_isTile(w)) {
      result.add(w);
      continue;
    }
    final prevIsTile = i > 0 && _isTile(children[i - 1]);
    final nextIsTile = i < children.length - 1 && _isTile(children[i + 1]);
    result.add(
      _wrapChildWithRadius(
        w,
        positionalTileRadius(isFirst: !prevIsTile, isLast: !nextIsTile),
      ),
    );
  }
  return result;
}

class CardTile extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius? borderRadius;
  final Color? color;

  const CardTile({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
    this.borderRadius,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isM3E = context.select<PlusSettingsProvider?, bool>(
      (p) => p?.plusEnableMaterialExpressive ?? true,
    );
    final effectiveRadius =
        borderRadius ?? BorderRadius.circular(connectedTileBigRadius);
    final ShapeBorder shape = isM3E
        ? RoundedSuperellipseBorder(borderRadius: effectiveRadius)
        : RoundedRectangleBorder(borderRadius: effectiveRadius);
    return ClipPath(
      clipper: _TileClipper(shape),
      child: Material(
        color: color ?? Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A labelled section header used to group settings, form rows and lists.
class SectionHeader extends StatelessWidget {
  final String label;
  final EdgeInsetsGeometry padding;

  const SectionHeader(
    this.label, {
    super.key,
    this.padding = AppPaddings.sectionHeader,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(label, style: sectionHeaderTextStyle(context)),
    );
  }
}

class ToggleTile extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? subtitle;
  final List<Widget> helpWidgets;
  final bool noPadding;

  const ToggleTile({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.helpWidgets = const [],
    this.noPadding = false,
  });

  @override
  Widget build(BuildContext context) {
    final handleToggle = onChanged == null
        ? null
        : hapticSwitchOnChanged(context, onChanged!);
    final tileShape = Theme.of(context).listTileTheme.shape;
    return TvFocusRing(
      shape: tileShape,
      child: ListTile(
        shape: tileShape,
        contentPadding: noPadding
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 20),
        title: Text(label),
        subtitle: subtitle,
        onTap: handleToggle == null ? null : () => handleToggle(!value),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (helpWidgets.isNotEmpty)
              AppIconButton(
                icon: const Icon(Icons.help_outline),
                tooltip: tr('about'),
                onPressed: () =>
                    showHelpDialog(context, title: label, content: helpWidgets),
              ),
            Semantics(
              container: true,
              label: label,
              toggled: value,
              enabled: onChanged != null,
              excludeSemantics: true,
              onTap: handleToggle == null ? null : () => handleToggle(!value),
              child: Switch(value: value, onChanged: handleToggle),
            ),
          ],
        ),
      ),
    );
  }
}

/// A labelled slider over a fixed list of integer options, with the chosen
/// value rendered by [labelBuilder]. Mirrors the update-interval/minimum-age
/// sliders in the settings page and stays its own [StatefulWidget] so dragging
/// only rebuilds this tile; the value is committed when the drag ends.
class NumericOptionSliderTile extends StatefulWidget {
  final String label;
  final List<int> options;
  final int value;
  final ValueChanged<int> onChanged;
  final String Function(int value) labelBuilder;

  const NumericOptionSliderTile({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    required this.labelBuilder,
  });

  @override
  State<NumericOptionSliderTile> createState() =>
      _NumericOptionSliderTileState();
}

class _NumericOptionSliderTileState extends State<NumericOptionSliderTile> {
  late double sliderVal;
  bool showLabel = true;

  int get _selected =>
      widget.options[sliderVal.round().clamp(0, widget.options.length - 1)];

  String get _label => widget.labelBuilder(_selected);

  @override
  void initState() {
    super.initState();
    _syncFromValue();
  }

  @override
  void didUpdateWidget(covariant NumericOptionSliderTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.options.length != widget.options.length) {
      _syncFromValue();
    }
  }

  void _syncFromValue() {
    final index = widget.options.indexOf(widget.value);
    sliderVal = (index >= 0 ? index : 0).toDouble();
  }

  void _commit() => widget.onChanged(_selected);

  @override
  Widget build(BuildContext context) {
    final max = (widget.options.length - 1).toDouble();
    final rawSlider = Slider(
      value: sliderVal,
      max: max,
      divisions: widget.options.length > 1 ? widget.options.length - 1 : null,
      label: _label,
      onChanged: (double value) {
        setState(() {
          sliderVal = value;
        });
      },
      onChangeStart: (double value) {
        setState(() {
          showLabel = false;
        });
      },
      onChangeEnd: (double value) {
        setState(() {
          showLabel = true;
        });
        _commit();
      },
    );

    final Widget slider = context.read<SettingsProvider>().isTV
        ? Row(
            children: [
              AppIconButton(
                icon: const Icon(Icons.remove),
                onPressed: sliderVal <= 0
                    ? null
                    : () {
                        setState(() {
                          sliderVal = (sliderVal - 1).clamp(0.0, max);
                        });
                        _commit();
                      },
              ),
              Expanded(child: Text(_label, textAlign: TextAlign.center)),
              AppIconButton(
                icon: const Icon(Icons.add),
                onPressed: sliderVal >= max
                    ? null
                    : () {
                        setState(() {
                          sliderVal = (sliderVal + 1).clamp(0.0, max);
                        });
                        _commit();
                      },
              ),
            ],
          )
        : rawSlider;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        showLabel
            ? Text('${widget.label}: $_label')
            : const SizedBox(height: 20),
        slider,
      ],
    );
  }
}

class LegacyMaterialBridge extends StatelessWidget {
  final Widget child;

  const LegacyMaterialBridge({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    // ignore: deprecated_member_use
    return MaterialUiCompatibilityBridge(child: child);
  }
}

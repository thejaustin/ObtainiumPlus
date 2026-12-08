import 'package:obtainium/utils/app_shapes.dart';
import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:provider/provider.dart';

/// A modern glassmorphic dialog widget with backdrop blur effect and fluid dismiss.
class GlassDialog extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget content;
  final List<Widget>? actions;
  final bool scrollable;
  final IconData? icon;
  final double? width;
  final bool dismissible;
  final bool showCloseButton;

  const GlassDialog({
    super.key,
    required this.title,
    this.subtitle,
    required this.content,
    this.actions,
    this.scrollable = true,
    this.icon,
    this.width,
    this.dismissible = true,
    this.showCloseButton = true,
  });

  @override
  Widget build(BuildContext context) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final enableGlass = plusSettings.plusEnableGlassmorphism;
    final shapes = AppShapes.of(context);

    final dialogWidget = Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        width: width,
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 600),
        decoration: ShapeDecoration(
          color: enableGlass
              ? Theme.of(context).colorScheme.surfaceContainerHigh.withValues(
                  alpha: AppConstants.glassSurfaceAlpha,
                )
              : Theme.of(context).colorScheme.surfaceContainerHigh,
          shape: shapes.borderOf(
            ShapeRole.dialog,
            side: BorderSide(
              color: enableGlass
                  ? Theme.of(context).colorScheme.onSurface.withValues(
                      alpha: AppConstants.glassBorderAlpha,
                    )
                  : Theme.of(context).colorScheme.outlineVariant.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.35
                          : 0.65,
                    ),
              width: 1,
            ),
          ),
          shadows: AppShadows.smooth(
            color: Colors.black,
            opacity: enableGlass ? 0.28 : 0.1,
            blurFactor: enableGlass ? 1.5 : 1.0,
          ),
        ),
        // Blur must stay inside this ClipRRect so it is clipped to the
        // dialog's bounds and never bleeds over the content behind it.
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shapes.borderOf(ShapeRole.dialog)),
          child: Builder(
            builder: (context) {
              final inner = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(context, enableGlass),
                  Flexible(
                    child: scrollable
                        ? SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: content,
                          )
                        : Padding(
                            padding: const EdgeInsets.all(20),
                            child: content,
                          ),
                  ),
                  if (actions != null && actions!.isNotEmpty)
                    _buildActions(context),
                ],
              );
              final materialInner = Material(
                type: MaterialType.transparency,
                child: inner,
              );
              if (!enableGlass) return materialInner;
              return BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: AppConstants.glassBlurSigma,
                  sigmaY: AppConstants.glassBlurSigma,
                ),
                child: materialInner,
              );
            },
          ),
        ),
      ),
    );

    if (!dismissible) return dialogWidget;

    return Dismissible(
      key: const ValueKey('glass_dialog_dismissible'),
      direction: DismissDirection.down,
      onDismissed: (_) {
        AppHaptics.selectionClick();
        Navigator.of(context).maybePop();
      },
      child: dialogWidget,
    );
  }

  Widget _buildHeader(BuildContext context, bool enableGlass) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final surfaceColor = colorScheme.surfaceContainerHighest;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.primary.withValues(alpha: enableGlass ? 0.12 : 0.07),
            surfaceColor.withValues(alpha: enableGlass ? 0.40 : 0.90),
          ],
        ),
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.35 : 0.65,
            ),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer
                    .withValues(alpha: AppOpacity.half),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Theme.of(context).colorScheme.primary),
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (showCloseButton)
            AppIconButton(
              icon: const Icon(Icons.close_rounded, size: 20),
              tooltip:
                  Localizations.of<MaterialLocalizations>(
                    context,
                    MaterialLocalizations,
                  )?.closeButtonTooltip ??
                  tr('close'),
              visualDensity: VisualDensity.compact,
              onPressed: () {
                AppHaptics.selectionClick();
                Navigator.of(context).maybePop();
              },
            ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context) {
    final theme = Theme.of(context);
    final surfaceColor = theme.colorScheme.surfaceContainerHighest;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            surfaceColor.withValues(alpha: AppOpacity.low),
            theme.colorScheme.primaryContainer.withValues(alpha: 0.12),
          ],
        ),
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.35 : 0.65,
            ),
            width: 1,
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: actions!.map((action) {
          return Padding(
            padding: const EdgeInsets.only(left: 8),
            child: action,
          );
        }).toList(),
      ),
    );
  }
}

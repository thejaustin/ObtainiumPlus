import 'dart:ui';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/components/common/conditional_blur.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/pages/discover.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:provider/provider.dart';

/// Shows a dialog when user enters an unsupported URL,
/// suggesting alternative sources they can use.
Future<void> showUnsupportedSourceDialog({
  required BuildContext context,
  List<String>? suggestedSources,
  String? failedUrl,
}) {
  final plusSettings = context.read<PlusSettingsProvider>();
  final enableGlass = plusSettings.plusEnableGlassmorphism;

  // Default supported sources if none provided
  final sources =
      suggestedSources ??
      [
        'GitHub',
        'GitLab',
        'APKPure',
        'APKMirror',
        'F-Droid',
        'Huawei AppGallery',
      ];

  return showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 500),
        decoration: BoxDecoration(
          color: enableGlass
              ? Theme.of(context).colorScheme.surface.withValues(alpha: 0.85)
              : Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.dialog),
          border: Border.all(
            color: Theme.of(
              context,
            ).colorScheme.outline.withValues(alpha: AppOpacity.subtle),
            width: 1,
          ),
          boxShadow: AppShadows.smooth(
            color: Colors.black,
            opacity: enableGlass ? 0.2 : 0.1,
            blurFactor: enableGlass ? 1.5 : 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.dialog),
          child: ConditionalBlur(
            sigma: 15,
            enabled: enableGlass,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(context, enableGlass),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: _buildContent(context, sources, failedUrl),
                  ),
                ),
                _buildActions(context),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _buildHeader(BuildContext context, bool enableGlass) {
  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          Theme.of(context).colorScheme.tertiaryContainer.withValues(
            alpha: enableGlass ? 0.3 : 0.5,
          ),
          Theme.of(context).colorScheme.tertiaryContainer.withValues(
            alpha: enableGlass ? 0.15 : 0.25,
          ),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppShapes.of(context).radiusOf(ShapeRole.dialog)),
      ),
    ),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.tertiary.withValues(alpha: AppOpacity.low),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.link_off_outlined,
            color: Theme.of(context).colorScheme.tertiary,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            tr('unsupportedUrl'),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );
}

Widget _buildContent(
  BuildContext context,
  List<String> sources,
  String? failedUrl,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        tr('unsupportedUrlDescription'),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      // Show failed URL for debugging (if developer mode or long-press)
      if (failedUrl != null && failedUrl.isNotEmpty) ...[
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.errorContainer.withValues(alpha: AppOpacity.medium),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Theme.of(
                context,
              ).colorScheme.error.withValues(alpha: AppOpacity.low),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.bug_report_outlined,
                    size: 16,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Failed URL (for debugging):',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SelectableText(
                failedUrl,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 20),
      Text(
        tr('supportedSources').toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: sources
            .map((source) => _buildSourceChip(context, source))
            .toList(),
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(
            context,
          ).colorScheme.primaryContainer.withValues(alpha: AppOpacity.medium),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Theme.of(
              context,
            ).colorScheme.primary.withValues(alpha: AppOpacity.low),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.lightbulb_outline,
              color: Theme.of(context).colorScheme.primary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('supportedSourcesTip'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

Widget _buildSourceChip(BuildContext context, String source) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: Theme.of(
        context,
      ).colorScheme.primaryContainer.withValues(alpha: AppOpacity.half),
      borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
      border: Border.all(
        color: Theme.of(
          context,
        ).colorScheme.primary.withValues(alpha: AppOpacity.medium),
        width: 1,
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          _getSourceIcon(source),
          size: 16,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: 6),
        Text(
          source,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
        ),
      ],
    ),
  );
}

IconData _getSourceIcon(String source) {
  switch (source.toLowerCase()) {
    case 'github':
      return Icons.code_outlined;
    case 'gitlab':
      return Icons.account_tree_outlined;
    case 'apkpure':
    case 'apkmirror':
    case 'apkcombo':
      return Icons.android_outlined;
    case 'f-droid':
    case 'fdroid':
      return Icons.shopping_bag_outlined;
    case 'huawei appgallery':
    case 'huawei':
      return Icons.store_outlined;
    case 'google play':
    case 'play store':
      return Icons.shop_outlined;
    default:
      return Icons.link_outlined;
  }
}

Widget _buildActions(BuildContext context) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(
        alpha: AppOpacity.medium,
      ),
      borderRadius: BorderRadius.vertical(
        bottom: Radius.circular(
          AppShapes.of(context).radiusOf(ShapeRole.dialog),
        ),
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('ok')),
          ),
        ),
        const SizedBox(width: 8),
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: AppFilledButton(
            onPressed: () {
              Navigator.pop(context);
              final nav = globalNavigatorKey.currentState;
              if (nav != null) {
                Navigator.push(
                  nav.context,
                  MaterialPageRoute(builder: (context) => const DiscoverPage()),
                );
              }
            },
            child: Text(tr('browseSupportedSources')),
          ),
        ),
      ],
    ),
  );
}

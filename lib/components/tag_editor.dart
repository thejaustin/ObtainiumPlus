import 'package:obtainium/utils/app_shapes.dart';
import 'dart:ui';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/utils/haptic_utils.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:flutter/services.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/models/app_in_memory.dart';
import 'package:provider/provider.dart';

/// Tag editor dialog for adding/removing tags from apps
Future<List<String>?> showTagEditor({
  required BuildContext context,
  required List<String> currentTags,
  required List<String> allTags,
}) async {
  final plusSettings = context.read<PlusSettingsProvider>();
  final enableGlass = plusSettings.plusEnableGlassmorphism;

  final selectedTags = Set<String>.from(currentTags);
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  try {
    return await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 24,
            ),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 500, maxHeight: 600),
              decoration: BoxDecoration(
                color: enableGlass
                    ? Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.85)
                    : Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: AppShapes.of(
                  context,
                ).borderRadiusOf(ShapeRole.dialog),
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
                borderRadius: AppShapes.of(
                  context,
                ).borderRadiusOf(ShapeRole.dialog),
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Add new tag with M3E shape morphing
                              Row(
                                children: [
                                  Expanded(
                                    child: ValueListenableBuilder<TextEditingValue>(
                                      valueListenable: _controller,
                                      builder: (context, val, _) {
                                        final isFocused = _focusNode.hasFocus;
                                        final hasText = val.text.isNotEmpty;
                                        final isActive = isFocused || hasText;
                                        final colorScheme = Theme.of(
                                          context,
                                        ).colorScheme;
                                        final shapes = AppShapes.of(context);

                                        return AnimatedContainer(
                                          duration: Duration(
                                            milliseconds:
                                                plusSettings
                                                    .plusEnableEnhancedAnimations
                                                ? 280
                                                : 0,
                                          ),
                                          curve: Easing.emphasizedDecelerate,
                                          decoration: BoxDecoration(
                                            borderRadius: isActive
                                                ? shapes.borderRadiusOf(
                                                    ShapeRole.input,
                                                  )
                                                : shapes.borderRadiusOf(
                                                    ShapeRole.card,
                                                  ),
                                            boxShadow: isActive
                                                ? [
                                                    BoxShadow(
                                                      color: colorScheme.primary
                                                          .withValues(
                                                            alpha: 0.14,
                                                          ),
                                                      blurRadius: 10,
                                                      spreadRadius: 0.5,
                                                      offset: const Offset(
                                                        0,
                                                        1.5,
                                                      ),
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                          child: TextField(
                                            controller: _controller,
                                            focusNode: _focusNode,
                                            decoration: InputDecoration(
                                              hintText: tr('newTag'),
                                              border: OutlineInputBorder(
                                                borderRadius: isActive
                                                    ? shapes.borderRadiusOf(
                                                        ShapeRole.input,
                                                      )
                                                    : shapes.borderRadiusOf(
                                                        ShapeRole.card,
                                                      ),
                                                borderSide: BorderSide(
                                                  color: isActive
                                                      ? colorScheme.primary
                                                      : colorScheme
                                                            .outlineVariant
                                                            .withValues(
                                                              alpha: 0.4,
                                                            ),
                                                  width: isActive ? 1.5 : 1.0,
                                                ),
                                              ),
                                              focusedBorder: OutlineInputBorder(
                                                borderRadius: shapes
                                                    .borderRadiusOf(
                                                      ShapeRole.input,
                                                    ),
                                                borderSide: BorderSide(
                                                  color: colorScheme.primary,
                                                  width: 1.6,
                                                ),
                                              ),
                                              enabledBorder: OutlineInputBorder(
                                                borderRadius: isActive
                                                    ? shapes.borderRadiusOf(
                                                        ShapeRole.input,
                                                      )
                                                    : shapes.borderRadiusOf(
                                                        ShapeRole.card,
                                                      ),
                                                borderSide: BorderSide(
                                                  color: isActive
                                                      ? colorScheme.primary
                                                      : colorScheme
                                                            .outlineVariant
                                                            .withValues(
                                                              alpha: 0.4,
                                                            ),
                                                  width: isActive ? 1.5 : 1.0,
                                                ),
                                              ),
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 16,
                                                    vertical: 12,
                                                  ),
                                              prefixIcon: const Icon(
                                                Icons.tag_outlined,
                                              ),
                                              suffixIcon: hasText
                                                  ? AppIconButton(
                                                      icon: const Icon(
                                                        Icons.clear,
                                                        size: 18,
                                                      ),
                                                      tooltip: tr('clear'),
                                                      onPressed: () {
                                                        _controller.clear();
                                                        setSheetState(() {});
                                                      },
                                                    )
                                                  : null,
                                            ),
                                            onChanged: (_) =>
                                                setSheetState(() {}),
                                            onSubmitted: (value) {
                                              if (value.trim().isNotEmpty) {
                                                setSheetState(() {
                                                  selectedTags.add(
                                                    value.trim(),
                                                  );
                                                  _controller.clear();
                                                });
                                              }
                                            },
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ScaleTouchWrapper(
                                    scaleDownFactor: 0.92,
                                    hapticOnPressDown: true,
                                    child: AppIconButton.filled(
                                      icon: const Icon(Icons.add),
                                      tooltip: tr('add'),
                                      onPressed: () {
                                        if (_controller.text
                                            .trim()
                                            .isNotEmpty) {
                                          setSheetState(() {
                                            selectedTags.add(
                                              _controller.text.trim(),
                                            );
                                            _controller.clear();
                                          });
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 20),

                              // Existing tags
                              if (allTags.isNotEmpty) ...[
                                Text(
                                  tr('existingTags'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.labelMedium,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: allTags.map((tag) {
                                    final isSelected = selectedTags.contains(
                                      tag,
                                    );
                                    return FilterChip(
                                      label: Text(tag),
                                      selected: isSelected,
                                      onSelected: (selected) {
                                        AppHaptics.selectionClick();
                                        setSheetState(() {
                                          if (selected) {
                                            selectedTags.add(tag);
                                          } else {
                                            selectedTags.remove(tag);
                                          }
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
                                const SizedBox(height: 16),
                              ],

                              // Selected tags
                              if (selectedTags.isNotEmpty) ...[
                                Text(
                                  tr('selectedTags'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.labelMedium,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: selectedTags.map((tag) {
                                    return Chip(
                                      label: Text(tag),
                                      deleteIcon: const Icon(
                                        Icons.close,
                                        size: 18,
                                      ),
                                      onDeleted: () {
                                        AppHaptics.lightImpact();
                                        setSheetState(() {
                                          selectedTags.remove(tag);
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      _buildActions(context, selectedTags.toList()),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  } finally {
    _controller.dispose();
    _focusNode.dispose();
  }
}

Widget _buildHeader(BuildContext context, bool enableGlass) {
  return Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          Theme.of(
            context,
          ).colorScheme.primary.withValues(alpha: enableGlass ? 0.10 : 0.07),
          Theme.of(context).colorScheme.surfaceContainerHighest.withValues(
            alpha: enableGlass ? 0.40 : 0.90,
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
            ).colorScheme.secondary.withValues(alpha: AppOpacity.low),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.tag_outlined,
            color: Theme.of(context).colorScheme.secondary,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            tr('editTags'),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );
}

Widget _buildActions(BuildContext context, List<String> selectedTags) {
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
            child: Text(tr('cancel')),
          ),
        ),
        const SizedBox(width: 8),
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: AppFilledButton(
            onPressed: () {
              AppHaptics.selectionClick();
              Navigator.pop(context, selectedTags);
            },
            child: Text(tr('save')),
          ),
        ),
      ],
    ),
  );
}

/// Get all unique tags from a list of apps
List<String> getAllTagsFromApps(List<MapEntry<String, AppInMemory>> apps) {
  final tags = <String>{};
  for (final app in apps) {
    final appTags = app.value.app.tags;
    tags.addAll(appTags);
  }
  return tags.toList()..sort();
}

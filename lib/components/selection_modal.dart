import 'dart:ui';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/generated_form.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/source_utils.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';

// ignore: must_be_immutable
class SelectionModal extends StatefulWidget {
  SelectionModal({
    super.key,
    required this.entries,
    this.selectedByDefault = true,
    this.onlyOneSelectionAllowed = false,
    this.titlesAreLinks = true,
    this.title,
    this.deselectThese = const [],
    this.showPickDifferentSources = false,
  });

  /// Returned (as the only entry) when the user taps "Pick different sources".
  static const pickSourcesSentinel = '__pick_different_sources__';
  bool showPickDifferentSources;

  String? title;
  Map<String, List<String>> entries;
  bool selectedByDefault;
  List<String> deselectThese;
  bool onlyOneSelectionAllowed;
  bool titlesAreLinks;

  @override
  State<SelectionModal> createState() => _SelectionModalState();
}

class _SelectionModalState extends State<SelectionModal> {
  Map<MapEntry<String, List<String>>, bool> entrySelections = {};
  String filterRegex = '';
  Map<MapEntry<String, List<String>>, bool> filteredEntrySelections = {};

  @override
  void initState() {
    super.initState();
    for (var entry in widget.entries.entries) {
      entrySelections.putIfAbsent(
        entry,
        () =>
            widget.selectedByDefault &&
            !widget.onlyOneSelectionAllowed &&
            !widget.deselectThese.contains(entry.key),
      );
    }
    if (widget.selectedByDefault && widget.onlyOneSelectionAllowed) {
      selectOnlyOne(widget.entries.entries.first.key);
    }
  }

  void selectOnlyOne(String url) {
    for (var e in entrySelections.keys) {
      entrySelections[e] = e.key == url;
    }
  }

  void selectAll({bool deselect = false}) {
    AppHaptics.selectionClick();
    for (var e in entrySelections.keys) {
      entrySelections[e] = !deselect;
    }
  }

  void _updateFilteredEntries() {
    filteredEntrySelections.clear();
    RegExp? re;
    if (filterRegex.isNotEmpty) {
      try {
        re = RegExp(filterRegex);
      } catch (_) {
        // Invalid regex — treat as plain substring match below
      }
    }
    entrySelections.forEach((key, value) {
      var searchableText = key.value.isEmpty ? key.key : key.value[0];
      if (filterRegex.isEmpty ||
          (re != null
              ? re.hasMatch(searchableText)
              : searchableText.contains(filterRegex))) {
        filteredEntrySelections.putIfAbsent(key, () => value);
      }
    });
    if (filterRegex.isNotEmpty && filteredEntrySelections.isEmpty) {
      RegExp? reCI;
      try {
        reCI = RegExp(filterRegex, caseSensitive: false);
      } catch (_) {}
      entrySelections.forEach((key, value) {
        var searchableText = key.value.isEmpty ? key.key : key.value[0];
        if (reCI != null
            ? reCI.hasMatch(searchableText)
            : searchableText.toLowerCase().contains(
                filterRegex.toLowerCase(),
              )) {
          filteredEntrySelections.putIfAbsent(key, () => value);
        }
      });
    }
  }

  Widget _getSelectAllButton() {
    if (widget.onlyOneSelectionAllowed) {
      return const SizedBox.shrink();
    }
    var noneSelected = entrySelections.values.where((v) => v == true).isEmpty;
    return noneSelected
        ? TextButton(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onPressed: () {
              setState(() {
                selectAll();
              });
            },
            child: Text(tr('selectAll')),
          )
        : TextButton(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onPressed: () {
              setState(() {
                selectAll(deselect: true);
              });
            },
            child: Text(tr('deselectX', args: [''])),
          );
  }

  @override
  Widget build(BuildContext context) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final enableGlass = plusSettings.plusEnableGlassmorphism;
    final colorScheme = Theme.of(context).colorScheme;

    final shapes = AppShapes.of(context);
    final dialogRadius = shapes.radiusOf(ShapeRole.dialog);
    final radius = dialogRadius;

    _updateFilteredEntries();

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 550, maxHeight: 650),
        decoration: ShapeDecoration(
          color: enableGlass
              ? colorScheme.surface.withValues(alpha: 0.78)
              : colorScheme.surfaceContainerHigh,
          shape: shapes.borderOf(
            ShapeRole.dialog,
            side: BorderSide(
              color: enableGlass
                  ? colorScheme.onSurface.withValues(alpha: 0.18)
                  : colorScheme.outline.withValues(alpha: AppOpacity.subtle),
              width: 1.5,
            ),
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: enableGlass ? 0.2 : 0.1),
              blurRadius: 20,
              spreadRadius: -5,
            ),
          ],
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shapes.borderOf(ShapeRole.dialog)),
          child: ConditionalBlur(
            sigma: 20,
            enabled: enableGlass,
            child: Stack(
              children: [
                if (enableGlass)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: 0.08),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.02),
                          ],
                          stops: const [0.0, 0.4, 1.0],
                        ),
                      ),
                    ),
                  ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHeader(
                      context,
                      enableGlass,
                      dialogRadius,
                      colorScheme,
                    ),
                    const Divider(height: 1, thickness: 0.5),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                        child: _buildContent(
                          context,
                          radius,
                          colorScheme,
                          plusSettings,
                        ),
                      ),
                    ),
                    const Divider(height: 1, thickness: 0.5),
                    _buildActions(context, dialogRadius, colorScheme),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    bool enableGlass,
    double radius,
    ColorScheme colorScheme,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primaryContainer.withValues(
              alpha: enableGlass ? 0.3 : 0.5,
            ),
            colorScheme.primaryContainer.withValues(
              alpha: enableGlass ? 0.15 : 0.25,
            ),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: AppOpacity.low),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.list_alt_rounded, color: colorScheme.primary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              widget.title ?? tr('pick'),
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    double radius,
    ColorScheme colorScheme,
    PlusSettingsProvider plusSettings,
  ) {
    final shapes = AppShapes.of(context);
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            borderRadius: shapes.borderRadiusOf(ShapeRole.input),
          ),
          child: GeneratedForm(
            items: [
              [
                GeneratedFormTextField(
                  'filter',
                  label: tr('filter'),
                  required: false,
                  additionalValidators: [
                    (value) => SourceUtils.regExValidator(value),
                  ],
                ),
              ],
            ],
            onValueChanges: (value, valid, isBuilding) {
              if (valid && !isBuilding) {
                if (value['filter'] != null) {
                  setState(() {
                    filterRegex = value['filter'];
                  });
                }
              }
            },
          ),
        ),
        const SizedBox(height: 20),
        ...filteredEntrySelections.keys.map((entry) {
          selectThis(bool? value) {
            value ??= false;
            value ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
            setState(() {
              if (value! && widget.onlyOneSelectionAllowed) {
                selectOnlyOne(entry.key);
              } else {
                entrySelections[entry] = value;
              }
            });
          }

          var urlLink = ScaleTouchWrapper(
            hapticOnPressDown: widget.titlesAreLinks,
            scaleDownFactor: 0.96,
            child: GestureDetector(
              onTap: !widget.titlesAreLinks
                  ? null
                  : () {
                      launchUrlString(
                        entry.key,
                        mode: LaunchMode.externalApplication,
                      );
                    },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.value.isEmpty ? entry.key : entry.value[0],
                    style: TextStyle(
                      decoration: widget.titlesAreLinks
                          ? TextDecoration.underline
                          : null,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.start,
                  ),
                  if (widget.titlesAreLinks)
                    Text(
                      Uri.parse(entry.key).host,
                      style: TextStyle(
                        decoration: TextDecoration.underline,
                        fontSize: 12,
                        color: colorScheme.onSurface.withValues(alpha: 0.8),
                      ),
                    ),
                ],
              ),
            ),
          );

          var descriptionText = entry.value.length <= 1
              ? const SizedBox.shrink()
              : Text(
                  entry.value[1].length > 128
                      ? '${entry.value[1].substring(0, 128)}...'
                      : entry.value[1],
                  style: TextStyle(
                    fontStyle: FontStyle.italic,
                    fontSize: 12,
                    color: colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                );

          var selectedEntries = entrySelections.entries
              .where((e) => e.value)
              .toList();

          return entrySelections[entry] == true &&
                  widget.onlyOneSelectionAllowed
              ? Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: ShapeDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.3),
                    shape: shapes.borderOf(
                      ShapeRole.card,
                      side: BorderSide(
                        color: colorScheme.primary.withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                  ),
                  child: RadioListTile<String>(
                    value: entry.key,
                    groupValue: selectedEntries.isEmpty
                        ? null
                        : selectedEntries.first.key.key,
                    onChanged: (value) {
                      AppHaptics.selectionClick();
                      setState(() => selectOnlyOne(entry.key));
                    },
                    title: urlLink,
                    subtitle: entry.value.length <= 1 ? null : descriptionText,
                    shape: shapes.borderOf(ShapeRole.card),
                    activeColor: colorScheme.primary,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                  ),
                )
              : AnimatedContainer(
                  duration: Duration(
                    milliseconds: plusSettings.plusEnableEnhancedAnimations
                        ? 200
                        : 0,
                  ),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: ShapeDecoration(
                    color: entrySelections[entry] == true
                        ? colorScheme.primaryContainer.withValues(alpha: 0.55)
                        : colorScheme.surfaceContainerHighest.withValues(
                            alpha: 0.42,
                          ),
                    shape: shapes.borderOf(
                      ShapeRole.card,
                      side: BorderSide(
                        color: entrySelections[entry] == true
                            ? colorScheme.primary.withValues(alpha: 0.65)
                            : colorScheme.outline.withValues(alpha: 0.15),
                        width: 1.5,
                      ),
                    ),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: CheckboxListTile(
                      value: entrySelections[entry],
                      onChanged: (value) {
                        AppHaptics.selectionClick();
                        selectThis(value);
                      },
                      title: urlLink,
                      subtitle: entry.value.length <= 1
                          ? null
                          : descriptionText,
                      controlAffinity: ListTileControlAffinity.leading,
                      shape: shapes.borderOf(ShapeRole.card),
                      activeColor: colorScheme.primary,
                      checkColor: colorScheme.onPrimary,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                    ),
                  ),
                );
        }),
      ],
    );
  }

  Widget _buildActions(
    BuildContext context,
    double radius,
    ColorScheme colorScheme,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (widget.showPickDifferentSources)
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).pop([SelectionModal.pickSourcesSentinel]),
                  child: Text(tr('pickDifferentSources')),
                ),
              ),
            ),
          _getSelectAllButton(),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('cancel')),
          ),
          const SizedBox(width: 8),
          AppFilledButton.tonal(
            onPressed: entrySelections.values.where((b) => b).isEmpty
                ? null
                : () {
                    Navigator.of(context).pop(
                      entrySelections.entries
                          .where((entry) => entry.value)
                          .map((e) => e.key.key)
                          .toList(),
                    );
                  },
            child: Text(
              widget.onlyOneSelectionAllowed
                  ? tr('pick')
                  : tr(
                      'selectX',
                      args: [
                        entrySelections.values
                            .where((b) => b)
                            .length
                            .toString(),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/motion.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/components/common/conditional_blur.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/common/drag_handle.dart';
import 'package:obtainium/models/apps_filter.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/page_storage_utils.dart';

class SortFilterPanel extends StatefulWidget {
  final AppsFilter filter;
  final VoidCallback onFilterChanged;
  final Map<String, int> categories;

  const SortFilterPanel({
    super.key,
    required this.filter,
    required this.onFilterChanged,
    required this.categories,
  });

  static Future<void> show(
    BuildContext context, {
    required AppsFilter filter,
    required VoidCallback onFilterChanged,
    required Map<String, int> categories,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      showDragHandle: false,
      builder: (context) => SortFilterPanel(
        filter: filter,
        onFilterChanged: onFilterChanged,
        categories: categories,
      ),
    );
  }

  @override
  State<SortFilterPanel> createState() => _SortFilterPanelState();
}

class _SortFilterPanelState extends State<SortFilterPanel>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late List<Animation<double>> _sectionAnimations;
  late final TextEditingController _nameController;
  late final TextEditingController _authorController;
  late final TextEditingController _idController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    // Staggered animations for 5 sections
    _sectionAnimations = List.generate(5, (i) {
      final start = i * 0.12;
      final end = (start + 0.4).clamp(0.0, 1.0);
      return CurvedAnimation(
        parent: _animController,
        curve: Interval(start, end, curve: Curves.easeOutCubic),
      );
    });

    _nameController = TextEditingController(text: widget.filter.nameFilter);
    _authorController = TextEditingController(text: widget.filter.authorFilter);
    _idController = TextEditingController(text: widget.filter.idFilter);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animsEnabled = context
          .read<PlusSettingsProvider>()
          .plusEnableEnhancedAnimations;
      if (animsEnabled) {
        _animController.forward();
      } else {
        _animController.value = 1.0;
      }
    });
  }

  @override
  void didUpdateWidget(SortFilterPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filter.nameFilter != _nameController.text) {
      _nameController.text = widget.filter.nameFilter;
    }
    if (widget.filter.authorFilter != _authorController.text) {
      _authorController.text = widget.filter.authorFilter;
    }
    if (widget.filter.idFilter != _idController.text) {
      _idController.text = widget.filter.idFilter;
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    _nameController.dispose();
    _authorController.dispose();
    _idController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settingsProvider = context.watch<ViewSettingsProvider>();
    final plusSettings = context.watch<PlusSettingsProvider>();
    final sourceProvider = SourceProvider();
    final isDark = theme.brightness == Brightness.dark;

    final radius = plusSettings.plusOverrideIndividualCornerRadius
        ? plusSettings.plusHomeCornerRadius
        : plusSettings.plusGlobalCornerRadius;

    final borderColor = plusSettings.plusEnableGlassmorphism
        ? theme.colorScheme.onSurface.withValues(alpha: 0.14)
        : theme.colorScheme.outlineVariant.withValues(alpha: AppOpacity.subtle);
    final sheetShape = AppShapes.of(context).borderOf(
      ShapeRole.sheet,
      side: BorderSide(color: borderColor, width: 1.0),
    );

    return ConditionalBlur(
      sigma: 16,
      enabled: plusSettings.plusEnableGlassmorphism,
      child: Material(
        color: plusSettings.plusEnableGlassmorphism
            ? theme.colorScheme.surface.withValues(alpha: 0.75)
            : (isDark
                  ? theme.colorScheme.surfaceContainerHigh
                  : theme.colorScheme.surfaceContainerLow),
        shape: sheetShape,
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // Glass sheen
            if (plusSettings.plusEnableGlassmorphism)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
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
              ),

            SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const DragHandle(margin: EdgeInsets.only(top: 10, bottom: 6)),

                  Flexible(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        8,
                        20,
                        24 + MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Header
                          _buildAnimatedSection(
                            0,
                            Padding(
                              padding: const EdgeInsets.only(bottom: 24),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr('filterApps'),
                                      style: theme.textTheme.headlineSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            letterSpacing: -0.5,
                                          ),
                                    ),
                                  ),
                                  ScaleTouchWrapper(
                                    hapticOnPressDown: true,
                                    scaleDownFactor: 0.92,
                                    child: TextButton.icon(
                                      onPressed: () {
                                        AppHaptics.mediumImpact();
                                        setState(() {
                                          widget.filter.statusFilter.clear();
                                          widget.filter.categoryFilter.clear();
                                          widget.filter.tagFilter.clear();
                                          widget.filter.nameFilter = '';
                                          widget.filter.authorFilter = '';
                                          widget.filter.idFilter = '';
                                          widget.filter.sourceFilter = '';
                                          widget.filter.includeUptodate = true;
                                          widget.filter.includeNonInstalled =
                                              true;
                                          _nameController.clear();
                                          _authorController.clear();
                                          _idController.clear();
                                        });
                                        widget.onFilterChanged();
                                      },
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 18,
                                      ),
                                      label: Text(tr('reset')),
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        foregroundColor:
                                            theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Sort section
                          if (plusSettings.plusEnableAdvancedSorting) ...[
                            _buildAnimatedSection(
                              1,
                              _buildSortSection(
                                settingsProvider,
                                theme,
                                radius,
                              ),
                            ),
                            const SizedBox(height: 28),
                          ],

                          // View mode section
                          _buildAnimatedSection(
                            2,
                            _buildViewModeSection(
                              settingsProvider,
                              theme,
                              radius,
                            ),
                          ),
                          const SizedBox(height: 28),

                          // Quick filters section
                          _buildAnimatedSection(
                            3,
                            _buildQuickFilterSection(theme, radius),
                          ),
                          const SizedBox(height: 28),

                          // Category filter section
                          if (widget.categories.isNotEmpty) ...[
                            _buildAnimatedSection(
                              4,
                              _buildCategorySection(theme, radius),
                            ),
                            const SizedBox(height: 28),
                          ],

                          // Tag filter section
                          _buildAnimatedSection(
                            4,
                            _buildTagSection(theme, radius),
                          ),
                          const SizedBox(height: 28),

                          // Advanced filters section
                          _buildAnimatedSection(
                            4,
                            _buildAdvancedSection(
                              sourceProvider,
                              theme,
                              radius,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimatedSection(int index, Widget child) {
    if (index >= _sectionAnimations.length) return child;
    return FadeTransition(
      opacity: _sectionAnimations[index],
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.1), // Subtle slide
          end: Offset.zero,
        ).animate(_sectionAnimations[index]),
        child: child,
      ),
    );
  }

  Widget _buildSectionHeader(String title, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.primary,
          letterSpacing: 1.2,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  OutlinedBorder _chipShape(double itemRadius) =>
      context.read<PlusSettingsProvider>().plusExpressiveFilterChips
      ? const StadiumBorder()
      : AppShapes.of(context).borderOf(ShapeRole.chip);

  Widget _buildSortSection(
    ViewSettingsProvider sp,
    ThemeData theme,
    double radius,
  ) {
    final currentSort = sp.appSortMethod;
    final itemRadius = (radius * 0.45).clamp(10.0, 16.0);
    final shape = _chipShape(itemRadius);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(tr('sortOptions'), theme),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: AppSortMethod.values.map((method) {
            final selected = currentSort == method;
            final details = _sortMethodDetails(method);
            return ChoiceChip(
              avatar: Icon(
                details.$2,
                size: 16,
                color: selected
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
              label: Text(details.$1),
              selected: selected,
              onSelected: (val) {
                if (val) {
                  AppHaptics.selectionClick();
                  sp.appSortMethod = method;
                }
              },
              shape: shape,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              selectedColor: theme.colorScheme.secondaryContainer,
              checkmarkColor: theme.colorScheme.onSecondaryContainer,
              side: BorderSide(
                color: selected
                    ? theme.colorScheme.primary.withValues(alpha: 0.5)
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                width: selected ? 1.2 : 0.8,
              ),
              labelStyle: TextStyle(
                color: selected
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
              showCheckmark: false,
            );
          }).toList(),
        ),
      ],
    );
  }

  (String, IconData) _sortMethodDetails(AppSortMethod method) {
    switch (method) {
      case AppSortMethod.latestUpdates:
        return (tr('latestUpdates'), Icons.update_rounded);
      case AppSortMethod.nameAZ:
        return (tr('nameAZ'), Icons.sort_by_alpha_rounded);
      case AppSortMethod.nameZA:
        return (tr('nameZA'), Icons.sort_by_alpha_rounded);
      case AppSortMethod.recentlyAdded:
        return (tr('recentlyAdded'), Icons.history_rounded);
      case AppSortMethod.installStatus:
        return (tr('installStatus'), Icons.install_mobile_rounded);
      case AppSortMethod.defaultSort:
        return (tr('defaultSort'), Icons.sort_rounded);
      case AppSortMethod.lastUsed:
        return (tr('lastUsed'), Icons.insights_rounded);
    }
  }

  Widget _buildViewModeSection(
    ViewSettingsProvider sp,
    ThemeData theme,
    double radius,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(tr('viewMode'), theme),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<ViewMode>(
            segments: [
              ButtonSegment(
                value: ViewMode.list,
                icon: const Icon(Icons.view_list_rounded, size: 20),
                label: Text(tr('listView')),
              ),
              ButtonSegment(
                value: ViewMode.grid,
                icon: const Icon(Icons.grid_view_rounded, size: 20),
                label: Text(tr('gridView')),
              ),
            ],
            selected: {sp.globalViewMode},
            onSelectionChanged: (modes) {
              AppHaptics.selectionClick();
              sp.globalViewMode = modes.first;
            },
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.comfortable,
              shape: AppShapes.of(context).borderOf(ShapeRole.segmented),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickFilterSection(ThemeData theme, double radius) {
    final statusFilter = widget.filter.statusFilter;
    final itemRadius = (radius * 0.45).clamp(10.0, 16.0);
    final shape = _chipShape(itemRadius);

    Widget buildChip(String label, IconData icon, String key) {
      final selected = statusFilter.contains(key);
      return FilterChip(
        avatar: selected ? null : Icon(icon, size: 16),
        label: Text(label),
        selected: selected,
        onSelected: (val) {
          AppHaptics.selectionClick();
          setState(() {
            if (val) {
              statusFilter.add(key);
            } else {
              statusFilter.remove(key);
            }
          });
          widget.onFilterChanged();
        },
        shape: shape,
        selectedColor: theme.colorScheme.secondaryContainer,
        checkmarkColor: theme.colorScheme.onSecondaryContainer,
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.5)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          width: selected ? 1.2 : 0.8,
        ),
        labelStyle: TextStyle(
          color: selected
              ? theme.colorScheme.onSecondaryContainer
              : theme.colorScheme.onSurfaceVariant,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(tr('filter'), theme),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            buildChip(tr('updates'), Icons.update_rounded, 'updates'),
            buildChip(
              tr('installed'),
              Icons.install_mobile_rounded,
              'installed',
            ),
            buildChip(
              tr('quickFilterUpToDate'),
              Icons.check_circle_outline_rounded,
              'uptodate',
            ),
            buildChip(
              tr('notInstalled'),
              Icons.cloud_download_outlined,
              'notinstalled',
            ),
            buildChip(tr('trackOnly'), Icons.visibility_outlined, 'trackonly'),
          ],
        ),
      ],
    );
  }

  Widget _buildCategorySection(ThemeData theme, double radius) {
    final cats = widget.categories;
    final selectedCats = widget.filter.categoryFilter;
    final itemRadius = (radius * 0.4).clamp(8.0, 16.0);
    final shape = _chipShape(itemRadius);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(tr('categories'), theme),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: cats.keys.map((cat) {
            final selected = selectedCats.contains(cat);
            final color = Color(cats[cat]!);
            return FilterChip(
              avatar: selected
                  ? null
                  : Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
              label: Text(cat),
              selected: selected,
              selectedColor: color.withValues(alpha: 0.22),
              checkmarkColor: color,
              side: BorderSide(
                color: selected
                    ? color.withValues(alpha: 0.7)
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                width: selected ? 1.2 : 0.8,
              ),
              labelStyle: TextStyle(
                color: selected
                    ? (theme.brightness == Brightness.dark
                          ? Colors.white
                          : color)
                    : null,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (val) {
                AppHaptics.selectionClick();
                setState(() {
                  if (val) {
                    selectedCats.add(cat);
                  } else {
                    selectedCats.remove(cat);
                  }
                });
                widget.onFilterChanged();
              },
              shape: shape,
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildTagSection(ThemeData theme, double radius) {
    final appsProvider = context.read<AppsProvider>();
    final allTags = appsProvider
        .getAppValues(deepCopy: false)
        .expand((a) => a.app.tags)
        .toSet()
        .toList();
    allTags.sort();

    final selectedTags = widget.filter.tagFilter;
    final itemRadius = (radius * 0.4).clamp(8.0, 16.0);
    final shape = _chipShape(itemRadius);

    if (allTags.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(tr('tags'), theme),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: allTags.map((tag) {
            final selected = selectedTags.contains(tag);
            return FilterChip(
              avatar: selected
                  ? null
                  : Icon(
                      Icons.tag_rounded,
                      size: 15,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
              label: Text(tag),
              selected: selected,
              selectedColor: theme.colorScheme.secondaryContainer,
              checkmarkColor: theme.colorScheme.onSecondaryContainer,
              side: BorderSide(
                color: selected
                    ? theme.colorScheme.primary.withValues(alpha: 0.5)
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                width: selected ? 1.2 : 0.8,
              ),
              labelStyle: TextStyle(
                color: selected
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (val) {
                AppHaptics.selectionClick();
                setState(() {
                  if (val) {
                    selectedTags.add(tag);
                  } else {
                    selectedTags.remove(tag);
                  }
                });
                widget.onFilterChanged();
              },
              shape: shape,
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildAdvancedSection(
    SourceProvider sourceProvider,
    ThemeData theme,
    double radius,
  ) {
    final hasAdvancedFilters =
        widget.filter.nameFilter.isNotEmpty ||
        widget.filter.authorFilter.isNotEmpty ||
        widget.filter.idFilter.isNotEmpty ||
        widget.filter.sourceFilter.isNotEmpty ||
        !widget.filter.includeUptodate ||
        !widget.filter.includeNonInstalled;

    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const PageStorageKey<String>('sort_filter_advanced'),
        tilePadding: EdgeInsets.zero,
        initiallyExpanded: hasAdvancedFilters,
        onExpansionChanged: (_) => AppHaptics.selectionClick(),
        expansionAnimationStyle: const AnimationStyle(
          curve: Easing.emphasizedDecelerate,
          reverseCurve: Easing.emphasizedAccelerate,
          duration: Duration(milliseconds: 280),
        ),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.tune_rounded,
            size: 20,
            color: theme.colorScheme.primary,
          ),
        ),
        title: Text(
          tr('advancedOptions'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        children: [
          const SizedBox(height: 16),
          _buildTextField(
            tr('appName'),
            _nameController,
            (v) {
              widget.filter.nameFilter = v;
              widget.onFilterChanged();
            },
            theme,
            prefixIcon: Icons.search_rounded,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            tr('author'),
            _authorController,
            (v) {
              widget.filter.authorFilter = v;
              widget.onFilterChanged();
            },
            theme,
            prefixIcon: Icons.person_outline_rounded,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            tr('appId'),
            _idController,
            (v) {
              widget.filter.idFilter = v;
              widget.onFilterChanged();
            },
            theme,
            prefixIcon: Icons.fingerprint_rounded,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            decoration: InputDecoration(
              labelText: tr('appSource'),
              prefixIcon: const Icon(Icons.source_outlined, size: 20),
              filled: true,
              fillColor: theme.colorScheme.surfaceContainerHigh.withValues(
                alpha: 0.6,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: AppShapes.of(
                  context,
                ).borderRadiusOf(ShapeRole.input),
                borderSide: BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.3,
                  ),
                  width: 1.0,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: AppShapes.of(
                  context,
                ).borderRadiusOf(ShapeRole.input),
                borderSide: BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.3,
                  ),
                  width: 1.0,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16.0),
                borderSide: BorderSide(
                  color: theme.colorScheme.primary,
                  width: 1.8,
                ),
              ),
            ),
            initialValue: widget.filter.sourceFilter.isEmpty
                ? null
                : widget.filter.sourceFilter,
            items: [
              DropdownMenuItem<String>(value: null, child: Text(tr('none'))),
              ...sourceProvider.sources.map(
                (e) => DropdownMenuItem<String>(
                  value: e.runtimeType.toString(),
                  child: Text(e.name),
                ),
              ),
            ],
            onChanged: (val) {
              widget.filter.sourceFilter = val ?? '';
              widget.onFilterChanged();
            },
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('upToDateApps')),
            subtitle: Text(
              widget.filter.includeUptodate ? tr('yes') : tr('no'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            value: widget.filter.includeUptodate,
            onChanged: (val) {
              AppHaptics.selectionClick();
              setState(() {
                widget.filter.includeUptodate = val;
              });
              widget.onFilterChanged();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('nonInstalledApps')),
            subtitle: Text(
              widget.filter.includeNonInstalled ? tr('yes') : tr('no'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            value: widget.filter.includeNonInstalled,
            onChanged: (val) {
              AppHaptics.selectionClick();
              setState(() {
                widget.filter.includeNonInstalled = val;
              });
              widget.onFilterChanged();
            },
          ),
          const SizedBox(height: 12),
        ].withOwnPageStorage(),
      ),
    );
  }

  Widget _buildTextField(
    String label,
    TextEditingController controller,
    Function(String) onChanged,
    ThemeData theme, {
    IconData prefixIcon = Icons.search_rounded,
  }) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, child) {
        final hasText = value.text.isNotEmpty;
        return Focus(
          child: Builder(
            builder: (fContext) {
              final isFocused = Focus.of(fContext).hasFocus;
              final isShifted = isFocused || hasText;
              final shapes = AppShapes.of(fContext);
              return AnimatedContainer(
                duration: Duration(
                  milliseconds: AppMotion.enabled(fContext) ? 280 : 0,
                ),
                curve: Easing.emphasizedDecelerate,
                decoration: BoxDecoration(
                  borderRadius: isShifted
                      ? shapes.borderRadiusOf(ShapeRole.input)
                      : shapes.borderRadiusOf(ShapeRole.card),
                  boxShadow: isShifted
                      ? [
                          BoxShadow(
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.14,
                            ),
                            blurRadius: 12,
                            spreadRadius: 1,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: TextField(
                  key: ValueKey<String>('sort_filter_input_$label'),
                  controller: controller,
                  onChanged: onChanged,
                  decoration: InputDecoration(
                    labelText: label,
                    prefixIcon: Icon(prefixIcon, size: 20),
                    suffixIcon: hasText
                        ? AppIconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            tooltip: tr('clear'),
                            onPressed: () {
                              controller.clear();
                              onChanged('');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerHigh
                        .withValues(alpha: 0.6),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: isShifted
                          ? shapes.borderRadiusOf(ShapeRole.input)
                          : shapes.borderRadiusOf(ShapeRole.card),
                      borderSide: BorderSide(
                        color: isShifted
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant.withValues(
                                alpha: 0.3,
                              ),
                        width: isShifted ? 1.5 : 1.0,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: isShifted
                          ? shapes.borderRadiusOf(ShapeRole.input)
                          : shapes.borderRadiusOf(ShapeRole.card),
                      borderSide: BorderSide(
                        color: isShifted
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant.withValues(
                                alpha: 0.3,
                              ),
                        width: isShifted ? 1.5 : 1.0,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: shapes.borderRadiusOf(ShapeRole.input),
                      borderSide: BorderSide(
                        color: theme.colorScheme.primary,
                        width: 1.8,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

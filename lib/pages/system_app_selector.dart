import 'dart:async';

import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/utils/haptic_utils.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:flutter/services.dart';
import 'package:android_package_manager/android_package_manager.dart';
import 'package:obtainium/components/app_icon_shimmer.dart';
import 'package:obtainium/components/common/drag_handle.dart';
import 'package:obtainium/components/empty_state.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/components/import_error_dialog.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/components/ui_widgets.dart';

enum SystemAppSortMethod {
  nameAZ,
  nameZA,
  recentlyUpdated,
  recentlyInstalled,
  size,
  systemFirst,
  userFirst,
}

enum SystemAppViewMode { list, grid }

class SystemAppSelector extends StatefulWidget {
  /// When true, tapping an app pops the route with its URL string instead of
  /// toggling selection. Used by AddAppPage to pre-fill the URL field.
  final bool returnUrlOnSelect;
  final bool isModal;
  final ScrollController? scrollController;

  const SystemAppSelector({
    super.key,
    this.returnUrlOnSelect = false,
    this.isModal = false,
    this.scrollController,
  });

  @override
  State<SystemAppSelector> createState() => _SystemAppSelectorState();
}

class _SystemAppSelectorState extends State<SystemAppSelector> {
  bool _isLoading = true;
  bool _isImporting = false;
  bool _showSystemApps = false;
  String _searchQuery = '';
  List<_EnhancedPackageInfo> _apps = [];
  final Set<String> _loadedIconPackages = {};

  // View settings
  SystemAppViewMode _viewMode = SystemAppViewMode.list;
  SystemAppSortMethod _sortMethod = SystemAppSortMethod.nameAZ;
  bool _sortAscending = true;

  // Label filter
  Map<String, List<String>> _appLabels = {};
  Set<String> _selectedLabels = {};

  // Grid column count (0 = adaptive based on screen width)
  int _gridColumnCount = 0;

  @override
  void initState() {
    super.initState();
    _loadApps();
  }

  Future<void> _loadApps() async {
    setState(() => _isLoading = true);
    try {
      final installed = await AppInstallService.getAllInstalledInfo();
      if (mounted) {
        setState(() {
          _apps = installed
              .map((pkg) => _EnhancedPackageInfo.fromPackageInfo(pkg))
              .toList();
          _isLoading = false;
        });
        _sortApps();
        // Prioritize user apps to prevent Vivo/OEM system service theme crashes
        final userPackages = installed
            .where((pkg) => ((pkg.applicationInfo?.flags ?? 0) & 1) == 0)
            .toList();
        _loadIcons(userPackages);
        if (_showSystemApps) {
          final systemPackages = installed
              .where((pkg) => ((pkg.applicationInfo?.flags ?? 0) & 1) != 0)
              .toList();
          _loadIcons(systemPackages);
        }
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _toggleShowSystemApps() {
    setState(() => _showSystemApps = !_showSystemApps);
    if (_showSystemApps) {
      AppInstallService.getAllInstalledInfo().then((installed) {
        if (!mounted) return;
        final sysPkgs = installed
            .where((pkg) => ((pkg.applicationInfo?.flags ?? 0) & 1) != 0)
            .toList();
        _loadIcons(sysPkgs);
      });
    }
  }

  /// Icon edge in physical pixels requested from the native batch call;
  /// tiles draw at most ~48 dp.
  static const int _iconSizePx = 96;
  static const int _nativeBatchSize = 50;
  static const int _firstNativeBatchSize = 16;
  bool _nativeLabelIconsUnavailable = false;
  Timer? _refreshTimer;

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  /// Coalesces icon/label arrivals into at most one rebuild per ~100 ms
  /// instead of one per batch.
  void _scheduleRefresh() {
    if (_refreshTimer?.isActive ?? false) return;
    _refreshTimer = Timer(const Duration(milliseconds: 100), () {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadIcons(List<PackageInfo> packages) async {
    final toLoad = packages
        .where(
          (pkg) =>
              pkg.packageName != null &&
              !_loadedIconPackages.contains(pkg.packageName),
        )
        .toList();
    if (toLoad.isEmpty) return;
    for (final pkg in toLoad) {
      if (pkg.packageName != null) _loadedIconPackages.add(pkg.packageName!);
    }

    // Build O(1) index map to eliminate repeated O(N) indexWhere lookups
    final Map<String, int> indexMap = {
      for (int i = 0; i < _apps.length; i++)
        if (_apps[i].packageName != null) _apps[i].packageName!: i,
    };

    // Load in display order (shown rows before hidden ones) so the first
    // screenful fills in first instead of following install order.
    final tracked = context.read<AppsProvider>().apps;
    int displayRank(PackageInfo p) {
      final idx = indexMap[p.packageName] ?? _apps.length;
      final hidden =
          idx < _apps.length &&
          ((!_showSystemApps && _apps[idx].isSystemApp) ||
              tracked.containsKey(p.packageName));
      return hidden ? idx + _apps.length : idx;
    }

    final ranks = {for (final p in toLoad) p.packageName!: displayRank(p)};
    toLoad.sort(
      (a, b) => ranks[a.packageName]!.compareTo(ranks[b.packageName]!),
    );

    var remaining = toLoad;
    if (!_nativeLabelIconsUnavailable) {
      remaining = await _loadIconsNative(toLoad);
    }
    if (remaining.isNotEmpty && mounted) {
      await _loadIconsPerPackage(remaining, indexMap);
    }
    if (!mounted) return;
    _refreshTimer?.cancel();
    // Labels arrive after the first sort (which ran on package names), so
    // re-sort once now that they are in.
    _sortApps();
  }

  /// One native call per [_nativeBatchSize] packages returning label + a
  /// small pre-scaled icon each. Returns the packages it could not handle
  /// (everything from the first failure on if the native method is missing).
  Future<List<PackageInfo>> _loadIconsNative(List<PackageInfo> toLoad) async {
    // A small first batch returns sooner, so the rows on screen fill in first.
    for (
      int i = 0, n = _firstNativeBatchSize;
      i < toLoad.length;
      i += n, n = _nativeBatchSize
    ) {
      if (!mounted) return const [];
      final batch = toLoad.sublist(i, (i + n).clamp(0, toLoad.length));
      Map<String, ({String? label, Uint8List? icon})> result;
      try {
        result = await AppInstallService.getLabelsAndIcons([
          for (final p in batch) p.packageName!,
        ], sizePx: _iconSizePx).timeout(const Duration(seconds: 20));
      } on MissingPluginException {
        _nativeLabelIconsUnavailable = true;
        return toLoad.sublist(i);
      } on PlatformException {
        _nativeLabelIconsUnavailable = true;
        return toLoad.sublist(i);
      } on TimeoutException {
        return toLoad.sublist(i);
      }
      if (!mounted) return const [];
      // Re-index: a sort may have run while awaiting.
      final indexMap = {
        for (int j = 0; j < _apps.length; j++)
          if (_apps[j].packageName != null) _apps[j].packageName!: j,
      };
      var anyUpdated = false;
      result.forEach((pkgName, data) {
        final idx = indexMap[pkgName];
        if (idx == null) return;
        if (data.icon != null) _apps[idx].icon = data.icon;
        if (data.label != null) _apps[idx].appName = data.label;
        anyUpdated = true;
      });
      if (anyUpdated) _scheduleRefresh();
    }
    return const [];
  }

  /// Fallback: two android_package_manager calls per package.
  Future<void> _loadIconsPerPackage(
    List<PackageInfo> toLoad,
    Map<String, int> indexMap,
  ) async {
    const batchSize = 6;
    for (int i = 0; i < toLoad.length; i += batchSize) {
      if (!mounted) return;
      final batch = toLoad.sublist(i, (i + batchSize).clamp(0, toLoad.length));
      bool anyUpdated = false;
      await Future.wait(
        batch.map((pkg) async {
          try {
            final iconBytes = await pkg.applicationInfo?.getAppIcon().timeout(
              const Duration(seconds: 4),
              onTimeout: () => null,
            );
            final appName = await pkg.applicationInfo?.getAppLabel().timeout(
              const Duration(seconds: 4),
              onTimeout: () => null,
            );
            final idx = indexMap[pkg.packageName];
            if (idx != null &&
                idx < _apps.length &&
                _apps[idx].packageName == pkg.packageName) {
              if (iconBytes != null) _apps[idx].icon = iconBytes;
              if (appName != null) _apps[idx].appName = appName;
              anyUpdated = true;
            }
          } catch (_) {}
        }),
      );
      if (mounted && anyUpdated) _scheduleRefresh();
    }
  }

  void _sortApps() {
    setState(() {
      _apps.sort((a, b) {
        int result;
        switch (_sortMethod) {
          case SystemAppSortMethod.nameAZ:
          case SystemAppSortMethod.nameZA:
            result = (a.appName ?? a.packageName ?? '').compareTo(
              b.appName ?? b.packageName ?? '',
            );
            if (_sortMethod == SystemAppSortMethod.nameZA) result = -result;
          case SystemAppSortMethod.recentlyUpdated:
            result = (b.lastUpdateTime ?? 0).compareTo(a.lastUpdateTime ?? 0);
          case SystemAppSortMethod.recentlyInstalled:
            result = (b.firstInstallTime ?? 0).compareTo(
              a.firstInstallTime ?? 0,
            );
          case SystemAppSortMethod.size:
            result = (b.size ?? 0).compareTo(a.size ?? 0);
          case SystemAppSortMethod.systemFirst:
            result = b.isSystemApp ? -1 : 1;
          case SystemAppSortMethod.userFirst:
            result = a.isSystemApp ? -1 : 1;
        }
        return _sortAscending ? result : -result;
      });
    });
  }

  List<String> _getAllLabels() {
    final labels = <String>{};
    for (final labels_ in _appLabels.values) {
      labels.addAll(labels_);
    }
    return labels.toList()..sort();
  }

  List<_EnhancedPackageInfo> _getFilteredApps() {
    final trackedApps = context.read<AppsProvider>().apps;
    return _apps.where((pkg) {
      if (trackedApps.containsKey(pkg.packageName)) return false;
      if (!_showSystemApps && pkg.isSystemApp) return false;
      if (_searchQuery.isNotEmpty) {
        final text = '${pkg.appName ?? ''} ${pkg.packageName ?? ''}'
            .toLowerCase();
        if (!text.contains(_searchQuery.toLowerCase())) return false;
      }
      if (_selectedLabels.isNotEmpty) {
        final appLabels = _appLabels[pkg.packageName] ?? [];
        if (!appLabels.any((l) => _selectedLabels.contains(l))) return false;
      }
      return true;
    }).toList();
  }

  int get _selectedCount => _apps.where((a) => a.isSelected).length;

  void _toggleSelectAll(List<_EnhancedPackageInfo> filtered) {
    AppHaptics.selectionClick();
    final allSelected = filtered.every((a) => a.isSelected);
    setState(() {
      for (final app in filtered) {
        app.isSelected = !allSelected;
      }
    });
  }

  void _showLabelEditor(String packageName) {
    final currentLabels = _appLabels[packageName] ?? [];
    final allLabels = _getAllLabels();
    final controller = TextEditingController();
    final focusNode = FocusNode();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      showDragHandle: false, // the sheet draws its own handle
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final selectedLabels = Set<String>.from(currentLabels);

          void addLabel(String value) {
            final trimmed = value.trim();
            if (trimmed.isEmpty) return;
            setSheetState(() => selectedLabels.add(trimmed));
            controller.clear();
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(
                    AppShapes.of(context).radiusOf(ShapeRole.sheet),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: DragHandle(
                      width: 40,
                      margin: const EdgeInsets.only(bottom: 12),
                    ),
                  ),
                  Text(
                    tr('editLabels'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (allLabels.isNotEmpty) ...[
                    Text(
                      tr('existingLabels'),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: allLabels.map((label) {
                        final isSelected = selectedLabels.contains(label);
                        return FilterChip(
                          label: Text(label),
                          selected: isSelected,
                          onSelected: (val) => setSheetState(() {
                            if (val)
                              selectedLabels.add(label);
                            else
                              selectedLabels.remove(label);
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Add new label with M3E shape morphing
                  Row(
                    children: [
                      Expanded(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: controller,
                          builder: (context, val, _) {
                            final isFocused = focusNode.hasFocus;
                            final hasText = val.text.isNotEmpty;
                            final isActive = isFocused || hasText;
                            final colorScheme = Theme.of(context).colorScheme;

                            return AnimatedContainer(
                              duration: Duration(
                                milliseconds:
                                    context
                                        .watch<PlusSettingsProvider>()
                                        .plusEnableEnhancedAnimations
                                    ? 280
                                    : 0,
                              ),
                              curve: Easing.emphasizedDecelerate,
                              decoration: BoxDecoration(
                                borderRadius: (isActive
                                    ? AppShapes.of(
                                        context,
                                      ).borderRadiusOf(ShapeRole.input)
                                    : AppShapes.of(
                                        context,
                                      ).borderRadiusOf(ShapeRole.card)),
                                boxShadow: isActive
                                    ? [
                                        BoxShadow(
                                          color: colorScheme.primary.withValues(
                                            alpha: 0.14,
                                          ),
                                          blurRadius: 10,
                                          spreadRadius: 0.5,
                                          offset: const Offset(0, 1.5),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: TextField(
                                controller: controller,
                                focusNode: focusNode,
                                decoration: InputDecoration(
                                  hintText: tr('newLabel'),
                                  border: OutlineInputBorder(
                                    borderRadius: (isActive
                                        ? AppShapes.of(
                                            context,
                                          ).borderRadiusOf(ShapeRole.input)
                                        : AppShapes.of(
                                            context,
                                          ).borderRadiusOf(ShapeRole.card)),
                                    borderSide: BorderSide(
                                      color: isActive
                                          ? colorScheme.primary
                                          : colorScheme.outlineVariant
                                                .withValues(alpha: 0.4),
                                      width: isActive ? 1.5 : 1.0,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: AppShapes.of(
                                      context,
                                    ).borderRadiusOf(ShapeRole.input),
                                    borderSide: BorderSide(
                                      color: colorScheme.primary,
                                      width: 1.6,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: (isActive
                                        ? AppShapes.of(
                                            context,
                                          ).borderRadiusOf(ShapeRole.input)
                                        : AppShapes.of(
                                            context,
                                          ).borderRadiusOf(ShapeRole.card)),
                                    borderSide: BorderSide(
                                      color: isActive
                                          ? colorScheme.primary
                                          : colorScheme.outlineVariant
                                                .withValues(alpha: 0.4),
                                      width: isActive ? 1.5 : 1.0,
                                    ),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  suffixIcon: hasText
                                      ? AppIconButton(
                                          icon: const Icon(
                                            Icons.clear,
                                            size: 18,
                                          ),
                                          tooltip: tr('clear'),
                                          onPressed: () {
                                            controller.clear();
                                            setSheetState(() {});
                                          },
                                        )
                                      : null,
                                ),
                                onChanged: (_) => setSheetState(() {}),
                                onSubmitted: addLabel,
                                textInputAction: TextInputAction.done,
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
                          onPressed: () => addLabel(controller.text),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  Row(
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
                            setState(
                              () => _appLabels[packageName] = selectedLabels
                                  .toList(),
                            );
                            Navigator.pop(context);
                          },
                          child: Text(tr('save')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      controller.dispose();
      focusNode.dispose();
    });
  }

  double _appBarBottomHeight(bool hasLabels) {
    // Search bar ~56px + padding 12px bottom + 8px top gap = ~76px base
    // Labels row: 40px + 8px gap
    double height = 68;
    if (hasLabels) height += 48;
    return height;
  }

  @override
  Widget build(BuildContext context) {
    final appsProvider = context.watch<AppsProvider>();
    final filteredApps = _getFilteredApps();
    final allLabels = _getAllLabels();
    final hasLabels = allLabels.isNotEmpty;
    final bottomHeight = _appBarBottomHeight(hasLabels);
    final allFilteredSelected =
        filteredApps.isNotEmpty && filteredApps.every((a) => a.isSelected);

    final plusSettings = context.watch<PlusSettingsProvider>();

    final gridColumns = GridMetrics.adaptiveColumns(
      context,
      preferred: _gridColumnCount,
      cardless: plusSettings.plusGridCardlessStyle,
    );
    final gridRatio = GridMetrics.gridAspectRatio(
      gridColumns,
      hasExtraDetails: true,
    );

    final screenWidth = MediaQuery.sizeOf(context).width;
    final double adaptiveMargin = screenWidth > 1040
        ? ((screenWidth - 1040) / 2).clamp(8.0, double.infinity)
        : 8.0;

    final viewWidget = _isLoading
        ? const Center(
            child: SizedBox(
              width: 48,
              height: 48,
              child: ExpressiveCircularProgressIndicator(),
            ),
          )
        : filteredApps.isEmpty
        ? EmptyStateWidget(
            icon: Icons.apps_rounded,
            title: tr('noMatchingApps'),
            subtitle: tr('tryAdjustingFilters'),
          )
        : _viewMode == SystemAppViewMode.list
        ? ListView.builder(
            controller: widget.scrollController,
            itemCount: filteredApps.length,
            padding: EdgeInsets.symmetric(
              horizontal: adaptiveMargin,
              vertical: 8,
            ),
            itemBuilder: (_, index) =>
                _buildAppTile(filteredApps[index], appsProvider),
          )
        : GridView.builder(
            controller: widget.scrollController,
            itemCount: filteredApps.length,
            padding: EdgeInsets.symmetric(
              horizontal: adaptiveMargin,
              vertical: 8,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: gridColumns,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: gridRatio,
            ),
            itemBuilder: (_, index) =>
                _buildGridAppTile(filteredApps[index], appsProvider),
          );

    if (widget.isModal) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(
                AppShapes.of(context).radiusOf(ShapeRole.sheet),
              ),
            ),
            child: ConditionalBlur(
              enabled: plusSettings.plusEnableGlassmorphism,
              sigma: 20,
              child: Container(
                color: plusSettings.plusEnableGlassmorphism
                    ? Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.85)
                    : Theme.of(context).colorScheme.surfaceContainerLow,
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tr('importInstalledApps'),
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                            if (!widget.returnUrlOnSelect &&
                                filteredApps.isNotEmpty)
                              ScaleTouchWrapper(
                                hapticOnPressDown: true,
                                scaleDownFactor: 0.88,
                                child: AppIconButton(
                                  icon: Icon(
                                    allFilteredSelected
                                        ? Icons.deselect_rounded
                                        : Icons.select_all_rounded,
                                  ),
                                  tooltip: allFilteredSelected
                                      ? tr('deselectAll')
                                      : tr('selectAll'),
                                  onPressed: () =>
                                      _toggleSelectAll(filteredApps),
                                ),
                              ),
                            ScaleTouchWrapper(
                              hapticOnPressDown: true,
                              scaleDownFactor: 0.88,
                              child: AppIconButton(
                                icon: Icon(
                                  _viewMode == SystemAppViewMode.list
                                      ? Icons.grid_view_outlined
                                      : Icons.view_list_outlined,
                                ),
                                onPressed: () => setState(
                                  () => _viewMode =
                                      _viewMode == SystemAppViewMode.list
                                      ? SystemAppViewMode.grid
                                      : SystemAppViewMode.list,
                                ),
                                tooltip: _viewMode == SystemAppViewMode.list
                                    ? tr('gridView')
                                    : tr('listView'),
                              ),
                            ),
                            PopupMenuButton<SystemAppSortMethod>(
                              icon: const Icon(Icons.sort_outlined),
                              tooltip: tr('sortBy'),
                              onSelected: (value) {
                                AppHaptics.selectionClick();
                                setState(() {
                                  if (_sortMethod == value) {
                                    _sortAscending = !_sortAscending;
                                  } else {
                                    _sortMethod = value;
                                    _sortAscending = true;
                                  }
                                  _sortApps();
                                });
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: SystemAppSortMethod.nameAZ,
                                  child: Text(tr('nameAZ')),
                                ),
                                PopupMenuItem(
                                  value: SystemAppSortMethod.nameZA,
                                  child: Text(tr('nameZA')),
                                ),
                                PopupMenuItem(
                                  value: SystemAppSortMethod.recentlyUpdated,
                                  child: Text(tr('recentlyUpdated')),
                                ),
                                PopupMenuItem(
                                  value: SystemAppSortMethod.recentlyInstalled,
                                  child: Text(tr('recentlyInstalled')),
                                ),
                                PopupMenuItem(
                                  value: SystemAppSortMethod.size,
                                  child: Text(tr('size')),
                                ),
                                PopupMenuItem(
                                  value: SystemAppSortMethod.systemFirst,
                                  child: Text(tr('systemAppsFirst')),
                                ),
                                PopupMenuItem(
                                  value: SystemAppSortMethod.userFirst,
                                  child: Text(tr('userAppsFirst')),
                                ),
                              ],
                            ),
                            ScaleTouchWrapper(
                              hapticOnPressDown: true,
                              scaleDownFactor: 0.88,
                              child: AppIconButton(
                                icon: Icon(
                                  _showSystemApps
                                      ? Icons.system_update_rounded
                                      : Icons.person_outline_rounded,
                                ),
                                onPressed: _toggleShowSystemApps,
                                tooltip: tr('showSystemApps'),
                              ),
                            ),
                            ScaleTouchWrapper(
                              hapticOnPressDown: true,
                              scaleDownFactor: 0.88,
                              child: AppIconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.pop(context),
                                tooltip: tr('close'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: AnimatedContainer(
                          duration: Duration(
                            milliseconds:
                                plusSettings.plusEnableEnhancedAnimations
                                ? 280
                                : 0,
                          ),
                          curve: Easing.emphasizedDecelerate,
                          decoration: BoxDecoration(
                            borderRadius: (_searchQuery.isNotEmpty
                                ? AppShapes.of(
                                    context,
                                  ).borderRadiusOf(ShapeRole.input)
                                : AppShapes.of(
                                    context,
                                  ).borderRadiusOf(ShapeRole.card)),
                            boxShadow: _searchQuery.isNotEmpty
                                ? [
                                    BoxShadow(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.16),
                                      blurRadius: 14,
                                      spreadRadius: 1,
                                      offset: const Offset(0, 2),
                                    ),
                                  ]
                                : null,
                          ),
                          child: SearchBar(
                            hintText: tr('searchApps'),
                            leading: const Icon(Icons.search),
                            onChanged: (val) =>
                                setState(() => _searchQuery = val),
                            elevation: WidgetStateProperty.all(0),
                            shape: WidgetStateProperty.resolveWith((states) {
                              final isFocused = states.contains(
                                WidgetState.focused,
                              );
                              final isShifted =
                                  isFocused || _searchQuery.isNotEmpty;
                              return AppShapes.of(context).borderOf(
                                isShifted ? ShapeRole.input : ShapeRole.card,
                                side: BorderSide(
                                  color: isShifted
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context)
                                            .colorScheme
                                            .outlineVariant
                                            .withValues(alpha: 0.3),
                                  width: isShifted ? 1.5 : 1.0,
                                ),
                              );
                            }),
                            backgroundColor: WidgetStateProperty.all(
                              Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHigh.withValues(
                                alpha: plusSettings.plusEnableGlassmorphism
                                    ? 0.5
                                    : 1.0,
                              ),
                            ),
                            trailing: _isLoading
                                ? null
                                : [
                                    if (_searchQuery.isNotEmpty)
                                      AppIconButton(
                                        icon: const Icon(Icons.clear, size: 20),
                                        tooltip: tr('clear'),
                                        onPressed: () =>
                                            setState(() => _searchQuery = ''),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.only(right: 12),
                                      child: Text(
                                        '${filteredApps.length}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ],
                          ),
                        ),
                      ),
                      if (hasLabels) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 40,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            itemCount: allLabels.length + 1,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, index) {
                              if (index == 0) {
                                return FilterChip(
                                  label: Text(tr('all')),
                                  selected: _selectedLabels.isEmpty,
                                  onSelected: (selected) {
                                    if (selected)
                                      setState(() => _selectedLabels.clear());
                                  },
                                );
                              }
                              final label = allLabels[index - 1];
                              return FilterChip(
                                label: Text(label),
                                selected: _selectedLabels.contains(label),
                                onSelected: (selected) => setState(() {
                                  if (selected)
                                    _selectedLabels.add(label);
                                  else
                                    _selectedLabels.remove(label);
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Expanded(child: viewWidget),
                    ],
                  ),
                  floatingActionButton: widget.returnUrlOnSelect
                      ? null
                      : AnimatedScale(
                          scale: _selectedCount > 0 ? 1.0 : 0.0,
                          duration: Duration(
                            milliseconds:
                                plusSettings.plusEnableEnhancedAnimations
                                ? 200
                                : 0,
                          ),
                          curve: Curves.easeOutBack,
                          child: ScaleTouchWrapper(
                            hapticOnPressDown:
                                _selectedCount > 0 && !_isImporting,
                            scaleDownFactor: 0.95,
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Theme.of(context).colorScheme.primary,
                                    Theme.of(context).colorScheme.tertiary,
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: AppShapes.of(
                                  context,
                                ).borderRadiusOf(ShapeRole.fab),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.25),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.38),
                                    blurRadius: 16,
                                    spreadRadius: 1,
                                    offset: const Offset(0, 6),
                                  ),
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.16),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: FloatingActionButton.extended(
                                onPressed: (_selectedCount == 0 || _isImporting)
                                    ? null
                                    : () {
                                        AppHaptics.selectionClick();
                                        _importSelectedApps(appsProvider);
                                      },
                                backgroundColor: Colors.transparent,
                                elevation: 0,
                                hoverElevation: 0,
                                focusElevation: 0,
                                highlightElevation: 0,
                                icon: _isImporting
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child:
                                            ExpressiveCircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onPrimary,
                                            ),
                                      )
                                    : Icon(
                                        Icons.download_outlined,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onPrimary,
                                      ),
                                label: Text(
                                  _isImporting
                                      ? tr('importing')
                                      : tr(
                                          'importXApps',
                                          args: [_selectedCount.toString()],
                                        ),
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(tr('importInstalledApps')),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        flexibleSpace: ClipRRect(
          child: ConditionalBlur(
            sigma: 15,
            enabled: plusSettings.plusEnableGlassmorphism,
            child: Container(
              color: plusSettings.plusEnableGlassmorphism
                  ? Theme.of(context).colorScheme.surface.withValues(alpha: 0.7)
                  : Theme.of(context).colorScheme.surfaceContainerLow,
            ),
          ),
        ),
        actions: [
          if (!widget.returnUrlOnSelect && filteredApps.isNotEmpty)
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              scaleDownFactor: 0.88,
              child: AppIconButton(
                icon: Icon(
                  allFilteredSelected
                      ? Icons.deselect_rounded
                      : Icons.select_all_rounded,
                ),
                tooltip: allFilteredSelected
                    ? tr('deselectAll')
                    : tr('selectAll'),
                onPressed: () => _toggleSelectAll(filteredApps),
              ),
            ),
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.88,
            child: AppIconButton(
              icon: Icon(
                _viewMode == SystemAppViewMode.list
                    ? Icons.grid_view_outlined
                    : Icons.view_list_outlined,
              ),
              onPressed: () => setState(
                () => _viewMode = _viewMode == SystemAppViewMode.list
                    ? SystemAppViewMode.grid
                    : SystemAppViewMode.list,
              ),
              tooltip: _viewMode == SystemAppViewMode.list
                  ? tr('gridView')
                  : tr('listView'),
            ),
          ),
          PopupMenuButton<SystemAppSortMethod>(
            icon: const Icon(Icons.sort_outlined),
            tooltip: tr('sortBy'),
            onSelected: (value) => setState(() {
              if (_sortMethod == value) {
                _sortAscending = !_sortAscending;
              } else {
                _sortMethod = value;
                _sortAscending = true;
              }
              _sortApps();
            }),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: SystemAppSortMethod.nameAZ,
                child: Text(tr('nameAZ')),
              ),
              PopupMenuItem(
                value: SystemAppSortMethod.nameZA,
                child: Text(tr('nameZA')),
              ),
              PopupMenuItem(
                value: SystemAppSortMethod.recentlyUpdated,
                child: Text(tr('recentlyUpdated')),
              ),
              PopupMenuItem(
                value: SystemAppSortMethod.recentlyInstalled,
                child: Text(tr('recentlyInstalled')),
              ),
              PopupMenuItem(
                value: SystemAppSortMethod.size,
                child: Text(tr('size')),
              ),
              PopupMenuItem(
                value: SystemAppSortMethod.systemFirst,
                child: Text(tr('systemAppsFirst')),
              ),
              PopupMenuItem(
                value: SystemAppSortMethod.userFirst,
                child: Text(tr('userAppsFirst')),
              ),
            ],
          ),
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.88,
            child: AppIconButton(
              icon: Icon(
                _showSystemApps
                    ? Icons.system_update_rounded
                    : Icons.person_outline_rounded,
              ),
              onPressed: _toggleShowSystemApps,
              tooltip: tr('showSystemApps'),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(bottomHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: Duration(
                    milliseconds: plusSettings.plusEnableEnhancedAnimations
                        ? 280
                        : 0,
                  ),
                  curve: Easing.emphasizedDecelerate,
                  decoration: BoxDecoration(
                    borderRadius: (_searchQuery.isNotEmpty
                        ? AppShapes.of(context).borderRadiusOf(ShapeRole.input)
                        : AppShapes.of(context).borderRadiusOf(ShapeRole.card)),
                    boxShadow: _searchQuery.isNotEmpty
                        ? [
                            BoxShadow(
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withValues(alpha: 0.16),
                              blurRadius: 14,
                              spreadRadius: 1,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: SearchBar(
                    hintText: tr('searchApps'),
                    leading: const Icon(Icons.search),
                    onChanged: (val) => setState(() => _searchQuery = val),
                    elevation: WidgetStateProperty.all(0),
                    shape: WidgetStateProperty.resolveWith((states) {
                      final isFocused = states.contains(WidgetState.focused);
                      final isShifted = isFocused || _searchQuery.isNotEmpty;
                      return AppShapes.of(context).borderOf(
                        isShifted ? ShapeRole.input : ShapeRole.card,
                        side: BorderSide(
                          color: isShifted
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant
                                    .withValues(alpha: 0.3),
                          width: isShifted ? 1.5 : 1.0,
                        ),
                      );
                    }),
                    backgroundColor: WidgetStateProperty.all(
                      Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHigh.withValues(
                        alpha: plusSettings.plusEnableGlassmorphism
                            ? AppOpacity.half
                            : 1.0,
                      ),
                    ),
                    trailing: _isLoading
                        ? null
                        : [
                            if (_searchQuery.isNotEmpty)
                              AppIconButton(
                                icon: const Icon(Icons.clear, size: 20),
                                tooltip: tr('clear'),
                                onPressed: () =>
                                    setState(() => _searchQuery = ''),
                              ),
                            Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Text(
                                '${filteredApps.length}',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ],
                  ),
                ),
                if (hasLabels) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: allLabels.length + 1,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return FilterChip(
                            label: Text(tr('all')),
                            selected: _selectedLabels.isEmpty,
                            onSelected: (selected) {
                              if (selected)
                                setState(() => _selectedLabels.clear());
                            },
                          );
                        }
                        final label = allLabels[index - 1];
                        return FilterChip(
                          label: Text(label),
                          selected: _selectedLabels.contains(label),
                          onSelected: (selected) => setState(() {
                            if (selected)
                              _selectedLabels.add(label);
                            else
                              _selectedLabels.remove(label);
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(
              child: SizedBox(
                width: 48,
                height: 48,
                child: ExpressiveCircularProgressIndicator(),
              ),
            )
          : Padding(
              padding: EdgeInsets.only(
                top:
                    MediaQuery.of(context).padding.top +
                    kToolbarHeight +
                    bottomHeight,
              ),
              child: filteredApps.isEmpty
                  ? EmptyStateWidget(
                      icon: Icons.apps_rounded,
                      title: tr('noMatchingApps'),
                      subtitle: tr('tryAdjustingFilters'),
                    )
                  : _viewMode == SystemAppViewMode.list
                  ? ListView.builder(
                      itemCount: filteredApps.length,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemBuilder: (_, index) =>
                          _buildAppTile(filteredApps[index], appsProvider),
                    )
                  : GridView.builder(
                      itemCount: filteredApps.length,
                      padding: const EdgeInsets.all(8),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: gridColumns,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: gridRatio,
                      ),
                      itemBuilder: (_, index) =>
                          _buildGridAppTile(filteredApps[index], appsProvider),
                    ),
            ),
      floatingActionButton: widget.returnUrlOnSelect
          ? null
          : AnimatedScale(
              scale: _selectedCount > 0 ? 1.0 : 0.0,
              duration: Duration(
                milliseconds: plusSettings.plusEnableEnhancedAnimations
                    ? 200
                    : 0,
              ),
              curve: Curves.easeOutBack,
              child: ScaleTouchWrapper(
                hapticOnPressDown: _selectedCount > 0 && !_isImporting,
                scaleDownFactor: 0.95,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).colorScheme.primary,
                        Theme.of(context).colorScheme.tertiary,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: AppShapes.of(
                      context,
                    ).borderRadiusOf(ShapeRole.fab),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.38),
                        blurRadius: 16,
                        spreadRadius: 1,
                        offset: const Offset(0, 6),
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: FloatingActionButton.extended(
                    onPressed: (_selectedCount == 0 || _isImporting)
                        ? null
                        : () {
                            AppHaptics.selectionClick();
                            _importSelectedApps(appsProvider);
                          },
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    hoverElevation: 0,
                    focusElevation: 0,
                    highlightElevation: 0,
                    icon: _isImporting
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: ExpressiveCircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.onPrimary,
                            ),
                          )
                        : Icon(
                            Icons.download_outlined,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                    label: Text(
                      _isImporting
                          ? tr('importing')
                          : tr(
                              'importXApps',
                              args: [_selectedCount.toString()],
                            ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  // Null (decode at full size) when the layout hands us a non-finite size, so
  // round() can't throw "Infinity or NaN toInt" (OBTAINIUMPLUS-3S).
  int? _decodeWidth(double size) {
    final px = size * MediaQuery.devicePixelRatioOf(context);
    return px.isFinite && px > 0 ? px.round() : null;
  }

  Widget _buildIconWidget(Uint8List? icon, double size) {
    if (icon != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(
          icon,
          width: size,
          height: size,
          // Decode at display size, not the bitmap's full resolution.
          cacheWidth: _decodeWidth(size),
          gaplessPlayback: true,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    return AppIconShimmer(size: size);
  }

  Widget _buildAppTile(_EnhancedPackageInfo pkg, AppsProvider appsProvider) {
    final appLabels = _appLabels[pkg.packageName] ?? [];

    return ScaleTouchWrapper(
      hapticOnPressDown: true,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        elevation: 0,
        color: pkg.isSelected
            ? Theme.of(context).colorScheme.primaryContainer.withValues(
                alpha: AppOpacity.moderate,
              )
            : Theme.of(context).colorScheme.surfaceContainerLow.withValues(
                alpha: AppOpacity.half,
              ),
        shape: AppShapes.of(context).borderOf(
          ShapeRole.card,
          side: BorderSide(
            color: pkg.isSelected
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.6)
                : Theme.of(context).colorScheme.outlineVariant.withValues(
                    alpha: Theme.of(context).brightness == Brightness.dark
                        ? 0.35
                        : 0.65,
                  ),
            width: pkg.isSelected ? 1.5 : 1.0,
          ),
        ),
        child: InkWell(
          borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
          onTap: () {
            if (widget.returnUrlOnSelect) {
              if (pkg.packageName == null) return;
              Navigator.pop(
                context,
                'https://play.google.com/store/apps/details?id=${pkg.packageName}',
              );
            } else {
              setState(() => pkg.isSelected = !pkg.isSelected);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                _buildIconWidget(pkg.icon, 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pkg.appName ?? pkg.packageName ?? '',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          pkg.packageName ?? '',
                          if (pkg.versionName != null) pkg.versionName!,
                        ].join('  ·  '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(
                            context,
                          ).colorScheme.onSurface.withValues(alpha: 0.6),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (appLabels.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: appLabels
                              .map((label) => _buildLabelChip(label))
                              .toList(),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!widget.returnUrlOnSelect) ...[
                  ScaleTouchWrapper(
                    hapticOnPressDown: true,
                    scaleDownFactor: 0.88,
                    child: AppIconButton(
                      icon: const Icon(Icons.label_outline, size: 20),
                      onPressed: () => _showLabelEditor(pkg.packageName!),
                      tooltip: tr('editLabels'),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Checkbox(
                    value: pkg.isSelected,
                    onChanged: (value) =>
                        setState(() => pkg.isSelected = value ?? false),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridAppTile(
    _EnhancedPackageInfo pkg,
    AppsProvider appsProvider,
  ) {
    final appLabels = _appLabels[pkg.packageName] ?? [];

    return ScaleTouchWrapper(
      hapticOnPressDown: true,
      child: Card(
        elevation: 0,
        color: pkg.isSelected
            ? Theme.of(context).colorScheme.primaryContainer.withValues(
                alpha: AppOpacity.moderate,
              )
            : Theme.of(context).colorScheme.surfaceContainerLow.withValues(
                alpha: AppOpacity.half,
              ),
        shape: AppShapes.of(context).borderOf(
          ShapeRole.card,
          side: BorderSide(
            color: pkg.isSelected
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.6)
                : Theme.of(context).colorScheme.outlineVariant.withValues(
                    alpha: Theme.of(context).brightness == Brightness.dark
                        ? 0.35
                        : 0.65,
                  ),
            width: pkg.isSelected ? 1.5 : 1.0,
          ),
        ),
        child: InkWell(
          borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
          onTap: () {
            if (widget.returnUrlOnSelect) {
              if (pkg.packageName == null) return;
              Navigator.pop(
                context,
                'https://play.google.com/store/apps/details?id=${pkg.packageName}',
              );
            } else {
              setState(() => pkg.isSelected = !pkg.isSelected);
            }
          },
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Expanded(child: _buildIconWidget(pkg.icon, double.infinity)),
                const SizedBox(height: 6),
                Text(
                  pkg.appName ?? pkg.packageName ?? '',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                if (pkg.versionName != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    pkg.versionName!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurface.withValues(alpha: 0.55),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ],
                if (appLabels.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 2,
                    runSpacing: 2,
                    children: appLabels
                        .take(2)
                        .map((l) => _buildLabelChip(l, small: true))
                        .toList(),
                  ),
                ],
                if (!widget.returnUrlOnSelect) ...[
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Checkbox(
                        value: pkg.isSelected,
                        onChanged: (v) =>
                            setState(() => pkg.isSelected = v ?? false),
                        visualDensity: VisualDensity.compact,
                      ),
                      ScaleTouchWrapper(
                        hapticOnPressDown: true,
                        scaleDownFactor: 0.88,
                        child: AppIconButton(
                          icon: const Icon(Icons.label_outline, size: 16),
                          onPressed: () => _showLabelEditor(pkg.packageName!),
                          tooltip: tr('editLabels'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabelChip(String label, {bool small = false}) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 4 : 8,
        vertical: small ? 1 : 2,
      ),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.secondaryContainer.withValues(alpha: AppOpacity.half),
        borderRadius: BorderRadius.circular(small ? 4 : 8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          fontSize: small ? 8 : null,
          color: Theme.of(context).colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }

  Future<void> _importSelectedApps(AppsProvider appsProvider) async {
    if (_isImporting) return;
    final selectedApps = _apps.where((a) => a.isSelected).toList();
    if (selectedApps.isEmpty) return;

    final urls = selectedApps
        .map(
          (a) =>
              'https://play.google.com/store/apps/details?id=${a.packageName}',
        )
        .toList();

    setState(() => _isImporting = true);
    try {
      final errors = await appsProvider.addAppsByURL(urls);
      if (!mounted) return;
      if (errors.isEmpty) {
        final count = selectedApps.length;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(true);
        }
        final scaffoldCtx = globalNavigatorKey.currentContext;
        if (scaffoldCtx != null && scaffoldCtx.mounted) {
          ScaffoldMessenger.of(scaffoldCtx).showSnackBar(
            SnackBar(
              content: Text(
                tr('importedX', args: [plural('apps', count).toLowerCase()]),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        showDialog(
          context: context,
          builder: (ctx) =>
              ImportErrorDialog(urlsLength: urls.length, errors: errors),
        );
      }
    } catch (e) {
      if (mounted) showError(e, context);
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }
}

class _EnhancedPackageInfo {
  String? packageName;
  String? appName;
  String? versionName;
  Uint8List? icon;
  bool isSystemApp;
  bool isSelected = false;
  int? size;
  int? firstInstallTime;
  int? lastUpdateTime;

  _EnhancedPackageInfo({
    this.packageName,
    this.appName,
    this.versionName,
    this.icon,
    this.isSystemApp = false,
    this.firstInstallTime,
    this.lastUpdateTime,
  });

  factory _EnhancedPackageInfo.fromPackageInfo(PackageInfo pkg) {
    return _EnhancedPackageInfo(
      packageName: pkg.packageName,
      appName: pkg.packageName, // Set asynchronously in _loadIcons
      versionName: pkg.versionName,
      icon: null,
      isSystemApp: (pkg.applicationInfo?.flags ?? 0) & 1 != 0,
      firstInstallTime: pkg.firstInstallTime,
      lastUpdateTime: pkg.lastUpdateTime,
    );
  }
}

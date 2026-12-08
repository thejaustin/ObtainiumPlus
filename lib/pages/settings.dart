import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:obtainium/components/device_optimization_sheet.dart';
import 'package:obtainium/components/settings/connected_settings_bar.dart';
import 'package:obtainium/components/settings/settings_hero_overview.dart';
import 'package:obtainium/components/settings/settings_search_jump.dart';
import 'package:obtainium/components/settings/settings_browse_list.dart';
import 'package:obtainium/components/settings/settings_sections.dart';
import 'package:obtainium/components/settings/settings_tab_content.dart';
import 'package:obtainium/components/changelog/credits_sheet.dart';
import 'package:obtainium/pages/changelog.dart';
import 'package:obtainium/pages/developer_settings.dart';
import 'package:obtainium/pages/import_export.dart';
import 'package:obtainium/pages/logs.dart';
import 'package:obtainium/pages/microg_hub.dart';
import 'package:obtainium/pages/system_app_selector.dart';
import 'package:obtainium/pages/system_updates.dart';
import 'package:obtainium/providers/apps_provider.dart' show getInstalledInfo;
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/services/settings_section_controller.dart';
import 'package:obtainium/utils/app_utils.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/components/settings/settings_layout_customizer_sheet.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:provider/provider.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// Height of the floating category pill ([SettingsSectionDock] with its
/// own surface): 5 + 40 + 5. Fixed so bottom padding can be exact.
const double kSettingsDockHeight = 50.0;

/// Gap between the separate category pill and whatever sits below it.
const double kSettingsDockGap = 8.0;

class SettingsPage extends StatefulWidget {
  final int? initialTab;

  /// Set only for the home-tab instance: home hosts the category bar
  /// (Visual Lab `bottom` / `merged` placements) and drives the selected
  /// section through it. Standalone pushed pages leave this null.
  final SettingsSectionController? sectionController;

  const SettingsPage({super.key, this.initialTab, this.sectionController});

  @override
  State<SettingsPage> createState() => SettingsPageState();
}

class SettingsPageState extends State<SettingsPage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ScrollController _tabsScrollController = ScrollController();
  String _searchQuery = '';
  Timer? _searchDebounce;
  bool _showIntervalLabel = true;
  late Future<AndroidDeviceInfo> _androidInfoFuture;
  int _selectedSectionIndex = 0;
  // List browse style only: whether a category is open (else the list).
  bool _listOpen = false;
  int _previousSectionIndex = 0;
  late final Future<dynamic> _versionFuture = getInstalledInfo(obtainiumId);
  // One key per switcher child: the outgoing and incoming tab both stay
  // mounted during the crossfade, so a shared GlobalKey was duplicated.
  GlobalKey _resultsKey = GlobalKey();
  String? _resultsKeyId;
  int _connectedSearchMatches = 0;
  GlobalKey _resultsKeyFor(String id) {
    if (id != _resultsKeyId) {
      _resultsKeyId = id;
      _resultsKey = GlobalKey();
    }
    return _resultsKey;
  }

  final List<GlobalKey> _chipKeys = List.generate(
    kSettingsSections.length,
    (_) => GlobalKey(),
  );
  bool _noResults = false;

  /// Floating section dock slides away while scrolling down through a
  /// section and returns on scroll-up, so it never sits on top of content.
  final ValueNotifier<bool> _dockVisible = ValueNotifier(true);

  bool _onUserScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n.direction != ScrollDirection.idle) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (n.direction == ScrollDirection.reverse &&
        n.metrics.pixels > 24 &&
        n.metrics.extentAfter > 0) {
      _setDockVisible(false);
    } else if (n.direction == ScrollDirection.forward ||
        n.metrics.pixels <= 24) {
      _setDockVisible(true);
    }
    return false;
  }

  void _setDockVisible(bool visible) {
    _dockVisible.value = visible;
    widget.sectionController?.dockVisible.value = visible;
  }

  /// Search jump (preview): leave the search, open [section], then scroll
  /// the row titled [title] into view and pulse a highlight over it. If the
  /// row sits on a subpage (Look & motion cards, "More…"), the section opens
  /// and that is as far as it goes.
  void _jumpToRow(int section, String title) {
    AppHaptics.selectionClick();
    _searchController.clear();
    if (_selectedSectionIndex != section) _selectSection(section);
    var tries = 0;
    void attempt() {
      if (!mounted) return;
      final root = _resultsKey.currentContext;
      final row = root == null ? null : findRowByTitle(root, title);
      if (row != null) {
        revealAndHighlightRow(context, row);
      } else if (++tries < 6) {
        WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => attempt());
  }

  void scrollToTop() {
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
    }
    if (!_scrollController.hasClients || _scrollController.offset <= 0) return;
    if (!context.read<PlusSettingsProvider>().plusEnableEnhancedAnimations) {
      _scrollController.jumpTo(0);
      return;
    }
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  void _selectSection(int index) {
    if (_selectedSectionIndex == index) {
      // List style: the default category is already "selected" while the
      // list is showing, so re-selecting it still has to open it.
      if (!_listOpen) {
        setState(() => _listOpen = true);
        return;
      }
      AppHaptics.lightImpact();
      scrollToTop();
      return;
    }
    AppHaptics.selectionClick();
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
    setState(() {
      _previousSectionIndex = _selectedSectionIndex;
      _selectedSectionIndex = index;
      _listOpen = true;
    });
    widget.sectionController?.section.value = index;
    _setDockVisible(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index < 0 || index >= _chipKeys.length) return;
      final chipContext = _chipKeys[index].currentContext;
      if (chipContext == null) return;
      Scrollable.ensureVisible(
        chipContext,
        alignment: 0.5,
        duration: Duration(
          milliseconds:
              context.read<PlusSettingsProvider>().plusEnableEnhancedAnimations
              ? 250
              : 0,
        ),
        curve: Curves.easeOutCubic,
      );
    });
  }

  static int _mapInitialTab(int t) {
    if (t <= 2) return 0;
    if (t == 3 || t == 4) return 1;
    if (t == 5) return 2;
    if (t == 6) return 3;
    return 4;
  }

  void _scheduleEmptyCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _resultsKey.currentContext?.findRenderObject();
      final empty =
          _searchQuery.isNotEmpty &&
          box is RenderBox &&
          box.hasSize &&
          box.size.height < 1 &&
          _connectedSearchMatches == 0;
      if (empty != _noResults) setState(() => _noResults = empty);
    });
  }

  @override
  void initState() {
    super.initState();
    final controller = widget.sectionController;
    // The home tab's page is rebuilt on every tab switch; resume the
    // category the hosted bar still shows.
    _selectedSectionIndex = widget.initialTab != null || controller == null
        ? _mapInitialTab(widget.initialTab ?? 0)
        : controller.section.value.clamp(0, kSettingsSections.length - 1);
    _previousSectionIndex = _selectedSectionIndex;
    _listOpen = widget.initialTab != null;
    if (controller != null) {
      controller.onSelect = _selectSection;
      // Not during build: home's bar listens to these notifiers.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        controller.section.value = _selectedSectionIndex;
        controller.searching.value = false;
        controller.dockVisible.value = true;
      });
    }
    _androidInfoFuture = DeviceInfoPlugin().androidInfo;
    _searchController.addListener(() {
      // Debounce: each change rebuilds and re-filters every settings section.
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        setState(() {
          _searchQuery = _searchController.text.trim();
        });
        widget.sectionController?.searching.value = _searchQuery.isNotEmpty;
      });
    });
  }

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab &&
        widget.initialTab != null) {
      setState(() {
        _selectedSectionIndex = _mapInitialTab(widget.initialTab!);
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    final controller = widget.sectionController;
    if (controller != null && controller.onSelect == _selectSection) {
      controller.onSelect = null;
    }
    _searchController.dispose();
    _scrollController.dispose();
    _dockVisible.dispose();
    _tabsScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final settingsProvider = context.watch<SettingsProvider>();
    _scheduleEmptyCheck();

    final screenWidth = MediaQuery.of(context).size.width;
    final double adaptiveMargin = screenWidth > 1040
        ? ((screenWidth - 1040) / 2).clamp(16.0, double.infinity)
        : 16.0;

    final hasMainBottomNavBar =
        plusSettings.plusEnableBottomNavBar &&
        !plusSettings.plusTopUILayout &&
        !settingsProvider.isTV;
    final mainNavBarHeight = hasMainBottomNavBar ? 88.0 : 0.0;
    final listStyle =
        plusSettings.plusLabSettingsBrowseStyle == SettingsBrowseStyle.list;
    final placement = plusSettings.plusSettingsNavPlacement;
    // Home draws the category bar (separate pill or merged into its nav
    // bar) when this is its tab and its bottom bar is showing.
    final hostedBar =
        widget.sectionController != null &&
        hasMainBottomNavBar &&
        !listStyle &&
        placement != SettingsNavPlacement.top;
    // Merged needs the main bar; anywhere else it behaves like bottom.
    final effectivePlacement = placement == SettingsNavPlacement.merged
        ? SettingsNavPlacement.bottom
        : placement;
    final useSettingsScaffoldBottomBar =
        !listStyle &&
        effectivePlacement == SettingsNavPlacement.bottom &&
        !hasMainBottomNavBar;
    final useSettingsFloatingBottomDock =
        !listStyle &&
        effectivePlacement == SettingsNavPlacement.bottom &&
        hasMainBottomNavBar &&
        !hostedBar;
    final showTopPinnedCategoryBar =
        !listStyle &&
        effectivePlacement == SettingsNavPlacement.top &&
        _searchQuery.isEmpty;
    final isCompact = plusSettings.plusUseCompactSettings;
    final switcherId = _searchQuery.isNotEmpty
        ? 'search_$_searchQuery'
        : listStyle
        ? 'list_${_listOpen ? _selectedSectionIndex : -1}'
        : 'tab_$_selectedSectionIndex';

    return PopScope(
      // List style: back from an opened category returns to the list.
      canPop: !(listStyle && _listOpen && _searchQuery.isEmpty),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _listOpen = false);
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        bottomNavigationBar: useSettingsScaffoldBottomBar
            ? ClipRect(
                child: AnimatedAlign(
                  duration: Duration(
                    milliseconds: plusSettings.plusEnableEnhancedAnimations
                        ? 280
                        : 0,
                  ),
                  curve: Easing.emphasizedDecelerate,
                  alignment: Alignment.topCenter,
                  heightFactor: _searchQuery.isNotEmpty ? 0.0 : 1.0,
                  child: NavigationBar(
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainer,
                    selectedIndex: _selectedSectionIndex,
                    onDestinationSelected: _selectSection,
                    destinations: [
                      for (final info in kSettingsSections)
                        NavigationDestination(
                          icon: Icon(info.icon),
                          selectedIcon: Icon(info.selectedIcon),
                          label: tr(info.shortKey),
                        ),
                    ],
                  ),
                ),
              )
            : null,
        body: Stack(
          children: [
            NotificationListener<UserScrollNotification>(
              onNotification: _onUserScroll,
              child: CustomScrollView(
                key: const PageStorageKey<String>('settings_page_scroll'),
                controller: _scrollController,
                physics: plusSettings.scrollPhysics,
                slivers: [
                  CustomAppBar(
                    title: tr('settings'),
                    // Visual Lab: compact = the standard pinned toolbar; large
                    // follows the one-handed reachability header (today).
                    forceOneHanded:
                        plusSettings.plusLabSettingsHeaderSize ==
                            SettingsHeaderSize.compact
                        ? false
                        : null,
                    actions:
                        plusSettings.plusLabSettingsAppBarActions ==
                            SettingsAppBarActionsStyle.labelledChips
                        ? _buildLabelledChipActions(context, plusSettings)
                        : _buildIconActions(context, plusSettings),
                    bottom: PreferredSize(
                      preferredSize: Size.fromHeight(isCompact ? 54 : 60),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          adaptiveMargin,
                          0,
                          adaptiveMargin,
                          isCompact ? 8 : 12,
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
                            borderRadius: BorderRadius.circular(
                              _searchQuery.isNotEmpty
                                  ? AppShapes.of(
                                      context,
                                    ).radiusOf(ShapeRole.card)
                                  : AppShapes.of(
                                      context,
                                    ).radiusOf(ShapeRole.pill),
                            ),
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
                            controller: _searchController,
                            // A focused field is re-focused when a pushed page
                            // pops, popping the keyboard up unasked; drop focus
                            // as soon as the user taps elsewhere.
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            constraints: BoxConstraints(
                              minHeight: isCompact ? 42 : 48,
                              maxHeight: isCompact ? 46 : 52,
                            ),
                            hintText: tr('searchSettings'),
                            leading: const Icon(Icons.search, size: 20),
                            trailing: [
                              if (_searchQuery.isNotEmpty)
                                AppIconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: tr('clear'),
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () => _searchController.clear(),
                                ),
                            ],
                            elevation: WidgetStateProperty.all(0),
                            shape: WidgetStateProperty.resolveWith((states) {
                              final isFocused = states.contains(
                                WidgetState.focused,
                              );
                              final isShifted =
                                  isFocused || _searchQuery.isNotEmpty;
                              final shapes = AppShapes.of(context);
                              return shapes.borderOf(
                                isShifted ? ShapeRole.card : ShapeRole.pill,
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
                              Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (showTopPinnedCategoryBar)
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _SettingsCategoryBarDelegate(
                        height: isCompact ? 48.0 : 54.0,
                        scrollController: _tabsScrollController,
                        scrollPhysics: plusSettings.scrollPhysics,
                        adaptiveMargin: adaptiveMargin,
                        selectedIndex: _selectedSectionIndex,
                        isCompact: isCompact,
                        isM3E: plusSettings.plusEnableMaterialExpressive,
                        cornerRadius: plusSettings.plusGlobalCornerRadius,
                        colorScheme: Theme.of(context).colorScheme,
                        chipKeys: _chipKeys,
                        onSelect: _selectSection,
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(
                      horizontal: adaptiveMargin,
                      vertical: plusSettings.plusUseCompactSettings ? 4 : 8,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: AnimatedSwitcher(
                        duration: Duration(
                          milliseconds:
                              plusSettings.plusEnableEnhancedAnimations
                              ? 280
                              : 0,
                        ),
                        switchInCurve: Easing.emphasizedDecelerate,
                        switchOutCurve: Easing.emphasizedAccelerate,
                        layoutBuilder:
                            (
                              Widget? currentChild,
                              List<Widget> previousChildren,
                            ) {
                              return Stack(
                                alignment: Alignment.topCenter,
                                children: <Widget>[
                                  ...previousChildren,
                                  if (currentChild != null) currentChild,
                                ],
                              );
                            },
                        transitionBuilder:
                            (Widget child, Animation<double> animation) {
                              final bool isForward =
                                  _selectedSectionIndex >=
                                  _previousSectionIndex;
                              final beginOffset = _searchQuery.isNotEmpty
                                  ? const Offset(0.0, 0.03)
                                  : Offset(isForward ? 0.04 : -0.04, 0.0);
                              return FadeTransition(
                                opacity: CurvedAnimation(
                                  parent: animation,
                                  curve: Easing.emphasizedDecelerate,
                                ),
                                child: SlideTransition(
                                  position:
                                      Tween<Offset>(
                                        begin: beginOffset,
                                        end: Offset.zero,
                                      ).animate(
                                        CurvedAnimation(
                                          parent: animation,
                                          curve: Easing.emphasizedDecelerate,
                                        ),
                                      ),
                                  child: ScaleTransition(
                                    scale: Tween<double>(begin: 0.985, end: 1.0)
                                        .animate(
                                          CurvedAnimation(
                                            parent: animation,
                                            curve: Easing.emphasizedDecelerate,
                                          ),
                                        ),
                                    child: child,
                                  ),
                                ),
                              );
                            },
                        child: KeyedSubtree(
                          key: ValueKey<String>(switcherId),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_searchQuery.isNotEmpty && _noResults)
                                _SettingsEmptyState(
                                  onClear: _searchController.clear,
                                  onSelectSection: (index) {
                                    _searchController.clear();
                                    _selectSection(index);
                                  },
                                ),
                              // Matching pages first: below every matching
                              // setting they ended up off-screen on phones.
                              if (_searchQuery.isNotEmpty)
                                _buildConnectedSearchResults(
                                  context,
                                  isCompact,
                                ),
                              if (_searchQuery.isEmpty &&
                                  !(listStyle && _listOpen) &&
                                  plusSettings.plusLabShowSettingsHero)
                                SettingsHeroOverview(
                                  onSearchKeyword: (keyword) {
                                    _searchController.text = keyword;
                                  },
                                  onSelectTab: _selectSection,
                                ),
                              if (listStyle &&
                                  _searchQuery.isEmpty &&
                                  !_listOpen)
                                SettingsBrowseList(onOpen: _selectSection)
                              else ...[
                                if (listStyle && _searchQuery.isEmpty)
                                  SettingsBrowseBack(
                                    onBack: () =>
                                        setState(() => _listOpen = false),
                                  ),
                                KeyedSubtree(
                                  key: _resultsKeyFor(switcherId),
                                  child: SettingsSearchJumpLayer(
                                    enabled:
                                        plusSettings.plusSettingsSearchJump &&
                                        _searchQuery.isNotEmpty,
                                    onJump: _jumpToRow,
                                    child: SettingsTabContent(
                                      section: _selectedSectionIndex,
                                      searchQuery: _searchQuery,
                                      androidInfoFuture: _androidInfoFuture,
                                      showIntervalLabel: _showIntervalLabel,
                                      onIntervalLabelChange: (val) => setState(
                                        () => _showIntervalLabel = val,
                                      ),
                                      onSetState: (fn) => setState(fn),
                                    ),
                                  ),
                                ),
                                if (_searchQuery.isEmpty)
                                  _buildConnectedSettingsForSection(
                                    context,
                                    _selectedSectionIndex,
                                    isCompact,
                                  ),
                              ],
                              const SizedBox(height: 24),
                              _buildFooter(context),
                              SizedBox(
                                // paddingOf(bottom) already includes the main
                                // nav bar (Home uses extendBody) plus the system
                                // gesture inset, so only add our own clearance.
                                // A hosted (home) bar is part of that inset too.
                                height: useSettingsScaffoldBottomBar
                                    ? 24.0
                                    : mainNavBarHeight +
                                          MediaQuery.paddingOf(context).bottom +
                                          (useSettingsFloatingBottomDock
                                              ? kSettingsDockGap +
                                                    kSettingsDockHeight +
                                                    16.0
                                              : 24.0),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (useSettingsFloatingBottomDock && _searchQuery.isEmpty)
              Positioned(
                left: 16,
                right: 16,
                bottom:
                    mainNavBarHeight +
                    MediaQuery.paddingOf(context).bottom +
                    kSettingsDockGap,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: _dockVisible,
                      builder: (context, visible, child) {
                        final anims = plusSettings.plusEnableEnhancedAnimations;
                        return IgnorePointer(
                          ignoring: !visible,
                          child: AnimatedSlide(
                            offset: visible
                                ? Offset.zero
                                : const Offset(0, 1.6),
                            duration: Duration(milliseconds: anims ? 260 : 0),
                            curve: visible
                                ? Easing.emphasizedDecelerate
                                : Easing.emphasizedAccelerate,
                            child: AnimatedOpacity(
                              opacity: visible ? 1 : 0,
                              duration: Duration(milliseconds: anims ? 200 : 0),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: SettingsSectionDock(
                        selectedIndex: _selectedSectionIndex,
                        isM3E: plusSettings.plusEnableMaterialExpressive,
                        animsEnabled: plusSettings.plusEnableEnhancedAnimations,
                        cornerRadius: plusSettings.plusGlobalCornerRadius,
                        onSelect: _selectSection,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDensityToggle(PlusSettingsProvider plusSettings) {
    return ScaleTouchWrapper(
      hapticOnPressDown: false,
      scaleDownFactor: 0.88,
      child: AppIconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tr('plusUseCompactSettings'),
        icon: Icon(
          plusSettings.plusUseCompactSettings
              ? Icons.density_small_rounded
              : Icons.density_medium_rounded,
          size: 20,
          color: plusSettings.plusUseCompactSettings
              ? Theme.of(context).colorScheme.primary
              : null,
        ),
        onPressed: () {
          final next = !plusSettings.plusUseCompactSettings;
          next ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
          plusSettings.plusUseCompactSettings = next;
        },
      ),
    );
  }

  // Icon buttons, not pill chips: two labelled chips plus the density
  // toggle overflowed the bar at phone width.
  List<Widget> _buildIconActions(
    BuildContext context,
    PlusSettingsProvider plusSettings,
  ) {
    final layoutConfig = plusSettings.settingsLayoutConfig;
    final hasCustomLayout =
        layoutConfig.pinnedBlocks.isNotEmpty ||
        layoutConfig.hiddenBlocks.isNotEmpty;

    return [
      ScaleTouchWrapper(
        hapticOnPressDown: true,
        scaleDownFactor: 0.88,
        child: AppIconButton(
          visualDensity: VisualDensity.compact,
          tooltip: tr('customizeSettingsLayout'),
          icon: Icon(
            Icons.dashboard_customize_rounded,
            size: 20,
            color: hasCustomLayout
                ? Theme.of(context).colorScheme.primary
                : null,
          ),
          onPressed: () {
            AppHaptics.selectionClick();
            SettingsLayoutCustomizerSheet.show(context);
          },
        ),
      ),
      FutureBuilder<dynamic>(
        future: _versionFuture,
        builder: (context, snap) {
          final String? v = snap.data?.versionName as String?;
          return ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.88,
            child: AppIconButton(
              visualDensity: VisualDensity.compact,
              tooltip: (v != null && v.isNotEmpty)
                  ? '${tr('viewChangelog')} ($v)'
                  : tr('viewChangelog'),
              icon: const Icon(Icons.new_releases_outlined, size: 20),
              onPressed: () => showWhatsNewSheet(context),
            ),
          );
        },
      ),
      _buildDensityToggle(plusSettings),
    ];
  }

  /// Visual Lab opt-in: the pre-p15 labelled chips. They overflowed the bar
  /// at 360dp (by ~146px), so they now sit in a width-capped horizontal
  /// scroller instead of overflowing.
  List<Widget> _buildLabelledChipActions(
    BuildContext context,
    PlusSettingsProvider plusSettings,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final isM3E = plusSettings.plusEnableMaterialExpressive;
    Widget chip({
      required IconData icon,
      required String label,
      required String tooltip,
      required VoidCallback onPressed,
    }) {
      return ScaleTouchWrapper(
        hapticOnPressDown: true,
        scaleDownFactor: 0.92,
        child: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: ActionChip(
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            tooltip: tooltip,
            avatar: Icon(icon, size: 15, color: colorScheme.primary),
            label: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
            ),
            shape: CardMetrics.shape(
              CardMetrics.pill(plusSettings.plusGlobalCornerRadius),
              expressive: isM3E,
              side: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              ),
            ),
            backgroundColor: colorScheme.surfaceContainerLow,
            onPressed: () {
              AppHaptics.selectionClick();
              onPressed();
            },
          ),
        ),
      );
    }

    return [
      ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.6,
        ),
        child: SingleChildScrollView(
          key: const PageStorageKey<String>('settings_appbar_chips'),
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              chip(
                icon: Icons.dashboard_customize_rounded,
                label: tr('customizeSettingsLayout'),
                tooltip: tr('customizeSettingsLayout'),
                onPressed: () {
                  AppHaptics.selectionClick();
                  SettingsLayoutCustomizerSheet.show(context);
                },
              ),
              FutureBuilder<dynamic>(
                future: _versionFuture,
                builder: (context, snap) {
                  final String? v = snap.data?.versionName as String?;
                  return chip(
                    icon: Icons.new_releases_outlined,
                    label: (v != null && v.isNotEmpty)
                        ? v
                        : tr('viewChangelog'),
                    tooltip: tr('viewChangelog'),
                    onPressed: () => showWhatsNewSheet(context),
                  );
                },
              ),
            ],
          ),
        ),
      ),
      _buildDensityToggle(plusSettings),
    ];
  }

  List<_SettingsLink> _links(BuildContext context) {
    final settingsProvider = context.read<SettingsProvider>();
    final colorScheme = Theme.of(context).colorScheme;
    return [
      _SettingsLink(
        icon: Icons.code_rounded,
        label: tr('appSource'),
        url: settingsProvider.sourceUrl,
        color: colorScheme.primary,
      ),
      _SettingsLink(
        icon: Icons.help_outline_rounded,
        label: tr('wiki'),
        url: 'https://wiki.obtainium.imranr.dev/',
        color: colorScheme.primary,
      ),
      _SettingsLink(
        icon: Icons.favorite_rounded,
        label: tr('supportDevelopment'),
        url: 'https://github.com/sponsors/thejaustin',
        color: colorScheme.primary,
      ),
      _SettingsLink(
        icon: Icons.groups_rounded,
        label: 'Credits',
        color: colorScheme.primary,
        onTap: () => showCreditsSheet(context),
      ),
      _SettingsLink(
        icon: Icons.apps_rounded,
        label: tr('crowdsourcedConfigsLabel'),
        url: 'https://apps.obtainium.imranr.dev/',
        color: colorScheme.primary,
      ),
    ];
  }

  Widget _buildFooter(BuildContext context) {
    if (_searchQuery.isNotEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Divider(
          indent: 32,
          endIndent: 32,
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
        const SizedBox(height: 12),
        // Top-aligned so a label that wraps doesn't lift its icon above the
        // others.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _links(context).map((link) {
            return Expanded(
              child: _FooterIcon(
                icon: link.icon,
                label: link.label,
                url: link.url,
                onTap: link.onTap,
                accentColor: link.color,
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildConnectedSettingsForSection(
    BuildContext context,
    int sectionIndex,
    bool isCompact,
  ) => ConnectedSettingsBar(
    items: _connectedItemsForSection(context, sectionIndex),
    isCompact: isCompact,
  );

  /// Page links (Logs, Developer & Diagnostics, …) live only in these
  /// related bars, which are hidden while searching; match them too so a
  /// search for "developer" finds something.
  Widget _buildConnectedSearchResults(BuildContext context, bool isCompact) {
    final q = _searchQuery.toLowerCase();
    final seen = <String>{};
    final matches =
        [
          for (var i = 0; i < kSettingsSections.length; i++)
            ..._connectedItemsForSection(context, i),
        ].where((item) {
          final hit =
              item.title.toLowerCase().contains(q) ||
              (item.subtitle?.toLowerCase().contains(q) ?? false);
          return hit && seen.add(item.title);
        }).toList();
    _connectedSearchMatches = matches.length;
    if (matches.isEmpty) return const SizedBox.shrink();
    return ConnectedSettingsBar(items: matches, isCompact: isCompact);
  }

  List<ConnectedSettingItem> _connectedItemsForSection(
    BuildContext context,
    int sectionIndex,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    List<ConnectedSettingItem> items = [];

    final importExport = ConnectedSettingItem(
      icon: Icons.import_export_rounded,
      title: tr('importExport'),
      subtitle: tr('relatedImportExportDesc'),
      accentColor: colorScheme.tertiary,
      onTap: () => pushRoute(context, const ImportExportPage()),
    );
    final battery = ConnectedSettingItem(
      icon: Icons.battery_charging_full_rounded,
      title: tr('disableBatteryOptimisation'),
      subtitle: tr('relatedBatteryDesc'),
      accentColor: colorScheme.secondary,
      onTap: () => showDeviceOptimizationSheet(context: context),
    );
    ConnectedSettingItem section(int index, Color accent) =>
        ConnectedSettingItem(
          icon: kSettingsSections[index].icon,
          title: tr(kSettingsSections[index].labelKey),
          subtitle: tr(kSettingsSections[index].descKey),
          accentColor: accent,
          onTap: () => _selectSection(index),
        );

    switch (sectionIndex) {
      case SettingsSectionIndex.lookAndMotion:
        items = [
          section(SettingsSectionIndex.homeAndLibrary, colorScheme.primary),
          importExport,
        ];
        break;

      case SettingsSectionIndex.homeAndLibrary:
        items = [
          section(SettingsSectionIndex.lookAndMotion, colorScheme.primary),
          ConnectedSettingItem(
            icon: Icons.apps_rounded,
            title: tr('showSystemApps'),
            subtitle: tr('relatedSystemAppsDesc'),
            accentColor: colorScheme.secondary,
            onTap: () => pushRoute(context, const SystemAppSelector()),
          ),
        ];
        break;

      case SettingsSectionIndex.updatesAndNotifications:
        // Update Health has its own row at the top of this section.
        items = [
          battery,
          section(SettingsSectionIndex.installAndSafety, colorScheme.tertiary),
        ];
        break;

      case SettingsSectionIndex.installAndSafety:
        items = [
          ConnectedSettingItem(
            icon: Icons.extension_rounded,
            title: tr('microGHub'),
            subtitle: tr('microGHubDescription'),
            accentColor: colorScheme.secondary,
            onTap: () => pushRoute(context, const MicroGHubPage()),
          ),
          section(
            SettingsSectionIndex.updatesAndNotifications,
            colorScheme.primary,
          ),
        ];
        break;

      case SettingsSectionIndex.advanced:
        items = [
          ConnectedSettingItem(
            icon: Icons.receipt_long_rounded,
            title: tr('logs'),
            subtitle: tr('relatedLogsDesc'),
            accentColor: colorScheme.primary,
            onTap: () => pushRoute(context, const LogsPage()),
          ),
          ConnectedSettingItem(
            icon: Icons.developer_mode_rounded,
            title: tr('developerAndDiagnostics'),
            subtitle: tr('relatedDeveloperDesc'),
            accentColor: colorScheme.tertiary,
            onTap: () => pushRoute(context, const DeveloperSettingsPage()),
          ),
          ConnectedSettingItem(
            icon: Icons.system_update_rounded,
            title: tr('systemUpdates'),
            subtitle: tr('relatedSystemUpdatesDesc'),
            accentColor: colorScheme.primary,
            onTap: () => pushRoute(context, const SystemUpdatesPage()),
          ),
        ];
        break;
    }

    return items;
  }
}

class _SettingsLink {
  final IconData icon;
  final String label;
  final String url;
  final Color color;

  /// Opens something in the app instead of a web page; [url] is then unused.
  final VoidCallback? onTap;
  const _SettingsLink({
    required this.icon,
    required this.label,
    required this.color,
    this.url = '',
    this.onTap,
  });
}

Future<void> _openSettingsUrl(String url) async {
  try {
    await launchUrlString(url, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class _SettingsEmptyState extends StatelessWidget {
  final VoidCallback onClear;
  final ValueChanged<int>? onSelectSection;

  const _SettingsEmptyState({required this.onClear, this.onSelectSection});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final plusSettings = context.watch<PlusSettingsProvider>();
    final isCompact = plusSettings.plusUseCompactSettings;

    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: isCompact ? 32.0 : 48.0,
        horizontal: 20.0,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: EdgeInsets.all(isCompact ? 18 : 24),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.search_off_rounded,
              size: isCompact ? 48 : 64,
              color: colorScheme.primary.withValues(alpha: 0.8),
            ),
          ),
          SizedBox(height: isCompact ? 16 : 24),
          Text(
            tr('noResults'),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            tr('tryDifferentSearch'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.94,
            child: AppFilledButton.tonalIcon(
              onPressed: () {
                AppHaptics.selectionClick();
                onClear();
              },
              icon: const Icon(Icons.refresh_rounded),
              label: Text(tr('clearSearch')),
            ),
          ),
          if (onSelectSection != null) ...[
            const SizedBox(height: 28),
            Text(
              tr('relatedSettings'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.primary,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (var i = 0; i < kSettingsSections.length; i++)
                  _buildQuickCategoryChip(
                    context,
                    i,
                    kSettingsSections[i].icon,
                    tr(kSettingsSections[i].labelKey),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuickCategoryChip(
    BuildContext context,
    int index,
    IconData icon,
    String label,
  ) {
    final cs = Theme.of(context).colorScheme;
    final plusSettings = context.watch<PlusSettingsProvider>();
    final radius = CardMetrics.pill(plusSettings.plusGlobalCornerRadius);
    final isM3E = plusSettings.plusEnableMaterialExpressive;

    return ActionChip(
      avatar: Icon(icon, size: 16, color: cs.primary),
      label: Text(label),
      shape: CardMetrics.shape(radius, expressive: isM3E),
      backgroundColor: cs.surfaceContainerHigh,
      onPressed: () {
        AppHaptics.selectionClick();
        onSelectSection?.call(index);
      },
    );
  }
}

class _SettingsCategoryBarDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final ScrollController scrollController;
  final ScrollPhysics scrollPhysics;
  final double adaptiveMargin;
  final int selectedIndex;
  final bool isCompact;
  final bool isM3E;
  final double cornerRadius;
  final ColorScheme colorScheme;
  final List<GlobalKey> chipKeys;
  final ValueChanged<int> onSelect;

  const _SettingsCategoryBarDelegate({
    required this.height,
    required this.scrollController,
    required this.scrollPhysics,
    required this.adaptiveMargin,
    required this.selectedIndex,
    required this.isCompact,
    required this.isM3E,
    required this.cornerRadius,
    required this.colorScheme,
    required this.chipKeys,
    required this.onSelect,
  });

  static const _tabs = kSettingsSections;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final isPinnedScrolled = overlapsContent || shrinkOffset > 0;
    return Container(
      height: height,
      decoration: BoxDecoration(
        // Opaque: at 96% the content scrolling underneath showed through.
        color: isPinnedScrolled
            ? colorScheme.surfaceContainer
            : colorScheme.surface,
        border: isPinnedScrolled
            ? Border(
                bottom: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.28),
                  width: 0.8,
                ),
              )
            : null,
      ),
      child: ListView.builder(
        key: const PageStorageKey<String>('settings_tabs_scroll'),
        controller: scrollController,
        scrollDirection: Axis.horizontal,
        physics: scrollPhysics,
        padding: EdgeInsets.symmetric(horizontal: adaptiveMargin, vertical: 4),
        itemCount: _tabs.length,
        itemBuilder: (context, index) {
          final isSelected = selectedIndex == index;
          final tab = _tabs[index];
          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: ScaleTouchWrapper(
              hapticOnPressDown: false,
              scaleDownFactor: 0.95,
              child: ChoiceChip(
                key: chipKeys[index],
                visualDensity: isCompact ? VisualDensity.compact : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                avatar: Icon(
                  isSelected ? tab.selectedIcon : tab.icon,
                  size: 16,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                label: Text(tr(tab.labelKey)),
                selected: isSelected,
                onSelected: (_) => onSelect(index),
                shape: CardMetrics.shape(
                  CardMetrics.pill(cornerRadius),
                  expressive: isM3E,
                  side: BorderSide(
                    color: isSelected
                        ? colorScheme.primary.withValues(alpha: 0.38)
                        : colorScheme.outlineVariant.withValues(alpha: 0.25),
                    width: isSelected ? 1.2 : 1.0,
                  ),
                ),
                showCheckmark: false,
                backgroundColor: colorScheme.surfaceContainer,
                selectedColor: colorScheme.primaryContainer,
                labelStyle: TextStyle(
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _SettingsCategoryBarDelegate oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.isCompact != isCompact ||
        oldDelegate.isM3E != isM3E ||
        oldDelegate.cornerRadius != cornerRadius ||
        oldDelegate.colorScheme != colorScheme ||
        oldDelegate.adaptiveMargin != adaptiveMargin;
  }
}

/// The Settings category bar: five sections, the selected one labelled.
///
/// With [surface] (default) it is a self-contained floating pill of fixed
/// [kSettingsDockHeight]; without, just the row, for hosting inside another
/// surface (the merged home nav bar).
class SettingsSectionDock extends StatelessWidget {
  final int selectedIndex;
  final bool isM3E;
  final bool animsEnabled;
  final double cornerRadius;
  final ValueChanged<int> onSelect;
  final bool surface;

  const SettingsSectionDock({
    super.key,
    required this.selectedIndex,
    required this.isM3E,
    required this.animsEnabled,
    required this.cornerRadius,
    required this.onSelect,
    this.surface = true,
  });

  static const _items = kSettingsSections;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final outer = CardMetrics.pill(cornerRadius);
    final inner = CardMetrics.inner(cornerRadius);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(_items.length, (i) {
          final sel = i == selectedIndex;
          final item = _items[i];
          return Expanded(
            // Selected section gets the room for its label.
            flex: sel ? 2 : 1,
            child: Semantics(
              button: true,
              selected: sel,
              label: tr(item.shortKey),
              excludeSemantics: true,
              child: Tooltip(
                message: tr(item.shortKey),
                child: ScaleTouchWrapper(
                  hapticOnPressDown: false,
                  scaleDownFactor: 0.92,
                  child: InkWell(
                    customBorder: CardMetrics.shape(inner, expressive: isM3E),
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: animsEnabled ? 240 : 0),
                      curve: Easing.emphasizedDecelerate,
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 6,
                      ),
                      decoration: ShapeDecoration(
                        color: sel ? cs.primaryContainer : Colors.transparent,
                        shape: CardMetrics.shape(inner, expressive: isM3E),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            sel ? item.selectedIcon : item.icon,
                            size: 18,
                            color: sel
                                ? cs.onPrimaryContainer
                                : cs.onSurfaceVariant,
                          ),
                          if (sel) ...[
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                tr(item.shortKey),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: cs.onPrimaryContainer,
                                    ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
    if (!surface) return row;
    return SizedBox(
      height: kSettingsDockHeight,
      child: Material(
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.22),
        color: cs.surfaceContainerHigh.withValues(alpha: 0.96),
        shape: CardMetrics.shape(
          outer,
          expressive: isM3E,
          side: BorderSide(color: cs.primary.withValues(alpha: 0.22), width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: row,
      ),
    );
  }
}

class _FooterIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  final String url;
  final VoidCallback? onTap;
  final Color? accentColor;

  const _FooterIcon({
    required this.icon,
    required this.label,
    required this.url,
    this.onTap,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isM3E = context
        .watch<PlusSettingsProvider>()
        .plusEnableMaterialExpressive;
    return ScaleTouchWrapper(
      hapticOnPressDown: true,
      scaleDownFactor: 0.92,
      child: InkWell(
        customBorder: CardMetrics.shape(16, expressive: isM3E),
        onTap: () {
          AppHaptics.selectionClick();
          if (onTap != null) {
            onTap!();
          } else {
            _openSettingsUrl(url);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: colorScheme.primaryContainer,
                  shape: CardMetrics.shape(14, expressive: isM3E),
                ),
                child: Icon(
                  icon,
                  color: colorScheme.onPrimaryContainer,
                  size: 22,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

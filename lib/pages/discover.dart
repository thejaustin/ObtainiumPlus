import 'dart:async';
import 'dart:ui';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/utils/app_constants.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:flutter/services.dart';
import 'package:obtainium/app_sources/fdroid.dart';
import 'package:obtainium/components/app_tile_skeleton.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:obtainium/components/discover_app_icon.dart';
import 'package:obtainium/components/discover_section_header.dart';
import 'package:obtainium/components/empty_state.dart';
import 'package:obtainium/components/generated_form_renderer.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/components/add_app_sheet.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/models/app_source.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/app_search_service.dart';
import 'package:obtainium/services/discover_feed_service.dart';
import 'package:provider/provider.dart';

class DiscoverPage extends StatefulWidget {
  final bool showAppBar;
  final bool showSearchBar;
  final String initialQuery;

  /// When set (e.g. when Discover is embedded in the Add App page),
  /// tapping a result passes its URL to this callback instead of
  /// navigating to the Add App tab.
  final ValueChanged<String>? onAppSelected;

  const DiscoverPage({
    super.key,
    this.showAppBar = true,
    this.showSearchBar = true,
    this.initialQuery = '',
    this.onAppSelected,
  });

  @override
  State<DiscoverPage> createState() => DiscoverPageState();
}

typedef _Category = ({String slug, String label, IconData icon});

const _fdroidCategories = <_Category>[
  (slug: 'connectivity', label: 'Connectivity', icon: Icons.wifi_rounded),
  (slug: 'development', label: 'Development', icon: Icons.code_rounded),
  (slug: 'games', label: 'Games', icon: Icons.sports_esports_rounded),
  (slug: 'graphics', label: 'Graphics', icon: Icons.palette_rounded),
  (slug: 'internet', label: 'Internet', icon: Icons.language_rounded),
  (slug: 'money', label: 'Money', icon: Icons.account_balance_wallet_rounded),
  (slug: 'multimedia', label: 'Multimedia', icon: Icons.play_circle_rounded),
  (slug: 'navigation', label: 'Navigation', icon: Icons.map_rounded),
  (slug: 'phone-sms', label: 'Phone & SMS', icon: Icons.phone_rounded),
  (slug: 'reading', label: 'Reading', icon: Icons.menu_book_rounded),
  (slug: 'security', label: 'Security', icon: Icons.security_rounded),
  (slug: 'system', label: 'System', icon: Icons.settings_rounded),
  (slug: 'theming', label: 'Theming', icon: Icons.style_rounded),
  (slug: 'time', label: 'Time', icon: Icons.access_time_rounded),
  (slug: 'writing', label: 'Writing', icon: Icons.edit_rounded),
];

class DiscoverPageState extends State<DiscoverPage> {
  bool searching = false;
  bool _loadingMore = false;
  String searchQuery = '';
  String? _selectedCategory;
  int _browsePage = 1;
  bool _browseHasMore = false;
  Map<String, MapEntry<String, List<String>>> results = {};
  SourceProvider sourceProvider = SourceProvider();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchFocused = false;
  Map<String, Map<String, dynamic>> sourceQuerySettings = {};
  Timer? _searchDebounce;

  // Suggested-apps feed shown when Discover is idle (no query, no category).
  List<DiscoverFeedApp> _suggestions = [];
  bool _feedRequested = false;

  @override
  void initState() {
    super.initState();
    searchQuery = widget.initialQuery;
    _searchController.text = widget.initialQuery;
    _searchFocusNode.addListener(_onSearchFocusChange);

    // Initialize default query settings for searchable sources
    for (var source in searchableSources) {
      sourceQuerySettings[source.name] = getDefaultValuesFromFormItems([
        source.searchQuerySettingFormItems,
      ]);
    }
  }

  void _onSearchFocusChange() {
    if (mounted) {
      setState(() {
        _isSearchFocused = _searchFocusNode.hasFocus;
      });
    }
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChange);
    _searchFocusNode.dispose();
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Loads the suggested-apps feed: cached content renders immediately,
  /// then a background refresh (TTL-gated inside the service) replaces it
  /// when fresh data lands. Any failure just leaves the feed empty/stale.
  Future<void> _loadSuggestedFeed() async {
    final cached = await DiscoverFeedService.getCachedFeed();
    if (mounted && cached.isNotEmpty) {
      setState(() => _suggestions = cached);
    }
    final fresh = await DiscoverFeedService.refreshFeedIfStale();
    if (mounted && fresh != null && fresh.isNotEmpty) {
      setState(() => _suggestions = fresh);
    }
  }

  void _openAddApp(String url) {
    if (widget.onAppSelected != null) {
      widget.onAppSelected!(url);
      return;
    }
    // Standalone fallback: Add App is no longer a tab, open it as a bottom sheet.
    showAddAppSheet(context: context, initialUrl: url);
  }

  List<AppSource> get searchableSources =>
      sourceProvider.sources.where((e) => e.canSearch).toList();

  Future<void> runSearch() async {
    if (searchQuery.isEmpty) return;

    setState(() {
      searching = true;
      results = {};
      _selectedCategory = null;
      _browsePage = 1;
      _browseHasMore = false;
    });

    try {
      final settingsProvider = context.read<SettingsProvider>();

      final searchResult = await AppSearchService.searchAllSources(
        searchQuery,
        sourceProvider: sourceProvider,
        querySettings: sourceQuerySettings,
        deselectedSources: settingsProvider.searchDeselected,
      );

      if (!mounted) return;
      setState(() {
        results = searchResult.results;
      });
    } catch (e) {
      talker.warning('Discover search error: $e');
    } finally {
      if (mounted)
        setState(() {
          searching = false;
        });
    }
  }

  FDroid get _fdroidSource => sourceProvider.sources.whereType<FDroid>().first;

  bool get _isBrowseMode => _selectedCategory != null && searchQuery.isEmpty;

  Future<void> _startBrowse(String slug) async {
    _searchDebounce?.cancel();
    setState(() {
      _selectedCategory = slug;
      _browsePage = 1;
      _browseHasMore = false;
      searching = true;
      results = {};
    });
    try {
      final res = await _fdroidSource.browseCategory(slug, page: 1);
      if (!mounted) return;
      setState(() {
        results = {
          for (final e in res.apps.entries) e.key: MapEntry('F-Droid', e.value),
        };
        _browsePage = 1;
        _browseHasMore = res.hasMore;
      });
    } catch (e) {
      talker.warning('Category browse failed for $slug: $e');
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> _loadMoreBrowse() async {
    if (_loadingMore || !_browseHasMore || _selectedCategory == null) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = _browsePage + 1;
      final res = await _fdroidSource.browseCategory(
        _selectedCategory!,
        page: nextPage,
      );
      if (!mounted) return;
      setState(() {
        for (final e in res.apps.entries) {
          results[e.key] = MapEntry('F-Droid', e.value);
        }
        _browsePage = nextPage;
        _browseHasMore = res.hasMore;
      });
    } catch (e) {
      talker.warning('Category load-more failed: $e');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _clearBrowse() {
    setState(() {
      _selectedCategory = null;
      _browsePage = 1;
      _browseHasMore = false;
      results = {};
    });
  }

  void showSearchOptions() {
    showDialog(
      context: context,
      builder: (context) {
        return GlassDialog(
          title: tr('searchOptions'),
          icon: Icons.tune_outlined,
          content: StatefulBuilder(
            builder: (context, setModalState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: searchableSources
                    .where((s) => s.searchQuerySettingFormItems.isNotEmpty)
                    .map((source) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8.0),
                            child: Text(
                              source.name,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                            ),
                          ),
                          GeneratedForm(
                            items: source.searchQuerySettingFormItems.map((e) {
                              if (sourceQuerySettings[source.name]?.containsKey(
                                    e.key,
                                  ) ??
                                  false) {
                                e.value =
                                    sourceQuerySettings[source.name]![e.key];
                              }
                              return [e];
                            }).toList(),
                            onValueChanges: (values, valid, isBuilding) {
                              if (!isBuilding) {
                                sourceQuerySettings[source.name] = values;
                              }
                            },
                          ),
                          const Divider(),
                        ],
                      );
                    })
                    .toList(),
              );
            },
          ),
          actions: [
            AppFilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('ok')),
            ),
          ],
        );
      },
    );
  }

  Widget _buildListResultTile(
    String url,
    String name,
    String description,
    String sourceName, {
    String? iconUrl,
    int resultIndex = 0,
  }) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final animsEnabled = plusSettings.plusEnableEnhancedAnimations;
    final radius = plusSettings.plusOverrideIndividualCornerRadius
        ? plusSettings.plusHomeCornerRadius
        : plusSettings.plusGlobalCornerRadius;
    final staggerMs = animsEnabled
        ? (80 + (resultIndex < 8 ? resultIndex * 35 : 0))
        : 0;
    return TweenAnimationBuilder<double>(
      key: ValueKey(url),
      duration: Duration(milliseconds: staggerMs + 220),
      tween: Tween(begin: 0.0, end: 1.0),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 10),
          child: child,
        ),
      ),
      child: ScaleTouchWrapper(
        hapticOnPressDown: true,
        child: ListTile(
          leading: DiscoverAppIcon(
            iconUrl: iconUrl,
            sourceName: sourceName,
            size: 44,
            borderRadius: CardMetrics.inner(radius),
          ),
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (description.isNotEmpty)
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 4),
              DiscoverSourceChip(
                sourceName: sourceName,
                borderRadius: CardMetrics.inner(radius),
              ),
            ],
          ),
          isThreeLine: description.isNotEmpty,
          trailing: AppFilledButton.tonal(
            onPressed: () {
              AppHaptics.selectionClick();
              _openAddApp(url);
            },
            style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text(tr('add')),
          ),
          onTap: () {
            AppHaptics.selectionClick();
            _openAddApp(url);
          },
        ),
      ),
    );
  }

  Widget _buildAppGrid(
    String url,
    PlusSettingsProvider plusSettings, {
    Map<String, MapEntry<String, List<String>>>? from,
    String? iconUrl,
    int resultIndex = 0,
  }) {
    final result = (from ?? results)[url];
    if (result == null) return const SizedBox.shrink();
    final name = result.value.isNotEmpty ? result.value[0] : '';
    final description = result.value.length > 1 ? result.value[1] : '';
    final sourceName = result.key;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final animsEnabled = plusSettings.plusEnableEnhancedAnimations;

    final radius = plusSettings.plusOverrideIndividualCornerRadius
        ? plusSettings.plusHomeCornerRadius
        : plusSettings.plusGlobalCornerRadius;
    final staggerMs = animsEnabled
        ? (60 + (resultIndex < 12 ? resultIndex * 40 : 0))
        : 0;

    return TweenAnimationBuilder<double>(
      key: ValueKey(url),
      duration: Duration(milliseconds: staggerMs + 250),
      tween: Tween(begin: 0.0, end: 1.0),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 12),
          child: child,
        ),
      ),
      child: ClipRRect(
        borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
        child: ConditionalBlur(
          sigma: 12,
          enabled: plusSettings.plusEnableGlassmorphism,
          child: AnimatedContainer(
            duration: Duration(milliseconds: animsEnabled ? 300 : 0),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow.withValues(
                alpha: plusSettings.plusEnableGlassmorphism ? 0.65 : 1.0,
              ),
              borderRadius: AppShapes.of(
                context,
              ).borderRadiusOf(ShapeRole.card),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(
                  alpha: isDark ? 0.35 : 0.65,
                ),
                width: 1.0,
              ),
            ),
            child: Stack(
              children: [
                if (plusSettings.plusEnableGlassmorphism)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? [
                                  Colors.white.withValues(alpha: 0.15),
                                  Colors.white.withValues(alpha: 0.05),
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.2),
                                ]
                              : [
                                  Colors.white.withValues(alpha: 0.7),
                                  Colors.white.withValues(alpha: 0.2),
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.05),
                                ],
                          stops: const [0.0, 0.3, 0.8, 1.0],
                        ),
                      ),
                    ),
                  ),
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  child: InkWell(
                    borderRadius: AppShapes.of(
                      context,
                    ).borderRadiusOf(ShapeRole.card),
                    onTap: () {
                      AppHaptics.selectionClick();
                      _openAddApp(url);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Center(
                              child: DiscoverAppIcon(
                                iconUrl: iconUrl,
                                sourceName: sourceName,
                                size: 64,
                                borderRadius: CardMetrics.inner(radius),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (description.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                height: 1.2,
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Center(
                            child: DiscoverSourceChip(
                              sourceName: sourceName,
                              borderRadius: CardMetrics.inner(radius),
                            ),
                          ),
                          const SizedBox(height: 10),
                          AppFilledButton.tonal(
                            onPressed: () {
                              AppHaptics.selectionClick();
                              _openAddApp(url);
                            },
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              shape: AppShapes.of(
                                context,
                              ).borderOf(ShapeRole.button),
                            ),
                            child: Text(tr('add')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChips() {
    return SliverToBoxAdapter(
      child: DiscoverCategoryRow(
        selectedCategory: _selectedCategory,
        onCategorySelected: (slug) {
          AppHaptics.selectionClick();
          if (slug == null || slug == _selectedCategory) {
            _clearBrowse();
          } else {
            _startBrowse(slug);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final viewSettings = context.watch<ViewSettingsProvider>();
    final plusSettings = context.watch<PlusSettingsProvider>();
    final settingsProvider = context.watch<SettingsProvider>();
    final isGridView = viewSettings.discoverViewMode == ViewMode.grid;
    final suggestionsEnabled = plusSettings.plusDiscoverSuggestions;
    final showSuggestions =
        suggestionsEnabled &&
        searchQuery.isEmpty &&
        _selectedCategory == null &&
        !searching &&
        results.isEmpty &&
        _suggestions.isNotEmpty;
    if (suggestionsEnabled && !_feedRequested) {
      _feedRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadSuggestedFeed();
      });
    }
    final suggestionResults = showSuggestions
        ? {
            for (final s in _suggestions)
              s.url: MapEntry(s.sourceName, [s.name, s.description]),
          }
        : <String, MapEntry<String, List<String>>>{};
    final suggestionIcons = showSuggestions
        ? {for (final s in _suggestions) s.url: s.iconUrl}
        : <String, String?>{};
    final scrollContent = CustomScrollView(
      key: const PageStorageKey<String>('discover_page_scroll'),
      physics: plusSettings.scrollPhysics,
      slivers: [
        if (widget.showAppBar) CustomAppBar(title: tr('discover')),
        if (widget.showSearchBar)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: Duration(
                      milliseconds: plusSettings.plusEnableEnhancedAnimations
                          ? 280
                          : 0,
                    ),
                    curve: Easing.emphasizedDecelerate,
                    decoration: BoxDecoration(
                      borderRadius: (_isSearchFocused || searchQuery.isNotEmpty
                          ? AppShapes.of(
                              context,
                            ).borderRadiusOf(ShapeRole.input)
                          : AppShapes.of(
                              context,
                            ).borderRadiusOf(ShapeRole.card)),
                      boxShadow: (_isSearchFocused || searchQuery.isNotEmpty)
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
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      decoration: InputDecoration(
                        hintText: tr('searchSomeSourcesLabel'),
                        prefixIcon: AppIconButton(
                          icon: const Icon(Icons.tune),
                          onPressed: () {
                            AppHaptics.selectionClick();
                            showSearchOptions();
                          },
                          tooltip: tr('searchOptions'),
                        ),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (searchQuery.isNotEmpty)
                              AppIconButton(
                                icon: const Icon(Icons.clear),
                                tooltip: tr('clear'),
                                onPressed: () {
                                  AppHaptics.selectionClick();
                                  _searchDebounce?.cancel();
                                  _searchController.clear();
                                  setState(() {
                                    searchQuery = '';
                                    results = {};
                                  });
                                },
                              ),
                            AppIconButton(
                              icon: const Icon(Icons.search),
                              tooltip: tr('search'),
                              onPressed: () {
                                AppHaptics.selectionClick();
                                runSearch();
                              },
                            ),
                          ],
                        ),
                        border: OutlineInputBorder(
                          borderRadius:
                              (_isSearchFocused || searchQuery.isNotEmpty
                              ? AppShapes.of(
                                  context,
                                ).borderRadiusOf(ShapeRole.input)
                              : AppShapes.of(
                                  context,
                                ).borderRadiusOf(ShapeRole.card)),
                          borderSide: BorderSide(
                            color: (_isSearchFocused || searchQuery.isNotEmpty)
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outlineVariant,
                            width: (_isSearchFocused || searchQuery.isNotEmpty)
                                ? 1.8
                                : 1.0,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius:
                              (_isSearchFocused || searchQuery.isNotEmpty
                              ? AppShapes.of(
                                  context,
                                ).borderRadiusOf(ShapeRole.input)
                              : AppShapes.of(
                                  context,
                                ).borderRadiusOf(ShapeRole.card)),
                          borderSide: BorderSide(
                            color: (_isSearchFocused || searchQuery.isNotEmpty)
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outlineVariant
                                      .withValues(alpha: 0.3),
                            width: (_isSearchFocused || searchQuery.isNotEmpty)
                                ? 1.8
                                : 1.0,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: AppShapes.of(
                            context,
                          ).borderRadiusOf(ShapeRole.input),
                          borderSide: BorderSide(
                            color: Theme.of(context).colorScheme.primary,
                            width: 1.8,
                          ),
                        ),
                      ),
                      onChanged: (value) {
                        // setState so the clear button and per-source filter
                        // chips react to the query as it is typed
                        setState(() {
                          searchQuery = value;
                          if (_selectedCategory != null) {
                            _selectedCategory = null;
                            results = {};
                          }
                        });
                        _searchDebounce?.cancel();
                        _searchDebounce = Timer(
                          const Duration(milliseconds: 800),
                          () {
                            if (mounted && searchQuery.isNotEmpty) runSearch();
                          },
                        );
                      },
                      onSubmitted: (_) {
                        _searchDebounce?.cancel();
                        runSearch();
                      },
                    ),
                  ),
                  AnimatedSize(
                    duration: Duration(
                      milliseconds: plusSettings.plusEnableEnhancedAnimations
                          ? 250
                          : 0,
                    ),
                    curve: Curves.easeInOutCubic,
                    child: searchQuery.isNotEmpty
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(height: 12),
                              Consumer<SettingsProvider>(
                                builder: (context, settingsProvider, child) {
                                  return Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: searchableSources.map((source) {
                                      final isSelected = !settingsProvider
                                          .searchDeselected
                                          .contains(source.name);
                                      return FilterChip(
                                        label: Text(source.name),
                                        selected: isSelected,
                                        onSelected: (selected) {
                                          AppHaptics.selectionClick();
                                          final currentDeselected =
                                              List<String>.from(
                                                settingsProvider
                                                    .searchDeselected,
                                              );
                                          if (selected) {
                                            currentDeselected.remove(
                                              source.name,
                                            );
                                          } else {
                                            currentDeselected.add(source.name);
                                          }
                                          settingsProvider.searchDeselected =
                                              currentDeselected;
                                          if (searchQuery.isNotEmpty) {
                                            runSearch();
                                          }
                                        },
                                      );
                                    }).toList(),
                                  );
                                },
                              ),
                            ],
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        // Category chips — visible when no search query is active
        if (searchQuery.isEmpty) _buildCategoryChips(),
        // Suggested apps feed — shown while Discover is idle (no query,
        // no category, no results). Reuses the same tiles as search.
        if (showSuggestions) ...[
          SliverToBoxAdapter(
            child: DiscoverSectionHeader(
              title: tr('discoverSuggestedHeader'),
              trailing: AppIconButton(
                tooltip: isGridView ? tr('listView') : tr('gridView'),
                icon: Icon(
                  isGridView
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                ),
                onPressed: () {
                  AppHaptics.selectionClick();
                  viewSettings.discoverViewMode = isGridView
                      ? ViewMode.list
                      : ViewMode.grid;
                },
              ),
            ),
          ),
          isGridView
              ? SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.68,
                        ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final url = suggestionResults.keys.elementAt(index);
                      return _buildAppGrid(
                        url,
                        plusSettings,
                        from: suggestionResults,
                        iconUrl: suggestionIcons[url],
                        resultIndex: index,
                      );
                    }, childCount: suggestionResults.length),
                  ),
                )
              : SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final url = suggestionResults.keys.elementAt(index);
                    final result = suggestionResults[url];
                    if (result == null) return const SizedBox.shrink();
                    final name = result.value.isNotEmpty ? result.value[0] : '';
                    final description = result.value.length > 1
                        ? result.value[1]
                        : '';
                    return _buildListResultTile(
                      url,
                      name,
                      description,
                      result.key,
                      iconUrl: suggestionIcons[url],
                      resultIndex: index,
                    );
                  }, childCount: suggestionResults.length),
                ),
        ],
        if (searching || results.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
              child: Row(
                children: [
                  if (!searching)
                    Text(
                      plural('apps', results.length),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                    ),
                  const Spacer(),
                  AppIconButton(
                    tooltip: isGridView ? tr('listView') : tr('gridView'),
                    icon: Icon(
                      isGridView
                          ? Icons.view_list_rounded
                          : Icons.grid_view_rounded,
                    ),
                    onPressed: () {
                      AppHaptics.selectionClick();
                      viewSettings.discoverViewMode = isGridView
                          ? ViewMode.list
                          : ViewMode.grid;
                    },
                  ),
                ],
              ),
            ),
          ),
        if (searching)
          isGridView
              ? SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.68,
                        ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => const AppTileSkeleton(isGrid: true),
                      childCount: 6,
                    ),
                  ),
                )
              : SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => const AppTileSkeleton(isGrid: false),
                    childCount: 6,
                  ),
                )
        else if (results.isNotEmpty)
          isGridView
              ? SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.68,
                        ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildAppGrid(
                        results.keys.elementAt(index),
                        plusSettings,
                        resultIndex: index,
                      ),
                      childCount: results.length,
                    ),
                  ),
                )
              : SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final url = results.keys.elementAt(index);
                    final result = results[url];
                    if (result == null) return const SizedBox.shrink();
                    final name = result.value.isNotEmpty ? result.value[0] : '';
                    final description = result.value.length > 1
                        ? result.value[1]
                        : '';
                    final sourceName = result.key;
                    return _buildListResultTile(
                      url,
                      name,
                      description,
                      sourceName,
                      resultIndex: index,
                    );
                  }, childCount: results.length),
                )
        else if (!searching && searchQuery.isNotEmpty)
          SliverFillRemaining(
            child: EmptyStateWidget(
              icon: Icons.search_off_rounded,
              title: tr('noResults'),
              subtitle: tr('tryAdjustingFilters'),
            ),
          ),
        // Load more button for browse mode
        if (_isBrowseMode && results.isNotEmpty && _browseHasMore)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ScaleTouchWrapper(
                hapticOnPressDown: !_loadingMore,
                scaleDownFactor: 0.96,
                child: AppFilledButton.tonal(
                  onPressed: _loadingMore ? null : _loadMoreBrowse,
                  child: _loadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: ExpressiveCircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : Text(tr('loadMore')),
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: SizedBox(
            height:
                (plusSettings.plusEnableBottomNavBar &&
                    !plusSettings.plusTopUILayout &&
                    !settingsProvider.isTV)
                ? (plusSettings.plusFloatingNavBar ? 108.0 : 92.0)
                : (MediaQuery.of(context).padding.bottom + 24.0),
          ),
        ),
      ],
    );

    if (!widget.showAppBar) {
      return scrollContent;
    }

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: scrollContent,
    );
  }
}

/// Horizontal category pill row for the Discover content, styled to match
/// the settings page's section-chip row. Extracted as a standalone widget
/// so it can be reused when Discover is embedded in the Add App flow.
class DiscoverCategoryRow extends StatelessWidget {
  /// Currently selected category slug, or null for "All".
  final String? selectedCategory;

  /// Called with the tapped category slug, or null when "All" is tapped.
  final ValueChanged<String?> onCategorySelected;

  const DiscoverCategoryRow({
    super.key,
    required this.selectedCategory,
    required this.onCategorySelected,
  });

  Widget _buildChip(
    BuildContext context, {
    required String label,
    IconData? icon,
    required bool isSelected,
    required VoidCallback onTap,
    required double cornerRadius,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8.0),
      child: Container(
        decoration: isSelected
            ? BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colorScheme.primaryContainer,
                    colorScheme.tertiaryContainer,
                  ],
                ),
                borderRadius: AppShapes.of(
                  context,
                ).borderRadiusOf(ShapeRole.chip),
                boxShadow: AppShadows.glow(
                  color: colorScheme.primary,
                  intensity: 0.35,
                ),
              )
            : null,
        child: ChoiceChip(
          avatar: icon == null
              ? null
              : Icon(
                  icon,
                  size: 16,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
          label: Text(label),
          selected: isSelected,
          onSelected: (_) {
            AppHaptics.selectionClick();
            onTap();
          },
          shape: AppShapes.of(context).borderOf(ShapeRole.chip),
          side: isSelected
              ? BorderSide(
                  color: colorScheme.primary.withValues(alpha: 0.3),
                  width: 1,
                )
              : BorderSide.none,
          showCheckmark: false,
          backgroundColor: colorScheme.surfaceContainer,
          selectedColor: Colors.transparent,
          labelStyle: TextStyle(
            color: isSelected
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurfaceVariant,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final cornerRadius = plusSettings.plusGlobalCornerRadius;
    return SizedBox(
      height: 50,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _buildChip(
            context,
            label: tr('all'),
            isSelected: selectedCategory == null,
            onTap: () => onCategorySelected(null),
            cornerRadius: cornerRadius,
          ),
          ..._fdroidCategories.map(
            (cat) => _buildChip(
              context,
              label: cat.label,
              icon: cat.icon,
              isSelected: selectedCategory == cat.slug,
              onTap: () => onCategorySelected(cat.slug),
              cornerRadius: cornerRadius,
            ),
          ),
        ],
      ),
    );
  }
}

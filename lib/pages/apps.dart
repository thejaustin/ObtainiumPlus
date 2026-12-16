import 'dart:async';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/components/app_grid_tile.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/components/sideloading_notice.dart';
import 'package:obtainium/components/apps/app_actions_context_menu.dart';
import 'package:obtainium/components/apps/app_grid_view.dart';
import 'package:obtainium/components/apps/category_filter_bar.dart';
import 'package:obtainium/components/apps/niagara_alphabet_scrubber.dart';
import 'package:obtainium/components/apps/tag_filter_bar.dart';
import 'package:obtainium/components/apps/app_dashboard.dart';
import 'package:obtainium/components/apps/app_changelog.dart' as changelog;
import 'package:obtainium/components/common/contextual_tip.dart';
import 'package:obtainium/components/common/layout_shift_guard.dart';
import 'package:obtainium/components/add_app_sheet.dart';
import 'package:obtainium/utils/app_utils.dart';
import 'package:obtainium/components/empty_state.dart';
import 'package:obtainium/pages/settings.dart';
import 'package:obtainium/components/omnibar.dart';
import 'package:obtainium/components/search/command_center.dart';
import 'package:obtainium/models/apps_filter.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/utils/modal_utils.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/services/usage_stats_service.dart';
import 'package:obtainium/theme.dart';
import 'package:obtainium/services/app_search_service.dart';
import 'package:obtainium/services/app_update_service.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/apps/app_list_view.dart';
import 'package:obtainium/components/sort_filter_panel.dart';
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:obtainium/components/generated_form.dart';
import 'package:obtainium/components/generated_form_modal.dart';
import 'package:obtainium/components/generated_form_renderer.dart'
    show TvTextFieldFocus;
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/utils/locale_utils.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/components/apps/active_operations_banner.dart';
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:obtainium/components/category_editor_selector.dart';
import 'package:obtainium/components/apps/category_sections.dart';
import 'package:obtainium/models/app_in_memory.dart';
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/utils/start_updates.dart';
import 'package:obtainium/components/app_tile_skeleton.dart';

class AppsPage extends StatefulWidget {
  final AppsFilter? initialFilter;
  final int? initialTab;
  const AppsPage({super.key, this.initialFilter, this.initialTab});

  @override
  State<AppsPage> createState() => AppsPageState();
}

/// App-list tiles only offer "changes" when notes are stored; see
/// [changelog.getChangeLogFn].
Null Function()? getChangeLogFn(BuildContext context, App app) =>
    changelog.getChangeLogFn(context, app, requireNotes: true);

class AppsPageState extends State<AppsPage> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  late AppsFilter filter = widget.initialFilter ?? AppsFilter();
  final AppsFilter neutralFilter = AppsFilter();
  var updatesOnlyFilter = AppsFilter(
    includeUptodate: false,
    includeNonInstalled: false,
  );
  Set<String> selectedAppIds = {};
  final GlobalKey _listStartKey = GlobalKey();
  final LayoutShiftController _listShift = LayoutShiftController();
  String? activeTag;

  // Inline discover search state
  Map<String, MapEntry<String, List<String>>> _discoverResults = {};
  bool _isDiscoverSearching = false;
  String? _activeDiscoverQuery;
  bool _discoverSearchFailed = false;
  Set<String> _pendingDiscoverAddUrls = {};

  /// Clears the current selection, if any. Returns whether there was a
  /// selection to clear, so callers (e.g. the system-back handler) can decide
  /// whether to treat the back gesture as "clear selection" or fall through
  /// to normal back-navigation behavior.
  bool clearSelected() {
    final ap = context.read<AppsProvider>();
    final hadSelection =
        selectedAppIds.isNotEmpty || ap.selectedAppIds.isNotEmpty;
    setState(() {
      selectedAppIds.clear();
      ap.clearSelection();
    });
    return hadSelection;
  }

  void selectThese(List<App> apps) {
    if (selectedAppIds.isEmpty) {
      final ap = context.read<AppsProvider>();
      setState(() {
        for (var a in apps) {
          selectedAppIds.add(a.id);
        }
        ap.selectApps(selectedAppIds);
      });
    }
  }

  void _clearDiscoverResults() {
    setState(() {
      _discoverResults = {};
      _isDiscoverSearching = false;
      _activeDiscoverQuery = null;
      _discoverSearchFailed = false;
      _pendingDiscoverAddUrls = {};
    });
  }

  Future<void> _runDiscoverSearch(String query) async {
    if (query.trim().isEmpty) return;
    setState(() {
      _activeDiscoverQuery = query.trim();
      _isDiscoverSearching = true;
      _discoverResults = {};
      _discoverSearchFailed = false;
    });
    try {
      final settings = context.read<SettingsProvider>();
      final result = await AppSearchService.searchAllSources(
        query.trim(),
        sourceProvider: SourceProvider(),
        deselectedSources: settings.searchDeselected,
      );
      if (mounted && _activeDiscoverQuery == query.trim()) {
        setState(() {
          _discoverResults = result.results;
          _discoverSearchFailed = result.allSourcesFailed;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _discoverSearchFailed = true);
    } finally {
      if (mounted) setState(() => _isDiscoverSearching = false);
    }
  }

  static const _startupCheckDelay = Duration(milliseconds: 1500);
  static const _startupCheckFreshness = Duration(minutes: 30);
  bool _startupRefresh = false;
  final GlobalKey<RefreshIndicatorState> _refreshIndicatorKey =
      GlobalKey<RefreshIndicatorState>();

  late final ScrollController scrollController = ScrollController();

  final ValueNotifier<({bool isCollapsed, bool showScrollToTop})>
  scrollFabState = ValueNotifier((isCollapsed: false, showScrollToTop: false));
  double _lastScrollOffset = 0;
  Map<String, AppUsageStats> _usageStats = {};
  bool _usageStatsRequested = false;
  int _usageStatsGen = 0;

  // Only the "last used" sort needs these; loading them at startup put a
  // year-long usage query in the middle of the first frames.
  Future<void> _loadUsageStats() async {
    final granted = await UsageStatsService.isUsageAccessGranted();
    if (!granted) return;
    final stats = await UsageStatsService.getAllUsageStats();
    if (mounted) {
      setState(() {
        _usageStats = stats;
        _usageStatsGen++;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_onScroll);
    final ap = context.read<AppsProvider>();
    if (ap.selectedAppIds.isNotEmpty) {
      selectedAppIds = ap.selectedAppIds.toSet();
    }
  }

  void _onScroll() {
    if (!scrollController.hasClients) return;
    final offset = scrollController.offset;
    final delta = offset - _lastScrollOffset;
    _lastScrollOffset = offset;

    final prev = scrollFabState.value;
    bool nextCollapsed = prev.isCollapsed;
    if (offset <= 48) {
      nextCollapsed = false;
    } else if (delta > 6) {
      nextCollapsed = true;
    } else if (delta < -6) {
      nextCollapsed = false;
    }
    final nextShowScrollTop = offset > 360;

    if (nextCollapsed != prev.isCollapsed ||
        nextShowScrollTop != prev.showScrollToTop) {
      scrollFabState.value = (
        isCollapsed: nextCollapsed,
        showScrollToTop: nextShowScrollTop,
      );
    }
  }

  void scrollToTop() {
    if (_activeDiscoverQuery != null) {
      _clearDiscoverResults();
    }
    if (!scrollController.hasClients || scrollController.offset <= 0) return;
    scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _listShift.dispose();
    scrollController.removeListener(_onScroll);
    scrollFabState.dispose();
    scrollController.dispose();
    super.dispose();
  }

  var sourceProvider = SourceProvider();

  // Memoization fields to make builds and scrolling instantaneous for large app lists
  int? _memoAppsRevision;
  int? _memoAppsCount;
  String? _memoBaseFilterKey;
  String? _memoSortKey;
  List<AppInMemory>? _memoAllApps;
  List<AppInMemory>? _memoUpdatesApps;
  List<AppInMemory>? _memoInstalledApps;
  Set<String>? _memoExistingUpdates;
  List<String>? _memoNewInstalls;
  Set<String>? _memoAllAppIdSet;
  Set<String>? _memoUpdatesAppIdSet;
  Set<String>? _memoInstalledAppIdSet;
  List<String?>? _memoAllCategories;
  List<String?>? _memoUpdatesCategories;
  List<String?>? _memoInstalledCategories;

  /// Tips for what this screen can do, shown one at a time in order.
  List<TipSpec> _homeTips(
    ViewSettingsProvider viewSettings,
    BehaviorSettingsProvider behaviorSettings, {
    required bool hasScrubber,
  }) => [
    if (viewSettings.globalViewMode != ViewMode.grid &&
        !(behaviorSettings.swipeRightAction == AppSwipeAction.none &&
            behaviorSettings.swipeLeftAction == AppSwipeAction.none))
      TipSpec(
        id: 'swipeActions',
        icon: Icons.swipe_rounded,
        title: tr('tipSwipeTitle'),
        message: tr('tipSwipeMessage'),
      ),
    TipSpec(
      id: 'multiSelect',
      icon: Icons.checklist_rounded,
      title: tr('tipSelectTitle'),
      message: tr('tipSelectMessage'),
    ),
    if (hasScrubber)
      TipSpec(
        id: 'alphabetRail',
        icon: Icons.sort_by_alpha_rounded,
        title: tr('tipRailTitle'),
        message: tr('tipRailMessage'),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final plusSettings = context.watch<PlusSettingsProvider>();
    final appsProvider = context.watch<AppsProvider>();

    if (appsProvider.apps.isEmpty && !appsProvider.loadingApps) {
      return Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: EmptyStateWidget(
          title: tr('noApps'),
          subtitle: tr('onboardingAddAppsSubtitle'),
          icon: Icons.auto_awesome_rounded,
          actionLabel: tr('addApp'),
          onActionPressed: () {
            showAddAppSheet(context: context);
          },
        ),
      );
    }

    final settingsProvider = context.watch<SettingsProvider>();
    // Top nav (TabBar) and bottom nav both already provide their own
    // settings entry point (an AppBar gear icon or a Settings tab,
    // respectively) — showing this page's own gear too would give the
    // user two ways to reach Settings on screen at once.
    final hasExternalSettingsEntry =
        (plusSettings.plusTopUILayout && !settingsProvider.isTV) ||
        plusSettings.plusEnableBottomNavBar;
    final viewSettings = context.watch<ViewSettingsProvider>();
    final updateSettings = context.watch<UpdateSettingsProvider>();
    final behaviorSettings = context.watch<BehaviorSettingsProvider>();
    // Deferred to `else` branch of `canReuse` check to avoid allocating a
    // 160+ element list on every frame when the memoized view can be reused.
    late List<AppInMemory> listedApps;

    refresh() {
      AppHaptics.lightImpact();
      var refreshFailed = false;
      final np = context.read<NotificationsProvider>();
      // The automatic check on launch skips apps that were checked a moment
      // ago (by the background task or the last launch), which spares the
      // GitHub rate limit; pulling to refresh still checks everything.
      final cutoff = _startupRefresh
          ? DateTime.now().subtract(_startupCheckFreshness)
          : null;
      _startupRefresh = false;
      return appsProvider
          .checkUpdates(ignoreAppsCheckedAfter: cutoff)
          .then((updates) {
            unawaited(
              clearStaleUpdateNotification(
                np,
                appsProvider.findAppIdsWithPendingUpdates(installedOnly: true),
              ),
            );
            return updates;
          })
          .catchError((e) {
            refreshFailed = true;
            if (context.mounted) showError(e is Map ? e['errors'] : e, context);
            return <App>[];
          })
          .whenComplete(() {
            if (refreshFailed) {
              AppHaptics.heavyImpact();
            } else {
              AppHaptics.lightImpact();
            }
          });
    }

    if (!appsProvider.loadingApps &&
        appsProvider.apps.isNotEmpty &&
        settingsProvider.checkJustStarted() &&
        updateSettings.checkOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        // Let the launch animation, icon decoding and the installed-app scan
        // settle before the check's network and parsing work starts; DNS can
        // be warmed meanwhile.
        appsProvider.prewarmUpdateHosts();
        await Future.delayed(_startupCheckDelay);
        if (!mounted) return;
        final indicator = _refreshIndicatorKey.currentState;
        if (indicator == null) return;
        // refresh() consumes the flag; clear it afterwards too, so a show()
        // that never starts a refresh can't make the user's next manual
        // pull skip recently checked apps.
        _startupRefresh = true;
        indicator.show().whenComplete(() => _startupRefresh = false);
      });
    }

    final baseFilterKey =
        '${filter.nameFilter}|${filter.authorFilter}|${filter.idFilter}|${filter.categoryFilter.join(",")}|${filter.tagFilter.join(",")}|${filter.sourceFilter}|${filter.includeUptodate}|${filter.includeNonInstalled}|$activeTag';
    if (viewSettings.sortColumn == SortColumnSettings.lastUsed &&
        !_usageStatsRequested) {
      _usageStatsRequested = true;
      _loadUsageStats();
    }
    final sortKey =
        '${viewSettings.sortColumn.name}|${viewSettings.sortOrder.name}|${viewSettings.pinUpdates}|${viewSettings.buryNonInstalled}|$_usageStatsGen';
    final appsRevision = appsProvider.appsRevision;
    final appsCount = appsProvider.apps.length;

    final canReuse =
        _memoAllApps != null &&
        _memoAppsRevision == appsRevision &&
        _memoAppsCount == appsCount &&
        _memoBaseFilterKey == baseFilterKey &&
        _memoSortKey == sortKey;

    late final Set<String> listedAppIdSet;
    late final Set<String> existingUpdates;
    late final List<String> newInstalls;

    if (canReuse) {
      existingUpdates = _memoExistingUpdates!;
      newInstalls = _memoNewInstalls!;
    } else {
      listedApps = appsProvider.getAppValues(deepCopy: false).toList();
      // Pre-compute lowercase filter tokens once (not per-app inside the loop).
      final lowerNameTokens = filter.nameFilter.isNotEmpty
          ? filter.nameFilter
                .split(' ')
                .where((t) => t.trim().isNotEmpty)
                .map((t) => t.toLowerCase())
                .toList()
          : const <String>[];
      final lowerAuthorTokens = filter.authorFilter.isNotEmpty
          ? filter.authorFilter
                .split(' ')
                .where((t) => t.trim().isNotEmpty)
                .map((t) => t.toLowerCase())
                .toList()
          : const <String>[];

      listedApps = listedApps.where((app) {
        if (app.app.installedVersion == app.app.latestVersion &&
            !(filter.includeUptodate)) {
          return false;
        }
        if (app.app.installedVersion == null && !(filter.includeNonInstalled)) {
          return false;
        }
        if (lowerNameTokens.isNotEmpty || lowerAuthorTokens.isNotEmpty) {
          // Use pre-computed memoized lowerName and lowerAuthor from AppInMemory
          final lowerName = app.lowerName;
          final lowerAuthor = app.lowerAuthor;
          for (var t in lowerNameTokens) {
            if (!lowerName.contains(t)) return false;
          }
          for (var t in lowerAuthorTokens) {
            if (!lowerAuthor.contains(t)) return false;
          }
        }
        if (filter.idFilter.isNotEmpty) {
          if (!app.app.id.contains(filter.idFilter)) {
            return false;
          }
        }
        if (activeTag != null && !app.app.tags.contains(activeTag)) {
          return false;
        }
        if (filter.categoryFilter.isNotEmpty &&
            !app.app.categories.any(filter.categoryFilter.contains)) {
          return false;
        }
        if (filter.sourceFilter.isNotEmpty) {
          final srcType =
              app.sourceType ??
              sourceProvider
                  .getSource(
                    app.app.url,
                    overrideSource: app.app.overrideSource,
                  )
                  .runtimeType
                  .toString();
          if (srcType != filter.sourceFilter) return false;
        }
        return true;
      }).toList();

      // Pre-compute sort keys using cached lowercased strings
      final sortCol = viewSettings.sortColumn;
      final sortKeyMap = <AppInMemory, String>{
        for (final a in listedApps)
          a: (sortCol == SortColumnSettings.authorName
              ? (a.lowerAuthor + a.lowerName)
              : (a.lowerName + a.lowerAuthor)),
      };

      listedApps.sort((a, b) {
        int result = 0;
        if (sortCol == SortColumnSettings.authorName ||
            sortCol == SortColumnSettings.nameAuthor) {
          result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
        } else if (sortCol == SortColumnSettings.releaseDate) {
          final aDate = a.app.releaseDate;
          final bDate = b.app.releaseDate;
          final isDescending =
              viewSettings.sortOrder == SortOrderSettings.descending;
          if (aDate == null && bDate == null) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          } else if (aDate == null) {
            result = isDescending ? -1 : 1;
          } else if (bDate == null) {
            result = isDescending ? 1 : -1;
          } else {
            result = aDate.compareTo(bDate);
          }
        } else if (sortCol == SortColumnSettings.installDate) {
          final aDate =
              a.app.effectiveFirstInstalled ??
              (a.installedInfo?.firstInstallTime != null
                  ? DateTime.fromMillisecondsSinceEpoch(
                      a.installedInfo!.firstInstallTime!,
                    )
                  : null);
          final bDate =
              b.app.effectiveFirstInstalled ??
              (b.installedInfo?.firstInstallTime != null
                  ? DateTime.fromMillisecondsSinceEpoch(
                      b.installedInfo!.firstInstallTime!,
                    )
                  : null);
          final isDescending =
              viewSettings.sortOrder == SortOrderSettings.descending;
          if (aDate == null && bDate == null) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          } else if (aDate == null) {
            result = isDescending ? -1 : 1;
          } else if (bDate == null) {
            result = isDescending ? 1 : -1;
          } else {
            result = aDate.compareTo(bDate);
          }
        } else if (sortCol == SortColumnSettings.lastUpdated) {
          final aDate =
              a.app.effectiveLastInstalled ??
              (a.installedInfo?.lastUpdateTime != null
                  ? DateTime.fromMillisecondsSinceEpoch(
                      a.installedInfo!.lastUpdateTime!,
                    )
                  : null);
          final bDate =
              b.app.effectiveLastInstalled ??
              (b.installedInfo?.lastUpdateTime != null
                  ? DateTime.fromMillisecondsSinceEpoch(
                      b.installedInfo!.lastUpdateTime!,
                    )
                  : null);
          final isDescending =
              viewSettings.sortOrder == SortOrderSettings.descending;
          if (aDate == null && bDate == null) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          } else if (aDate == null) {
            result = isDescending ? -1 : 1;
          } else if (bDate == null) {
            result = isDescending ? 1 : -1;
          } else {
            result = aDate.compareTo(bDate);
          }
        } else if (sortCol == SortColumnSettings.lastCheckDate) {
          final aDate = a.app.lastUpdateCheck;
          final bDate = b.app.lastUpdateCheck;
          final isDescending =
              viewSettings.sortOrder == SortOrderSettings.descending;
          if (aDate == null && bDate == null) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          } else if (aDate == null) {
            result = isDescending ? -1 : 1;
          } else if (bDate == null) {
            result = isDescending ? 1 : -1;
          } else {
            result = aDate.compareTo(bDate);
          }
        } else if (sortCol == SortColumnSettings.source) {
          final aSrc = (a.app.overrideSource ?? a.app.url).toLowerCase();
          final bSrc = (b.app.overrideSource ?? b.app.url).toLowerCase();
          result = aSrc.compareTo(bSrc);
          if (result == 0) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          }
        } else if (sortCol == SortColumnSettings.added) {
          final aDate = a.app.effectiveFirstInstalled ?? a.app.lastUpdateCheck;
          final bDate = b.app.effectiveFirstInstalled ?? b.app.lastUpdateCheck;
          final isDescending =
              viewSettings.sortOrder == SortOrderSettings.descending;
          if (aDate == null && bDate == null) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          } else if (aDate == null) {
            result = isDescending ? -1 : 1;
          } else if (bDate == null) {
            result = isDescending ? 1 : -1;
          } else {
            result = aDate.compareTo(bDate);
          }
        } else if (sortCol == SortColumnSettings.lastUsed) {
          final aStats =
              _usageStats[a.app.id] ??
              _usageStats[a.installedInfo?.packageName];
          final bStats =
              _usageStats[b.app.id] ??
              _usageStats[b.installedInfo?.packageName];
          final aDate = aStats?.lastTimeUsed;
          final bDate = bStats?.lastTimeUsed;
          final isDescending =
              viewSettings.sortOrder == SortOrderSettings.descending;
          if (aDate == null && bDate == null) {
            result = sortKeyMap[a]!.compareTo(sortKeyMap[b]!);
          } else if (aDate == null) {
            result = isDescending ? -1 : 1;
          } else if (bDate == null) {
            result = isDescending ? 1 : -1;
          } else {
            result = aDate.compareTo(bDate);
          }
        }
        return result;
      });

      if (viewSettings.sortOrder == SortOrderSettings.descending) {
        listedApps = listedApps.reversed.toList();
      }

      // findAllPendingUpdates is memoized on appsProvider
      final pending = appsProvider.findAllPendingUpdates();
      existingUpdates = pending.updates; // Set<String>
      newInstalls = pending.newInstalls; // List<String>

      if (viewSettings.pinUpdates) {
        var temp = <AppInMemory>[];
        listedApps = listedApps.where((sa) {
          if (existingUpdates.contains(sa.app.id)) {
            temp.add(sa);
            return false;
          }
          return true;
        }).toList();
        listedApps = [...temp, ...listedApps];
      }

      if (viewSettings.buryNonInstalled) {
        var temp = <AppInMemory>[];
        listedApps = listedApps.where((sa) {
          if (sa.app.installedVersion == null) {
            temp.add(sa);
            return false;
          }
          return true;
        }).toList();
        listedApps = [...listedApps, ...temp];
      }

      var tempRenamed = <AppInMemory>[];
      var tempPinned = <AppInMemory>[];
      var tempNotPinned = <AppInMemory>[];
      for (var a in listedApps) {
        if (a.app.hasPendingRepoRename) {
          tempRenamed.add(a);
        } else if (a.app.pinned) {
          tempPinned.add(a);
        } else {
          tempNotPinned.add(a);
        }
      }
      listedApps = [...tempRenamed, ...tempPinned, ...tempNotPinned];

      // Store pre-partitioned lists in memo cache
      _memoAppsRevision = appsRevision;
      _memoAppsCount = appsCount;
      _memoBaseFilterKey = baseFilterKey;
      _memoSortKey = sortKey;
      _memoAllApps = listedApps;
      _memoUpdatesApps = listedApps
          .where((a) => existingUpdates.contains(a.app.id))
          .toList();
      _memoInstalledApps = listedApps
          .where((a) => a.app.installedVersion != null)
          .toList();
      _memoExistingUpdates = existingUpdates;
      _memoNewInstalls = newInstalls;

      List<String?> extractSortedCategories(List<AppInMemory> source) {
        final catSet = <String?>{};
        for (final a in source) {
          if (a.app.categories.isEmpty) {
            catSet.add(null);
          } else {
            catSet.addAll(a.app.categories);
          }
        }
        final list = catSet.toList();
        list.sort((a, b) {
          if (a == null) return 1;
          if (b == null) return -1;
          return a.toLowerCase().compareTo(b.toLowerCase());
        });
        return list;
      }

      _memoAllCategories = extractSortedCategories(_memoAllApps!);
      _memoUpdatesCategories = extractSortedCategories(_memoUpdatesApps!);
      _memoInstalledCategories = extractSortedCategories(_memoInstalledApps!);

      _memoAllAppIdSet = _memoAllApps!.map((e) => e.app.id).toSet();
      _memoUpdatesAppIdSet = _memoUpdatesApps!.map((e) => e.app.id).toSet();
      _memoInstalledAppIdSet = _memoInstalledApps!.map((e) => e.app.id).toSet();
    }

    // Instantaneous O(1) partition selection based on statusFilter
    late final List<String?> listedCategories;
    if (filter.statusFilter.contains('updates')) {
      listedApps = _memoUpdatesApps!;
      listedAppIdSet = _memoUpdatesAppIdSet!;
      listedCategories = _memoUpdatesCategories!;
    } else if (filter.statusFilter.contains('installed')) {
      listedApps = _memoInstalledApps!;
      listedAppIdSet = _memoInstalledAppIdSet!;
      listedCategories = _memoInstalledCategories!;
    } else if (filter.statusFilter.contains('trackonly')) {
      listedApps = _memoAllApps!
          .where((a) => a.app.additionalSettings['trackOnly'] == true)
          .toList();
      listedAppIdSet = listedApps.map((e) => e.app.id).toSet();
      final catSet = <String?>{};
      for (final a in listedApps) {
        if (a.app.categories.isEmpty)
          catSet.add(null);
        else
          catSet.addAll(a.app.categories);
      }
      listedCategories = catSet.toList()
        ..sort(
          (a, b) => a == null
              ? 1
              : b == null
              ? -1
              : a.toLowerCase().compareTo(b.toLowerCase()),
        );
    } else if (filter.statusFilter.contains('uptodate')) {
      listedApps = _memoAllApps!
          .where(
            (a) =>
                a.app.installedVersion != null &&
                !existingUpdates.contains(a.app.id),
          )
          .toList();
      listedAppIdSet = listedApps.map((e) => e.app.id).toSet();
      final catSet = <String?>{};
      for (final a in listedApps) {
        if (a.app.categories.isEmpty)
          catSet.add(null);
        else
          catSet.addAll(a.app.categories);
      }
      listedCategories = catSet.toList()
        ..sort(
          (a, b) => a == null
              ? 1
              : b == null
              ? -1
              : a.toLowerCase().compareTo(b.toLowerCase()),
        );
    } else if (filter.statusFilter.contains('notinstalled')) {
      listedApps = _memoAllApps!
          .where((a) => a.app.installedVersion == null)
          .toList();
      listedAppIdSet = listedApps.map((e) => e.app.id).toSet();
      final catSet = <String?>{};
      for (final a in listedApps) {
        if (a.app.categories.isEmpty)
          catSet.add(null);
        else
          catSet.addAll(a.app.categories);
      }
      listedCategories = catSet.toList()
        ..sort(
          (a, b) => a == null
              ? 1
              : b == null
              ? -1
              : a.toLowerCase().compareTo(b.toLowerCase()),
        );
    } else {
      listedApps = _memoAllApps!;
      listedAppIdSet = _memoAllAppIdSet!;
      listedCategories = _memoAllCategories!;
    }

    selectedAppIds = selectedAppIds.where(listedAppIdSet.contains).toSet();

    toggleAppSelected(App app) {
      final ap = context.read<AppsProvider>();
      setState(() {
        if (selectedAppIds.contains(app.id)) {
          selectedAppIds.remove(app.id);
        } else {
          selectedAppIds.add(app.id);
        }
        ap.toggleAppSelection(app.id);
      });
    }

    var existingUpdateIdsAllOrSelected = selectedAppIds.isEmpty
        ? (filter.statusFilter.contains('updates')
              ? listedAppIdSet.toList()
              : existingUpdates.where(listedAppIdSet.contains).toList())
        : existingUpdates.where(selectedAppIds.contains).toList();
    var newInstallIdsAllOrSelected = newInstalls
        .where(
          (element) => selectedAppIds.isEmpty
              ? listedAppIdSet.contains(element)
              : selectedAppIds.contains(element),
        )
        .toList();

    List<String> trackOnlyUpdateIdsAllOrSelected = [];
    bool isNotTrackOnly(String id) {
      final app = appsProvider.apps[id];
      if (app != null && app.app.additionalSettings['trackOnly'] == true) {
        trackOnlyUpdateIdsAllOrSelected.add(id);
        return false;
      }
      return true;
    }

    existingUpdateIdsAllOrSelected = existingUpdateIdsAllOrSelected
        .where(isNotTrackOnly)
        .toList();
    newInstallIdsAllOrSelected = newInstallIdsAllOrSelected
        .where(isNotTrackOnly)
        .toList();

    Set<App> selectedApps = selectedAppIds.isEmpty
        ? const <App>{}
        : listedApps
              .where((a) => selectedAppIds.contains(a.app.id))
              .map((e) => e.app)
              .toSet();

    // Pinned updates sit above the name-sorted list; the rail gives them one
    // ↑ entry so its letters stay in scroll order.
    final Set<String> scrubberLeading = viewSettings.pinUpdates
        ? existingUpdates
        : const {};
    // Reserve an end gutter only when the alphabet rail renders, so it never
    // overlaps the rightmost column (mirrors the scrubber's mount condition).
    final double scrubberGutter =
        !settingsProvider.isTV &&
            _activeDiscoverQuery == null &&
            !viewSettings.groupsInCurrentView &&
            NiagaraAlphabetScrubber.willShow(
              listedApps,
              leadingIds: scrubberLeading,
            )
        ? NiagaraAlphabetScrubber.railGutter
        : 0.0;

    getLoadingWidgets() {
      // Show M3E skeleton tiles during initial load instead of hourglass icon
      if (appsProvider.loadingApps && listedApps.isEmpty) {
        if (viewSettings.globalViewMode == ViewMode.grid) {
          final columnCount = GridMetrics.adaptiveColumns(
            context,
            preferred: viewSettings.gridColumnCount,
            cardless: plusSettings.plusGridCardlessStyle,
          );
          return [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              sliver: SliverGrid(
                delegate: SliverChildBuilderDelegate(
                  (_, __) => const AppTileSkeleton(isGrid: true),
                  childCount: 12,
                  addRepaintBoundaries: false,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columnCount,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: GridMetrics.childAspectRatio(
                    columnCount: columnCount,
                    hasExtraDetails:
                        viewSettings.displayShowVersion ||
                        viewSettings.displayShowAuthor ||
                        viewSettings.displayShowDate ||
                        plusSettings.plusShowTagsInList,
                    squareTiles: plusSettings.plusGridSquareTiles,
                  ),
                ),
              ),
            ),
          ];
        }
        return [
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (_, __) => const AppTileSkeleton(isGrid: false),
              childCount: 10,
              addRepaintBoundaries: false,
            ),
          ),
        ];
      }

      return [
        if (listedApps.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.0, end: 1.0),
                      duration: Duration(
                        milliseconds: plusSettings.plusEnableEnhancedAnimations
                            ? 800
                            : 0,
                      ),
                      curve: Curves.elasticOut,
                      builder: (context, value, child) {
                        return Transform.scale(
                          scale: value,
                          child: Opacity(
                            opacity: value.clamp(0.0, 1.0),
                            child: Icon(
                              appsProvider.apps.isEmpty
                                  ? Icons.apps_outage_rounded
                                  : Icons.search_off_rounded,
                              size: 80,
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withValues(alpha: 0.5),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    Text(
                      appsProvider.apps.isEmpty
                          ? tr('noApps')
                          : tr('noAppsForFilter'),
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                      textAlign: TextAlign.center,
                    ),
                    if (appsProvider.apps.isEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        tr('onboardingAddAppsSubtitle'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ] else ...[
                      if (filter.nameFilter.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          tr('searchOnlineViaCommandCenter'),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: 20),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          if (filter.nameFilter.isNotEmpty)
                            ScaleTouchWrapper(
                              hapticOnPressDown: true,
                              scaleDownFactor: 0.96,
                              child: AppFilledButton.icon(
                                onPressed: () {
                                  AppHaptics.selectionClick();
                                  CommandCenter.show(
                                    context,
                                    initialQuery: filter.nameFilter,
                                  );
                                },
                                icon: const Icon(Icons.travel_explore_rounded),
                                label: Text(
                                  '${tr('search')} "${filter.nameFilter}"',
                                ),
                              ),
                            ),
                          ScaleTouchWrapper(
                            hapticOnPressDown: true,
                            scaleDownFactor: 0.96,
                            child: AppOutlinedButton.icon(
                              onPressed: () {
                                AppHaptics.selectionClick();
                                setState(() {
                                  filter = AppsFilter();
                                  activeTag = null;
                                  _clearDiscoverResults();
                                });
                              },
                              icon: const Icon(Icons.filter_alt_off_rounded),
                              label: Text(tr('clearFilter')),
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
        if (appsProvider.loadingApps && listedApps.isNotEmpty)
          const SliverToBoxAdapter(
            child: ExpressiveProgressIndicator(value: null),
          ),
      ];
    }

    void startUpdate(int appIndex) {
      appsProvider
          .downloadAndInstallLatestApps([
            listedApps[appIndex].app.id,
          ], globalNavigatorKey.currentContext ?? context)
          .then((res) {
            if (res.isNotEmpty && context.mounted) {
              var np = context.read<NotificationsProvider>();
              np.cancel(UpdateNotification([]).id);
              np.cancel(
                SilentUpdateAttemptNotification([], id: res[0].hashCode).id,
              );
            }
          })
          .catchError((e) {
            if (context.mounted) showError(e, context);
          });
    }

    getUpdateButton(int appIndex) {
      return ScaleTouchWrapper(
        scaleDownFactor: 0.92,
        hapticOnPressDown: !appsProvider.areDownloadsRunning(),
        child: AppIconButton.filledTonal(
          visualDensity: VisualDensity.compact,
          style: IconButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
            side: BorderSide(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.3),
              width: 0.8,
            ),
          ),
          tooltip:
              listedApps[appIndex].app.additionalSettings['trackOnly'] == true
              ? tr('markUpdated')
              : tr('update'),
          onPressed: appsProvider.areDownloadsRunning()
              ? null
              : () => startUpdate(appIndex),
          icon: Icon(
            listedApps[appIndex].app.additionalSettings['trackOnly'] == true
                ? Icons.check_circle_outline
                : Icons.install_mobile,
            size: 18,
          ),
        ),
      );
    }

    getVersionText(int appIndex) {
      var installed = listedApps[appIndex].app.installedVersion;
      var latest = listedApps[appIndex].app.latestVersion;
      if (installed != null && installed != latest) {
        return '$installed → $latest';
      }
      return installed ?? tr('notInstalled');
    }

    getChangesButtonString(int appIndex, bool hasChangeLogFn) {
      final releaseDate = listedApps[appIndex].app.releaseDate;
      return releaseDate == null
          ? (hasChangeLogFn ? tr('changes') : '')
          : DateFormat('yyyy-MM-dd').format(releaseDate.toLocal());
    }

    Widget buildAuthorText(int appIndex) {
      return Text(
        tr('byX', args: [listedApps[appIndex].author]),
        maxLines: 1,
        style: TextStyle(
          overflow: TextOverflow.ellipsis,
          fontWeight: listedApps[appIndex].app.pinned
              ? FontWeight.bold
              : FontWeight.normal,
        ),
      );
    }

    Widget buildRepoMovedRow() {
      final colorScheme = Theme.of(context).colorScheme;
      final infoColor = colorScheme.primary.withValues(alpha: 0.7);
      final textColor = colorScheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline, color: infoColor, size: 14),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                tr('repoRenamed'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textColor, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    getSingleAppHorizTile(int index) {
      var showChangesFn = getChangeLogFn(context, listedApps[index].app);
      var trackOnly =
          listedApps[index].app.additionalSettings['trackOnly'] == true;
      var hasUpdate = existingUpdates.contains(listedApps[index].app.id);
      // Also show the install button for uninstalled, non-track-only apps
      var needsInstall =
          !trackOnly && listedApps[index].app.installedVersion == null;
      Widget trailingRow = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          (settingsProvider.isTV && (hasUpdate || needsInstall))
              ? getUpdateButton(index)
              : const SizedBox.shrink(),
          (settingsProvider.isTV && (hasUpdate || needsInstall))
              ? const SizedBox(width: 5)
              : const SizedBox.shrink(),
          InkWell(
            onTap: showChangesFn,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(
                  (plusSettings.plusGlobalCornerRadius * 0.6).clamp(8.0, 20.0),
                ),
                color:
                    behaviorSettings.highlightTouchTargets &&
                        showChangesFn != null
                    ? (Theme.of(context).brightness == Brightness.light
                              ? Theme.of(context).primaryColor
                              : Theme.of(context).primaryColorLight)
                          .withValues(
                            alpha:
                                Theme.of(context).brightness == Brightness.light
                                ? 20 / 255
                                : 40 / 255,
                          )
                    : null,
              ),
              padding: behaviorSettings.highlightTouchTargets
                  ? const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 0)
                  : const EdgeInsetsDirectional.fromSTEB(24, 0, 0, 0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width / 4,
                        ),
                        child: Text(
                          getVersionText(index),
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: isVersionPseudo(listedApps[index].app)
                              ? TextStyle(fontStyle: FontStyle.italic)
                              : null,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        getChangesButtonString(index, showChangesFn != null),
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          decoration: showChangesFn != null
                              ? TextDecoration.underline
                              : TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );

      var transparent = Theme.of(
        context,
      ).colorScheme.surface.withValues(alpha: 0).value;
      var categories = listedApps[index].app.categories;
      List<double> stops = [
        if (categories.isNotEmpty)
          ...categories.asMap().entries.map(
            (e) => ((e.key / (categories.length - 1)) - 0.0001),
          ),
        1,
      ];
      if (stops.length == 2) {
        stops[0] = 0.9999;
      }
      return Container(
        decoration: BoxDecoration(
          gradient: categories.isEmpty
              ? null
              : LinearGradient(
                  stops: stops,
                  begin: const Alignment(-1, 0),
                  end: const Alignment(-0.97, 0),
                  colors: [
                    ...categories.map(
                      (e) => Color(
                        viewSettings.categories[e] ?? transparent,
                      ).withValues(alpha: 1),
                    ),
                    Color(transparent),
                  ],
                ),
        ),
        child: ListTile(
          autofocus: index == 0 && settingsProvider.isTV,
          minLeadingWidth: 48,
          tileColor: listedApps[index].app.pinned
              ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08)
              : Colors.transparent,
          selectedTileColor: Theme.of(context).colorScheme.primary.withValues(
            alpha: listedApps[index].app.pinned ? 0.2 : 0.1,
          ),
          selected: selectedAppIds.contains(listedApps[index].app.id),
          onLongPress: () {
            if (selectedAppIds.isNotEmpty) {
              AppHaptics.selectionClick();
              toggleAppSelected(listedApps[index].app);
            } else {
              AppHaptics.heavyImpact();
              AppActionsContextMenu.show(
                context,
                listedApps[index],
                onEnterMultiSelect: () {
                  toggleAppSelected(listedApps[index].app);
                },
              );
            }
          },
          leading: (settingsProvider.isTV)
              ? Checkbox(
                  value: selectedAppIds.contains(listedApps[index].app.id),
                  onChanged: (_) {
                    toggleAppSelected(listedApps[index].app);
                  },
                )
              : SizedBox(
                  width: 48,
                  height: 48,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      AppIconWidget(
                        appId: listedApps[index].app.id,
                        installed: listedApps[index].installedInfo != null,
                        appsProvider: appsProvider,
                      ),
                      Positioned(
                        right: -8,
                        bottom: -8,
                        child: AppIconActionBadge(
                          appInMemory: listedApps[index],
                          hasUpdate: hasUpdate,
                          needsInstall: needsInstall,
                          isAmbiguous:
                              hasUpdate &&
                              listedApps[index]
                                      .app
                                      .additionalSettings['isAmbiguousUpdate'] ==
                                  true,
                          iconSize: 40,
                          onPressed: appsProvider.areDownloadsRunning()
                              ? null
                              : () => startUpdate(index),
                        ),
                      ),
                    ],
                  ),
                ),
          title: Text(
            maxLines: 1,
            listedApps[index].name,
            style: TextStyle(
              overflow: TextOverflow.ellipsis,
              fontWeight: listedApps[index].app.pinned
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          ),
          subtitle: listedApps[index].app.hasPendingRepoRename
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [buildAuthorText(index), buildRepoMovedRow()],
                )
              : buildAuthorText(index),
          trailing: listedApps[index].downloadProgress != null
              ? SizedBox(
                  child: Text(
                    listedApps[index].downloadProgress! >= 0
                        ? tr(
                            'percentProgress',
                            args: [
                              listedApps[index].downloadProgress!
                                  .toInt()
                                  .toString(),
                            ],
                          )
                        : tr('installing'),
                    textAlign: (listedApps[index].downloadProgress! >= 0)
                        ? TextAlign.start
                        : TextAlign.end,
                  ),
                )
              : trailingRow,
          onTap: () {
            if (selectedAppIds.isNotEmpty) {
              toggleAppSelected(listedApps[index].app);
            } else {
              AppHaptics.selectionClick();
              showAdaptiveDetailSheet(
                context: context,
                builder: (context, controller) => AppPage(
                  appId: listedApps[index].app.id,
                  isModal: true,
                  scrollController: controller,
                ),
              );
            }
          },
        ),
      );
    }

    getSelectAllButton() {
      final isSelected = selectedAppIds.isNotEmpty;
      final selecting = !isSelected;
      final count = selecting ? listedApps.length : selectedAppIds.length;
      void toggle() {
        AppHaptics.selectionClick();
        if (selecting) {
          selectThese(listedApps.map((e) => e.app).toList());
        } else {
          clearSelected();
        }
      }

      return Semantics(
        container: true,
        button: true,
        label: '${selecting ? tr('selectAll') : tr('deselectAll')} ($count)',
        excludeSemantics: true,
        onTap: toggle,
        child: AnimatedSwitcher(
          duration: Duration(
            milliseconds: plusSettings.plusEnableEnhancedAnimations ? 200 : 0,
          ),
          child: isSelected
              ? ScaleTouchWrapper(
                  key: const ValueKey('deselect'),
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.92,
                  child: TextButton.icon(
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: toggle,
                    icon: Icon(
                      Icons.deselect_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    label: AnimatedSwitcher(
                      duration: Duration(
                        milliseconds: plusSettings.plusEnableEnhancedAnimations
                            ? 200
                            : 0,
                      ),
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: Text(
                        selectedAppIds.length.toString(),
                        key: ValueKey('sel_${selectedAppIds.length}'),
                      ),
                    ),
                  ),
                )
              : ScaleTouchWrapper(
                  key: const ValueKey('selectAll'),
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.92,
                  child: TextButton.icon(
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: toggle,
                    icon: Icon(
                      Icons.select_all_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    label: AnimatedSwitcher(
                      duration: Duration(
                        milliseconds: plusSettings.plusEnableEnhancedAnimations
                            ? 200
                            : 0,
                      ),
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: Text(
                        listedApps.length.toString(),
                        key: ValueKey('all_${listedApps.length}'),
                      ),
                    ),
                  ),
                ),
        ),
      );
    }

    getMassObtainFunction() {
      return appsProvider.areDownloadsRunning() ||
              (existingUpdateIdsAllOrSelected.isEmpty &&
                  newInstallIdsAllOrSelected.isEmpty &&
                  trackOnlyUpdateIdsAllOrSelected.isEmpty)
          ? null
          : () {
              AppHaptics.heavyImpact();
              List<GeneratedFormItem> formItems = [];
              if (existingUpdateIdsAllOrSelected.isNotEmpty) {
                formItems.add(
                  GeneratedFormSwitch(
                    'updates',
                    label: tr(
                      'updateX',
                      args: [
                        plural(
                          'apps',
                          existingUpdateIdsAllOrSelected.length,
                        ).toLowerCase(),
                      ],
                    ),
                    defaultValue: true,
                  ),
                );
              }
              if (newInstallIdsAllOrSelected.isNotEmpty) {
                formItems.add(
                  GeneratedFormSwitch(
                    'installs',
                    label: tr(
                      'installX',
                      args: [
                        plural(
                          'apps',
                          newInstallIdsAllOrSelected.length,
                        ).toLowerCase(),
                      ],
                    ),
                    defaultValue: existingUpdateIdsAllOrSelected.isEmpty,
                  ),
                );
              }
              if (trackOnlyUpdateIdsAllOrSelected.isNotEmpty) {
                formItems.add(
                  GeneratedFormSwitch(
                    'trackonlies',
                    label: tr(
                      'markXTrackOnlyAsUpdated',
                      args: [
                        plural('apps', trackOnlyUpdateIdsAllOrSelected.length),
                      ],
                    ),
                    defaultValue:
                        existingUpdateIdsAllOrSelected.isEmpty &&
                        newInstallIdsAllOrSelected.isEmpty,
                  ),
                );
              }
              showDialog<Map<String, dynamic>?>(
                context: context,
                builder: (BuildContext ctx) {
                  var totalApps =
                      existingUpdateIdsAllOrSelected.length +
                      newInstallIdsAllOrSelected.length +
                      trackOnlyUpdateIdsAllOrSelected.length;
                  return GeneratedFormModal(
                    title: tr(
                      'changeX',
                      args: [plural('apps', totalApps).toLowerCase()],
                    ),
                    items: formItems.map((e) => [e]).toList(),
                    initValid: true,
                  );
                },
              ).then((values) async {
                if (values != null) {
                  if (values.isEmpty) {
                    values = getDefaultValuesFromFormItems([formItems]);
                  }
                  bool shouldInstallUpdates = values['updates'] == true;
                  bool shouldInstallNew = values['installs'] == true;
                  bool shouldMarkTrackOnlies = values['trackonlies'] == true;
                  List<String> toInstall = [];
                  if (shouldInstallUpdates) {
                    toInstall.addAll(existingUpdateIdsAllOrSelected);
                  }
                  if (shouldInstallNew) {
                    toInstall.addAll(newInstallIdsAllOrSelected);
                  }
                  if (shouldMarkTrackOnlies) {
                    toInstall.addAll(trackOnlyUpdateIdsAllOrSelected);
                  }
                  appsProvider
                      .downloadAndInstallLatestApps(
                        toInstall,
                        globalNavigatorKey.currentContext ?? context,
                      )
                      .then((value) {
                        if (value.isNotEmpty && context.mounted) {
                          if (shouldInstallUpdates) {
                            showMessage(tr('appsUpdated'), context);
                          }
                          var np = context.read<NotificationsProvider>();
                          np.cancel(UpdateNotification([]).id);
                        }
                      })
                      .catchError((e) {
                        if (e is MultiAppMultiError &&
                            e.successfulAppIds.isNotEmpty) {
                          final count = e.successfulAppIds.length;
                          final failedCount = e.idsByErrorString.values
                              .fold<int>(0, (acc, list) => acc + list.length);
                          if (shouldInstallUpdates && context.mounted) {
                            showMessage(
                              tr(
                                'partialBatchSuccess',
                                args: [
                                  plural('apps', count),
                                  plural('apps', failedCount),
                                ],
                              ),
                              context,
                            );
                          }
                          if (context.mounted) {
                            var np = context.read<NotificationsProvider>();
                            np.cancel(UpdateNotification([]).id);
                          }
                        }
                        if (context.mounted) showError(e, context);
                      });
                }
              });
            };
    }

    launchCategorizeDialog() {
      return () async {
        try {
          Set<String>? preselected;
          var showPrompt = false;
          for (var element in selectedApps) {
            var currentCats = element.categories.toSet();
            if (preselected == null) {
              preselected = currentCats;
            } else {
              if (!settingsProvider.setEqual(currentCats, preselected)) {
                showPrompt = true;
                break;
              }
            }
          }
          var cont = true;
          if (showPrompt) {
            cont =
                await showDialog<Map<String, dynamic>?>(
                  context: context,
                  builder: (BuildContext ctx) {
                    return GeneratedFormModal(
                      title: tr('categorize'),
                      items: const [],
                      initValid: true,
                      message: tr('selectedCategorizeWarning'),
                    );
                  },
                ) !=
                null;
          }
          if (!context.mounted) return;
          if (cont) {
            await showDialog<Map<String, dynamic>?>(
              context: context,
              builder: (BuildContext ctx) {
                return GeneratedFormModal(
                  title: tr('categorize'),
                  items: const [],
                  initValid: true,
                  singleNullReturnButton: tr('continue'),
                  additionalWidgets: [
                    CategoryEditorSelector(
                      preselected: !showPrompt ? preselected ?? {} : {},
                      showLabelWhenNotEmpty: false,
                      onSelected: (categories) {
                        appsProvider.saveApps(
                          selectedApps.map((e) {
                            e.categories = categories;
                            return e;
                          }).toList(),
                        );
                      },
                    ),
                  ],
                );
              },
            );
          }
        } catch (err) {
          if (context.mounted) showError(err, context);
        }
      };
    }

    showMassMarkDialog() {
      return showDialog(
        context: context,
        builder: (BuildContext ctx) {
          return GlassDialog(
            title: tr(
              'markXSelectedAppsAsUpdated',
              args: [selectedAppIds.length.toString()],
            ),
            content: Text(
              tr('onlyWorksWithNonVersionDetectApps'),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontStyle: FontStyle.italic,
              ),
            ),
            actions: [
              ScaleTouchWrapper(
                hapticOnPressDown: true,
                scaleDownFactor: 0.94,
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  child: Text(tr('no')),
                ),
              ),
              ScaleTouchWrapper(
                hapticOnPressDown: true,
                scaleDownFactor: 0.94,
                child: TextButton(
                  onPressed: () {
                    AppHaptics.selectionClick();
                    appsProvider.saveApps(
                      selectedApps.map((a) {
                        if (a.installedVersion != null &&
                            !appsProvider.isVersionDetectionPossible(
                              appsProvider.apps[a.id],
                            )) {
                          a.installedVersion = a.latestVersion;
                        }
                        return a;
                      }).toList(),
                    );

                    Navigator.of(context).pop();
                  },
                  child: Text(tr('yes')),
                ),
              ),
            ],
          );
        },
      ).whenComplete(() {
        if (context.mounted) Navigator.of(context).pop();
      });
    }

    pinSelectedApps() {
      var pinStatus = selectedApps.where((element) => element.pinned).isEmpty;
      appsProvider.saveApps(
        selectedApps.map((e) {
          e.pinned = pinStatus;
          return e;
        }).toList(),
      );
      Navigator.of(context).pop();
    }

    toggleSelectedAppsDisabled() {
      final disable =
          selectedApps.where((e) => e.disabled).length != selectedApps.length;
      AppHaptics.selectionClick();
      unawaited(
        appsProvider.setAppsDisabled(selectedApps.map((e) => e.id), disable),
      );
      Navigator.of(context).pop();
    }

    showMoreOptionsDialog() {
      return showDialog(
        context: context,
        builder: (BuildContext ctx) {
          return GlassDialog(
            title: tr('moreOptions'),
            icon: Icons.more_vert_rounded,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: pinSelectedApps,
                    child: Text(
                      selectedApps.where((element) => element.pinned).isEmpty
                          ? tr('pinToTop')
                          : tr('unpinFromTop'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Divider(),
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: toggleSelectedAppsDisabled,
                    child: Text(
                      selectedApps.every((e) => e.disabled)
                          ? tr('enableApp')
                          : tr('disableApp'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Divider(),
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: () {
                      String urls = '';
                      for (var a in selectedApps) {
                        urls += '${a.url}\n';
                      }
                      urls = urls.substring(0, urls.length - 1);
                      Share.share(
                        urls,
                        subject: 'Obtainium - ${tr('appsString')}',
                      );
                      Navigator.of(context).pop();
                    },
                    child: Text(
                      tr('shareSelectedAppURLs'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Divider(),
                ScaleTouchWrapper(
                  hapticOnPressDown: selectedAppIds.isNotEmpty,
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: selectedAppIds.isEmpty
                        ? null
                        : () {
                            String urls = '';
                            for (var a in selectedApps) {
                              urls +=
                                  'https://apps.obtainium.page/redirect?r=obtainium://app/${Uri.encodeComponent(safeJsonEncode({'id': a.id, 'url': a.url, 'author': a.author, 'name': a.name, 'preferredApkIndex': a.preferredApkIndex, 'additionalSettings': safeJsonEncode(a.additionalSettings), 'overrideSource': a.overrideSource}))}\n\n';
                            }
                            Share.share(
                              urls,
                              subject: 'Obtainium - ${tr('appsString')}',
                            );
                          },
                    child: Text(
                      tr('shareAppConfigLinks'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Divider(),
                ScaleTouchWrapper(
                  hapticOnPressDown: selectedAppIds.isNotEmpty,
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: selectedAppIds.isEmpty
                        ? null
                        : () {
                            var encoder = safeJsonEncoderWithIndent("    ");
                            var exportJSON = encoder.convert(
                              sanitizeJsonValue(
                                appsProvider.generateExportJSON(
                                  appIds: selectedApps
                                      .map((e) => e.id)
                                      .toList(),
                                  overrideExportSettings: 0,
                                ),
                              ),
                            );
                            String fn =
                                '${tr('obtainiumExportHyphenatedLowercase')}-${DateTime.now().toIso8601String().replaceAll(':', '-')}-count-${selectedApps.length}';
                            XFile f = XFile.fromData(
                              Uint8List.fromList(utf8.encode(exportJSON)),
                              mimeType: 'application/json',
                              name: fn,
                            );
                            Share.shareXFiles(
                              [f],
                              fileNameOverrides: ['$fn.json'],
                            );
                          },
                    child: Text(
                      '${tr('share')} - ${tr('obtainiumExport')}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Divider(),
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: () {
                      appsProvider
                          .downloadAppAssets(
                            selectedApps.map((e) => e.id).toList(),
                            globalNavigatorKey.currentContext ?? context,
                          )
                          .catchError(
                            // ignore: invalid_return_type_for_catch_error
                            (e) => showError(
                              e,
                              globalNavigatorKey.currentContext ?? context,
                            ),
                          );
                      Navigator.of(context).pop();
                    },
                    child: Text(
                      tr(
                        'downloadX',
                        args: [lowerCaseIfEnglish(tr('releaseAsset'))],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const Divider(),
                ScaleTouchWrapper(
                  hapticOnPressDown: !appsProvider.areDownloadsRunning(),
                  scaleDownFactor: 0.96,
                  child: TextButton(
                    onPressed: appsProvider.areDownloadsRunning()
                        ? null
                        : showMassMarkDialog,
                    child: Text(
                      tr('markSelectedAppsUpdated'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    getMainBottomButtons() {
      final hasObtainWork = getMassObtainFunction() != null;
      return [
        ScaleTouchWrapper(
          hapticOnPressDown: hasObtainWork,
          child: AppIconButton(
            visualDensity: VisualDensity.compact,
            onPressed: getMassObtainFunction(),
            tooltip: selectedAppIds.isEmpty
                ? tr('installUpdateApps')
                : tr('installUpdateSelectedApps'),
            icon: const Icon(Icons.file_download_outlined),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: selectedAppIds.isNotEmpty,
          child: AppIconButton(
            visualDensity: VisualDensity.compact,
            onPressed: selectedAppIds.isEmpty
                ? null
                : () {
                    AppHaptics.heavyImpact();
                    appsProvider.removeAppsWithModal(
                      context,
                      selectedApps.toList(),
                    );
                  },
            tooltip: tr('removeSelectedApps'),
            icon: const Icon(Icons.delete_outline_outlined),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: selectedAppIds.isNotEmpty,
          child: AppIconButton(
            visualDensity: VisualDensity.compact,
            onPressed: selectedAppIds.isEmpty ? null : launchCategorizeDialog(),
            tooltip: tr('categorize'),
            icon: const Icon(Icons.category_outlined),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: selectedAppIds.isNotEmpty,
          child: AppIconButton(
            visualDensity: VisualDensity.compact,
            onPressed: selectedAppIds.isEmpty ? null : showMoreOptionsDialog,
            tooltip: tr('more'),
            icon: const Icon(Icons.more_horiz),
          ),
        ),
      ];
    }

    showFilterDialog() async {
      // M3E sort & filter sheet (sort, view mode, status chips, categories,
      // tags, text filters); restored after 7ca61415 unwired it.
      await SortFilterPanel.show(
        context,
        filter: filter,
        onFilterChanged: () {
          if (mounted) setState(() {});
        },
        // ViewSettingsProvider is the live category store (SettingsProvider
        // caches the same key and goes stale when categories are added).
        categories: context.read<ViewSettingsProvider>().categories,
      );
    }

    getFilterButtonsRow() {
      final bool hasSelection = selectedAppIds.isNotEmpty;
      final colorScheme = Theme.of(context).colorScheme;

      if (hasSelection) {
        return AnimatedContainer(
          duration: Duration(
            milliseconds: plusSettings.plusEnableEnhancedAnimations ? 250 : 0,
          ),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: ShapeDecoration(
            color: colorScheme.surfaceContainerHigh.withValues(
              alpha: plusSettings.plusEnableGlassmorphism ? 0.85 : 0.96,
            ),
            shape: CardMetrics.shape(
              CardMetrics.pill(plusSettings.plusGlobalCornerRadius),
              expressive: plusSettings.plusEnableMaterialExpressive,
              side: BorderSide(
                color: colorScheme.primary.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            shadows: [
              BoxShadow(
                color: colorScheme.primary.withValues(alpha: 0.16),
                blurRadius: 14,
                spreadRadius: 1,
                offset: const Offset(0, 3),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              getSelectAllButton(),
              const SizedBox(width: 4),
              Container(
                width: 1,
                height: 22,
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: getMainBottomButtons(),
                ),
              ),
            ],
          ),
        );
      }

      var isFilterOff = filter.isIdenticalTo(neutralFilter, settingsProvider);
      final isGrid = viewSettings.globalViewMode == ViewMode.grid;

      return AnimatedContainer(
        duration: Duration(
          milliseconds: plusSettings.plusEnableEnhancedAnimations ? 250 : 0,
        ),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            getSelectAllButton(),
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              child: AppIconButton(
                color: colorScheme.primary,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                tooltip: isFilterOff
                    ? tr('filterApps')
                    : '${tr('filter')} - ${tr('remove')}',
                onPressed: isFilterOff
                    ? () {
                        AppHaptics.selectionClick();
                        showFilterDialog();
                      }
                    : () {
                        AppHaptics.selectionClick();
                        setState(() {
                          filter = AppsFilter();
                        });
                      },
                icon: Icon(
                  isFilterOff ? Icons.search_rounded : Icons.search_off_rounded,
                ),
              ),
            ),
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              child: AppIconButton(
                color: colorScheme.primary,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                tooltip: isGrid ? tr('listView') : tr('gridView'),
                onPressed: () {
                  AppHaptics.selectionClick();
                  viewSettings.globalViewMode = isGrid
                      ? ViewMode.list
                      : ViewMode.grid;
                },
                icon: Icon(
                  isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const VerticalDivider(),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: getMainBottomButtons(),
              ),
            ),
          ],
        ),
      );
    }

    getDisplayedList() {
      final isGrid = viewSettings.globalViewMode == ViewMode.grid;

      if (viewSettings.groupsInCurrentView &&
          !(listedCategories.isEmpty ||
              (listedCategories.length == 1 && listedCategories[0] == null))) {
        return CategorySections(
          listedApps: listedApps,
          listedCategories: listedCategories,
          selectedAppIds: selectedAppIds,
          pendingUpdates: existingUpdates,
          toggleAppSelected: toggleAppSelected,
          onAppTap: (app) {
            AppHaptics.selectionClick();
            showAdaptiveDetailSheet(
              context: context,
              builder: (context, controller) => AppPage(
                appId: app.id,
                isModal: true,
                scrollController: controller,
              ),
            );
          },
          getChangeLogFn: getChangeLogFn,
          getCachedCategoryColor: (colorVal) => Color(colorVal),
        );
      }

      if (isGrid) {
        return AppGridView(
          apps: listedApps,
          endInset: scrubberGutter,
          selectedAppIds: selectedAppIds,
          onToggleSelected: toggleAppSelected,
          updateAppIds: existingUpdates,
          onAppTap: (app) {
            AppHaptics.selectionClick();
            showAdaptiveDetailSheet(
              context: context,
              builder: (context, controller) => AppPage(
                appId: app.id,
                isModal: true,
                scrollController: controller,
              ),
            );
          },
        );
      }

      // The expressive list (AppListTile, swipe actions, pinned reordering)
      // was replaced by the upstream ListTile in 7ca61415; restored behind
      // the existing "modern app list tile" setting.
      if (plusSettings.plusEnableModernAppListTile && !settingsProvider.isTV) {
        return AppListView(
          apps: listedApps,
          endInset: scrubberGutter,
          selectedAppIds: selectedAppIds,
          onToggleSelected: toggleAppSelected,
          updateAppIds: existingUpdates,
          getChangeLogFn: getChangeLogFn,
          onAppTap: (app) {
            showAdaptiveDetailSheet(
              context: context,
              builder: (context, controller) => AppPage(
                appId: app.id,
                isModal: true,
                scrollController: controller,
              ),
            );
          },
        );
      }

      return SliverPadding(
        padding: EdgeInsets.only(right: scrubberGutter),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate((
            BuildContext context,
            int index,
          ) {
            return getSingleAppHorizTile(index);
          }, childCount: listedApps.length),
        ),
      );
    }

    return PopScope(
      canPop: selectedAppIds.isEmpty && _activeDiscoverQuery == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          if (_activeDiscoverQuery != null) {
            _clearDiscoverResults();
          } else {
            clearSelected();
          }
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: Stack(
          children: [
            RefreshIndicator(
              key: _refreshIndicatorKey,
              onRefresh: refresh,
              notificationPredicate: updateSettings.useRefreshButton
                  ? (_) => false
                  : defaultScrollNotificationPredicate,
              child: Scrollbar(
                interactive: true,
                controller: scrollController,
                child: CustomScrollView(
                  key: const PageStorageKey<String>('apps_custom_scroll_view'),
                  physics: plusSettings.scrollPhysics,
                  controller: scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: <Widget>[
                    CustomAppBar(
                      title: tr('appsString'),
                      subtitle: plusSettings.plusHeaderContextSubtitle
                          ? '${plural('apps', listedApps.length)}' +
                                (existingUpdates.isNotEmpty
                                    ? ' · ${plural('updatesCount', existingUpdates.length)}'
                                    : '')
                          : null,
                      forceOneHanded:
                          settingsProvider.getAppBarStyleForPage('apps') ==
                              AppBarStyle.large
                          ? true
                          : null,

                      actions: [
                        if (plusSettings.plusShowAppBarSearch &&
                            !plusSettings.plusEnableHomeDashboard)
                          ScaleTouchWrapper(
                            hapticOnPressDown: true,
                            scaleDownFactor: 0.88,
                            child: AppIconButton(
                              icon: const Icon(Icons.search_rounded),
                              tooltip: tr('search'),
                              onPressed: () {
                                AppHaptics.selectionClick();
                                CommandCenter.show(context);
                              },
                            ),
                          ),
                        if (settingsProvider.isTV ||
                            updateSettings.useRefreshButton)
                          ValueListenableBuilder<double?>(
                            valueListenable: context
                                .read<AppsProvider>()
                                .refreshProgress,
                            builder: (context, refreshProgress, _) =>
                                ScaleTouchWrapper(
                                  hapticOnPressDown: true,
                                  scaleDownFactor: 0.88,
                                  child: refreshProgress == null
                                      ? AppIconButton(
                                          onPressed: () {
                                            AppHaptics.selectionClick();
                                            _refreshIndicatorKey.currentState
                                                ?.show();
                                          },
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                          ),
                                          tooltip: tr('refresh'),
                                        )
                                      : AppIconButton(
                                          onPressed: () {
                                            AppHaptics.selectionClick();
                                            context
                                                .read<AppsProvider>()
                                                .cancelUpdateCheck();
                                          },
                                          icon: const Icon(Icons.stop_rounded),
                                          tooltip: tr('cancel'),
                                        ),
                                ),
                          ),
                        if (!plusSettings.plusEnableFAB)
                          // A single InkWell handles tap+long-press on
                          // one recognizer — nesting IconButton's own
                          // tap recognizer inside an outer
                          // GestureDetector(onLongPress:) put two
                          // recognizers in the same arena and could
                          // delay/suppress the plain tap.
                          Tooltip(
                            message: tr('moreAddOptionsHint'),
                            child: InkResponse(
                              radius: 24,
                              onTap: () {
                                AppHaptics.selectionClick();
                                CommandCenter.show(context);
                              },
                              onLongPress: () {
                                AppHaptics.heavyImpact();
                                AppActionsFAB.showAddAppMenu(context);
                              },
                              child: const Padding(
                                padding: EdgeInsets.all(12),
                                child: Icon(Icons.add_rounded),
                              ),
                            ),
                          ),
                        ScaleTouchWrapper(
                          hapticOnPressDown: true,
                          scaleDownFactor: 0.88,
                          child: AppIconButton(
                            icon: Icon(
                              viewSettings.globalViewMode == ViewMode.grid
                                  ? Icons.view_list_rounded
                                  : Icons.grid_view_rounded,
                            ),
                            tooltip:
                                viewSettings.globalViewMode == ViewMode.grid
                                ? tr('listView')
                                : tr('gridView'),
                            onPressed: () {
                              AppHaptics.selectionClick();
                              setState(() {
                                viewSettings.globalViewMode =
                                    viewSettings.globalViewMode == ViewMode.grid
                                    ? ViewMode.list
                                    : ViewMode.grid;
                              });
                            },
                          ),
                        ),
                        ScaleTouchWrapper(
                          hapticOnPressDown: true,
                          scaleDownFactor: 0.88,
                          child: AppIconButton(
                            icon: Icon(
                              filter.isIdenticalTo(
                                    neutralFilter,
                                    settingsProvider,
                                  )
                                  ? Icons.filter_list_rounded
                                  : Icons.filter_list_off_rounded,
                              color:
                                  filter.isIdenticalTo(
                                    neutralFilter,
                                    settingsProvider,
                                  )
                                  ? null
                                  : Theme.of(context).colorScheme.primary,
                            ),
                            tooltip:
                                filter.isIdenticalTo(
                                  neutralFilter,
                                  settingsProvider,
                                )
                                ? tr('filterApps')
                                : '${tr('filter')} - ${tr('remove')}',
                            onPressed: () {
                              AppHaptics.selectionClick();
                              if (filter.isIdenticalTo(
                                neutralFilter,
                                settingsProvider,
                              )) {
                                showFilterDialog();
                              } else {
                                setState(() {
                                  filter = AppsFilter();
                                });
                              }
                            },
                          ),
                        ),
                        if (!hasExternalSettingsEntry)
                          ScaleTouchWrapper(
                            hapticOnPressDown: true,
                            scaleDownFactor: 0.88,
                            child: AppIconButton(
                              icon: const Icon(Icons.settings_rounded),
                              tooltip: tr('settings'),
                              onPressed: () {
                                AppHaptics.selectionClick();
                                pushRoute(context, const SettingsPage());
                              },
                            ),
                          ),
                      ],
                    ),
                    const SliverToBoxAdapter(child: SideloadingNotice()),
                    if (plusSettings.plusEnableHomeDashboard)
                      SliverToBoxAdapter(
                        child: LayoutShiftSource(
                          controller: _listShift,
                        child: AppDashboard(
                          searchQuery: filter.nameFilter,
                          currentFilterMode: filter.statusFilter.isEmpty
                              ? 'all'
                              : filter.statusFilter.first,
                          onFilterChanged: (newFilter) {
                            setState(() {
                              if (newFilter == 'all') {
                                filter.statusFilter = {};
                              } else {
                                filter.statusFilter = {newFilter};
                              }
                            });
                          },
                          onSearchQuery: (query) {
                            setState(() {
                              filter.nameFilter = query;
                              if (query.isEmpty) _clearDiscoverResults();
                            });
                          },
                          onUrlInput: (url) {
                            final ap = context.read<AppsProvider>();
                            ap
                                .addAppsByURL([url])
                                .then((errors) {
                                  if (!context.mounted) return;
                                  if (errors.isNotEmpty) {
                                    showError(errors[0][1], context);
                                  } else {
                                    final newApp = ap.apps.values
                                        .where((a) => a.app.url == url)
                                        .firstOrNull;
                                    if (newApp != null) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          behavior: SnackBarBehavior.floating,
                                          dismissDirection:
                                              DismissDirection.horizontal,
                                          duration: const Duration(seconds: 2),
                                          content: Text(tr('appAdded')),
                                          action: SnackBarAction(
                                            label: tr('install'),
                                            onPressed: () {
                                              ap.startUpdates([
                                                newApp.app.id,
                                              ], context);
                                            },
                                          ),
                                        ),
                                      );
                                    } else {
                                      showMessage(tr('appAdded'), context);
                                    }
                                  }
                                })
                                .catchError((Object e) {
                                  if (context.mounted) showError(e, context);
                                });
                          },
                          onDiscoverSearch: _runDiscoverSearch,
                          onCheckUpdates: refresh,
                        ),
                      ),
                      ),
                    SliverToBoxAdapter(
                      child: LayoutShiftSource(
                        controller: _listShift,
                        child: const ActiveOperationsBanner(),
                      ),
                    ),
                    if (_activeDiscoverQuery == null &&
                        filter.nameFilter.isEmpty &&
                        selectedAppIds.isEmpty &&
                        listedApps.isNotEmpty)
                      SliverToBoxAdapter(
                        child: ContextualTip(
                          tips: _homeTips(
                            viewSettings,
                            behaviorSettings,
                            hasScrubber: scrubberGutter > 0,
                          ),
                        ),
                      ),
                    if (viewSettings.displayShowFilterChips &&
                        !viewSettings.groupsInCurrentView)
                      CategoryFilterBar(
                        selectedCategories: filter.categoryFilter,
                        onCategoriesChanged: (newCats) {
                          setState(() {
                            filter.categoryFilter = newCats;
                          });
                        },
                      ),
                    if (plusSettings.plusEnableTags &&
                        viewSettings.displayShowFilterChips)
                      TagFilterBar(
                        activeTag: activeTag,
                        onTagSelected: (tag) {
                          AppHaptics.selectionClick();
                          setState(() {
                            activeTag = tag;
                          });
                        },
                      ),
                    SliverToBoxAdapter(child: SizedBox(key: _listStartKey)),
                    ...getLoadingWidgets(),
                    if (_activeDiscoverQuery != null)
                      ..._buildDiscoverResultsSlivers(context, plusSettings)
                    else
                      SliverLayoutShiftGuard(
                        controller: _listShift,
                        sliver: getDisplayedList(),
                      ),
                    // Read the inset inside this Scaffold: accounts for Home's
                    // nav bar (extendBody) + system gesture area + FAB clearance.
                    SliverToBoxAdapter(
                      child: Builder(
                        builder: (ctx) {
                          final hasNavBar =
                              plusSettings.plusEnableBottomNavBar &&
                              !plusSettings.plusTopUILayout &&
                              !settingsProvider.isTV;
                          final navBarHeight = hasNavBar ? 88.0 : 0.0;
                          final fabHeight =
                              (plusSettings.plusEnableFAB &&
                                  !settingsProvider.isTV)
                              ? 72.0
                              : 24.0;
                          return SizedBox(
                            height:
                                navBarHeight +
                                MediaQuery.paddingOf(ctx).bottom +
                                fabHeight,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!settingsProvider.isTV &&
                _activeDiscoverQuery == null &&
                !viewSettings.groupsInCurrentView)
              Positioned.fill(
                child: NiagaraAlphabetScrubber(
                  apps: listedApps,
                  scrollController: scrollController,
                  leadingIds: scrubberLeading,
                  listStartKey: _listStartKey,
                ),
              ),
          ],
        ),
        persistentFooterButtons:
            appsProvider.apps.isEmpty ||
                (plusSettings.plusEnableBottomNavBar && selectedAppIds.isEmpty)
            ? null
            : [getFilterButtonsRow()],
      ),
    );
  }

  Future<void> _addDiscoverApp(String url) async {
    if (_pendingDiscoverAddUrls.contains(url)) return;
    setState(() => _pendingDiscoverAddUrls.add(url));
    try {
      final errors = await context.read<AppsProvider>().addAppsByURL([url]);
      if (!mounted) return;
      if (errors.isNotEmpty) {
        showError(errors[0][1], context);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('appAdded'))));
        _clearDiscoverResults();
      }
    } finally {
      if (mounted) setState(() => _pendingDiscoverAddUrls.remove(url));
    }
  }

  List<Widget> _buildDiscoverResultsSlivers(
    BuildContext context,
    PlusSettingsProvider plusSettings,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final radius = plusSettings.plusOverrideIndividualCornerRadius
        ? plusSettings.plusHomeCornerRadius
        : plusSettings.plusGlobalCornerRadius;
    final itemRadius = (radius * 0.66).clamp(8.0, 16.0);

    // Header row: query label + clear button
    final header = SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Row(
          children: [
            Icon(Icons.travel_explore_rounded, size: 18, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '"$_activeDiscoverQuery"',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: cs.onSurface,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _clearDiscoverResults,
              icon: const Icon(Icons.close_rounded, size: 16),
              label: Text(tr('clear')),
              style: TextButton.styleFrom(
                foregroundColor: cs.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
      ),
    );

    if (_isDiscoverSearching && _discoverResults.isEmpty) {
      return [
        header,
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(child: ExpressiveCircularProgressIndicator()),
          ),
        ),
      ];
    }

    if (!_isDiscoverSearching && _discoverResults.isEmpty) {
      return [
        header,
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _discoverSearchFailed
                        ? Icons.wifi_off_rounded
                        : Icons.search_off_rounded,
                    color: cs.onSurfaceVariant,
                    size: 32,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _discoverSearchFailed
                        ? tr('searchAllSourcesFailed')
                        : tr('noResultsFound'),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      header,
      if (_isDiscoverSearching)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ExpressiveProgressIndicator(value: null, height: 3),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate((ctx, index) {
            final entry = _discoverResults.entries.elementAt(index);
            final url = entry.key;
            final result = entry.value;
            final name = result.value.isNotEmpty ? result.value[0] : url;
            final source = result.key;
            final isPending = _pendingDiscoverAddUrls.contains(url);

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Material(
                color: cs.surfaceContainer,
                borderRadius: AppShapes.of(ctx).borderRadiusOf(ShapeRole.card),
                child: ScaleTouchWrapper(
                  hapticOnPressDown: !isPending,
                  child: ListTile(
                    shape: AppShapes.of(ctx).borderOf(ShapeRole.card),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(itemRadius * 0.75),
                        color: cs.primaryContainer,
                      ),
                      child: Center(
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: TextStyle(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                      ),
                    ),
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            source,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSecondaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIconButton(
                          icon: const Icon(Icons.tune_rounded),
                          tooltip: tr('advancedOptions'),
                          onPressed: () {
                            _clearDiscoverResults();
                            showAddAppSheet(context: context, initialUrl: url);
                          },
                        ),
                        if (isPending)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: ExpressiveCircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            ),
                          )
                        else
                          AppIconButton(
                            icon: Icon(
                              Icons.add_circle_outline_rounded,
                              color: cs.primary,
                            ),
                            tooltip: tr('addApp'),
                            onPressed: () => _addDiscoverApp(url),
                          ),
                      ],
                    ),
                    onTap: isPending ? null : () => _addDiscoverApp(url),
                  ),
                ),
              ),
            );
          }, childCount: _discoverResults.length),
        ),
      ),
    ];
  }

  void openAppById(String appId) {
    AppsProvider appsProvider = context.read<AppsProvider>();

    AppInMemory? app = appsProvider.apps[appId];

    // Should exist, since we just looked it up, but just in case...
    if (app == null) {
      return;
    }

    AppHaptics.selectionClick();
    showAdaptiveDetailSheet(
      context: context,
      builder: (context, controller) => AppPage(
        appId: app.app.id,
        isModal: true,
        scrollController: controller,
      ),
    );
  }
}

class AppIconWidget extends StatefulWidget {
  final String appId;
  final bool installed;
  final AppsProvider appsProvider;

  const AppIconWidget({
    super.key,
    required this.appId,
    required this.installed,
    required this.appsProvider,
  });

  @override
  State<AppIconWidget> createState() => _AppIconWidgetState();
}

class _AppIconWidgetState extends State<AppIconWidget> {
  late final Future<void> _iconFuture;

  @override
  void initState() {
    super.initState();
    _iconFuture = widget.appsProvider.updateAppIcon(widget.appId);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      child: FutureBuilder(
        future: _iconFuture,
        builder: (ctx, val) {
          var icon = widget.appsProvider.apps[widget.appId]?.icon;
          return icon != null
              ? SizedBox(
                  width: 40,
                  height: 40,
                  child: Image.memory(
                    icon,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                    fit: BoxFit.contain,
                    opacity: AlwaysStoppedAnimation(widget.installed ? 1 : 0.6),
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationZ(0.31),
                      child: Padding(
                        padding: const EdgeInsets.all(15),
                        child: Image(
                          image: const AssetImage(
                            'assets/graphics/icon_small.png',
                          ),
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white.withValues(alpha: 0.4)
                              : Colors.white.withValues(alpha: 0.3),
                          colorBlendMode: BlendMode.modulate,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  ],
                );
        },
      ),
      onDoubleTap: () {
        pm.openApp(widget.appId);
      },
      onLongPress: () {
        AppHaptics.selectionClick();
        showAdaptiveDetailSheet(
          context: context,
          builder: (context, controller) => AppPage(
            appId: widget.appId,
            showOppositeOfPreferredView: true,
            isModal: true,
            scrollController: controller,
          ),
        );
      },
    );
  }
}

class _BulkUpdateDialog extends StatefulWidget {
  final List<String> existingUpdateIds;
  final List<String> newInstallIds;
  final List<String> trackOnlyUpdateIds;
  final int totalApps;
  final Map<String, AppInMemory> apps;

  const _BulkUpdateDialog({
    required this.existingUpdateIds,
    required this.newInstallIds,
    required this.trackOnlyUpdateIds,
    required this.totalApps,
    required this.apps,
  });

  @override
  State<_BulkUpdateDialog> createState() => _BulkUpdateDialogState();
}

class _BulkUpdateDialogState extends State<_BulkUpdateDialog> {
  late Set<String> selectedIds;

  @override
  void initState() {
    super.initState();
    selectedIds = {...widget.existingUpdateIds, ...widget.trackOnlyUpdateIds};
    if (widget.existingUpdateIds.isEmpty) {
      selectedIds.addAll(widget.newInstallIds);
    }
  }

  bool get allSelected => selectedIds.length == widget.totalApps;

  void _toggleAll() {
    setState(() {
      if (allSelected) {
        selectedIds.clear();
      } else {
        selectedIds = {
          ...widget.existingUpdateIds,
          ...widget.newInstallIds,
          ...widget.trackOnlyUpdateIds,
        };
      }
    });
  }

  Widget _sectionHeader(String label, List<String> ids, ColorScheme cs) {
    if (ids.isEmpty) return const SizedBox.shrink();
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Text(
            label,
            style: tt.bodySmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: cs.primary,
            ),
          ),
          Text(
            ' (${ids.length})',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _appCheckRow(String id, ColorScheme cs) {
    final aim = widget.apps[id];
    final tt = Theme.of(context).textTheme;
    if (aim == null) return const SizedBox.shrink();
    final isNewInstall = aim.app.installedVersion == null;
    final isUpdate =
        aim.app.installedVersion != null &&
        AppUpdateService.areVersionsDifferent(
          aim.app,
          aim.app.installedVersion,
          aim.app.latestVersion,
        );
    final versionLabel = isUpdate
        ? '${aim.app.installedVersion} → ${aim.app.latestVersion}'
        : aim.app.latestVersion;
    return CheckboxListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 4, right: 4),
      visualDensity: VisualDensity.compact,
      value: selectedIds.contains(id),
      onChanged: (checked) {
        AppHaptics.selectionClick();
        setState(() {
          if (checked == true) {
            selectedIds.add(id);
          } else {
            selectedIds.remove(id);
          }
        });
      },
      secondary: AppIcon(
        bytes: aim.icon,
        size: 36,
        radius: 8,
        dimmed: isNewInstall,
      ),
      title: Text(
        aim.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (aim.author.isNotEmpty)
            Text(
              tr('byX', args: [aim.author]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          if (versionLabel.isNotEmpty)
            Directionality(
              // Force LTR for the "old → new" transition so the arrow isn't
              // bidi-mirrored/reordered under RTL locales, which made it
              // look like a downgrade instead of an update.
              textDirection: isUpdate
                  ? ui.TextDirection.ltr
                  : Directionality.of(context),
              child: Text(
                versionLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
      controlAffinity: ListTileControlAffinity.leading,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GlassDialog(
      title: tr(
        'changeX',
        args: [plural('apps', widget.totalApps).toLowerCase()],
      ),
      icon: Icons.system_update_alt_rounded,
      scrollable: true,
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: allSelected,
                  tristate: selectedIds.isNotEmpty && !allSelected,
                  onChanged: (_) => _toggleAll(),
                  visualDensity: VisualDensity.compact,
                ),
                TextButton(
                  onPressed: _toggleAll,
                  child: Text(
                    allSelected
                        ? tr('deselectX', args: [widget.totalApps.toString()])
                        : tr('selectAll'),
                  ),
                ),
              ],
            ),
            _sectionHeader(tr('updates'), widget.existingUpdateIds, cs),
            ...widget.existingUpdateIds.map((id) => _appCheckRow(id, cs)),
            _sectionHeader(tr('nonInstalledApps'), widget.newInstallIds, cs),
            ...widget.newInstallIds.map((id) => _appCheckRow(id, cs)),
            if (widget.trackOnlyUpdateIds.isNotEmpty) ...[
              _sectionHeader(tr('trackOnly'), widget.trackOnlyUpdateIds, cs),
              ...widget.trackOnlyUpdateIds.map((id) => _appCheckRow(id, cs)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: context.read<SettingsProvider>().isTV,
          onPressed: () {
            Navigator.of(context).pop(null);
          },
          child: Text(tr('cancel')),
        ),
        AppFilledButton(
          onPressed: selectedIds.isEmpty
              ? null
              : () {
                  AppHaptics.selectionClick();
                  Navigator.of(context).pop(selectedIds);
                },
          child: Text(tr('continue')),
        ),
      ],
    );
  }
}

class _TVSearchBar extends StatefulWidget {
  const _TVSearchBar({
    required this.controller,
    required this.onChanged,
    required this.trailing,
    required this.hintText,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final List<Widget> trailing;
  final String hintText;

  @override
  State<_TVSearchBar> createState() => _TVSearchBarState();
}

class _TVSearchBarState extends State<_TVSearchBar> {
  final FocusNode _textFocus = FocusNode();
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _textFocus.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() => _isFocused = _textFocus.hasFocus);
  }

  @override
  void dispose() {
    _textFocus.removeListener(_onFocusChange);
    _textFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final isShifted = _isFocused || widget.controller.text.isNotEmpty;
    final shapes = AppShapes.of(context);
    final currentRadius = isShifted
        ? shapes.radiusOf(ShapeRole.input)
        : shapes.radiusOf(ShapeRole.card);
    return Column(
      children: [
        TvTextFieldFocus(
          textFocusNode: _textFocus,
          borderRadius: currentRadius,
          child: AnimatedContainer(
            duration: Duration(
              milliseconds: plusSettings.plusEnableEnhancedAnimations ? 250 : 0,
            ),
            curve: Easing.emphasizedDecelerate,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(currentRadius),
              boxShadow: isShifted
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
              focusNode: _textFocus,
              controller: widget.controller,
              onChanged: widget.onChanged,
              decoration: InputDecoration(
                hintText: widget.hintText,
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(currentRadius),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacings.elementGap),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: widget.trailing,
        ),
      ],
    );
  }
}

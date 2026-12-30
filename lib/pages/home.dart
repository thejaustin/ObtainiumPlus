import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/deep_link_parser.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/dcl_warning_dialog.dart';
import 'package:obtainium/pages/onboarding.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/components/force_update_dialog.dart';
import 'package:obtainium/components/critical_issue_dialog.dart';
import 'package:obtainium/services/known_issues_service.dart';
import 'package:obtainium/utils/crash_file_handler.dart';
import 'package:obtainium/utils/motion.dart';
import 'package:animations/animations.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:obtainium/components/generated_form_modal.dart';
import 'package:obtainium/components/omnibar.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/components/add_app_sheet.dart';
import 'package:obtainium/pages/apps.dart';
import 'package:obtainium/pages/import_export.dart';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/pages/settings.dart';
import 'package:obtainium/components/settings/settings_category_bar_host.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/services/settings_section_controller.dart';
import 'package:obtainium/pages/system_updates.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/core/logging/app_logger.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/pages/changelog.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/app_utils.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/version_constant.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/components/nav/plus_floating_nav_bar.dart';
import 'package:obtainium/utils/page_storage_utils.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => HomePageState();
}

class NavigationPageItem {
  late String title;
  late IconData icon;
  late IconData? selectedIcon;
  late Widget widget;

  NavigationPageItem(this.title, this.icon, this.widget, {this.selectedIcon});
}

class HomePageState extends State<HomePage> with TickerProviderStateMixin {
  late TabController _tabController;
  List<int> selectedIndexHistory = [];
  bool isReversing = false;
  late AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;

  /// When plusHideBottomBarOnScroll is enabled, tracks whether the navigation bar is visible.
  final ValueNotifier<bool> _navBarVisible = ValueNotifier(true);

  bool _onUserScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n.direction == ScrollDirection.reverse &&
        n.metrics.pixels > 24 &&
        n.metrics.extentAfter > 0) {
      _navBarVisible.value = false;
    } else if (n.direction == ScrollDirection.forward ||
        n.metrics.pixels <= 24) {
      _navBarVisible.value = true;
    }
    return false;
  }

  final GlobalKey<AppsPageState> _appsPageKey = GlobalKey<AppsPageState>();
  final GlobalKey<SettingsPageState> _settingsPageKey =
      GlobalKey<SettingsPageState>();

  /// Settings categories shown in this scaffold's bottom bar (Visual Lab
  /// `bottom` / `merged` placements) drive the Settings tab through this.
  final SettingsSectionController _settingsSection =
      SettingsSectionController();
  late List<NavigationPageItem> pages;

  bool _providersInitialized = false;
  late SourceProvider sourceProvider;
  late SettingsProvider settingsProvider;
  late AppsProvider appsProvider;

  // Key for the bottom nav bar's RepaintBoundary. (Pages read the bar's
  // inset via MediaQuery padding from extendBody, so no manual measuring —
  // the old per-build measure pass triggered an extra setState rebuild.)
  final GlobalKey _bottomNavBarKey = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_providersInitialized) {
      sourceProvider = context.read<SourceProvider>();
      settingsProvider = context.read<SettingsProvider>();
      appsProvider = context.read<AppsProvider>();
      _providersInitialized = true;
    }
  }

  bool _systemPageShown = false;

  List<NavigationPageItem> _buildPages(bool withSystemUpdates) => [
    NavigationPageItem(
      'appsString',
      Icons.apps_outlined,
      AppsPage(key: _appsPageKey),
      selectedIcon: Icons.apps_rounded,
    ),
    if (withSystemUpdates)
      NavigationPageItem(
        'systemUpdates',
        Icons.system_update_alt_rounded,
        const SystemUpdatesPage(),
        selectedIcon: Icons.system_update_alt_rounded,
      ),
    NavigationPageItem(
      'importExport',
      Icons.swap_vert_rounded,
      const ImportExportPage(),
      selectedIcon: Icons.import_export_rounded,
    ),
    NavigationPageItem(
      'settings',
      Icons.settings_outlined,
      SettingsPage(key: _settingsPageKey, sectionController: _settingsSection),
      selectedIcon: Icons.settings_rounded,
    ),
  ];

  /// Adds/removes the System updates destination when its setting changes,
  /// keeping the user on the same page.
  void _syncSystemUpdatesPage(bool show) {
    if (show == _systemPageShown) return;
    _systemPageShown = show;
    final oldTitles = pages.map((p) => p.title).toList();
    pages = _buildPages(show);
    final newTitles = pages.map((p) => p.title).toList();
    selectedIndexHistory = selectedIndexHistory
        .map((i) => i < oldTitles.length ? newTitles.indexOf(oldTitles[i]) : -1)
        .where((i) => i >= 0)
        .toList();
    final old = _tabController;
    _tabController = TabController(
      length: pages.length,
      vsync: this,
      initialIndex: selectedIndexHistory.isEmpty
          ? 0
          : selectedIndexHistory.last,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void initState() {
    super.initState();
    pages = _buildPages(false);

    _tabController = TabController(length: pages.length, vsync: this);
    initDeepLinks();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      var sp = context.read<SettingsProvider>();
      var plusSettings = context.read<PlusSettingsProvider>();
      const currentVersion = currentObtainiumPlusVersion;

      if (plusSettings.plusLastSeenVersion.isEmpty && !sp.welcomeShown) {
        // Fresh install: record the current version silently so the
        // "What's New" dialog only appears after a real update, and let
        // the welcome dialog below take over.
        plusSettings.plusLastSeenVersion = currentVersion;
      }

      if (plusSettings.plusLastSeenVersion != currentVersion &&
          !plusSettings.plusShowChangelogAfterUpdate) {
        // User opted out of the post-update changelog; still mark the
        // version as seen so re-enabling the toggle later doesn't
        // surface an outdated prompt.
        plusSettings.plusLastSeenVersion = currentVersion;
      }

      if (plusSettings.plusLastSeenVersion != currentVersion) {
        // Show What's New bottom sheet on update
        if (context.mounted) {
          await showWhatsNewSheet(
            context,
            targetVersion: currentVersion,
            sinceVersion: plusSettings.plusLastSeenVersion,
          );
        }
        plusSettings.plusLastSeenVersion = currentVersion;
        // Don't follow up with the verification warning on the same launch —
        // two consecutive startup modals after an update is terrible UX.
        sp.googleVerificationWarningShown = true;
      } else if (!sp.welcomeShown) {
        // First run: the guided onboarding (permissions, installer, tracking
        // Obtainium+ itself) replaces the old one-line welcome dialog.
        if (context.mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (routeContext) => OnboardingPage(
                onDone: () => Navigator.of(routeContext).pop(),
              ),
            ),
          );
          // Also when backed out of, so it never nags on later launches.
          sp.welcomeShown = true;
        }
      }
      if (!mounted) return;
      if (sp.memoryDclRestricted &&
          sp.useAndroidCertStore &&
          !sp.dclWarningShown) {
        await showDialog<void>(
          context: context,
          builder: (_) => DclWarningDialog(
            autofocus: sp.isTV,
            onOpenSettings: () => unawaited(openAppSettings()),
          ),
        );
        if (!sp.dclWarningShown) sp.dclWarningShown = true;
      }
      if (!mounted) return;
      // The old one-time "Note" dialog about Google's developer verification
      // repeated the sideloading banner on the Apps page (and its dates went
      // stale), so the banner is the only notice now.
      await _showKnownIssues();
    });
  }

  /// Remote known-issues notices for the running build (known_issues.json in
  /// the repo). Fetched after first frame with a timeout and cached; any
  /// failure shows nothing.
  Future<void> _showKnownIssues() async {
    try {
      final info = await AppInstallService.getInstalledInfo(
        AppConstants.obtainiumPlusId,
        printErr: false,
      );
      if (info == null || !mounted) return;
      final crashLog = await CrashFileHandler.getCrashLog();
      final issues = [
        ...await KnownIssuesService.getActiveIssues(
          info.versionName ?? '',
          info.versionCode ?? 0,
        ),
        // The previous run crashed with an error a newer build fixes.
        if (crashLog != null)
          ...await KnownIssuesService.getCrashIssues(
            info.versionName ?? '',
            crashLog,
          ),
      ];
      // Told once; the log is also kept for the crash screen's own use.
      if (crashLog != null && issues.isNotEmpty) {
        await CrashFileHandler.clearCrashLog();
      }
      for (final issue in issues) {
        if (!mounted) return;
        if (issue.forceUpdate) {
          await showDialog<void>(
            context: context,
            builder: (_) => ForceUpdateDialog(issue: issue),
          );
        } else {
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => CriticalIssueDialog(
              issue: issue,
              onCheckForUpdates: () {
                Navigator.of(dialogContext).pop();
                switchToPage(0);
                context.read<AppsProvider>().checkUpdates().catchError(
                  (_) => <App>[],
                );
              },
            ),
          );
        }
      }
    } catch (e) {
      AppLogger.error(e, message: 'Known-issues check failed');
    }
  }

  Future<void> initDeepLinks() async {
    _appLinks = AppLinks();

    goToAddApp(String data) async {
      // Add App is no longer a tab; open it as a bottom sheet and let
      // AddAppPage feed the URL into its form via initialUrl -> linkFn.
      if (!mounted) return;
      showAddAppSheet(context: context, initialUrl: data);
    }

    goToExistingApp(String appId) async {
      switchToPage(0);
      var attempts = 0;
      while (_appsPageKey.currentState == null) {
        if (++attempts > 50) return;
        await Future.delayed(const Duration(milliseconds: 100));
      }

      // Navigate to the app
      _appsPageKey.currentState?.openAppById(appId);
    }

    interpretLink(Uri uri) async {
      // Decodes the percent-encoded payload catalog sites send; also
      // accepts a `?url=` query param in place of the path.
      final link = parseObtainiumDeepLink(uri);
      final action = link.action;
      final data = link.data;
      try {
        if (action == 'add') {
          // Ensure apps are loaded
          AppsProvider appsProvider = context.read<AppsProvider>();
          await appsProvider.waitForAppsToLoad();
          if (!mounted) return;

          // See if we already have this app
          String? standardizedUrl;
          try {
            standardizedUrl = SourceProvider()
                .getSource(data)
                .standardizeUrl(data);
          } catch (_) {
            standardizedUrl = null;
          }

          AppInMemory? existingApp = appsProvider.apps.values
              .where(
                (AppInMemory a) =>
                    a.app.url == standardizedUrl || a.app.url == data,
              )
              .firstOrNull;

          if (existingApp != null) {
            await goToExistingApp(existingApp.app.id);
          } else {
            await goToAddApp(data);
          }
        } else if (action == 'app' || action == 'apps') {
          dynamic parsedData;
          try {
            parsedData = jsonDecode(data);
          } catch (e) {
            AppLogger.error(e, message: 'Failed to decode deep-link JSON');
            throw ObtainiumError(tr('invalidInput'));
          }
          final apps = action == 'app' ? [parsedData] : parsedData;
          if (apps is! List) throw ObtainiumError(tr('invalidInput'));
          // A link must not be able to weaken security on the apps it adds.
          final stripped = stripLinkUnsafeSettings(apps);
          // Importing replaces tracked apps with the same ID: warn first.
          await appsProvider.waitForAppsToLoad();
          final conflictCount = apps
              .whereType<Map>()
              .map((a) => a['id'])
              .whereType<String>()
              .where((id) => appsProvider.apps.containsKey(id))
              .length;
          if (!mounted) return;
          if (await showDialog(
                context: context,
                builder: (BuildContext ctx) {
                  return GeneratedFormModal(
                    title: tr(
                      'importX',
                      args: [
                        (action == 'app' ? tr('app') : tr('appsString'))
                            .toLowerCase(),
                      ],
                    ),
                    items: const [],
                    additionalWidgets: [
                      if (conflictCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            tr(
                              'importOverwriteWarning',
                              args: [conflictCount.toString()],
                            ),
                            style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      for (final app in apps.whereType<Map>())
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${app['name'] ?? app['id'] ?? '?'}'),
                          subtitle: Text(
                            '${app['url'] ?? ''}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (stripped > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            tr('linkUnsafeSettingsIgnored'),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ),
                      ExpansionTile(
                        key: const PageStorageKey<String>(
                          'home_deep_link_raw_json',
                        ),
                        onExpansionChanged: (_) => AppHaptics.selectionClick(),
                        expansionAnimationStyle: AnimationStyle(
                          curve: Easing.emphasizedDecelerate,
                          reverseCurve: Easing.emphasizedAccelerate,
                          duration: AppMotion.enabledNow(ctx)
                              ? const Duration(milliseconds: 260)
                              : Duration.zero,
                        ),
                        title: Text(tr('rawJson')),
                        children: [
                          Text(
                            data,
                            style: const TextStyle(fontFamily: 'monospace'),
                          ),
                        ].withOwnPageStorage(),
                      ),
                    ],
                  );
                },
              ) !=
              null) {
            if (!mounted) return;
            var appsProvider = context.read<AppsProvider>();
            var result = await appsProvider.import(
              safeJsonEncode({'apps': apps}),
            );
            if (!mounted) return;
            showMessage(
              tr(
                'importedX',
                args: [plural('apps', result.key.length).toLowerCase()],
              ),
              context,
            );
          }
        } else if (action == 'open') {
          final targetId = uri.queryParameters['id'];
          final AppsProvider ap = context.read<AppsProvider>();
          await ap.waitForAppsToLoad();
          if (targetId == null || !ap.apps.containsKey(targetId)) {
            throw ObtainiumError(tr('appNotFound'));
          }
          await goToExistingApp(targetId);
        } else if (action == 'refresh') {
          final targetId = uri.queryParameters['id'];
          await appsProvider.checkUpdates(
            specificIds: targetId != null ? [targetId] : null,
          );
        } else {
          throw ObtainiumError(tr('unknown'));
        }
      } catch (e) {
        if (mounted) showError(e, context);
      }
    }

    // Check initial link if app was in cold state (terminated)
    final appLink = await _appLinks.getInitialLink();
    if (appLink != null) {
      await interpretLink(appLink);
    }
    // Handle link when app is in warm state (front or background). Compare
    // against the initial link (rather than a one-shot skip flag) so a
    // genuinely new link arriving right after cold start isn't swallowed.
    var dedupeInitial = appLink != null;
    _linkSubscription = _appLinks.uriLinkStream.listen((uri) async {
      if (dedupeInitial) {
        dedupeInitial = false;
        if (uri == appLink) {
          return;
        }
      }
      await interpretLink(uri);
    });
  }

  void setIsReversing(int targetIndex) {
    bool reversing =
        selectedIndexHistory.isNotEmpty &&
        selectedIndexHistory.last > targetIndex;
    setState(() {
      isReversing = reversing;
    });
  }

  Future<void> switchToPage(int index) async {
    _navBarVisible.value = true;
    final currentTab = selectedIndexHistory.isEmpty
        ? 0
        : selectedIndexHistory.last;
    if (_tabController.index == index && currentTab == index) {
      // Re-tapping the active destination scrolls that page back to the top.
      AppHaptics.lightImpact();
      final title = index < pages.length ? pages[index].title : '';
      if (title == 'appsString') {
        _appsPageKey.currentState?.scrollToTop();
      } else if (title == 'settings') {
        _settingsPageKey.currentState?.scrollToTop();
      }
      return;
    }
    _tabController.animateTo(index);
    setIsReversing(index);
    if (index == 0) {
      setState(() {
        selectedIndexHistory.clear();
      });
    } else if (selectedIndexHistory.isEmpty ||
        (selectedIndexHistory.isNotEmpty &&
            selectedIndexHistory.last != index)) {
      setState(() {
        int existingInd = selectedIndexHistory.indexOf(index);
        if (existingInd >= 0) {
          selectedIndexHistory.removeAt(existingInd);
        }
        selectedIndexHistory.add(index);
      });
    }
  }

  /// Back with a text field focused (e.g. settings search) should only drop
  /// focus. It used to also switch to the Apps tab, tearing the settings page
  /// down mid-keyboard-dismiss ('_dependents.isEmpty' assertion).
  bool _dismissFocusedTextField() {
    final focus = FocusManager.instance.primaryFocus;
    final isText =
        focus?.context?.findAncestorStateOfType<EditableTextState>() != null;
    if (!isText) return false;
    focus!.unfocus();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final behaviorSettings = context.watch<BehaviorSettingsProvider>();
    final plusSettings = context.watch<PlusSettingsProvider>();
    final isSelecting = context.select<AppsProvider, bool>(
      (p) => p.selectedAppIds.isNotEmpty,
    );
    // Memoized per apps-revision, so download-progress ticks don't re-run
    // version matching across every tracked app.
    final updateCount = context.select<AppsProvider, int>(
      (p) => p.findAllPendingUpdates().updates.length,
    );

    _syncSystemUpdatesPage(
      plusSettings.enableAllPlusFeatures &&
          plusSettings.plusEnableSystemUpdateScanner,
    );
    final isTopNav = plusSettings.plusTopUILayout && !settingsProvider.isTV;
    final showNavBar =
        plusSettings.plusEnableBottomNavBar && !isTopNav && !isSelecting;
    final currentIndex = (showNavBar || isTopNav)
        ? (selectedIndexHistory.isEmpty ? 0 : selectedIndexHistory.last)
        : 0;
    // The add-app FAB belongs to the Apps tab only (index 0).
    final showAddFab =
        plusSettings.plusEnableFAB &&
        !settingsProvider.isTV &&
        currentIndex == 0;

    // With transitions disabled, render the page directly:
    // PageTransitionSwitcher with Duration.zero can leave the incoming
    // page at opacity 0 — a blank tab with no exception thrown. The same
    // applies when motion is off (in-app toggle or OS "remove animations").
    final pageBody =
        behaviorSettings.disablePageTransitions || !AppMotion.enabled(context)
        ? pages.elementAt(currentIndex).widget
        : PageTransitionSwitcher(
            duration: const Duration(milliseconds: 300),
            reverse: behaviorSettings.reversePageTransitions
                ? !isReversing
                : isReversing,
            transitionBuilder:
                (
                  Widget child,
                  Animation<double> animation,
                  Animation<double> secondaryAnimation,
                ) {
                  return SharedAxisTransition(
                    animation: animation,
                    secondaryAnimation: secondaryAnimation,
                    transitionType: SharedAxisTransitionType.horizontal,
                    // Match the Scaffold so transparent tabs never show the
                    // transition's fill (see MaterialUiThemeBridge).
                    fillColor: Theme.of(context).colorScheme.surface,
                    child: child,
                  );
                },
            child: KeyedSubtree(
              key: ValueKey(currentIndex),
              child: pages.elementAt(currentIndex).widget,
            ),
          );

    if (isTopNav) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          if (_dismissFocusedTextField()) return;
          setIsReversing(
            selectedIndexHistory.length >= 2
                ? selectedIndexHistory.reversed.toList()[1]
                : 0,
          );
          if (selectedIndexHistory.isNotEmpty) {
            setState(() {
              selectedIndexHistory.removeLast();
            });
            _tabController.animateTo(
              selectedIndexHistory.isEmpty ? 0 : selectedIndexHistory.last,
            );
            return;
          }
          final clearSelected =
              _appsPageKey.currentState?.clearSelected() ?? false;
          if (!clearSelected) {
            SystemNavigator.pop();
          }
        },
        child: Scaffold(
          backgroundColor: Theme.of(context).colorScheme.surface,
          appBar: AppBar(
            title: Text(
              tr(pages[currentIndex].title),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            bottom: TabBar(
              controller: _tabController,
              onTap: (index) {
                AppHaptics.selectionClick();
                switchToPage(index);
              },
              tabs: pages
                  .map((e) => Tab(icon: Icon(e.icon), text: tr(e.title)))
                  .toList(),
            ),
            actions: [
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
          floatingActionButton: showAddFab
              ? AppActionsFAB(
                  scrollStateListenable:
                      _appsPageKey.currentState?.scrollFabState,
                  onScrollToTop: () => _appsPageKey.currentState?.scrollToTop(),
                )
              : null,
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          body: NotificationListener<UserScrollNotification>(
            onNotification: _onUserScroll,
            child: pageBody,
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_dismissFocusedTextField()) return;
        if (showNavBar) {
          setIsReversing(
            selectedIndexHistory.length >= 2
                ? selectedIndexHistory.reversed.toList()[1]
                : 0,
          );
          if (selectedIndexHistory.isNotEmpty) {
            setState(() {
              selectedIndexHistory.removeLast();
            });
            return;
          }
        }
        final clearSelected =
            _appsPageKey.currentState?.clearSelected() ?? false;
        if (!clearSelected) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        // The omnibar "+" — the single entry point for the combined
        // add/search/discover flow, with scroll-aware morphing & scroll-to-top.
        floatingActionButton: showAddFab && !isSelecting
            ? AppActionsFAB(
                scrollStateListenable:
                    _appsPageKey.currentState?.scrollFabState,
                onScrollToTop: () => _appsPageKey.currentState?.scrollToTop(),
              )
            : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        body: NotificationListener<UserScrollNotification>(
          onNotification: _onUserScroll,
          child: settingsProvider.isTV && showNavBar
              ? Row(
                  children: [
                    FocusTraversalGroup(
                      child: NavigationRail(
                        destinations: pages
                            .asMap()
                            .entries
                            .map(
                              (entry) => NavigationRailDestination(
                                icon: entry.key == 0 && updateCount > 0
                                    ? Badge.count(
                                        count: updateCount,
                                        child: Icon(entry.value.icon),
                                      )
                                    : Icon(entry.value.icon),
                                selectedIcon: entry.key == 0 && updateCount > 0
                                    ? Badge.count(
                                        count: updateCount,
                                        child: Icon(
                                          entry.value.selectedIcon ??
                                              entry.value.icon,
                                        ),
                                      )
                                    : Icon(
                                        entry.value.selectedIcon ??
                                            entry.value.icon,
                                      ),
                                label: Text(tr(entry.value.title)),
                              ),
                            )
                            .toList(),
                        selectedIndex: currentIndex,
                        onDestinationSelected: switchToPage,
                        labelType: NavigationRailLabelType.all,
                      ),
                    ),
                    const VerticalDivider(thickness: 1, width: 1),
                    Expanded(child: pageBody),
                  ],
                )
              : pageBody,
        ),
        bottomNavigationBar: settingsProvider.isTV || !showNavBar
            ? null
            : _buildBottomNavBar(
                context,
                plusSettings,
                currentIndex,
                updateCount,
              ),
      ),
    );
  }

  Widget _buildBottomNavBar(
    BuildContext context,
    PlusSettingsProvider plusSettings,
    int currentIndex,
    int updateCount,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final isFloating = plusSettings.plusFloatingNavBar;
    final labelBehavior = context
        .select<ViewSettingsProvider, NavigationDestinationLabelBehavior>(
          (s) => s.navigationLabelBehavior,
        );

    // Shared keyboard focus handler
    Widget wrapWithFocus(Widget child) => FocusTraversalGroup(
      child: Focus(
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            switchToPage((currentIndex + 1) % pages.length);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            switchToPage((currentIndex - 1 + pages.length) % pages.length);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: child,
      ),
    );

    final isM3E = plusSettings.plusEnableMaterialExpressive;

    // Settings categories hosted in this bar while Settings is the current
    // tab (SettingsPage hides its own bar then — see its `hostedBar`).
    final placement = plusSettings.plusSettingsNavPlacement;
    final settingsIndex = pages.indexWhere((p) => p.title == 'settings');
    // The list browse style has no category bar to host.
    final hostsSettings =
        placement != SettingsNavPlacement.top &&
        plusSettings.plusLabSettingsBrowseStyle == SettingsBrowseStyle.tabs;
    final merged = placement == SettingsNavPlacement.merged;
    final settingsRow = hostsSettings
        ? SettingsCategoryBarHost(
            controller: _settingsSection,
            show: currentIndex == settingsIndex,
            separate: !merged,
          )
        : null;

    // Visual Lab glass strength: strong = the shipped sigmas (20 floating,
    // 16 flat). Merged mode is one surface, so one BackdropFilter — no
    // BackdropGroup needed.
    final blurStrength = plusSettings.plusLabNavBarBlur;
    final blurEnabled =
        plusSettings.plusEnableGlassmorphism &&
        blurStrength != NavBarBlurStrength.off;
    double sigmaFor(double strong) => blurStrength == NavBarBlurStrength.soft
        ? AppConstants.glassBlurSigmaSoft
        : strong;

    final navBar = NavigationBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
      indicatorColor: colorScheme.primaryContainer,
      indicatorShape: CardMetrics.shape(
        CardMetrics.pill(plusSettings.plusGlobalCornerRadius),
        expressive: isM3E,
      ),
      labelBehavior: labelBehavior,
      animationDuration: Duration(
        milliseconds: plusSettings.plusEnableEnhancedAnimations ? 400 : 250,
      ),
      destinations: pages
          .asMap()
          .entries
          .map(
            (entry) => NavigationDestination(
              icon: entry.key == 0 && updateCount > 0
                  ? Badge.count(
                      count: updateCount,
                      child: Icon(entry.value.icon),
                    )
                  : Icon(entry.value.icon),
              selectedIcon: entry.key == 0 && updateCount > 0
                  ? Badge.count(
                      count: updateCount,
                      child: Icon(
                        entry.value.selectedIcon ?? entry.value.icon,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    )
                  : Icon(
                      entry.value.selectedIcon ?? entry.value.icon,
                      color: colorScheme.onPrimaryContainer,
                    ),
              label: tr(entry.value.title),
            ),
          )
          .toList(),
      onDestinationSelected: (int index) async {
        AppHaptics.selectionClick();
        switchToPage(index);
      },
      selectedIndex: currentIndex,
    );

    final plusNavBar = PlusFloatingNavBar(
      // Rebuilt when destinations are added/removed: it sizes per-tab
      // animation controllers once.
      key: ValueKey(pages.length),
      pages: pages,
      currentIndex: currentIndex,
      onDestinationSelected: switchToPage,
      animationsEnabled: AppMotion.enabled(context),
      alwaysShowLabels:
          labelBehavior == NavigationDestinationLabelBehavior.alwaysShow,
      hideLabels:
          labelBehavior == NavigationDestinationLabelBehavior.alwaysHide,
      badges: {if (updateCount > 0) 0: updateCount},
    );

    // Translucent surfaces only read well with blur behind them, so the
    // Visual Lab "blur off" option also makes the bars opaque.
    final enableGlass = blurEnabled;
    // Shadow, clip and fill share one shape, so the floating bar follows the
    // corner settings everywhere instead of only at its clip.
    final shapes = AppShapes.of(context);

    final Widget bar = isFloating
        ? RepaintBoundary(
            key: _bottomNavBarKey,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!merged && settingsRow != null) settingsRow,
                    // Shadows outside ClipRRect so they aren't clipped.
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: shapes.borderOf(ShapeRole.card),
                        shadows: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 36,
                            spreadRadius: 0,
                            offset: const Offset(0, 4),
                          ),
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 14,
                            spreadRadius: -4,
                            offset: const Offset(0, 10),
                          ),
                          if (enableGlass)
                            BoxShadow(
                              color: colorScheme.primary.withValues(
                                alpha: 0.06,
                              ),
                              blurRadius: 28,
                              spreadRadius: 2,
                              offset: Offset.zero,
                            ),
                        ],
                      ),
                      child: ClipPath(
                        clipper: ShapeBorderClipper(
                          shape: shapes.borderOf(ShapeRole.card),
                        ),
                        child: ConditionalBlur(
                          enabled: blurEnabled,
                          sigma: sigmaFor(20),
                          child: Container(
                            decoration: ShapeDecoration(
                              color: colorScheme.surfaceContainerHigh
                                  .withValues(alpha: enableGlass ? 0.72 : 1.0),
                              shape: shapes.borderOf(
                                ShapeRole.card,
                                side: BorderSide(
                                  color: enableGlass
                                      ? colorScheme.primary.withValues(
                                          alpha: 0.18,
                                        )
                                      : colorScheme.outlineVariant.withValues(
                                          alpha: 0.18,
                                        ),
                                ),
                              ),
                            ),
                            child: Stack(
                              children: [
                                // Inner top-edge highlight beneath nav content
                                Positioned.fill(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          colorScheme.primaryContainer
                                              .withValues(
                                                alpha: enableGlass
                                                    ? 0.10
                                                    : 0.04,
                                              ),
                                          Colors.transparent,
                                        ],
                                        stops: const [0.0, 0.45],
                                      ),
                                    ),
                                  ),
                                ),
                                if (merged && settingsRow != null)
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      settingsRow,
                                      wrapWithFocus(plusNavBar),
                                    ],
                                  )
                                else
                                  wrapWithFocus(plusNavBar),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!merged && settingsRow != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: settingsRow,
                ),
              RepaintBoundary(
                key: _bottomNavBarKey,
                child: ClipRRect(
                  child: ConditionalBlur(
                    enabled: blurEnabled,
                    sigma: sigmaFor(16),
                    child: Container(
                      color: colorScheme.surface.withValues(
                        alpha: enableGlass ? 0.78 : 1.0,
                      ),
                      child: wrapWithFocus(
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Divider(
                              height: 1,
                              thickness: 1,
                              color: colorScheme.outlineVariant.withValues(
                                alpha: 0.4,
                              ),
                            ),
                            if (merged && settingsRow != null) settingsRow,
                            navBar,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );

    return ValueListenableBuilder<bool>(
      valueListenable: _navBarVisible,
      builder: (context, visible, child) {
        if (!plusSettings.plusHideBottomBarOnScroll) {
          return child!;
        }
        final anims = plusSettings.plusEnableEnhancedAnimations;
        return AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, 1.4),
          duration: Duration(milliseconds: anims ? 280 : 0),
          curve: visible
              ? Easing.emphasizedDecelerate
              : Easing.emphasizedAccelerate,
          child: AnimatedOpacity(
            opacity: visible ? 1.0 : 0.0,
            duration: Duration(milliseconds: anims ? 200 : 0),
            child: IgnorePointer(ignoring: !visible, child: child),
          ),
        );
      },
      child: bar,
    );
  }

  @override
  void dispose() {
    _navBarVisible.dispose();
    _settingsSection.dispose();
    _tabController.dispose();
    _linkSubscription?.cancel();
    super.dispose();
  }
}

/// Per-app settings a shared link must never set: they weaken security, or
/// (installerMode) would let a link pick a silent root/Shizuku install path.
const _linkUnsafeSettings = {
  'allowInsecure',
  'allowInsecureRedirects',
  'allowedSigningCertHashes',
  'enableCertificatePinning',
  'installerMode',
};

/// Removes [_linkUnsafeSettings] from each app's additionalSettings (stored
/// either as a map or as a JSON string). Returns how many were removed.
int stripLinkUnsafeSettings(List<dynamic> apps) {
  var removed = 0;
  for (final app in apps) {
    if (app is! Map) continue;
    final raw = app['additionalSettings'];
    Map<String, dynamic>? settings;
    if (raw is Map) {
      settings = Map<String, dynamic>.from(raw);
    } else if (raw is String) {
      try {
        settings = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    if (settings == null) continue;
    final before = settings.length;
    settings.removeWhere((k, _) => _linkUnsafeSettings.contains(k));
    removed += before - settings.length;
    app['additionalSettings'] = raw is String
        ? safeJsonEncode(settings)
        : settings;
  }
  return removed;
}

import 'dart:async';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/modal_utils.dart';
import 'package:obtainium/utils/app_utils.dart';
import 'package:obtainium/utils/url_validator.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:obtainium/components/generated_form_renderer.dart';
import 'package:obtainium/components/selection_modal.dart';
import 'package:obtainium/components/category_editor_selector.dart';
import 'package:obtainium/components/tag_editor.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/pages/home.dart';
import 'package:obtainium/components/app_tile_skeleton.dart';
import 'package:obtainium/pages/app.dart';
import 'package:obtainium/pages/discover.dart';
import 'package:obtainium/pages/import_export.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/services/app_search_service.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/app_sources/samsunggalaxystore.dart';
import 'package:obtainium/utils/page_storage_utils.dart';

class AddAppPage extends StatefulWidget {
  final int? initialTab;

  /// When set, the URL is fed into the form (via linkFn) as soon as the
  /// page is built — used by deep links and search results that open the
  /// Add App page as a pushed route.
  final String? initialUrl;
  final String? appId;

  const AddAppPage({
    super.key,
    this.isModal = false,
    this.scrollController,
    this.initialTab,
    this.initialUrl,
    this.appId,
  });

  final bool isModal;
  final ScrollController? scrollController;

  @override
  State<AddAppPage> createState() => AddAppPageState();
}

class AddAppPageState extends State<AddAppPage> {
  bool gettingAppInfo = false;
  bool gettingAppInfoSlow = false;
  Timer? _slowHintTimer;
  bool searching = false;

  String userInput = '';
  String searchQuery = '';
  String? pickedSourceOverride;
  String? previousPickedSourceOverride;
  AppSource? pickedSource;
  Map<String, dynamic> additionalSettings = {};
  bool additionalSettingsValid = true;
  bool inferAppIdIfOptional = true;
  List<String> pickedCategories = [];
  List<String> pickedTags = [];
  int urlInputKey = 0;
  SourceProvider sourceProvider = SourceProvider();
  Timer? _searchDebounce;
  Map<String, MapEntry<String, List<String>>> liveResults = {};
  bool liveSearching = false;

  @override
  void initState() {
    super.initState();
    final initialUrl = widget.initialUrl;
    final appId = widget.appId;

    if (appId != null && appId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          final appsProvider = context.read<AppsProvider>();
          final app = appsProvider.apps[appId]?.app;
          if (app != null) {
            setState(() {
              userInput = app.url;
              urlInputKey++; // Force text field update
              pickedSourceOverride = app.overrideSource;
              previousPickedSourceOverride = app.overrideSource;
              additionalSettings = Map.from(app.additionalSettings);
              pickedCategories = List.from(app.categories);
              pickedTags = List.from(app.tags);
              inferAppIdIfOptional = false;
            });
            try {
              sourceProvider.getSource(app.url);
              changeUserInput(
                app.url,
                true,
                false,
                updateUrlInput: true,
                overrideSource: app.overrideSource,
              );
            } catch (_) {}
          }
        }
      });
    } else if (initialUrl != null && initialUrl.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          linkFn(initialUrl);
        }
      });
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _slowHintTimer?.cancel();
    super.dispose();
  }

  String _activeLiveSearchQuery = '';

  void linkFn(String input) {
    try {
      if (input.isEmpty) {
        throw UnsupportedURLError();
      }
      sourceProvider.getSource(input);
      setState(() {
        liveResults = {};
        liveSearching = false;
      });
      changeUserInput(input, true, false, updateUrlInput: true);
    } catch (e) {
      showError(e, context);
    }
  }

  Future<void> runLiveSearch(String query) async {
    _activeLiveSearchQuery = query;
    if (query.length < 3) {
      setState(() {
        liveResults = {};
        liveSearching = false;
      });
      return;
    }

    setState(() {
      liveSearching = true;
    });

    try {
      final settingsProvider = context.read<SettingsProvider>();

      final searchResult = await AppSearchService.searchAllSources(
        query,
        sourceProvider: sourceProvider,
        deselectedSources: settingsProvider.searchDeselected,
      );

      if (!mounted) return;
      if (_activeLiveSearchQuery != query) return;
      setState(() {
        liveResults = searchResult.results;
      });
    } catch (e) {
      // Ignore background search errors
    } finally {
      if (mounted && _activeLiveSearchQuery == query) {
        setState(() {
          liveSearching = false;
        });
      }
    }
  }

  void changeUserInput(
    String input,
    bool valid,
    bool isBuilding, {
    bool updateUrlInput = false,
    String? overrideSource,
  }) {
    userInput = input;
    if (!isBuilding) {
      setState(() {
        if (overrideSource != null) {
          pickedSourceOverride = overrideSource;
        }
        bool overrideChanged =
            pickedSourceOverride != previousPickedSourceOverride;
        previousPickedSourceOverride = pickedSourceOverride;
        if (updateUrlInput) {
          urlInputKey++;
        }
        var prevHost = pickedSource?.hosts.isNotEmpty == true
            ? pickedSource?.hosts.firstOrNull
            : null;
        var source = valid
            ? sourceProvider.getSource(
                userInput,
                overrideSource: pickedSourceOverride,
              )
            : null;
        if (pickedSource?.sourceIdentifier != source?.sourceIdentifier ||
            overrideChanged ||
            (prevHost != null && prevHost != source?.hosts.firstOrNull)) {
          final isEditingApp = widget.appId != null;
          final existingSettings = isEditingApp
              ? (context
                        .read<AppsProvider>()
                        .apps[widget.appId]
                        ?.app
                        .additionalSettings ??
                    {})
              : <String, dynamic>{};
          pickedSource = source;
          final inputSettings =
              pickedSource?.runOnAddAppInputChange(userInput) ?? {};
          final defaultSettings = source != null
              ? getDefaultValuesFromFormItems(
                  source.combinedAppSpecificSettingFormItems,
                )
              : <String, dynamic>{};
          additionalSettings = {
            ...defaultSettings,
            ...inputSettings,
            if (isEditingApp) ...existingSettings,
          };
          additionalSettingsValid =
              source == null ||
              _requiredFormFieldsFilled(source, additionalSettings);
          inferAppIdIfOptional = !isEditingApp;
        }

        // Trigger live search if not a valid direct URL
        if (pickedSource == null ||
            pickedSource.runtimeType.toString() == 'DirectAPKLink' ||
            pickedSource.runtimeType.toString() == 'HTML') {
          _searchDebounce?.cancel();
          _searchDebounce = Timer(const Duration(milliseconds: 600), () {
            if (mounted && userInput.isNotEmpty) {
              runLiveSearch(userInput);
            }
          });
        } else {
          _searchDebounce?.cancel();
          _activeLiveSearchQuery = '';
          liveResults = {};
          liveSearching = false;
        }
      });
    }
  }

  bool _requiredFormFieldsFilled(
    AppSource source,
    Map<String, dynamic> additionalSettings,
  ) {
    for (var row in source.combinedAppSpecificSettingFormItems) {
      for (var item in row) {
        if (item is GeneratedFormTextField && item.required) {
          final value = additionalSettings[item.key];
          if (value == null || value.toString().trim().isEmpty) {
            return false;
          }
        }
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    AppsProvider appsProvider = context.read<AppsProvider>();
    SettingsProvider settingsProvider = context.watch<SettingsProvider>();
    PlusSettingsProvider plusSettings = context.watch<PlusSettingsProvider>();
    NotificationsProvider notificationsProvider = context
        .read<NotificationsProvider>();

    bool doingSomething = gettingAppInfo || searching;

    Future<bool> getTrackOnlyConfirmationIfNeeded(
      bool userPickedTrackOnly, {
      bool ignoreHideSetting = false,
    }) async {
      // Captured once, up front — pickedSource can go null via changeUserInput()
      // while this dialog's await is pending, and its builder can re-run on
      // an ancestor rebuild in the meantime (same race class as addApp()'s).
      final sourceEnforcesTrackOnly = pickedSource!.enforceTrackOnly;
      var useTrackOnly = userPickedTrackOnly || sourceEnforcesTrackOnly;
      if (useTrackOnly &&
          (!settingsProvider.hideTrackOnlyWarning || ignoreHideSetting)) {
        // ignore: use_build_context_synchronously
        var values = await showDialog(
          context: context,
          builder: (BuildContext ctx) {
            return GeneratedFormModal(
              initValid: true,
              title: tr(
                'xIsTrackOnly',
                args: [sourceEnforcesTrackOnly ? tr('source') : tr('app')],
              ),
              items: [
                [GeneratedFormSwitch('hide', label: tr('dontShowAgain'))],
              ],
              message:
                  '${sourceEnforcesTrackOnly ? tr('appsFromSourceAreTrackOnly') : tr('youPickedTrackOnly')}\n\n${tr('trackOnlyAppDescription')}',
            );
          },
        );
        if (values != null) {
          settingsProvider.hideTrackOnlyWarning = values['hide'] == true;
        }
        return useTrackOnly && values != null;
      } else {
        return true;
      }
    }

    getReleaseDateAsVersionConfirmationIfNeeded(
      bool userPickedTrackOnly,
    ) async {
      return (!(additionalSettings['releaseDateAsVersion'] == true &&
          // ignore: use_build_context_synchronously
          await showDialog(
                context: context,
                builder: (BuildContext ctx) {
                  return GeneratedFormModal(
                    title: tr('releaseDateAsVersion'),
                    items: const [],
                    message: tr('releaseDateAsVersionExplanation'),
                  );
                },
              ) ==
              null));
    }

    addApp({bool resetUserInputAfter = false}) async {
      setState(() {
        gettingAppInfo = true;
        gettingAppInfoSlow = false;
      });
      _slowHintTimer?.cancel();
      _slowHintTimer = Timer(const Duration(seconds: 8), () {
        if (mounted && gettingAppInfo) {
          setState(() => gettingAppInfoSlow = true);
        }
      });
      try {
        var userPickedTrackOnly = additionalSettings['trackOnly'] == true;
        App? app;
        if ((await getTrackOnlyConfirmationIfNeeded(userPickedTrackOnly)) &&
            (await getReleaseDateAsVersionConfirmationIfNeeded(
              userPickedTrackOnly,
            ))) {
          // Re-read pickedSource here rather than trusting the value from
          // before the awaits above: the URL field stays editable while
          // those confirmation prompts are pending, and changeUserInput()
          // sets pickedSource back to null if the edited input no longer
          // resolves to a source (#231).
          final source = pickedSource;
          if (source == null) {
            return;
          }
          var trackOnly = source.enforceTrackOnly || userPickedTrackOnly;
          var addedWithoutCheck = false;
          try {
            app = await sourceProvider.getApp(
              source,
              userInput.trim(),
              additionalSettings,
              currentApp: widget.appId != null
                  ? appsProvider.apps[widget.appId]?.app
                  : null,
              trackOnlyOverride: trackOnly,
              sourceIsOverriden: pickedSourceOverride != null,
              inferAppIdIfOptional: inferAppIdIfOptional,
            );
          } catch (e) {
            // Only offer the fallback for unexpected failures (network issues,
            // source bugs); typed errors mean the source was reachable and the
            // user should see the real problem.
            final unexpected = e is! ObtainiumError || e.unexpected;
            if (!unexpected || !settingsProvider.allowAddingAppsWithoutCheck) {
              rethrow;
            }
            if (!context.mounted) return;
            final proceed = await showConfirmDialog(
              context,
              title: tr('addWithoutCheckQuestion'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('addWithoutCheckExplanation')),
                  const SizedBox(height: 8),
                  Text('$e'),
                ],
              ),
              confirmText: tr('addAnyway'),
              autofocusConfirm: settingsProvider.isTV,
            );
            if (!proceed) return;
            if (!context.mounted) return;
            app = sourceProvider.buildPlaceholderApp(
              source,
              userInput.trim(),
              additionalSettings,
              sourceIsOverriden: pickedSourceOverride != null,
            );
            addedWithoutCheck = true;
          }
          // Only download the APK here if you need to for the package ID
          if (!addedWithoutCheck &&
              isTempId(app) &&
              app.additionalSettings['trackOnly'] != true) {
            var apkUrl = await appsProvider.confirmAppFileUrl(
              app,
              mounted ? context : null,
              false,
            );
            if (apkUrl == null) {
              throw ObtainiumError(tr('cancelled'));
            }
            app.preferredApkIndex = app.apkUrls
                .map((e) => e.value)
                .toList()
                .indexOf(apkUrl.value);
            // ignore: use_build_context_synchronously
            var downloadedArtifact = await appsProvider.downloadApp(
              app,
              globalNavigatorKey.currentContext,
              notificationsProvider: notificationsProvider,
            );
            DownloadedApk? downloadedFile;
            DownloadedDir? downloadedDir;
            if (downloadedArtifact is DownloadedApk) {
              downloadedFile = downloadedArtifact;
            } else if (downloadedArtifact is DownloadedDir) {
              downloadedDir = downloadedArtifact;
            }
            app.id = URLValidator.sanitizeAppId(
              downloadedFile?.appId ?? downloadedDir?.appId ?? app.id,
            );
          }
          if ((widget.appId == null || widget.appId != app.id) &&
              appsProvider.apps.containsKey(app.id)) {
            throw ObtainiumError(tr('appAlreadyAdded'));
          }
          if (widget.appId != null && widget.appId != app.id) {
            await appsProvider.removeApps([widget.appId!]);
          }
          if (!addedWithoutCheck &&
              (app.additionalSettings['trackOnly'] == true ||
                  app.additionalSettings['versionDetection'] != true)) {
            app.installedVersion = app.latestVersion;
          } else if (widget.appId != null) {
            final oldApp = appsProvider.apps[widget.appId]?.app;
            if (oldApp?.installedVersion != null) {
              app.installedVersion = oldApp!.installedVersion;
            }
          }
          app.categories = pickedCategories;
          app.tags = pickedTags;
          await appsProvider.saveApps([app], onlyIfExists: false);
        }
        if (app != null) {
          AppHaptics.selectionClick();
          final homeState = globalNavigatorKey.currentContext
              ?.findAncestorStateOfType<HomePageState>();
          homeState?.switchToPage(0);
          // Close Add/Edit App route or sheet so the user lands back on home/app page
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
          if (widget.appId == null) {
            showDraggableModalBottomSheet(
              context: globalNavigatorKey.currentContext ?? context,
              builder: (context, controller) => AppPage(
                appId: app!.id,
                isModal: true,
                scrollController: controller,
              ),
            );
          }
        }
      } catch (e) {
        if (context.mounted) showError(e, context);
      } finally {
        _slowHintTimer?.cancel();
        _slowHintTimer = null;
        if (mounted) {
          setState(() {
            gettingAppInfo = false;
            gettingAppInfoSlow = false;
            if (resetUserInputAfter) {
              changeUserInput('', false, true);
            }
          });
        }
      }
    }

    Widget getUrlInputRow() => Row(
      children: [
        Expanded(
          child: GeneratedForm(
            key: Key(urlInputKey.toString()),
            items: [
              [
                GeneratedFormTextField(
                  'appSourceURL',
                  label: tr('appSourceURL'),
                  value: userInput,
                  additionalValidators: [
                    (value) {
                      try {
                        sourceProvider
                            .getSource(
                              value ?? '',
                              overrideSource: pickedSourceOverride,
                            )
                            .standardizeUrl(value ?? '');
                      } catch (e) {
                        return e is String
                            ? e
                            : e is ObtainiumError
                            ? e.toString()
                            : tr('error');
                      }
                      return null;
                    },
                  ],
                ),
              ],
            ],
            onValueChanges: (values, valid, isBuilding) {
              changeUserInput(values['appSourceURL']!, valid, isBuilding);
            },
          ),
        ),
        const SizedBox(width: 16),
        gettingAppInfo
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Center(
                    child: ExpressiveCircularProgressIndicator(strokeWidth: 3),
                  ),
                  if (gettingAppInfoSlow) ...[
                    const SizedBox(height: 6),
                    Text(
                      tr('pleaseWait'),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              )
            : ScaleTouchWrapper(
                hapticOnPressDown:
                    !(doingSomething ||
                        pickedSource == null ||
                        (pickedSource!
                                .combinedAppSpecificSettingFormItems
                                .isNotEmpty &&
                            !additionalSettingsValid)),
                scaleDownFactor: 0.94,
                child: AppFilledButton.icon(
                  onPressed:
                      doingSomething ||
                          pickedSource == null ||
                          (pickedSource!
                                  .combinedAppSpecificSettingFormItems
                                  .isNotEmpty &&
                              !additionalSettingsValid)
                      ? null
                      : () {
                          AppHaptics.selectionClick();
                          addApp();
                        },
                  icon: Icon(
                    widget.appId != null
                        ? Icons.save_rounded
                        : Icons.add_rounded,
                    size: 18,
                  ),
                  label: Text(widget.appId != null ? tr('save') : tr('add')),
                ),
              ),
      ],
    );

    runSearch({bool filtered = true}) async {
      setState(() {
        searching = true;
      });
      var sourceStrings = <String, List<String>>{};
      sourceProvider.sources.where((e) => e.canSearch).forEach((s) {
        sourceStrings[s.name] = [s.name];
      });
      try {
        var searchSources =
            await showDialog<List<String>?>(
              context: context,
              builder: (BuildContext ctx) {
                return SelectionModal(
                  title: tr('selectX', args: [tr('sources').toLowerCase()]),
                  entries: sourceStrings,
                  selectedByDefault: true,
                  onlyOneSelectionAllowed: false,
                  titlesAreLinks: false,
                  deselectThese: settingsProvider.searchDeselected,
                );
              },
            ) ??
            [];
        if (searchSources.isNotEmpty) {
          settingsProvider.searchDeselected = sourceStrings.keys
              .where((s) => !searchSources.contains(s))
              .toList();
          List<MapEntry<String, Map<String, List<String>>>?>
          results = (await Future.wait(
            sourceProvider.sources
                .where((e) => searchSources.contains(e.name))
                .map((e) async {
                  try {
                    Map<String, dynamic>? querySettings = {};
                    if (e.includeAdditionalOptsInMainSearch) {
                      querySettings = await showDialog<Map<String, dynamic>?>(
                        context: context,
                        builder: (BuildContext ctx) {
                          return GeneratedFormModal(
                            title: tr('searchX', args: [e.name]),
                            items: [
                              ...e.searchQuerySettingFormItems.map((e) => [e]),
                              [
                                GeneratedFormTextField(
                                  'url',
                                  label: e.hosts.isNotEmpty
                                      ? tr('overrideSource')
                                      : tr('urlLabel'),
                                  autoCompleteOptions: [
                                    ...(e.hosts.isNotEmpty ? [e.hosts[0]] : []),
                                    ...appsProvider.apps.values
                                        .where(
                                          (a) =>
                                              sourceProvider
                                                  .getSource(
                                                    a.app.url,
                                                    overrideSource:
                                                        a.app.overrideSource,
                                                  )
                                                  .runtimeType ==
                                              e.runtimeType,
                                        )
                                        .map((a) {
                                          var uri = Uri.parse(a.app.url);
                                          return '${uri.origin}${uri.path}';
                                        }),
                                  ],
                                  value: e.hosts.isNotEmpty ? e.hosts[0] : '',
                                  required: true,
                                ),
                              ],
                            ],
                          );
                        },
                      );
                      if (querySettings == null) {
                        return null;
                      }
                    }
                    return MapEntry(
                      e.runtimeType.toString(),
                      await e
                          .search(searchQuery, querySettings: querySettings)
                          .timeout(const Duration(seconds: 20)),
                    );
                  } catch (err) {
                    if (err is TimeoutException) {
                      // Drop just this slow source instead of failing the
                      // whole multi-source search.
                      return null;
                    } else if (err is! CredsNeededError) {
                      rethrow;
                    } else {
                      err.unexpected = true;
                      if (context.mounted) showError(err, context);
                      return null;
                    }
                  }
                }),
          )).where((a) => a != null).toList();

          if (!mounted) return;

          // Interleave results instead of simple reduce
          Map<String, MapEntry<String, List<String>>> res = {};
          var si = 0;
          var done = false;
          while (!done) {
            done = true;
            for (var r in results) {
              var sourceName = r!.key;
              if (r.value.length > si) {
                done = false;
                var singleRes = r.value.entries.elementAt(si);
                res[singleRes.key] = MapEntry(sourceName, singleRes.value);
              }
            }
            si++;
          }
          if (res.isEmpty) {
            throw ObtainiumError(tr('noResults'));
          }
          if (!context.mounted) return;
          List<String>? selectedUrls = res.isEmpty
              ? []
              : await showDialog<List<String>?>(
                  context: context,
                  builder: (BuildContext ctx) {
                    return SelectionModal(
                      entries: res.map((k, v) => MapEntry(k, v.value)),
                      selectedByDefault: false,
                      onlyOneSelectionAllowed: true,
                      showPickDifferentSources: true,
                    );
                  },
                );
          if (selectedUrls != null &&
              selectedUrls.length == 1 &&
              selectedUrls[0] == SelectionModal.pickSourcesSentinel) {
            if (mounted) await runSearch();
            return;
          }
          if (selectedUrls != null && selectedUrls.isNotEmpty) {
            var sourceName = res[selectedUrls[0]]?.key;
            changeUserInput(
              selectedUrls[0],
              true,
              false,
              updateUrlInput: true,
              overrideSource: sourceName,
            );
          }
        }
      } catch (e) {
        if (context.mounted) showError(e, context);
      } finally {
        if (mounted) {
          setState(() {
            searching = false;
          });
        }
      }
    }

    Widget getHTMLSourceOverrideDropdown() => Column(
      children: [
        Row(
          children: [
            Expanded(
              child: GeneratedForm(
                items: [
                  [
                    GeneratedFormDropdown(
                      'overrideSource',
                      value: pickedSourceOverride ?? '',
                      [
                        MapEntry('', tr('none')),
                        ...sourceProvider.sources
                            .where(
                              (s) =>
                                  s.allowOverride ||
                                  (pickedSource != null &&
                                      pickedSource.runtimeType ==
                                          s.runtimeType),
                            )
                            .map(
                              (s) => MapEntry(s.runtimeType.toString(), s.name),
                            ),
                      ],
                      label: tr('overrideSource'),
                    ),
                  ],
                ],
                onValueChanges: (values, valid, isBuilding) {
                  fn() {
                    pickedSourceOverride =
                        (values['overrideSource'] == null ||
                            values['overrideSource'] == '')
                        ? null
                        : values['overrideSource'];
                  }

                  if (!isBuilding) {
                    setState(() {
                      fn();
                    });
                  } else {
                    fn();
                  }
                  changeUserInput(userInput, valid, isBuilding);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );

    bool shouldShowSearchBar() =>
        !plusSettings.plusEnableModernAddAppPage &&
        sourceProvider.sources.where((e) => e.canSearch).isNotEmpty &&
        pickedSource == null &&
        userInput.isEmpty;

    Widget getSearchBarRow() => Row(
      children: [
        Expanded(
          child: GeneratedForm(
            items: [
              [
                GeneratedFormTextField(
                  'searchSomeSources',
                  label: tr('searchSomeSourcesLabel'),
                  required: false,
                ),
              ],
            ],
            onValueChanges: (values, valid, isBuilding) {
              if (values.isNotEmpty && valid && !isBuilding) {
                setState(() {
                  searchQuery = values['searchSomeSources']!.trim();
                });
              }
            },
          ),
        ),
        const SizedBox(width: 16),
        searching
            ? const ExpressiveCircularProgressIndicator()
            : ScaleTouchWrapper(
                hapticOnPressDown: searchQuery.isNotEmpty && !doingSomething,
                scaleDownFactor: 0.94,
                child: AppFilledButton(
                  onPressed: searchQuery.isEmpty || doingSomething
                      ? null
                      : () {
                          AppHaptics.selectionClick();
                          runSearch();
                        },
                  child: Text(tr('search')),
                ),
              ),
      ],
    );

    Widget getAdditionalOptsCol() {
      final baseRadius = plusSettings.plusOverrideIndividualCornerRadius
          ? plusSettings.plusHomeCornerRadius
          : plusSettings.plusGlobalCornerRadius;
      final cardRadius = CardMetrics.card(baseRadius);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          CategoryEditorSelector(
            alignment: WrapAlignment.start,
            preselected: pickedCategories.toSet(),
            onSelected: (categories) {
              pickedCategories = categories;
            },
          ),
          if (plusSettings.plusEnableTags) ...[
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.start,
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...pickedTags.map(
                  (tag) => Chip(
                    label: Text(
                      tag,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSecondaryContainer,
                      ),
                    ),
                    avatar: Icon(
                      Icons.label_rounded,
                      size: 14,
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.secondaryContainer.withValues(alpha: 0.5),
                    side: BorderSide(
                      color: Theme.of(
                        context,
                      ).colorScheme.secondary.withValues(alpha: 0.25),
                      width: 0.8,
                    ),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 0,
                    ),
                    visualDensity: VisualDensity.compact,
                    deleteIcon: const Icon(Icons.close_rounded, size: 14),
                    onDeleted: () {
                      setState(() {
                        pickedTags.remove(tag);
                      });
                    },
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: Text(tr('editTags')),
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    final appsProvider = context.read<AppsProvider>();
                    final allTags = getAllTagsFromApps(
                      appsProvider.apps.entries.toList(),
                    );
                    final result = await showTagEditor(
                      context: context,
                      currentTags: pickedTags,
                      allTags: allTags,
                    );
                    if (result != null) {
                      setState(() {
                        pickedTags = result;
                      });
                    }
                  },
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(cardRadius),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant.withValues(
                  alpha: Theme.of(context).brightness == Brightness.dark
                      ? 0.35
                      : 0.65,
                ),
                width: 1.0,
              ),
            ),
            child: Theme(
              data: Theme.of(
                context,
              ).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const PageStorageKey<String>('add_app_advanced'),
                onExpansionChanged: (expanded) {
                  AppHaptics.selectionClick();
                },
                expansionAnimationStyle: AnimationStyle(
                  curve: Easing.emphasizedDecelerate,
                  reverseCurve: Easing.emphasizedAccelerate,
                  duration: const Duration(milliseconds: 320),
                ),
                shape: const Border(),
                collapsedShape: const Border(),
                leading: Icon(
                  Icons.tune_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(
                  tr('advancedOptions'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  tr(
                    'additionalOptsFor',
                    args: [pickedSource?.name ?? tr('source')],
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  PageStorage(
                    bucket: PageStorageBucket(),
                    child: Column(
                      children: [
                        () {
                          var formItems =
                              pickedSource!.combinedAppSpecificSettingFormItems;
                          if (settingsProvider.includePrereleasesByDefault ||
                              settingsProvider.shizukuPretendToBeGooglePlay) {
                            for (var row in formItems) {
                              for (var item in row) {
                                if (item.key == 'includePrereleases' &&
                                    settingsProvider
                                        .includePrereleasesByDefault) {
                                  item.value = true;
                                }
                                if (item.key ==
                                        'shizukuPretendToBeGooglePlay' &&
                                    settingsProvider
                                        .shizukuPretendToBeGooglePlay &&
                                    !(pickedSource is SamsungGalaxyStore &&
                                        additionalSettings['shizukuPretendToBeGalaxyStore'] ==
                                            true)) {
                                  item.value = true;
                                }
                              }
                            }
                          }
                          return GeneratedForm(
                            tileMode: true,
                            key: Key(
                              '${pickedSource.runtimeType.toString()}-${pickedSource?.hostChanged.toString()}-${pickedSource?.hostIdenticalDespiteAnyChange.toString()}',
                            ),
                            items: [
                              ...formItems,
                              ...(pickedSourceOverride != null
                                  ? pickedSource!.sourceConfigSettingFormItems
                                        .map((e) => [e])
                                  : []),
                            ],
                            onValueChanges: (values, valid, isBuilding) {
                              if (!isBuilding) {
                                setState(() {
                                  additionalSettings = values;
                                  additionalSettingsValid = valid;
                                });
                              } else {
                                additionalSettings = values;
                                additionalSettingsValid = valid;
                              }
                            },
                          );
                        }(),
                        if (pickedSource != null &&
                            pickedSource!.appIdInferIsOptional) ...[
                          const SizedBox(height: 8),
                          GeneratedForm(
                            tileMode: true,
                            key: const Key('inferAppIdIfOptional'),
                            items: [
                              [
                                GeneratedFormSwitch(
                                  'inferAppIdIfOptional',
                                  label: tr('tryInferAppIdFromCode'),
                                  value: inferAppIdIfOptional,
                                ),
                              ],
                            ],
                            onValueChanges: (values, valid, isBuilding) {
                              if (!isBuilding) {
                                setState(() {
                                  inferAppIdIfOptional =
                                      values['inferAppIdIfOptional'];
                                });
                              }
                            },
                          ),
                        ],
                        if (pickedSource != null &&
                            pickedSource!.enforceTrackOnly) ...[
                          const SizedBox(height: 8),
                          GeneratedForm(
                            tileMode: true,
                            key: Key(
                              '${pickedSource.runtimeType.toString()}-${pickedSource?.hostChanged.toString()}-${pickedSource?.hostIdenticalDespiteAnyChange.toString()}-appId',
                            ),
                            items: [
                              [
                                GeneratedFormTextField(
                                  'appId',
                                  label: '${tr('appId')} - ${tr('custom')}',
                                  required: false,
                                  additionalValidators: [
                                    (value) {
                                      if (value == null || value.isEmpty) {
                                        return null;
                                      }
                                      final isValid = RegExp(
                                        r'^([A-Za-z]{1}[A-Za-z\d_]*\.)+[A-Za-z][A-Za-z\d_]*$',
                                      ).hasMatch(value);
                                      if (!isValid) {
                                        return tr('invalidInput');
                                      }
                                      return null;
                                    },
                                  ],
                                ),
                              ],
                            ],
                            onValueChanges: (values, valid, isBuilding) {
                              if (!isBuilding) {
                                setState(() {
                                  additionalSettings['appId'] = values['appId'];
                                });
                              }
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ].withOwnPageStorage(),
              ),
            ),
          ),
        ],
      );
    }

    Widget getSourcesListWidget() {
      final colorScheme = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: Icon(
                Icons.hub_outlined,
                size: 16,
                color: colorScheme.primary,
              ),
              label: Text(tr('supportedSources')),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (context) {
                    return GeneratedFormModal(
                      singleNullReturnButton: tr('ok'),
                      title: tr('supportedSources'),
                      items: const [],
                      additionalWidgets: [
                        ...sourceProvider.sources.map(
                          (e) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: ScaleTouchWrapper(
                              hapticOnPressDown: e.hosts.isNotEmpty,
                              scaleDownFactor: 0.95,
                              child: InkWell(
                                onTap: e.hosts.isNotEmpty
                                    ? () {
                                        launchUrlString(
                                          'https://${e.hosts[0]}',
                                          mode: LaunchMode.externalApplication,
                                        );
                                      }
                                    : null,
                                child: Text(
                                  '${e.name}${e.enforceTrackOnly ? ' ${tr('trackOnlyInBrackets')}' : ''}${e.canSearch ? ' ${tr('searchableInBrackets')}' : ''}',
                                  style: TextStyle(
                                    decoration: e.hosts.isNotEmpty
                                        ? TextDecoration.underline
                                        : TextDecoration.none,
                                    color: e.hosts.isNotEmpty
                                        ? colorScheme.primary
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '${tr('note')}:',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr('selfHostedNote', args: [tr('overrideSource')]),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
            ActionChip(
              avatar: Icon(
                Icons.language_rounded,
                size: 16,
                color: colorScheme.secondary,
              ),
              label: Text(tr('crowdsourcedConfigsShort')),
              onPressed: () {
                launchUrlString(
                  'https://apps.obtainium.page/',
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          ],
        ),
      );
    }

    Widget _buildAppPreview() {
      if (pickedSource == null || userInput.isEmpty)
        return const SizedBox.shrink();
      final colorScheme = Theme.of(context).colorScheme;
      final plusSettings = context.watch<PlusSettingsProvider>();
      if (!plusSettings.plusEnableModernAddAppPage)
        return const SizedBox.shrink();

      final radius = plusSettings.plusGlobalCornerRadius;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0),
        child: Material(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(radius),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer.withValues(
                          alpha: 0.3,
                        ),
                        borderRadius: BorderRadius.circular(radius * 0.6),
                      ),
                      child: Icon(
                        Icons.get_app_rounded,
                        color: colorScheme.primary,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('appPreview'),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          Text(
                            pickedSource?.name ?? tr('unknown'),
                            style: Theme.of(context).textTheme.titleLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            userInput,
                            style: Theme.of(context).textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (pickedSource!.enforceTrackOnly) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(radius * 0.4),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            tr('trackOnlyAppDescription'),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colorScheme.error),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    Widget _buildLiveResults() {
      if (!liveSearching && liveResults.isEmpty) return const SizedBox.shrink();

      final colorScheme = Theme.of(context).colorScheme;
      final plusSettings = context.watch<PlusSettingsProvider>();
      final resultRadius = (plusSettings.plusGlobalCornerRadius * 0.6).clamp(
        8.0,
        20.0,
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4.0),
            child: Row(
              children: [
                Text(
                  tr('searchSuggestions'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (liveSearching) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: ExpressiveCircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (liveSearching && liveResults.isEmpty)
            const AppTileSkeleton(isGrid: false)
          else
            ...liveResults.entries.take(5).map((entry) {
              final url = entry.key;
              final name = entry.value.value.isNotEmpty
                  ? entry.value.value[0]
                  : '';
              final sourceName = entry.value.key;

              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  child: Material(
                    color: colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.3,
                    ),
                    borderRadius: BorderRadius.circular(resultRadius),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(resultRadius),
                      onTap: () {
                        AppHaptics.selectionClick();
                        linkFn(url);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12.0),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: colorScheme.primaryContainer,
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    sourceName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: colorScheme.secondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 14,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
        ],
      );
    }

    final showDiscover =
        !widget.isModal &&
        plusSettings.plusEnableDiscover &&
        pickedSource == null &&
        userInput.isEmpty;

    final formScrollView = CustomScrollView(
      key: const PageStorageKey<String>('add_app_form_scroll'),
      controller: widget.scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: widget.isModal
          ? const ClampingScrollPhysics()
          : const AlwaysScrollableScrollPhysics(),
      shrinkWrap: true,
      slivers: <Widget>[
        if (widget.isModal)
          SliverToBoxAdapter(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // No DragHandle here: every modal caller opens this through
                // showDraggableModalBottomSheet, which already draws one.
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Text(
                        widget.appId != null ? tr('editApp') : tr('addApp'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      AppIconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.of(context).pop(),
                        visualDensity: VisualDensity.compact,
                        tooltip: tr('close'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          CustomAppBar(
            title: tr('addApp'),
            actions: [
              AppIconButton(
                icon: const Icon(Icons.import_export_rounded),
                tooltip: tr('importExport'),
                onPressed: () {
                  AppHaptics.selectionClick();
                  pushRoute(context, const ImportExportPage());
                },
              ),
            ],
          ),
        SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    getUrlInputRow(),
                    const SizedBox(height: 16),
                    if (pickedSource != null) getHTMLSourceOverrideDropdown(),
                    _buildLiveResults(),
                    _buildAppPreview(),
                    if (shouldShowSearchBar()) getSearchBarRow(),
                    if (pickedSource != null)
                      FutureBuilder(
                        builder: (ctx, val) {
                          return val.data != null && val.data!.isNotEmpty
                              ? Text(
                                  val.data!,
                                  style: Theme.of(context).textTheme.bodySmall,
                                )
                              : const SizedBox();
                        },
                        future: pickedSource?.getSourceNote(),
                      ),
                    if (pickedSource != null) getAdditionalOptsCol(),
                    if (pickedSource == null && !showDiscover)
                      getSourcesListWidget(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final scaffold = Scaffold(
      backgroundColor: widget.isModal
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      body: showDiscover
          ? Column(
              children: [
                Flexible(child: formScrollView),
                Expanded(
                  child: DiscoverPage(
                    showAppBar: false,
                    showSearchBar: false,
                    onAppSelected: (url) => linkFn(url),
                  ),
                ),
              ],
            )
          : formScrollView,
    );

    if (widget.isModal) {
      final radius = plusSettings.plusOverrideIndividualCornerRadius
          ? plusSettings.plusHomeCornerRadius
          : plusSettings.plusGlobalCornerRadius;

      final sheetRadius = radius.clamp(20.0, 48.0);
      return ClipRRect(
        borderRadius: BorderRadius.vertical(top: Radius.circular(sheetRadius)),
        child: ConditionalBlur(
          enabled: plusSettings.plusEnableGlassmorphism,
          sigma: AppConstants.glassBlurSigma,
          child: Container(
            decoration: BoxDecoration(
              color: plusSettings.plusEnableGlassmorphism
                  ? Theme.of(context).colorScheme.surface.withValues(
                      alpha: AppConstants.glassSurfaceAlpha,
                    )
                  : Theme.of(context).colorScheme.surfaceContainerLow,
              border: Border(
                top: BorderSide(
                  color: plusSettings.plusEnableGlassmorphism
                      ? Theme.of(context).colorScheme.onSurface.withValues(
                          alpha: AppConstants.glassBorderAlpha,
                        )
                      : Theme.of(context).colorScheme.outlineVariant.withValues(
                          alpha: Theme.of(context).brightness == Brightness.dark
                              ? 0.35
                              : 0.65,
                        ),
                ),
              ),
            ),
            child: scaffold,
          ),
        ),
      );
    }

    return scaffold;
  }
}

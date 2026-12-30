import 'dart:async';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:flutter/services.dart';
import 'package:obtainium/components/tag_editor.dart';
import 'package:obtainium/components/generated_form_renderer.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/utils/locale_utils.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/components/apps/update_health_note.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/providers/notifications_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/components/category_editor_selector.dart';
import 'package:obtainium/services/app_update_service.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/components/apps/app_version_history.dart';
import 'package:obtainium/components/apps/app_changelog.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:share_plus/share_plus.dart';
import 'package:provider/provider.dart';
import 'package:android_intent_plus/android_intent.dart';
import 'package:android_package_manager/android_package_manager.dart'
    hide LaunchMode;
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/components/app_icon_shimmer.dart';
import 'package:obtainium/components/apps/app_variants_sheet.dart';
import 'package:obtainium/components/apps/app_description_card.dart';
import 'package:obtainium/services/app_variant_service.dart';
import 'package:obtainium/utils/page_storage_utils.dart';

/// Whether opening the detail page should resolve the selected APK's size.
///
/// The probe makes network requests, so it must follow the same
/// "check for updates on opening an app detail page" setting as the update
/// check itself.
bool shouldProbeDownloadSize({
  required bool checkUpdateOnDetailPage,
  required bool hasDownload,
  required bool updating,
  required bool areDownloadsRunning,
}) =>
    checkUpdateOnDetailPage &&
    !hasDownload &&
    !updating &&
    !areDownloadsRunning;

class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    required this.appId,
    this.showOppositeOfPreferredView = false,
    this.isModal = false,
    this.scrollController,
  });

  final String appId;
  final bool showOppositeOfPreferredView;
  final bool isModal;
  final ScrollController? scrollController;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  Future<void>? _iconFetch;
  String? _iconFetchId;

  /// One icon fetch per app id, not one per build.
  Future<void> _iconFuture(AppsProvider provider, String? id) {
    if (_iconFetch == null || _iconFetchId != id) {
      _iconFetchId = id;
      _iconFetch = provider.updateAppIcon(id);
    }
    return _iconFetch!;
  }

  /// Built on first use: most users never show the web page, and creating
  /// a WebView (and loading the app's page) on every open is costly.
  WebViewController? _webViewControllerInstance;
  WebViewController get _webViewController =>
      _webViewControllerInstance ??= _createWebViewController();
  bool _wasWebViewOpened = false;
  AppInMemory? prevApp;
  bool updating = false;
  bool _hasAutoCheckedVariants = false;

  Future<List<Map<String, String>>> _getInstalledStores() async {
    final stores = [
      {
        'name': 'Google Play Store',
        'package': 'com.android.vending',
        'scheme': 'market://details?id=',
      },
      {
        'name': 'Galaxy Store',
        'package': 'com.sec.android.app.samsungapps',
        'scheme': 'samsungapps://ProductDetail/',
      },
      {
        'name': 'Aurora Store',
        'package': 'com.aurora.store',
        'scheme': 'market://details?id=',
      },
      {
        'name': 'F-Droid',
        'package': 'org.fdroid.fdroid',
        'scheme': 'market://details?id=',
      },
      {
        'name': 'Droidify',
        'package': 'com.looker.droidify',
        'scheme': 'market://details?id=',
      },
    ];
    final List<Map<String, String>> installed = [];
    for (final store in stores) {
      try {
        await pm.getPackageInfo(
          packageName: store['package']!,
          flags: PackageInfoFlags({}),
        );
        installed.add(store);
      } catch (_) {}
    }
    return installed;
  }

  Future<void> _openInStore(
    String storePackage,
    String storeScheme,
    String appId,
  ) async {
    final intent = AndroidIntent(
      action: 'android.intent.action.VIEW',
      data: '$storeScheme$appId',
      package: storePackage,
    );
    try {
      await intent.launch();
    } catch (e) {
      if (storePackage == 'com.sec.android.app.samsungapps') {
        try {
          await launchUrlString(
            'https://apps.samsung.com/appquery/appDetail.as?appId=$appId',
          );
          return;
        } catch (_) {}
      }
      // Fallback
      final fallback = AndroidIntent(
        action: 'android.intent.action.VIEW',
        data: 'market://details?id=$appId',
      );
      try {
        await fallback.launch();
      } catch (_) {
        launchUrlString('https://play.google.com/store/apps/details?id=$appId');
      }
    }
  }

  void _showStoreChooser(BuildContext context, String appId) async {
    final installed = await _getInstalledStores();
    if (installed.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No supported stores found (Aurora Store, F-Droid, or Droidify)',
            ),
          ),
        );
      }
      return;
    }

    if (context.mounted) {
      final plusSettings = context.read<PlusSettingsProvider>();
      showDialog(
        context: context,
        builder: (ctx) => GlassDialog(
          title: tr('openInStore'),
          icon: Icons.storefront_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...installed.map(
                (store) => ListTile(
                  leading: const Icon(Icons.open_in_new),
                  title: Text(
                    store['name']!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    store['package']!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing:
                      plusSettings.plusDefaultStorePackage == store['package']
                      ? Chip(
                          label: Text(
                            tr('storeDefault'),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          avatar: Icon(
                            Icons.star_rounded,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primaryContainer.withValues(alpha: 0.6),
                          side: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.3),
                            width: 0.8,
                          ),
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          visualDensity: VisualDensity.compact,
                        )
                      : TextButton(
                          onPressed: () {
                            AppHaptics.selectionClick();
                            plusSettings.plusDefaultStorePackage =
                                store['package'];
                            plusSettings.plusDefaultStoreName = store['name'];
                            Navigator.pop(ctx);
                            _showStoreChooser(context, appId);
                          },
                          child: Text(tr('storeSetDefault')),
                        ),
                  onTap: () {
                    AppHaptics.selectionClick();
                    Navigator.pop(ctx);
                    _openInStore(store['package']!, store['scheme']!, appId);
                  },
                ),
              ),
              if (plusSettings.plusDefaultStorePackage != null)
                ListTile(
                  leading: const Icon(Icons.clear),
                  title: Text(tr('storeClearDefault')),
                  onTap: () {
                    AppHaptics.selectionClick();
                    plusSettings.plusDefaultStorePackage = null;
                    plusSettings.plusDefaultStoreName = null;
                    Navigator.pop(ctx);
                    _showStoreChooser(context, appId);
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('close')),
            ),
          ],
        ),
      );
    }
  }

  Widget buildRepoRenameWarning({
    required AppInMemory? app,
    required AppsProvider appsProvider,
    required Future<void> Function(String id) onUpdate,
  }) {
    if (app?.app.hasPendingRepoRename != true) {
      return const SizedBox.shrink();
    }
    var appValue = app!;
    var pendingUrl = appValue.app.pendingRepoRenameUrl!;
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        Material(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(16),
              bottom: Radius.circular(4),
            ),
          ),
          color: colorScheme.surfaceContainer,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 24,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('repoRenamed'),
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          tr('repoRenamedExplanation'),
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Material(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(4)),
          ),
          color: colorScheme.surfaceContainer,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    Icons.link_rounded,
                    size: 24,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('newUrl'),
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          pendingUrl,
                          style: textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Material(
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(4),
              bottom: Radius.circular(16),
            ),
          ),
          color: colorScheme.surfaceContainer,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                // Min tap target has a height of 48dp
                vertical: 10 - 4,
              ),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: AppOutlinedButton(
                      style: ButtonStyle(
                        backgroundColor: WidgetStateProperty.fromMap({
                          WidgetState.disabled: colorScheme.onSurface
                              .withValues(alpha: 0.10),
                          WidgetState.any: Colors.transparent,
                        }),
                        side: WidgetStatePropertyAll(
                          BorderSide(
                            width: 1,
                            strokeAlign: BorderSide.strokeAlignInside,
                            color: colorScheme.outlineVariant,
                          ),
                        ),
                        elevation: WidgetStatePropertyAll(0),
                        overlayColor: WidgetStateProperty.fromMap({
                          WidgetState.disabled: colorScheme.onSurfaceVariant
                              .withValues(alpha: 0),
                          WidgetState.pressed: colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.10),
                          WidgetState.focused: colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.10),
                          WidgetState.hovered: colorScheme.onSurfaceVariant
                              .withValues(alpha: 0.08),
                          WidgetState.any: colorScheme.onSurfaceVariant
                              .withValues(alpha: 0),
                        }),
                        foregroundColor: WidgetStateProperty.fromMap({
                          WidgetState.disabled: colorScheme.onSurface
                              .withValues(alpha: 0.38),
                          WidgetState.any: colorScheme.onSurfaceVariant,
                        }),
                        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
                      ),
                      onPressed: () async {
                        await appsProvider.updatePendingRepoRename(
                          appValue.app.id,
                          null,
                        );
                      },
                      child: Text(tr('dismiss')),
                    ),
                  ),
                  Expanded(
                    child: AppFilledButton.tonal(
                      style: ButtonStyle(
                        elevation: WidgetStatePropertyAll(0),
                        textStyle: WidgetStatePropertyAll(
                          textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      onPressed: () async {
                        await appsProvider.acceptRepoRename(
                          appValue.app.id,
                          pendingUrl,
                        );
                        if (mounted) {
                          onUpdate(appValue.app.id);
                        }
                      },
                      child: Text(tr('updateUrl')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  WebViewController _createWebViewController() {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame == true) {
              showError(
                ObtainiumError(error.description, unexpected: true),
                context,
              );
            }
          },
          onNavigationRequest: (NavigationRequest request) =>
              !(request.url.startsWith("http://") ||
                  request.url.startsWith("https://") ||
                  request.url.startsWith("ftp://") ||
                  request.url.startsWith("ftps://"))
              ? NavigationDecision.prevent
              : NavigationDecision.navigate,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    var appsProvider = context.watch<AppsProvider>();
    var plusSettings = context.watch<PlusSettingsProvider>();
    var viewSettings = context.watch<ViewSettingsProvider>();
    var updateSettings = context.watch<UpdateSettingsProvider>();
    final shapes = AppShapes.of(context);
    final cardRadius = plusSettings.plusOverrideIndividualCornerRadius
        ? plusSettings.plusHomeCornerRadius
        : plusSettings.plusGlobalCornerRadius;
    var showAppWebpageFinal =
        (viewSettings.showAppWebpage && !widget.showOppositeOfPreferredView) ||
        (!viewSettings.showAppWebpage && widget.showOppositeOfPreferredView);
    getUpdate(String id, {bool resetVersion = false}) async {
      try {
        if (mounted)
          setState(() {
            updating = true;
          });
        await appsProvider.checkUpdate(id);
        if (resetVersion) {
          appsProvider.apps[id]?.app.additionalSettings['versionDetection'] =
              true;
          final targetApp = appsProvider.apps[id];
          if (targetApp != null) {
            if (targetApp.app.installedVersion != null) {
              targetApp.app.installedVersion = targetApp.app.latestVersion;
            }
            appsProvider.saveApps([targetApp.app]);
          }
        }
      } catch (err) {
        if (err is RepositoryRenamedError && context.mounted) {
          await appsProvider.updatePendingRepoRename(id, err.newUrl);
        } else if (context.mounted) {
          showError(err, context);
        }
      } finally {
        if (mounted)
          setState(() {
            updating = false;
          });
      }
    }

    bool areDownloadsRunning = appsProvider.areDownloadsRunning();

    var sourceProvider = SourceProvider();
    AppInMemory? app = appsProvider.apps[widget.appId]?.deepCopy();
    var source = app != null
        ? sourceProvider.getSource(
            app.app.url,
            overrideSource: app.app.overrideSource,
          )
        : null;
    if (!areDownloadsRunning &&
        prevApp == null &&
        app != null &&
        updateSettings.checkUpdateOnDetailPage) {
      prevApp = app;
      // Not during build: the check notifies AppsProvider and sets state.
      final id = app.app.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) getUpdate(id);
      });
    }

    if (app != null &&
        app.app.installedVersion == null &&
        !_hasAutoCheckedVariants) {
      _hasAutoCheckedVariants = true;
      final targetAppId = app.app.id;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          final variants = await AppVariantService.findAllInstalledVariants(
            pm,
            targetAppId,
            url: app.app.url,
            name: app.name,
            apkUrls: app.app.apkUrls.map((e) => e.value).toList(),
          );
          if (variants.isNotEmpty && mounted) {
            final appToUpdate = appsProvider.apps[targetAppId];
            if (appToUpdate != null &&
                appToUpdate.app.installedVersion == null) {
              final chosen = variants.first;
              appToUpdate.app.installedVersion =
                  chosen.versionName ?? appToUpdate.app.latestVersion;
              appToUpdate.app.additionalSettings['linkedPackage'] =
                  chosen.packageName;
              appsProvider.saveApps([appToUpdate.app]);
              if (mounted) setState(() {});
            }
          }
        } catch (_) {}
      });
    }
    var trackOnly = app?.app.additionalSettings['trackOnly'] == true;

    bool isVersionDetectionStandard =
        app?.app.additionalSettings['versionDetection'] == true;

    bool installedVersionIsEstimate = app?.app != null
        ? isVersionPseudo(app!.app)
        : false;

    if (app != null && showAppWebpageFinal && !_wasWebViewOpened) {
      _wasWebViewOpened = true;
      _webViewController.loadRequest(Uri.parse(app.app.url));
    }

    getInfoColumn() {
      String versionLines = '';
      bool installed = app?.app.installedVersion != null;
      bool upToDate = app?.app.installedVersion == app?.app.latestVersion;
      if (installed) {
        versionLines = '${app?.app.installedVersion} ${tr('installed')}';
        if (upToDate) {
          versionLines += '/${tr('latest')}';
        }
      } else {
        versionLines = tr('notInstalled');
      }
      if (!upToDate) {
        versionLines += '\n${app?.app.latestVersion} ${tr('latest')}';
      }
      final lastUpdateCheck = app?.app.lastUpdateCheck?.toLocal();
      String infoLines = tr(
        'lastUpdateCheckX',
        args: [
          lastUpdateCheck == null
              ? tr('never')
              : lastUpdateCheck.toString().split('.').first,
        ],
      );
      if (trackOnly) {
        infoLines = '${tr('xIsTrackOnly', args: [tr('app')])}\n$infoLines';
      }
      final firstInstalled =
          app?.app.effectiveFirstInstalled ??
          (app?.installedInfo?.firstInstallTime != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  app!.installedInfo!.firstInstallTime!,
                )
              : null);
      if (firstInstalled != null) {
        infoLines =
            '${tr('installed')}: ${firstInstalled.toLocal().toString().split('.').first}\n$infoLines';
      }
      if (installedVersionIsEstimate) {
        var realVersion = app.installedInfo?.versionName;
        infoLines = realVersion != null
            ? '${tr('pseudoVersionInUse')} (OS installed $realVersion)\n$infoLines'
            : '${tr('pseudoVersionInUse')}\n$infoLines';
      }
      if ((app?.app.apkUrls.length ?? 0) > 0) {
        infoLines =
            '$infoLines\n${app?.app.apkUrls.length == 1 ? app?.app.apkUrls[0].key : plural('apk', app?.app.apkUrls.length ?? 0)}';
      }
      var changeLogFn = app != null ? getChangeLogFn(context, app.app) : null;
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                buildRepoRenameWarning(
                  app: app,
                  appsProvider: appsProvider,
                  onUpdate: (id) => getUpdate(id),
                ),
                if (app != null) UpdateHealthNote(app: app.app),
                ClipRRect(
                  borderRadius: shapes.borderRadiusOf(ShapeRole.card),
                  child: ConditionalBlur(
                    enabled: plusSettings.plusEnableGlassmorphism,
                    sigma: AppConstants.glassBlurSigma,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: plusSettings.plusEnableGlassmorphism
                            ? Theme.of(context).colorScheme.surface.withValues(
                                alpha: AppConstants.glassSurfaceAlpha,
                              )
                            : Theme.of(context).colorScheme.surfaceContainerLow,
                        borderRadius: shapes.borderRadiusOf(ShapeRole.card),
                        border: Border.all(
                          color: plusSettings.plusEnableGlassmorphism
                              ? Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(
                                  alpha: AppConstants.glassBorderAlpha,
                                )
                              : Theme.of(
                                  context,
                                ).colorScheme.outlineVariant.withValues(
                                  alpha:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? 0.35
                                      : 0.65,
                                ),
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      versionLines,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                    if (changeLogFn != null ||
                                        app?.app.releaseDate != null) ...[
                                      const SizedBox(height: 6),
                                      ScaleTouchWrapper(
                                        hapticOnPressDown: changeLogFn != null,
                                        scaleDownFactor: 0.90,
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            CardMetrics.pillRadius,
                                          ),
                                          onTap: changeLogFn != null
                                              ? () {
                                                  AppHaptics.selectionClick();
                                                  changeLogFn();
                                                }
                                              : null,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withValues(alpha: 0.08),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    CardMetrics.pillRadius,
                                                  ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.history_rounded,
                                                  size: 13,
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  app?.app.releaseDate
                                                          ?.toLocal()
                                                          .toString()
                                                          .split('.')
                                                          .first ??
                                                      tr('changes'),
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        color: Theme.of(
                                                          context,
                                                        ).colorScheme.primary,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    ScaleTouchWrapper(
                                      scaleDownFactor: 0.94,
                                      onTap: () {
                                        AppHaptics.selectionClick();
                                        showAppVariantsSheet(
                                          context: context,
                                          appId: app?.app.id ?? widget.appId,
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .surfaceContainerHighest
                                              .withValues(alpha: 0.7),
                                          borderRadius: BorderRadius.circular(
                                            CardMetrics.pillRadius,
                                          ),
                                          border: Border.all(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .outlineVariant
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.hub_outlined,
                                              size: 13,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.primary,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              app?.app.additionalSettings['linkedPackage'] !=
                                                      null
                                                  ? 'Linked: ${app!.app.additionalSettings['linkedPackage']}'
                                                  : (installed
                                                        ? 'Local install active'
                                                        : 'Find / Switch Local App'),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall
                                                  ?.copyWith(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(width: 3),
                                            Icon(
                                              Icons.arrow_drop_down,
                                              size: 14,
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (app?.app.installedVersion != null &&
                                  app?.app.installedVersion ==
                                      app?.app.latestVersion)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(
                                      CardMetrics.pillRadius,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        size: 14,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onPrimaryContainer,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        tr('upToDate'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onPrimaryContainer,
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                    ],
                                  ),
                                )
                              else if (app != null &&
                                  app.app.installedVersion != null &&
                                  AppUpdateService.areVersionsDifferent(
                                    app.app,
                                    app.app.installedVersion,
                                    app.app.latestVersion,
                                  ))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primaryContainer,
                                    borderRadius: BorderRadius.circular(
                                      CardMetrics.pillRadius,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 14,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onPrimaryContainer,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        tr('updateAvailable'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSecondaryContainer,
                                              fontWeight: FontWeight.bold,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                          if (infoLines.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            const Divider(height: 1),
                            const SizedBox(height: 10),
                            Text(
                              infoLines,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                    height: 1.4,
                                  ),
                            ),
                          ],
                          if (app?.app.apkUrls.isNotEmpty == true ||
                              app?.app.otherAssetUrls.isNotEmpty == true) ...[
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                ),
                                onPressed: app?.app == null || updating
                                    ? null
                                    : () async {
                                        try {
                                          await appsProvider.downloadAppAssets([
                                            app!.app.id,
                                          ], context);
                                        } catch (e) {
                                          if (context.mounted)
                                            showError(e, context);
                                        }
                                      },
                                icon: const Icon(
                                  Icons.attachment_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  tr(
                                    'downloadX',
                                    args: [
                                      lowerCaseIfEnglish(tr('releaseAsset')),
                                    ],
                                  ),
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          /* Certificate Hashes */
          if (app != null && app.certificateHashes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                clipBehavior: Clip.antiAlias,
                shape: shapes.borderOf(
                  ShapeRole.card,
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant
                        .withValues(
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
                    key: PageStorageKey<String>(
                      'app_cert_hashes_${app.app.id}',
                    ),
                    onExpansionChanged: (_) => AppHaptics.selectionClick(),
                    expansionAnimationStyle: AnimationStyle(
                      curve: Easing.emphasizedDecelerate,
                      reverseCurve: Easing.emphasizedAccelerate,
                      duration: const Duration(milliseconds: 300),
                    ),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.verified_user_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    title: Text(
                      plural('certificateHash', app.certificateHashes.length),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      app.hasMultipleSigners
                          ? tr('multipleSigners')
                          : '${app.certificateHashes.length} ${plural('certificateHash', app.certificateHashes.length).toLowerCase()}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    children: [
                      ...app.certificateHashes.map((hash) {
                        final innerR = CardMetrics.inner(
                          cardRadius,
                        ).clamp(10.0, 16.0);
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: ScaleTouchWrapper(
                            hapticOnPressDown: true,
                            scaleDownFactor: 0.98,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(innerR),
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: hash));
                                AppHaptics.selectionClick();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(tr('copiedToClipboard')),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withValues(alpha: 0.5),
                                  borderRadius: BorderRadius.circular(innerR),
                                  border: Border.all(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .outlineVariant
                                        .withValues(
                                          alpha:
                                              Theme.of(context).brightness ==
                                                  Brightness.dark
                                              ? 0.3
                                              : 0.5,
                                        ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: SelectableText(
                                        hash,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              fontFamily: 'monospace',
                                              fontSize: 11,
                                              letterSpacing: 0.5,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      Icons.copy_rounded,
                                      size: 16,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ].withOwnPageStorage(),
                  ),
                ),
              ),
            ),

          const SizedBox(height: 16),
          CategoryEditorSelector(
            alignment: WrapAlignment.center,
            preselected: app?.app.categories != null
                ? app!.app.categories.toSet()
                : {},
            onSelected: (categories) {
              if (app != null) {
                app.app.categories = categories;
                appsProvider.saveApps([app.app]);
              }
            },
          ),
          if (plusSettings.plusEnableTags) ...[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                ...app?.app.tags
                        .map(
                          (tag) => Chip(
                            label: Text(
                              tag,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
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
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .secondaryContainer
                                .withValues(alpha: 0.5),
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
                          ),
                        )
                        .toList() ??
                    [],
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(tr('editTags')),
                  onPressed: () async {
                    final allTags = getAllTagsFromApps(
                      appsProvider.apps.entries.toList(),
                    );
                    final result = await showTagEditor(
                      context: context,
                      currentTags: app?.app.tags ?? [],
                      allTags: allTags,
                    );
                    if (result != null && app != null) {
                      app.app.tags = result;
                      appsProvider.saveApps([app.app]);
                    }
                  },
                ),
              ],
            ),
          ],
          if (app != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: AppDescriptionCard(app: app),
            ),
        ],
      );
    }

    Widget _buildActionCard({
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      required Color color,
    }) {
      final actionRadius = CardMetrics.inner(cardRadius).clamp(14.0, 20.0);
      return ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 76),
        child: ScaleTouchWrapper(
          hapticOnPressDown: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  color.withValues(alpha: 0.16),
                  color.withValues(alpha: 0.06),
                ],
              ),
              borderRadius: BorderRadius.circular(actionRadius),
              border: Border.all(
                color: color.withValues(alpha: 0.28),
                width: 1.0,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(actionRadius),
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(actionRadius),
                splashColor: color.withValues(alpha: 0.18),
                highlightColor: color.withValues(alpha: 0.08),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 10,
                  ),
                  child: Column(
                    children: [
                      Icon(icon, color: color, size: 20),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget _buildSystemActions() {
      if (app == null) return const SizedBox.shrink();
      final colorScheme = Theme.of(context).colorScheme;
      final bool isInstalled = app.installedInfo != null;

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('systemActions'),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: plusSettings.scrollPhysics,
              child: Row(
                children: [
                  if (isInstalled) ...[
                    _buildActionCard(
                      icon: Icons.settings_applications_outlined,
                      label: tr('appInfo'),
                      onTap: () {
                        AppHaptics.selectionClick();
                        AppInstallService.openAppSettings(app.app.id);
                      },
                      color: colorScheme.secondary,
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (app.app.url.isNotEmpty) ...[
                    _buildActionCard(
                      icon: Icons.share_rounded,
                      label: tr('share'),
                      onTap: () {
                        AppHaptics.selectionClick();
                        Share.share(app.app.url);
                      },
                      color: colorScheme.tertiary,
                    ),
                    const SizedBox(width: 8),
                    _buildActionCard(
                      icon: Icons.public_rounded,
                      label: tr('website'),
                      onTap: () async {
                        AppHaptics.selectionClick();
                        launchUrlString(
                          app.app.url,
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    _buildActionCard(
                      icon: Icons.security_rounded,
                      label: tr('safetyScan'),
                      onTap: () async {
                        AppHaptics.selectionClick();
                        final vtUrl =
                            'https://www.virustotal.com/gui/search/${Uri.encodeComponent(app.app.url)}';
                        launchUrlString(
                          vtUrl,
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      color: colorScheme.secondary,
                    ),
                  ],
                  if (isInstalled) ...[
                    const SizedBox(width: 8),
                    _buildActionCard(
                      icon: Icons.block_flipped,
                      label: tr('forceStop'),
                      onTap: () async {
                        try {
                          AppHaptics.selectionClick();
                          AppInstallService.openAppSettings(app.app.id);
                        } catch (e) {
                          if (mounted) showError(e, context);
                        }
                      },
                      color: colorScheme.error,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget _buildDetailedSourceBadge() {
      final url = app?.app.url.toLowerCase() ?? '';
      IconData iconData = Icons.link_rounded;
      Color color = Theme.of(context).colorScheme.primary;
      String sourceName = tr('unknownSource');

      final isDark = Theme.of(context).brightness == Brightness.dark;

      if (url.contains('github.com')) {
        iconData = Icons.terminal_rounded;
        color = isDark
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.85)
            : const Color(0xFF24292E);
        sourceName = 'GitHub';
      } else if (url.contains('f-droid.org') || url.contains('izzysoft.de')) {
        iconData = Icons.android_rounded;
        color = const Color(0xFF1976D2);
        sourceName = url.contains('izzysoft.de') ? 'IzzyOnDroid' : 'F-Droid';
      } else if (url.contains('gitlab.com')) {
        iconData = Icons.account_tree_rounded;
        color = const Color(0xFFFC6D26);
        sourceName = 'GitLab';
      } else if (url.contains('codeberg.org')) {
        iconData = Icons.code_rounded;
        color = const Color(0xFF2185D0);
        sourceName = 'Codeberg';
      } else if (url.contains('play.google.com')) {
        iconData = Icons.shop_rounded;
        color = const Color(0xFF34A853);
        sourceName = 'Play Store';
      } else if (url.contains('apkmirror.com')) {
        iconData = Icons.archive_rounded;
        color = isDark ? const Color(0xFF80BBFF) : const Color(0xFF1A73E8);
        sourceName = 'APKMirror';
      } else if (url.contains('apkpure.net') || url.contains('apkpure.com')) {
        iconData = Icons.inventory_2_rounded;
        color = const Color(0xFF00B0FF);
        sourceName = 'APKPure';
      } else if (url.contains('apkcombo.com')) {
        iconData = Icons.view_comfy_rounded;
        color = const Color(0xFF7C4DFF);
        sourceName = 'APKCombo';
      } else if (url.contains('bitbucket.org')) {
        iconData = Icons.merge_rounded;
        color = const Color(0xFF0052CC);
        sourceName = 'Bitbucket';
      } else if (url.contains('git.sr.ht')) {
        iconData = Icons.hub_rounded;
        color = isDark ? const Color(0xFFB0BEC5) : const Color(0xFF37474F);
        sourceName = 'SourceHut';
      } else if (url.contains('sourceforge.net')) {
        iconData = Icons.build_rounded;
        color = const Color(0xFFFF6D00);
        sourceName = 'SourceForge';
      } else if (url.contains('itch.io')) {
        iconData = Icons.videogame_asset_rounded;
        color = const Color(0xFFFA5C5C);
        sourceName = 'itch.io';
      } else if (url.contains('aptoide.com')) {
        iconData = Icons.storefront_rounded;
        color = const Color(0xFFFF5722);
        sourceName = 'Aptoide';
      } else if (url.contains('coolapk.com')) {
        iconData = Icons.ac_unit_rounded;
        color = const Color(0xFF1ABC9C);
        sourceName = 'CoolApk';
      } else if (url.contains('appgallery.huawei.com') ||
          url.contains('appgallery.cloud.huawei.com')) {
        iconData = Icons.widgets_rounded;
        color = const Color(0xFFCF0A2C);
        sourceName = 'AppGallery';
      } else if (url.contains('uptodown.com')) {
        iconData = Icons.download_rounded;
        color = const Color(0xFF00C853);
        sourceName = 'Uptodown';
      } else if (url.contains('rustore.ru')) {
        iconData = Icons.shopping_bag_rounded;
        color = const Color(0xFF0077FF);
        sourceName = 'RuStore';
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
          border: Border.all(color: color.withValues(alpha: 0.32)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(iconData, size: 14, color: color),
            const SizedBox(width: 6),
            Text(
              sourceName,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    getFullInfoColumn({bool small = false}) => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        FutureBuilder(
          future: _iconFuture(appsProvider, app?.app.id),
          builder: (ctx, val) {
            final iconSize = small ? 80.0 : 120.0;
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                HeroMode(
                  enabled: !widget.isModal,
                  child: Hero(
                    tag: 'app_icon_${widget.appId}',
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: app?.icon != null
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.12),
                                  blurRadius: 24,
                                  offset: const Offset(0, 10),
                                ),
                                BoxShadow(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.primary.withValues(alpha: 0.10),
                                  blurRadius: 32,
                                  spreadRadius: -2,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: app?.icon != null
                          ? ScaleTouchWrapper(
                              hapticOnPressDown: app != null,
                              scaleDownFactor: 0.92,
                              child: AppIconAction(
                                semanticLabel: tr('openApp', args: [app!.name]),
                                onTap: () => pm.openApp(app.app.id),
                                borderRadius: 24,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(24),
                                  child: Image.memory(
                                    app.icon!,
                                    height: iconSize,
                                    width: iconSize,
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                    filterQuality: FilterQuality.medium,
                                    cacheWidth:
                                        (iconSize *
                                                MediaQuery.devicePixelRatioOf(
                                                  context,
                                                ))
                                            .round(),
                                    cacheHeight:
                                        (iconSize *
                                                MediaQuery.devicePixelRatioOf(
                                                  context,
                                                ))
                                            .round(),
                                  ),
                                ),
                              ),
                            )
                          : AppIconShimmer(size: iconSize, borderRadius: 24),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Center(child: _buildDetailedSourceBadge()),
        const SizedBox(height: 16),
        Text(
          app?.name ?? tr('app'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w900,
            letterSpacing: -1,
          ),
        ),
        Text(
          tr('byX', args: [app?.author ?? tr('unknown')]),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: ScaleTouchWrapper(
            hapticOnPressDown: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
              onTap: () {
                final id = app?.app.id;
                if (id != null && id.isNotEmpty) {
                  Clipboard.setData(ClipboardData(text: id));
                  AppHaptics.selectionClick();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(tr('copiedToClipboard')),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant
                        .withValues(
                          alpha: Theme.of(context).brightness == Brightness.dark
                              ? 0.35
                              : 0.65,
                        ),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      app?.app.id ?? '',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontFamily: 'monospace',
                        letterSpacing: 0,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.copy_rounded,
                      size: 12,
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        ScaleTouchWrapper(
          hapticOnPressDown: app?.app.url != null,
          scaleDownFactor: 0.95,
          child: InkWell(
            onTap: () {
              if (app?.app.url != null) {
                launchUrlString(
                  app?.app.url ?? '',
                  mode: LaunchMode.externalApplication,
                );
              }
            },
            onLongPress: () {
              Clipboard.setData(ClipboardData(text: app?.app.url ?? ''));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(tr('copiedToClipboard'))));
            },
            child: Text(
              app?.app.url ?? '',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.secondary,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
        getInfoColumn(),
        if (app != null) AppVersionHistoryWidget(app: app.app),

        const SizedBox(height: 16),
        _buildSystemActions(),
        SizedBox(height: 85 + MediaQuery.paddingOf(context).bottom),
      ],
    );

    getAppWebView() => app != null
        ? WebViewWidget(
            key: ObjectKey(_webViewController),
            controller: _webViewController
              ..setBackgroundColor(Theme.of(context).colorScheme.surface),
          )
        : Container();

    showMarkUpdatedDialog() {
      return showDialog(
        context: context,
        builder: (BuildContext ctx) {
          return GlassDialog(
            title: tr('alreadyUpToDateQuestion'),
            content:
                Container(), // Empty content as the question is in the title
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop();
                },
                child: Text(tr('no')),
              ),
              TextButton(
                onPressed: () {
                  AppHaptics.selectionClick();
                  var updatedApp = app?.app;
                  if (updatedApp != null) {
                    updatedApp.installedVersion = updatedApp.latestVersion;
                    appsProvider.saveApps([updatedApp]);
                  }
                  Navigator.of(context).pop();
                },
                child: Text(tr('yesMarkUpdated')),
              ),
            ],
          );
        },
      );
    }

    showAdditionalOptionsDialog() async {
      return await showDialog<Map<String, dynamic>?>(
        context: context,
        builder: (BuildContext ctx) {
          var items = (source?.combinedAppSpecificSettingFormItems ?? []).map((
            row,
          ) {
            row = row.map((e) {
              if (app?.app.additionalSettings[e.key] != null) {
                e.value = app?.app.additionalSettings[e.key];
              }
              return e;
            }).toList();
            return row;
          }).toList();

          return GeneratedFormModal(
            title: tr('additionalOptions'),
            items: items,
          );
        },
      );
    }

    handleAdditionalOptionChanges(Map<String, dynamic>? values) {
      if (app != null && values != null) {
        Map<String, dynamic> originalSettings = app.app.additionalSettings;
        app.app.additionalSettings = values;
        if (source?.enforceTrackOnly == true) {
          app.app.additionalSettings['trackOnly'] = true;
          if (context.mounted)
            showMessage(tr('appsFromSourceAreTrackOnly'), context);
        }
        var versionDetectionEnabled =
            app.app.additionalSettings['versionDetection'] == true &&
            originalSettings['versionDetection'] != true;
        var releaseDateVersionEnabled =
            app.app.additionalSettings['releaseDateAsVersion'] == true &&
            originalSettings['releaseDateAsVersion'] != true;
        var releaseDateVersionDisabled =
            app.app.additionalSettings['releaseDateAsVersion'] != true &&
            originalSettings['releaseDateAsVersion'] == true;
        if (releaseDateVersionEnabled) {
          if (app.app.releaseDate != null) {
            bool isUpdated = app.app.installedVersion == app.app.latestVersion;
            app.app.latestVersion = app.app.releaseDate!.microsecondsSinceEpoch
                .toString();
            if (isUpdated) {
              app.app.installedVersion = app.app.latestVersion;
            }
          }
        } else if (releaseDateVersionDisabled) {
          app.app.installedVersion =
              app.installedInfo?.versionName ?? app.app.installedVersion;
        }
        if (versionDetectionEnabled) {
          app.app.additionalSettings['versionDetection'] = true;
          app.app.additionalSettings['releaseDateAsVersion'] = false;
        }
        appsProvider.saveApps([app.app]).then((value) {
          getUpdate(app.app.id, resetVersion: versionDetectionEnabled);
        });
      }
    }

    getInstallOrUpdateButton() {
      final plusSettings = context.watch<PlusSettingsProvider>();
      final animsEnabled = plusSettings.plusEnableEnhancedAnimations;
      final colorScheme = Theme.of(context).colorScheme;
      final defaultStorePackage = plusSettings.plusDefaultStorePackage;
      final defaultStoreName = plusSettings.plusDefaultStoreName;

      final isInstalled = app?.app.installedVersion != null;
      final hasUpdate =
          isInstalled &&
          AppUpdateService.areVersionsDifferent(
            app!.app,
            app.app.installedVersion,
            app.app.latestVersion,
          );
      final isDownloading =
          app?.downloadProgress != null || areDownloadsRunning;
      final canAct = !updating && (!isInstalled || hasUpdate) && !isDownloading;

      final buttonText = defaultStoreName != null
          ? (isInstalled
                ? 'Update in $defaultStoreName'
                : 'Install in $defaultStoreName')
          : (isInstalled
                ? (!trackOnly ? tr('update') : tr('markUpdated'))
                : (!trackOnly ? tr('install') : tr('markInstalled')));

      // ── M3E state machine ─────────────────────────────────────────────────
      // Each state drives shape, color, and content independently.
      final String stateKey = isDownloading
          ? 'downloading'
          : updating
          ? 'checkingUpdates'
          : (isInstalled && !hasUpdate)
          ? 'open'
          : isInstalled
          ? 'update'
          : 'install';

      final ShapeBorder targetShape = (isDownloading || updating)
          ? const StadiumBorder()
          : shapes.borderOf(ShapeRole.button);

      final Color fillColor = (isDownloading || updating)
          ? colorScheme.surfaceContainerHighest
          : (isInstalled && !hasUpdate)
          ? colorScheme.secondaryContainer
          : isInstalled
          ? colorScheme.tertiaryContainer
          : colorScheme.primary;

      final Color onColor = (isDownloading || updating)
          ? colorScheme.onSurfaceVariant
          : (isInstalled && !hasUpdate)
          ? colorScheme.onSecondaryContainer
          : isInstalled
          ? colorScheme.onTertiaryContainer
          : colorScheme.onPrimary;

      // Content for each state, keyed so AnimatedSwitcher replaces them
      Widget content;
      if (updating) {
        content = Row(
          key: const ValueKey('checkingUpdates'),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: ExpressiveCircularProgressIndicator(
                strokeWidth: 2,
                color: onColor,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              tr('checkingForUpdates'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: onColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
      } else if (isDownloading) {
        final progress = app?.downloadProgress;
        content = Row(
          key: const ValueKey('downloading'),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: ExpressiveCircularProgressIndicator(
                strokeWidth: 2,
                color: onColor,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              progress != null && progress >= 0
                  ? '${progress.toInt()}%'
                  : tr('installing'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: onColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
      } else if (isInstalled && !hasUpdate) {
        content = Row(
          key: const ValueKey('open'),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.open_in_new_rounded, size: 18, color: onColor),
            const SizedBox(width: 8),
            Text(
              tr('open'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: onColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
      } else {
        content = Row(
          key: ValueKey(stateKey),
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isInstalled
                  ? Icons.system_update_alt_rounded
                  : Icons.download_rounded,
              size: 18,
              color: onColor,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                buttonText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: onColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      }

      VoidCallback? onPressed;
      if (!isDownloading) {
        if (isInstalled && !hasUpdate) {
          onPressed = () async {
            AppHaptics.selectionClick();
            if (app?.app.id != null) {
              await AppInstallService.openApp(app!.app.id);
            }
          };
        } else if (canAct) {
          onPressed = () async {
            if (defaultStorePackage != null && app?.app.id != null) {
              AppHaptics.heavyImpact();
              final scheme = defaultStorePackage == 'org.fdroid.fdroid'
                  ? 'fdroid.app://details?id='
                  : 'market://details?id=';
              try {
                await _openInStore(defaultStorePackage, scheme, app!.app.id);
              } catch (e) {
                if (context.mounted) showError(e, context);
              }
              return;
            }
            try {
              final successMessage = !isInstalled
                  ? tr('installed')
                  : tr('appsUpdated');
              AppHaptics.heavyImpact();
              final res = await appsProvider.downloadAndInstallLatestApps(
                app?.app.id != null ? [app!.app.id] : [],
                globalNavigatorKey.currentContext,
              );
              if (res.isNotEmpty && !trackOnly && context.mounted) {
                showMessage(successMessage, context);
              }
              if (res.isNotEmpty && context.mounted) {
                Navigator.of(context).pop();
              }
              if (res.isNotEmpty && context.mounted) {
                var np = context.read<NotificationsProvider>();
                np.cancel(UpdateNotification([]).id);
                np.cancel(
                  SilentUpdateAttemptNotification([], id: res[0].hashCode).id,
                );
              }
            } catch (e) {
              if (context.mounted) showError(e, context);
            }
          };
        }
      }

      // ── M3E shape-shifting wrapper ────────────────────────────────────────
      // Width morphs: compact pill when downloading, full-width otherwise.
      // Shape morphs: StadiumBorder (downloading) ↔ RoundedRectangle (action).
      final morphDuration = Duration(milliseconds: animsEnabled ? 400 : 0);
      const morphCurve = Cubic(0.05, 0.7, 0.1, 1.0); // expressiveDecelerate

      return LayoutBuilder(
        builder: (ctx, constraints) {
          final targetWidth = isDownloading
              ? constraints.maxWidth.clamp(140.0, 200.0)
              : constraints.maxWidth;

          return ScaleTouchWrapper(
            hapticOnPressDown: onPressed != null,
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: targetWidth),
                duration: morphDuration,
                curve: morphCurve,
                builder: (ctx, width, _) {
                  return TweenAnimationBuilder<ShapeBorder?>(
                    tween: ShapeBorderTween(
                      begin: shapes.borderOf(ShapeRole.button),
                      end: targetShape,
                    ),
                    duration: morphDuration,
                    curve: morphCurve,
                    builder: (ctx, shape, _) {
                      final resolvedShape =
                          shape ?? shapes.borderOf(ShapeRole.button);
                      return AnimatedContainer(
                        duration: Duration(
                          milliseconds: animsEnabled ? 260 : 0,
                        ),
                        curve: morphCurve,
                        width: width,
                        height: 48,
                        decoration: BoxDecoration(
                          color: fillColor,
                          // Mirror shape for BoxDecoration clip
                          borderRadius: resolvedShape is StadiumBorder
                              ? BorderRadius.circular(24)
                              : shapes.borderRadiusOf(ShapeRole.button),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          shape: resolvedShape,
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            customBorder: resolvedShape,
                            onTap: onPressed,
                            splashColor: onColor.withValues(alpha: 0.16),
                            highlightColor: onColor.withValues(alpha: 0.08),
                            child: Center(
                              child: AnimatedSwitcher(
                                duration: Duration(
                                  milliseconds: animsEnabled ? 200 : 0,
                                ),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) =>
                                    FadeTransition(
                                      opacity: anim,
                                      child: ScaleTransition(
                                        scale:
                                            Tween<double>(
                                              begin: 0.85,
                                              end: 1.0,
                                            ).animate(
                                              CurvedAnimation(
                                                parent: anim,
                                                curve: Curves.easeOutCubic,
                                              ),
                                            ),
                                        child: child,
                                      ),
                                    ),
                                child: Padding(
                                  key: ValueKey(stateKey),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: content,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          );
        },
      );
    }

    getBottomSheetMenu() {
      final colorScheme = Theme.of(context).colorScheme;
      final enableGlass = plusSettings.plusEnableGlassmorphism;
      final isFloating = plusSettings.plusFloatingActionBar;

      final menuContent = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(child: getInstallOrUpdateButton()),
                const SizedBox(width: 8.0),
                ScaleTouchWrapper(
                  hapticOnPressDown: app?.app.id != null,
                  scaleDownFactor: 0.92,
                  child: AppIconButton.filledTonal(
                    icon: const Icon(Icons.storefront_outlined),
                    tooltip: tr('openInStore'),
                    onPressed: app?.app.id != null
                        ? () {
                            AppHaptics.selectionClick();
                            _showStoreChooser(context, app!.app.id);
                          }
                        : null,
                  ),
                ),
                const SizedBox(width: 4.0),
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.92,
                  child: PopupMenuButton<String>(
                    tooltip: tr('more'),
                    icon: Icon(
                      Icons.more_vert,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    onSelected: (value) async {
                      AppHaptics.selectionClick();
                      switch (value) {
                        case 'additionalOptions':
                          var values = await showAdditionalOptionsDialog();
                          handleAdditionalOptionChanges(values);
                          break;
                        case 'settings':
                          if (app != null) {
                            appsProvider.openAppSettings(app.app.id);
                          }
                          break;
                        case 'moreInfo':
                          showDialog(
                            context: context,
                            builder: (BuildContext ctx) {
                              return GlassDialog(
                                title: app?.name ?? tr('app'),
                                content: getFullInfoColumn(small: true),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    child: Text(tr('continue')),
                                  ),
                                ],
                              );
                            },
                          );
                          break;
                        case 'variants':
                          if (app != null) {
                            showAppVariantsSheet(
                              context: context,
                              appId: app.app.id,
                            );
                          }
                          break;
                        case 'markUpdated':
                          showMarkUpdatedDialog();
                          break;
                        case 'resetStatus':
                          if (app != null) {
                            app.app.installedVersion = null;
                            appsProvider.saveApps([app.app]);
                          }
                          break;
                        case 'toggleDisabled':
                          if (app != null) {
                            AppHaptics.selectionClick();
                            app.app = app.app.copyWith(
                              disabled: !app.app.disabled,
                            );
                            unawaited(appsProvider.saveApps([app.app]));
                            setState(() {});
                          }
                          break;
                        case 'editTags':
                          if (app != null) {
                            AppHaptics.selectionClick();
                            final allTags = getAllTagsFromApps(
                              appsProvider.apps.entries.toList(),
                            );
                            final result = await showTagEditor(
                              context: context,
                              currentTags: app.app.tags,
                              allTags: allTags,
                            );
                            if (result != null && mounted) {
                              app.app.tags = result;
                              appsProvider.saveApps([app.app]);
                              setState(() {});
                            }
                          }
                          break;
                        case 'remove':
                          appsProvider
                              .removeAppsWithModal(
                                context,
                                app != null ? [app.app] : [],
                              )
                              .then((value) {
                                if (value == true && context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              });
                          break;
                      }
                    },
                    itemBuilder: (context) {
                      final isUpdating =
                          app?.downloadProgress != null || updating;
                      return [
                        if (source != null &&
                            source
                                .combinedAppSpecificSettingFormItems
                                .isNotEmpty)
                          PopupMenuItem(
                            value: 'additionalOptions',
                            enabled: !isUpdating,
                            child: ListTile(
                              leading: const Icon(Icons.edit_outlined),
                              title: Text(tr('additionalOptions')),
                              dense: true,
                            ),
                          ),
                        if (app != null && app.installedInfo != null)
                          PopupMenuItem(
                            value: 'settings',
                            child: ListTile(
                              leading: const Icon(Icons.settings_outlined),
                              title: Text(tr('settings')),
                              dense: true,
                            ),
                          ),
                        if (app != null)
                          const PopupMenuItem(
                            value: 'variants',
                            child: ListTile(
                              leading: Icon(Icons.hub_outlined),
                              title: Text('Local App & Variants'),
                              dense: true,
                            ),
                          ),
                        if (app != null && showAppWebpageFinal)
                          PopupMenuItem(
                            value: 'moreInfo',
                            child: ListTile(
                              leading: const Icon(Icons.info_outline),
                              title: Text(tr('more')),
                              dense: true,
                            ),
                          ),
                        if (app != null &&
                            app.app.installedVersion != null &&
                            AppUpdateService.areVersionsDifferent(
                              app.app,
                              app.app.installedVersion,
                              app.app.latestVersion,
                            ) &&
                            !isVersionDetectionStandard &&
                            !trackOnly)
                          PopupMenuItem(
                            value: 'markUpdated',
                            enabled: !isUpdating,
                            child: ListTile(
                              leading: const Icon(Icons.done_all_rounded),
                              title: Text(tr('markUpdated')),
                              dense: true,
                            ),
                          ),
                        if ((!isVersionDetectionStandard || trackOnly) &&
                            app != null &&
                            app.app.installedVersion != null &&
                            !AppUpdateService.areVersionsDifferent(
                              app.app,
                              app.app.installedVersion,
                              app.app.latestVersion,
                            ))
                          PopupMenuItem(
                            value: 'resetStatus',
                            enabled: !isUpdating,
                            child: ListTile(
                              leading: const Icon(Icons.restore_rounded),
                              title: Text(tr('resetInstallStatus')),
                              dense: true,
                            ),
                          ),
                        if (app != null)
                          PopupMenuItem(
                            value: 'toggleDisabled',
                            enabled: !isUpdating,
                            child: ListTile(
                              leading: Icon(
                                app.app.disabled
                                    ? Icons.play_arrow_rounded
                                    : Icons.block_outlined,
                              ),
                              title: Text(
                                app.app.disabled
                                    ? tr('enableApp')
                                    : tr('disableApp'),
                              ),
                              dense: true,
                            ),
                          ),
                        if (plusSettings.plusEnableTags && app != null)
                          PopupMenuItem(
                            value: 'editTags',
                            enabled: !isUpdating,
                            child: ListTile(
                              leading: const Icon(Icons.label_outline_rounded),
                              title: Text(tr('editTags')),
                              dense: true,
                            ),
                          ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: 'remove',
                          enabled: !isUpdating,
                          child: ListTile(
                            leading: Icon(
                              Icons.delete_outline_rounded,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            title: Text(
                              tr('remove'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                            dense: true,
                          ),
                        ),
                      ];
                    },
                  ),
                ),
              ],
            ),
          ),
          if (app != null)
            ValueListenableBuilder<double?>(
              valueListenable: app.downloadProgressNotifier,
              builder: (context, downloadProgress, child) {
                if (downloadProgress == null && !updating) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
                  child: ExpressiveProgressIndicator(
                    value: (downloadProgress != null && downloadProgress >= 0)
                        ? downloadProgress / 100
                        : null,
                  ),
                );
              },
            ),
        ],
      );

      // heightFactor: 1 — a plain Center in the bottomSheet slot grows to
      // the whole page height, covering the details with an empty panel.
      if (isFloating) {
        return SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: ClipRRect(
                  borderRadius: shapes.borderRadiusOf(ShapeRole.card),
                  child: ConditionalBlur(
                    enabled: enableGlass,
                    sigma: AppConstants.glassBlurSigma,
                    child: Container(
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHigh.withValues(
                          alpha: enableGlass ? 0.85 : 0.95,
                        ),
                        borderRadius: shapes.borderRadiusOf(ShapeRole.card),
                        border: Border.all(
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.35,
                          ),
                        ),
                        boxShadow: AppShadows.smooth(
                          color: Colors.black,
                          opacity: 0.12,
                        ),
                      ),
                      child: menuContent,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return ConditionalBlur(
        enabled: enableGlass,
        sigma: AppConstants.glassBlurSigma,
        child: Container(
          decoration: BoxDecoration(
            color: enableGlass
                ? colorScheme.surface.withValues(
                    alpha: AppConstants.glassSurfaceAlpha,
                  )
                : colorScheme.surfaceContainerLow,
            border: Border(
              top: BorderSide(
                color: enableGlass
                    ? colorScheme.onSurface.withValues(
                        alpha: AppConstants.glassBorderAlpha,
                      )
                    : colorScheme.outlineVariant.withValues(alpha: 0.25),
                width: 1,
              ),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            0,
            0,
            0,
            MediaQuery.of(context).padding.bottom,
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: menuContent,
            ),
          ),
        ),
      );
    }

    checkNowAction() => AppIconButton(
      icon: updating
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : const Icon(Icons.refresh_rounded),
      tooltip: tr('checkUpdates'),
      onPressed: app == null || updating
          ? null
          : () {
              AppHaptics.selectionClick();
              if (app.app.disabled) {
                showMessage(tr('appDisabledNoUpdateCheck'), context);
                return;
              }
              getUpdate(app.app.id);
            },
    );

    appScreenAppBar() => AppBar(
      leading: AppIconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: tr('back'),
        onPressed: () {
          Navigator.pop(context);
        },
      ),
      actions: [checkNowAction()],
    );

    buildScrollableBody() {
      final scrollableBody = showAppWebpageFinal
          ? PopScope(
              canPop: false,
              onPopInvoked: (didPop) {
                if (didPop) return;
                Navigator.of(context).pop();
              },
              child: getAppWebView(),
            )
          : CustomScrollView(
              key: PageStorageKey<String>('app_page_scroll_${widget.appId}'),
              controller: widget.scrollController,
              physics: widget.isModal
                  ? const ClampingScrollPhysics()
                  : plusSettings.scrollPhysics,
              slivers: [
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 840),
                      child: Column(children: [getFullInfoColumn()]),
                    ),
                  ),
                ),
                const SliverPadding(padding: EdgeInsets.only(bottom: 88)),
              ],
            );
      // Modal mode already dismisses via the sheet's own swipeDismissible
      // drag; skip RefreshIndicator there so it doesn't swallow that
      // downward drag as a pull-to-refresh instead of letting it bubble up
      // to the sheet.
      if (widget.isModal) {
        return scrollableBody;
      }
      return RefreshIndicator(
        onRefresh: () async {
          if (app != null) {
            if (app.app.disabled) {
              showMessage(tr('appDisabledNoUpdateCheck'), context);
              return;
            }
            getUpdate(app.app.id);
          }
        },
        child: scrollableBody,
      );
    }

    final scaffold = Theme(
      data: plusSettings.plusFloatingActionBar
          ? Theme.of(context).copyWith(
              bottomSheetTheme: const BottomSheetThemeData(
                backgroundColor: Colors.transparent,
                elevation: 0,
              ),
            )
          : Theme.of(context),
      child: Scaffold(
        appBar: widget.isModal
            ? AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                leading: AppIconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: tr('close'),
                  onPressed: () {
                    AppHaptics.selectionClick();
                    Navigator.of(context).pop();
                  },
                ),
                title: Text(
                  app?.name ?? '',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                centerTitle: true,
                actions: [
                  checkNowAction(),
                  AppIconButton(
                    icon: const Icon(Icons.hub_outlined),
                    tooltip: 'Local App & Variants',
                    onPressed: () {
                      AppHaptics.selectionClick();
                      showAppVariantsSheet(
                        context: context,
                        appId: app?.app.id ?? widget.appId,
                      );
                    },
                  ),
                ],
              )
            : (showAppWebpageFinal ? AppBar() : appScreenAppBar()),
        backgroundColor: widget.isModal
            ? Colors.transparent
            : Theme.of(context).colorScheme.surface,
        body: buildScrollableBody(),
        bottomSheet: getBottomSheetMenu(),
      ),
    );

    return scaffold;
  }
}

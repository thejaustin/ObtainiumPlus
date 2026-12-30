import 'package:obtainium/utils/app_shapes.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/device_optimization_sheet.dart';
import 'package:obtainium/components/settings/connected_setting_container.dart';
import 'package:obtainium/components/settings/app_behavior_section.dart';
import 'package:obtainium/components/settings/expressive_settings_group.dart';
import 'package:obtainium/components/settings/settings_sections.dart';
import 'package:obtainium/components/settings/settings_slider_tile.dart';
import 'package:obtainium/components/settings/settings_feature_toggle.dart';
import 'package:obtainium/components/settings/shizuku_status_card.dart';
import 'package:obtainium/components/system_app_selector_sheet.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/services/app_variant_service.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/utils/device_utils.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/services/shizuku_status_service.dart';
import 'package:obtainium/installers/shizuku_installer.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/utils/motion.dart';
import 'package:obtainium/pages/pinned_certificates.dart';
import 'package:obtainium/utils/nav_helper.dart';

/// App installation and update settings
class InstallationSection extends StatefulWidget {
  final String? searchQuery;
  final bool? showAdvancedSettings;

  const InstallationSection({
    super.key,
    this.searchQuery,
    this.showAdvancedSettings,
  });

  @override
  State<InstallationSection> createState() => _InstallationSectionState();
}

class _InstallationSectionState extends State<InstallationSection>
    with WidgetsBindingObserver {
  String? _installedShizukuPkg;
  bool _isShizukuGranted = false;
  int? _binderLatencyMs;
  bool _isTestingBinder = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShizukuStatusService.instance.status.addListener(_onShizukuStatus);
    _onShizukuStatus();
    _checkShizukuStatus();
  }

  @override
  void dispose() {
    ShizukuStatusService.instance.status.removeListener(_onShizukuStatus);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkShizukuStatus();
    }
  }

  /// Mirrors the shared status so this picker, the status card and Service
  /// Doctor never disagree.
  void _onShizukuStatus() {
    final snap = ShizukuStatusService.instance.status.value;
    if (!mounted || snap == null) return;
    setState(() {
      _installedShizukuPkg = snap.packageId;
      _isShizukuGranted = snap.isActive;
    });
  }

  Future<void> _checkShizukuStatus() async {
    try {
      await ShizukuStatusService.instance.refreshFrom(context);
    } catch (_) {}
  }

  Future<void> _testBinderLatency() async {
    if (_isTestingBinder) return;
    AppHaptics.selectionClick();
    setState(() => _isTestingBinder = true);
    int? latency;
    try {
      final snap = await ShizukuStatusService.instance.refreshFrom(context);
      latency = snap.latencyMs;
    } catch (_) {}
    if (mounted) {
      setState(() {
        _binderLatencyMs = latency;
        _isTestingBinder = false;
      });
    }
  }

  Widget _buildPrivilegedOpsTile(
    BuildContext context,
    BehaviorSettingsProvider settings,
  ) {
    final theme = Theme.of(context);
    Widget row(PrivilegedOp op, IconData icon, String title, String desc) {
      final current = settings.privilegedBackendFor(op);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              desc,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<PrivilegedBackend>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: [
                  ButtonSegment(
                    value: PrivilegedBackend.system,
                    label: Text(tr('privilegedBackendSystem')),
                  ),
                  ButtonSegment(
                    value: PrivilegedBackend.auto,
                    label: Text(tr('privilegedBackendAuto')),
                  ),
                  const ButtonSegment(
                    value: PrivilegedBackend.shizuku,
                    label: Text('Shizuku'),
                  ),
                  const ButtonSegment(
                    value: PrivilegedBackend.root,
                    label: Text('Root'),
                  ),
                ],
                selected: {current},
                onSelectionChanged: (v) {
                  AppHaptics.selectionClick();
                  settings.setPrivilegedBackend(op, v.first);
                },
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            tr('privilegedOpsDesc'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        row(
          PrivilegedOp.uninstall,
          Icons.delete_outline_rounded,
          tr('privilegedOpUninstall'),
          tr('privilegedOpUninstallDesc'),
        ),
        row(
          PrivilegedOp.batteryWhitelist,
          Icons.battery_saver_outlined,
          tr('privilegedOpBattery'),
          tr('privilegedOpBatteryDesc'),
        ),
      ],
    );
  }

  bool _matches(String text, {bool isAdvanced = false, String? desc}) {
    if (isAdvanced && !(widget.showAdvancedSettings ?? false)) return false;
    if (widget.searchQuery == null || widget.searchQuery!.isEmpty) return true;
    final q = widget.searchQuery!.toLowerCase();
    return text.toLowerCase().contains(q) ||
        (desc != null && desc.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final bool isSearching =
        widget.searchQuery != null && widget.searchQuery!.isNotEmpty;
    final plusSettings = context.watch<PlusSettingsProvider>();

    return Consumer<BehaviorSettingsProvider>(
      builder: (context, behaviorSettings, child) {
        final List<Widget> methodChildren = [
          // Installer method selector — unified radio picker
          if (_matches(tr('useShizuku'), desc: tr('useShizukuDescription')) ||
              _matches(
                tr('rootInstaller'),
                desc: tr('rootInstallerDescription'),
              ) ||
              _matches(tr('installMethod')) ||
              _matches(tr('installerMethodLabel')) ||
              _matches(
                tr('shizukuPretendToBeGooglePlay'),
                desc: tr('shizukuPretendToBeGooglePlayDescription'),
              ) ||
              _matches(
                tr('shizukuFallbackToSystem'),
                desc: tr('shizukuFallbackToSystemDescription'),
              ) ||
              (_matches('binder') || _matches(tr('searchKeywordBinder'))) ||
              !isSearching)
            _buildInstallerMethodSelector(
              context,
              behaviorSettings,
              plusSettings,
            ),
          if (_matches(tr('privilegedOps'), desc: tr('privilegedOpsDesc')) ||
              _matches(tr('privilegedOpUninstall')) ||
              _matches(tr('privilegedOpBattery')) ||
              !isSearching)
            _buildPrivilegedOpsTile(context, behaviorSettings),
        ];

        // Installer: the method picker comes first (see methodChildren).
        final List<Widget> installerChildren = [
          // Device Compatibility & Performance
          if (_matches(tr('devicePerformanceAndCompatibility')) ||
              (_matches('compatibility') ||
                  _matches(tr('searchKeywordCompatibility'))) ||
              (_matches('performance') ||
                  _matches(tr('searchKeywordPerformance'))) ||
              (_matches('device tuning') ||
                  _matches(tr('searchKeywordDeviceTuning'))) ||
              (_matches('device optimization') ||
                  _matches(tr('searchKeywordDeviceOptimization'))) ||
              (_matches('tuning') || _matches(tr('searchKeywordTuning'))) ||
              (_matches('speed') || _matches(tr('searchKeywordSpeed'))) ||
              _matches('oem') ||
              _matches('samsung') ||
              _matches('xiaomi') ||
              _matches('hyperos') ||
              _matches('miui') ||
              _matches('oneplus') ||
              _matches('oppo') ||
              _matches('nothing') ||
              _matches('vivo') ||
              _matches('transsion') ||
              _matches('motorola') ||
              _matches('autoblocker') ||
              (_matches('freeze') || _matches(tr('searchKeywordFreeze'))) ||
              !isSearching)
            ListTile(
              leading: buildSettingsIconBadge(
                context,
                Icons.tune_rounded,
                active: true,
              ),
              title: Text(
                tr('devicePerformanceAndCompatibility'),
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              subtitle: FutureBuilder<String>(
                future: DeviceUtils.getDeviceSummary(),
                builder: (context, snapshot) {
                  final detected = snapshot.data;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tr('devicePerformanceAndCompatibilitySubtitle'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (detected != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Detected: $detected',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w500,
                              ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  );
                },
              ),
              trailing: AppFilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: Text(tr('tune')),
                onPressed: () {
                  AppHaptics.selectionClick();
                  showDeviceOptimizationSheet(context: context);
                },
              ),
              onTap: () {
                AppHaptics.selectionClick();
                showDeviceOptimizationSheet(context: context);
              },
            ),
        ];

        // Downloads: parallel downloads is the master of the concurrency.
        final showDownloadLimit = _matches(
          tr('plusDownloadConcurrency'),
          desc: tr('plusDownloadConcurrencyDescription'),
          isAdvanced: true,
        );
        final List<Widget> downloadChildren = [
          // Parallel Downloads
          if (_matches(
            tr('parallelDownloads'),
            desc: tr('parallelDownloadsDescription'),
            isAdvanced: true,
          ))
            SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.file_download_outlined,
                active: behaviorSettings.parallelDownloads,
              ),
              title: Text(tr('parallelDownloads')),
              subtitle: Text(tr('parallelDownloadsDescription')),
              value: behaviorSettings.parallelDownloads,
              onChanged: (v) {
                v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                behaviorSettings.parallelDownloads = v;
              },
            ),
          if (showDownloadLimit)
            SettingsChildRows(
              enabled: behaviorSettings.parallelDownloads,
              children: [
                Consumer<SettingsProvider>(
                  builder: (context, settings, _) => SettingsSliderTile(
                    icon: Icons.download_for_offline_outlined,
                    title: tr('plusDownloadConcurrency'),
                    subtitle: tr('plusDownloadConcurrencyDescription'),
                    value: (settings.updateDownloadConcurrencyLimit - 1)
                        .toDouble()
                        .clamp(0, 4),
                    defaultValue: 0.0,
                    min: 0,
                    max: 4,
                    divisions: 4,
                    labelBuilder: (v) => (v.round() + 1).toString(),
                    onChanged: (val) {
                      settings.updateDownloadConcurrencyLimit = val.round() + 1;
                    },
                  ),
                ),
              ],
            ),
        ];

        final List<Widget> beforeChildren = [
          // Another build of the app already installed
          if (_matches(
            tr('askAboutOtherInstalledBuilds'),
            desc: tr('askAboutOtherInstalledBuildsDescription'),
          ))
            SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.layers_outlined,
                active: behaviorSettings.askAboutOtherInstalledBuilds,
              ),
              title: Text(tr('askAboutOtherInstalledBuilds')),
              subtitle: Text(tr('askAboutOtherInstalledBuildsDescription')),
              value: behaviorSettings.askAboutOtherInstalledBuilds,
              onChanged: (v) {
                v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                behaviorSettings.askAboutOtherInstalledBuilds = v;
              },
            ),
          if (_matches(
            tr('askAboutOtherInstalledBuilds'),
            desc: tr('askAboutOtherInstalledBuildsDescription'),
          ))
            const _ForgetVariantChoicesTile(),
          // App Verifier
          if (_matches(
            tr('beforeNewInstallsShareToAppVerifier'),
            desc: tr('beforeNewInstallsShareToAppVerifierDescription'),
          ))
            SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.verified_user_outlined,
                active: behaviorSettings.beforeNewInstallsShareToAppVerifier,
              ),
              title: Text(tr('beforeNewInstallsShareToAppVerifier')),
              subtitle: Text(
                tr('beforeNewInstallsShareToAppVerifierDescription'),
              ),
              value: behaviorSettings.beforeNewInstallsShareToAppVerifier,
              onChanged: (v) {
                v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                behaviorSettings.beforeNewInstallsShareToAppVerifier = v;
              },
            ),
          // Install Unknown Apps (system settings shortcut)
          if (_matches(tr('installUnknownApps')))
            ListTile(
              leading: buildSettingsIconBadge(
                context,
                Icons.install_mobile_outlined,
              ),
              title: Text(tr('installUnknownApps')),
              trailing: const Icon(Icons.open_in_new, size: 18),
              onTap: () async {
                try {
                  await AppInstallService.openInstallUnknownAppsSettings(
                    AppConstants.obtainiumPlusId,
                  );
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(tr('error'))));
                  }
                }
              },
            ),
        ];

        final List<Widget> sourceChildren = [
          // Allow Third-Party Sources
          if (_matches(
            tr('allowThirdPartySources'),
            desc: tr('allowThirdPartySourcesDescription'),
          ))
            SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.source_outlined,
                active: behaviorSettings.allowThirdPartySources,
              ),
              title: Text(tr('allowThirdPartySources')),
              subtitle: Text(tr('allowThirdPartySourcesDescription')),
              value: behaviorSettings.allowThirdPartySources,
              onChanged: (v) {
                v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                behaviorSettings.allowThirdPartySources = v;
              },
            ),
          // Use Play Store App Links
          if (_matches(
            tr('usePlayStoreAppLinks'),
            desc: tr('usePlayStoreAppLinksDescription'),
          ))
            SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.storefront_outlined,
                active: behaviorSettings.usePlayStoreAppLinks,
              ),
              title: Text(tr('usePlayStoreAppLinks')),
              subtitle: Text(tr('usePlayStoreAppLinksDescription')),
              value: behaviorSettings.usePlayStoreAppLinks,
              onChanged: (v) {
                v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                behaviorSettings.usePlayStoreAppLinks = v;
              },
            ),
          // MicroG Compat Hub
          if (_matches(
            tr('plusEnableMicroGHub'),
            desc: tr('plusEnableMicroGHubDescription'),
            isAdvanced: true,
          ))
            buildFeatureToggle<PlusSettingsProvider>(
              context,
              icon: Icons.hub_outlined,
              title: tr('plusEnableMicroGHub'),
              subtitle: tr('plusEnableMicroGHubDescription'),
              value: (s) => s.plusEnableMicroGHub,
              onChanged: (s, v) => s.plusEnableMicroGHub = v,
            ),
          // Android certificate store (embedded Cronet vs dart:io)
          if (_matches(
            tr('certificatePinning'),
            desc: tr('certificatePinningAdditiveHelp'),
          ))
            const _CertificatePinningTile(),
          if (_matches(
            tr('androidCertStore'),
            desc: tr('androidCertStoreHelp'),
          ))
            const _AndroidCertStoreTile(),
        ];

        final List<Widget> moreChildren = [
          // Standalone Installer
          if (_matches(
            tr('plusEnableStandaloneInstaller'),
            desc: tr('plusEnableStandaloneInstallerDescription'),
          ))
            buildFeatureToggle<PlusSettingsProvider>(
              context,
              icon: Icons.install_mobile_outlined,
              title: tr('plusEnableStandaloneInstaller'),
              subtitle: tr('plusEnableStandaloneInstallerDescription'),
              value: (s) => s.plusEnableStandaloneInstaller,
              onChanged: (s, v) => s.plusEnableStandaloneInstaller = v,
            ),
          // Smart Retries & Caching
          if (_matches(
            tr('plusSmartRetries'),
            desc: tr('plusSmartRetriesDescription'),
            isAdvanced: true,
          ))
            buildFeatureToggle<PlusSettingsProvider>(
              context,
              icon: Icons.bolt_outlined,
              title: tr('plusSmartRetries'),
              subtitle: tr('plusSmartRetriesDescription'),
              value: (s) => s.plusEnableSmartRetries,
              onChanged: (s, v) => s.plusEnableSmartRetries = v,
            ),
          // Update Ownership (Android 14+)
          if (_matches(
            tr('plusUpdateOwnership'),
            desc: tr('plusUpdateOwnershipDescription'),
            isAdvanced: true,
          ))
            buildFeatureToggle<PlusSettingsProvider>(
              context,
              icon: Icons.security_update_good_rounded,
              title: tr('plusUpdateOwnership'),
              subtitle: tr('plusUpdateOwnershipDescription'),
              value: (s) => s.plusEnableUpdateOwnership,
              onChanged: (s, v) => s.plusEnableUpdateOwnership = v,
            ),
          // User Pre-approval (Android 14+)
          if (_matches(
            tr('plusUserPreapproval'),
            desc: tr('plusUserPreapprovalDescription'),
            isAdvanced: true,
          ))
            buildFeatureToggle<PlusSettingsProvider>(
              context,
              icon: Icons.touch_app_outlined,
              title: tr('plusUserPreapproval'),
              subtitle: tr('plusUserPreapprovalDescription'),
              value: (s) => s.plusEnableUserPreapproval,
              onChanged: (s, v) => s.plusEnableUserPreapproval = v,
            ),
          // Import Installed Apps
          if (_matches(
            tr('importInstalledApps'),
            desc: tr('importInstalledAppsDescription'),
          ))
            ListTile(
              leading: buildSettingsIconBadge(
                context,
                Icons.install_mobile_rounded,
                active: true,
              ),
              title: Text(tr('importInstalledApps')),
              subtitle: Text(tr('importInstalledAppsDescription')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                AppHaptics.selectionClick();
                showSystemAppSelectorSheet(context: context);
              },
            ),
        ];

        bool present(List<Widget> ws) =>
            ws.any((w) => !(w is SizedBox && w.child == null));
        String? label(String key) => isSearching ? null : tr(key);
        final moreBody = present(moreChildren)
            ? ExpressiveSettingsGroup(
                title: label('settingsMore'),
                persistKey: 'install.more',
                icon: Icons.more_horiz_rounded,
                children: moreChildren,
              )
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (present(methodChildren) || present(installerChildren))
              ExpressiveSettingsGroup(
                title: label('installerMethodLabel'),
                description: isSearching ? null : tr('installationGroupDesc'),
                persistKey: 'installation_method',
                icon: Icons.install_mobile_rounded,
                children: [...methodChildren, ...installerChildren],
              ),
            if (present(downloadChildren))
              ExpressiveSettingsGroup(
                title: label('settingsGroupDownloads'),
                persistKey: 'install.downloads',
                icon: Icons.file_download_outlined,
                children: downloadChildren,
              ),
            if (present(beforeChildren))
              ExpressiveSettingsGroup(
                title: label('settingsGroupBeforeInstalling'),
                persistKey: 'install.before',
                icon: Icons.fact_check_outlined,
                children: beforeChildren,
              ),
            if (present(sourceChildren))
              ExpressiveSettingsGroup(
                title: label('settingsGroupSources'),
                persistKey: 'install.sources',
                icon: Icons.source_outlined,
                children: sourceChildren,
              ),
            AppBehaviorSection(
              searchQuery: widget.searchQuery,
              showAdvancedSettings: widget.showAdvancedSettings,
              part: AppBehaviorPart.safety,
            ),
            if (moreBody != null)
              isSearching
                  ? moreBody
                  : ExpressiveSettingsGroup(
                      persistKey: 'install.moreLink',
                      children: [
                        SettingsSubpageLink.more(
                          subtitle: tr('settingsMoreInstallDesc'),
                          searching: false,
                          child: moreBody,
                        ),
                      ],
                    ),
          ],
        );
      },
    );
  }

  /// Unified installer method picker — replaces the old separate Shizuku and
  /// Root switches with a single radio group that also shows availability.
  Widget _buildInstallerMethodSelector(
    BuildContext context,
    BehaviorSettingsProvider behaviorSettings,
    PlusSettingsProvider plusSettings,
  ) {
    final currentMode = behaviorSettings.installerMode;
    final shizukuAvailable = _installedShizukuPkg != null && _isShizukuGranted;
    final shizukuInstalled = _installedShizukuPkg != null;
    final isShizukuPlus = _installedShizukuPkg == AppConstants.shizukuPlusId;
    final hasExternal =
        behaviorSettings.externalInstallerPackage != null &&
        behaviorSettings.externalInstallerPackage!.isNotEmpty;

    Future<void> onSelectShizuku() async {
      AppHaptics.selectionClick();
      final shizukuInstaller = ShizukuInstaller(
        SettingsProvider(behaviorSettings.prefs),
      );
      final resCode = await shizukuInstaller.checkPermissionWithRetry();
      final isGranted =
          resCode?.startsWith('authorized') == true ||
          resCode?.startsWith('granted') == true;
      if (isGranted) {
        behaviorSettings.useShizuku = true;
        behaviorSettings.installerMode = 'shizuku';
        _checkShizukuStatus();
        return;
      }
      // Keep the current choice: a stopped Shizuku (e.g. after a reboot)
      // shouldn't silently switch an existing Shizuku user to the system
      // installer; installs fall back on their own when allowed.
      if (!context.mounted) return;
      final pkg = await ShizukuInstaller.getInstalledShizukuPackageId();
      if (pkg == null) {
        _showError(context, ObtainiumError(tr('shizukuNotInstalled')));
        return;
      }
      final isPlus = pkg == AppConstants.shizukuPlusId;
      switch (resCode) {
        case 'binder_not_found':
        case 'services_not_found':
        case null:
          _showError(
            context,
            ObtainiumError(
              isPlus
                  ? tr('shizukuPlusServiceStopped')
                  : tr('shizukuBinderNotFound'),
            ),
          );
        case 'old_shizuku':
          _showError(context, ObtainiumError(tr('shizukuOld')));
        case 'old_android_with_adb':
          _showError(context, ObtainiumError(tr('shizukuOldAndroidWithADB')));
        case 'denied':
          _showError(context, ObtainiumError(tr('shizukuPermissionDenied')));
        default:
          _showError(context, ObtainiumError(tr('shizukuBinderNotFound')));
      }
      _checkShizukuStatus();
    }

    Widget buildChip(String label, {bool available = true, Color? color}) {
      final chipColor =
          color ??
          (available
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHighest);
      final textColor = available
          ? Theme.of(context).colorScheme.onPrimaryContainer
          : Theme.of(context).colorScheme.onSurfaceVariant;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: chipColor,
          borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.pill),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
      );
    }

    Widget buildOption({
      required String mode,
      required IconData icon,
      required String title,
      required String description,
      Widget? chip,
      bool enabled = true,
    }) {
      final selected = currentMode == mode;
      Future<void> onActivate() async {
        if (mode == 'shizuku') {
          await onSelectShizuku();
        } else {
          AppHaptics.selectionClick();
          behaviorSettings.useShizuku = false;
          behaviorSettings.installerMode = mode;
        }
      }

      return ScaleTouchWrapper(
        scaleDownFactor: 0.98,
        hapticOnPressDown: enabled,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Radio<String>(
                value: mode,
                groupValue: currentMode,
                onChanged: enabled ? (_) => onActivate() : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: selected && enabled
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            title,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: enabled
                                      ? (selected
                                            ? Theme.of(
                                                context,
                                              ).colorScheme.onSurface
                                            : null)
                                      : Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                        if (chip != null) ...[
                          const SizedBox(width: 6),
                          AnimatedSwitcher(
                            duration: AppMotion.duration(
                              context,
                              const Duration(milliseconds: 200),
                            ),
                            child: KeyedSubtree(
                              key: ValueKey(chip.hashCode),
                              child: chip,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: 16,
            right: 16,
            top: 12,
            bottom: 2,
          ),
          child: Row(
            children: [
              Icon(
                Icons.install_mobile_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                tr('installerMethodLabel'),
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),

        buildOption(
          mode: 'system',
          icon: Icons.android_rounded,
          title: tr('installMethodSystem'),
          description: tr('installMethodSystemDescription'),
        ),

        buildOption(
          mode: 'shizuku',
          icon: isShizukuPlus
              ? Icons.electric_bolt_rounded
              : Icons.terminal_outlined,
          title: shizukuInstalled
              ? (isShizukuPlus ? 'Shizuku+' : tr('installMethodShizuku'))
              : tr('installMethodShizuku'),
          description: shizukuAvailable
              ? tr('installMethodShizukuDescription')
              : shizukuInstalled
              ? tr('shizukuBinderNotFound')
              : tr('shizukuNotInstalled'),
          chip: shizukuAvailable
              ? buildChip(tr('installerAvailable'))
              : buildChip(tr('installerUnavailable'), available: false),
        ),

        buildOption(
          mode: 'root',
          icon: Icons.admin_panel_settings_outlined,
          title: tr('installMethodRoot'),
          description: tr('installMethodRootDescription'),
        ),

        if (hasExternal)
          buildOption(
            mode: 'external',
            icon: Icons.open_in_new_rounded,
            title: tr('installMethodExternal'),
            description: tr('installMethodExternalDescription'),
          ),

        // Shizuku sub-options — only shown when mode is shizuku
        AnimatedSize(
          duration: Duration(
            milliseconds: plusSettings.plusEnableEnhancedAnimations ? 280 : 0,
          ),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: currentMode == 'shizuku'
              ? ConnectedSettingContainer(
                  label: shizukuInstalled && isShizukuPlus
                      ? 'Shizuku+'
                      : tr('installMethodShizuku'),
                  margin: const EdgeInsets.only(
                    left: 20,
                    right: 16,
                    top: 4,
                    bottom: 8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (plusSettings.plusSettingsUseHeroCards)
                        const ShizukuStatusCard(
                          margin: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                        ),

                      SwitchListTile.adaptive(
                        dense: true,
                        secondary: const Icon(Icons.shop_outlined, size: 20),
                        title: Text(tr('shizukuPretendToBeGooglePlay')),
                        subtitle: Text(
                          tr('shizukuPretendToBeGooglePlayDescription'),
                        ),
                        value: behaviorSettings.shizukuPretendToBeGooglePlay,
                        onChanged: (v) {
                          v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                          behaviorSettings.shizukuPretendToBeGooglePlay = v;
                        },
                      ),

                      SwitchListTile.adaptive(
                        dense: true,
                        secondary: const Icon(
                          Icons.swap_horiz_rounded,
                          size: 20,
                        ),
                        title: Text(tr('shizukuFallbackToSystem')),
                        subtitle: Text(
                          tr('shizukuFallbackToSystemDescription'),
                        ),
                        value: behaviorSettings.shizukuFallbackToSystem,
                        onChanged: (v) {
                          v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                          behaviorSettings.shizukuFallbackToSystem = v;
                        },
                      ),

                      // The status card has its own latency retest; only
                      // offer this one when the card is hidden.
                      if (_isShizukuGranted &&
                          !plusSettings.plusSettingsUseHeroCards)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.speed_rounded,
                            size: 20,
                            color: Theme.of(context).colorScheme.tertiary,
                          ),
                          title: AnimatedSwitcher(
                            duration: Duration(
                              milliseconds:
                                  plusSettings.plusEnableEnhancedAnimations
                                  ? 200
                                  : 0,
                            ),
                            child: Text(
                              _isTestingBinder
                                  ? tr('testingBinder')
                                  : _binderLatencyMs != null
                                  ? tr(
                                      'binderLatency',
                                      args: ['$_binderLatencyMs'],
                                    )
                                  : tr('testBinderConnection'),
                              key: ValueKey<String>(
                                _isTestingBinder
                                    ? 'testing'
                                    : _binderLatencyMs != null
                                    ? 'result_$_binderLatencyMs'
                                    : 'idle',
                              ),
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color:
                                        _binderLatencyMs != null &&
                                            !_isTestingBinder
                                        ? (_binderLatencyMs! < 50
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.primary
                                              : _binderLatencyMs! < 120
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.tertiary
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.error)
                                        : null,
                                  ),
                            ),
                          ),
                          trailing: _isTestingBinder
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: ExpressiveCircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : AppFilledButton.tonal(
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  onPressed: () {
                                    AppHaptics.selectionClick();
                                    _testBinderLatency();
                                  },
                                  child: Text(
                                    _binderLatencyMs != null
                                        ? tr('diagRetest')
                                        : tr('diagTest'),
                                  ),
                                ),
                        ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),

        AnimatedOpacity(
          opacity:
              (currentMode == 'shizuku' &&
                  behaviorSettings.shizukuFallbackToSystem)
              ? 1.0
              : 0.0,
          duration: Duration(
            milliseconds: plusSettings.plusEnableEnhancedAnimations
                ? AppConstants.mediumAnimationMs
                : 0,
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
            child: Row(
              children: [
                Icon(
                  Icons.swap_horiz_rounded,
                  size: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  tr('installerFallbackLabel'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showError(BuildContext context, ObtainiumError error) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(error.message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// Clears every app's "Don't ask again" from the another-build dialog. Only
/// shown while at least one app has it set.
class _ForgetVariantChoicesTile extends StatelessWidget {
  const _ForgetVariantChoicesTile();

  @override
  Widget build(BuildContext context) {
    final appsProvider = context.watch<AppsProvider>();
    final remembered = appsProvider.apps.values
        .map((a) => a.app)
        .where(
          (a) => a.additionalSettings.containsKey(
            AppVariantService.rememberedChoiceKey,
          ),
        )
        .toList();
    if (remembered.isEmpty) return const SizedBox.shrink();
    return ListTile(
      leading: buildSettingsIconBadge(context, Icons.restart_alt_rounded),
      title: Text(tr('forgetVariantChoices')),
      subtitle: Text(
        plural('forgetVariantChoicesDescription', remembered.length),
      ),
      onTap: () async {
        AppHaptics.selectionClick();
        for (final a in remembered) {
          a.additionalSettings.remove(AppVariantService.rememberedChoiceKey);
        }
        await appsProvider.saveApps(remembered);
      },
    );
  }
}

/// "Use Android certificate store" row: on by default; shown off and disabled
/// while Android blocks dynamic code loading (Cronet cannot run then).
class _AndroidCertStoreTile extends StatelessWidget {
  const _AndroidCertStoreTile();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final blocked = settings.memoryDclRestricted;
    final enabled = settings.useAndroidCertStore && !blocked;
    return SwitchListTile.adaptive(
      secondary: buildSettingsIconBadge(
        context,
        Icons.verified_user_outlined,
        active: enabled,
      ),
      title: Text(tr('androidCertStore')),
      subtitle: Text(
        blocked
            ? tr('androidCertStoreUnavailable')
            : tr('androidCertStoreHelp'),
      ),
      value: enabled,
      onChanged: blocked
          ? null
          : (v) {
              v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              settings.useAndroidCertStore = v;
            },
    );
  }
}

/// Opens the certificate pinning page (built-in and user-managed pin sets).
class _CertificatePinningTile extends StatelessWidget {
  const _CertificatePinningTile();

  @override
  Widget build(BuildContext context) {
    final enabled = context.select<SettingsProvider, bool>(
      (s) => s.enableCertificatePinning,
    );
    return ListTile(
      leading: buildSettingsIconBadge(
        context,
        Icons.push_pin_outlined,
        active: enabled,
      ),
      title: Text(tr('certificatePinning')),
      subtitle: Text(tr(enabled ? 'enabled' : 'disabled')),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          traversalEdgeBehavior: traversalEdgeBehaviorFor(context),
          builder: (_) => const CertificatePinningPage(),
        ),
      ),
    );
  }
}

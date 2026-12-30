import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/components/settings/connected_setting_container.dart';
import 'package:obtainium/components/settings/expressive_settings_group.dart';
import 'package:obtainium/components/settings/notification_settings_section.dart';
import 'package:obtainium/components/settings/settings_sections.dart';
import 'package:obtainium/components/settings/settings_feature_toggle.dart';
import 'package:obtainium/components/settings/settings_slider_tile.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/providers/behavior_settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'dart:async';
import 'package:obtainium/providers/logs_provider.dart';
import 'package:obtainium/services/background_update_service.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/utils/motion.dart';
import 'package:obtainium/utils/nav_helper.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';

/// Updates & notifications tab: checking, "only when" guards, what to
/// update, notifications and a More… page.
/// PERFORMANCE: Extracted to reduce unnecessary rebuilds
class UpdateSettingsSection extends StatelessWidget {
  final bool showIntervalLabel;
  final Function(bool) onIntervalLabelChange;
  final Future<AndroidDeviceInfo>? androidInfoFuture;
  final String? searchQuery;
  final bool? showAdvancedSettings;

  const UpdateSettingsSection({
    super.key,
    required this.showIntervalLabel,
    required this.onIntervalLabelChange,
    required this.androidInfoFuture,
    this.searchQuery,
    this.showAdvancedSettings,
  });

  bool _matches(String text, {bool isAdvanced = false, String? desc}) {
    if (isAdvanced && !(showAdvancedSettings ?? false)) return false;
    if (searchQuery == null || searchQuery!.isEmpty) return true;
    final q = searchQuery!.toLowerCase();
    return text.toLowerCase().contains(q) ||
        (desc != null && desc.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final bool isSearching = searchQuery != null && searchQuery!.isNotEmpty;
    String? label(String key) => isSearching ? null : tr(key);
    bool present(List<Widget> ws) =>
        ws.any((w) => !(w is SizedBox && w.child == null));

    // Update Health status row; the related-links bar no longer repeats it.
    final healthChildren = <Widget>[
      if (_matches(tr('updateHealth'), desc: tr('updateHealthSubtitle')))
        ListTile(
          title: Text(tr('updateHealth')),
          subtitle: Text(tr('updateHealthSubtitle')),
          leading: buildSettingsIconBadge(
            context,
            Icons.healing_outlined,
            active: true,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => NavHelper.pushUpdateHealthPage(context),
        ),
    ];

    final checkingChildren = <Widget>[
      if (_matches(tr('runBgCheckNow')))
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: _RunBgUpdateCheckNowButton(),
        ),
      if (_matches(tr('checkOnStart'), desc: tr('checkOnStartDescription')))
        Consumer<UpdateSettingsProvider>(
          builder: (context, updateSettings, _) => SwitchListTile.adaptive(
            secondary: buildSettingsIconBadge(
              context,
              Icons.power_settings_new_outlined,
              active: updateSettings.checkOnStart,
            ),
            title: Text(tr('checkOnStart')),
            subtitle: Text(tr('checkOnStartDescription')),
            value: updateSettings.checkOnStart,
            onChanged: (val) {
              val ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              updateSettings.checkOnStart = val;
            },
          ),
        ),
      if (_matches(tr('bgUpdateCheckInterval'))) _buildIntervalSlider(context),
      if (_matches(tr('useRefreshButton')) &&
          !context.read<SettingsProvider>().isTV)
        Consumer<UpdateSettingsProvider>(
          builder: (context, updateSettings, _) => SwitchListTile.adaptive(
            secondary: buildSettingsIconBadge(
              context,
              Icons.refresh_rounded,
              active: updateSettings.useRefreshButton,
            ),
            title: Text(tr('useRefreshButton')),
            value: updateSettings.useRefreshButton,
            onChanged: (val) {
              val ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              updateSettings.useRefreshButton = val;
            },
          ),
        ),
      _buildScheduleOptions(context),
    ];

    // Only when: the three-way background guards, then what gets checked
    // and how the check runs.
    final wifiGuardMatches =
        _matches(tr('whenNotOnWiFi')) || _matches(tr('bgUpdateRequiresWifi'));
    final chargingGuardMatches =
        _matches(tr('whenNotCharging')) ||
        _matches(tr('bgUpdateRequiresCharging'));
    final onlyWhenChildren = <Widget>[
      if (wifiGuardMatches)
        _buildBgGuardTile(
          context,
          icon: Icons.wifi_off_outlined,
          title: tr('whenNotOnWiFi'),
          getValue: (s) => s.bgGuardOnWiFi,
          setValue: (s, v) => s.bgGuardOnWiFi = v,
        ),
      if (chargingGuardMatches)
        _buildBgGuardTile(
          context,
          icon: Icons.battery_alert_outlined,
          title: tr('whenNotCharging'),
          getValue: (s) => s.bgGuardWhileCharging,
          setValue: (s, v) => s.bgGuardWhileCharging = v,
        ),
      if (_matches(
        tr('onlyCheckInstalledOrTrackOnlyApps'),
        desc: tr('onlyCheckInstalledOrTrackOnlyAppsDescription'),
      ))
        Consumer<UpdateSettingsProvider>(
          builder: (context, s, _) => SwitchListTile.adaptive(
            secondary: buildSettingsIconBadge(
              context,
              Icons.check_circle_outline,
              active: s.onlyCheckInstalledOrTrackOnlyApps,
            ),
            title: Text(tr('onlyCheckInstalledOrTrackOnlyApps')),
            subtitle: Text(tr('onlyCheckInstalledOrTrackOnlyAppsDescription')),
            value: s.onlyCheckInstalledOrTrackOnlyApps,
            onChanged: (v) {
              v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              s.onlyCheckInstalledOrTrackOnlyApps = v;
            },
          ),
        ),
      if (_matches(tr('checkSystemDisabledApps')))
        Consumer<UpdateSettingsProvider>(
          builder: (context, s, _) => SwitchListTile.adaptive(
            secondary: buildSettingsIconBadge(
              context,
              Icons.block_outlined,
              active: s.checkSystemDisabledApps,
            ),
            title: Text(tr('checkSystemDisabledApps')),
            subtitle: Text(tr('checkSystemDisabledAppsHelp')),
            value: s.checkSystemDisabledApps,
            onChanged: (v) {
              v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              s.checkSystemDisabledApps = v;
            },
          ),
        ),
      _buildForegroundServiceSection(context),
    ];

    final whatChildren = <Widget>[
      _buildPerformanceAndSources(context, more: false),
      if (_matches(tr('allowAddingAppsWithoutCheck')))
        Consumer<UpdateSettingsProvider>(
          builder: (context, updateSettings, _) => SwitchListTile.adaptive(
            secondary: buildSettingsIconBadge(
              context,
              Icons.add_circle_outline,
              active: updateSettings.allowAddingAppsWithoutCheck,
            ),
            title: Text(tr('allowAddingAppsWithoutCheck')),
            subtitle: Text(tr('allowAddingAppsWithoutCheckHelp')),
            value: updateSettings.allowAddingAppsWithoutCheck,
            onChanged: (value) {
              value ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              updateSettings.allowAddingAppsWithoutCheck = value;
            },
          ),
        ),
      if (_matches(
        tr('excludedCategoriesFromChecks'),
        desc: tr('excludedCategoriesFromChecksDescription'),
      ))
        const _ExcludedCategoriesTile(),
    ];

    final moreChildren = <Widget>[
      _buildConcurrencyLimitTile(context),
      _buildPerformanceAndSources(context, more: true),
      if (_matches(
        tr('xiaomiBatteryTroubleshooting'),
        desc: tr('xiaomiBatteryTroubleshootingDescription'),
      ))
        _buildXiaomiTroubleshooting(context),
    ];
    final moreBody = present(moreChildren)
        ? ExpressiveSettingsGroup(
            title: label('settingsMore'),
            persistKey: 'updates.more',
            icon: Icons.more_horiz_rounded,
            children: moreChildren,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (present(healthChildren))
          ExpressiveSettingsGroup(
            persistKey: 'updates.health',
            children: healthChildren,
          ),
        if (present(checkingChildren))
          ExpressiveSettingsGroup(
            title: label('settingsGroupChecking'),
            description: isSearching ? null : tr('updatesGroupDesc'),
            persistKey: 'updates_schedule',
            icon: Icons.schedule_rounded,
            children: checkingChildren,
          ),
        if (present(onlyWhenChildren))
          ExpressiveSettingsGroup(
            title: label('settingsGroupOnlyWhen'),
            description: isSearching ? null : tr('deviceOptionsGroupDesc'),
            persistKey: 'updates_constraints',
            icon: Icons.battery_charging_full_rounded,
            children: onlyWhenChildren,
          ),
        if (present(whatChildren))
          ExpressiveSettingsGroup(
            title: label('settingsGroupWhatToUpdate'),
            description: isSearching ? null : tr('updateOptionsGroupDesc'),
            persistKey: 'updates_performance',
            icon: Icons.rule_rounded,
            children: whatChildren,
          ),
        NotificationSettingsSection(
          searchQuery: searchQuery,
          showAdvancedSettings: showAdvancedSettings,
        ),
        if (moreBody != null)
          isSearching
              ? moreBody
              : ExpressiveSettingsGroup(
                  persistKey: 'updates.moreLink',
                  children: [
                    SettingsSubpageLink.more(
                      subtitle: tr('settingsMoreUpdatesDesc'),
                      searching: false,
                      child: moreBody,
                    ),
                  ],
                ),
      ],
    );
  }

  Widget _buildConcurrencyLimitTile(BuildContext context) {
    if (!_matches(
      tr('plusUpdateCheckConcurrency'),
      desc: tr('plusUpdateCheckConcurrencyDescription'),
      isAdvanced: true,
    )) {
      return const SizedBox.shrink();
    }
    return Consumer<SettingsProvider>(
      builder: (context, settings, _) {
        const steps = [1, 2, 4, 6, 8, 12];
        final idx = steps.indexOf(settings.updateCheckConcurrencyLimit);
        final sliderVal = (idx < 0 ? 3 : idx).toDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsSliderTile(
              icon: Icons.speed_outlined,
              title: tr('plusUpdateCheckConcurrency'),
              subtitle: tr('plusUpdateCheckConcurrencyDescription'),
              value: sliderVal,
              defaultValue: 3.0,
              min: 0,
              max: 5,
              divisions: 5,
              labelBuilder: (v) => steps[v.round().clamp(0, 5)].toString(),
              onChanged: (val) {
                settings.updateCheckConcurrencyLimit =
                    steps[val.round().clamp(0, 5)];
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildForegroundServiceSection(BuildContext context) {
    if (!_matches(tr('foregroundServiceExplanation')) &&
        !_matches(tr('foregroundServiceTitle'))) {
      return const SizedBox.shrink();
    }
    return Consumer<UpdateSettingsProvider>(
      builder: (context, settings, child) {
        return SwitchListTile.adaptive(
          secondary: buildSettingsIconBadge(
            context,
            Icons.run_circle_outlined,
            active: settings.useFGService,
          ),
          title: Text(tr('foregroundServiceTitle')),
          subtitle: Text(tr('foregroundServiceDesc')),
          value: settings.useFGService,
          onChanged: (value) {
            value ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
            settings.useFGService = value;
          },
        );
      },
    );
  }

  Widget _buildXiaomiTroubleshooting(BuildContext context) {
    return FutureBuilder<AndroidDeviceInfo>(
      future: androidInfoFuture,
      builder: (ctx, snapshot) {
        if (snapshot.hasData) {
          final device = snapshot.data!;
          final isXiaomi =
              [
                'xiaomi',
                'poco',
                'redmi',
              ].contains(device.manufacturer.toLowerCase()) ||
              ['xiaomi', 'poco', 'redmi'].contains(device.brand.toLowerCase());

          if (isXiaomi) {
            return ListTile(
              leading: Builder(
                builder: (ctx) => buildSettingsIconBadge(
                  ctx,
                  Icons.battery_alert_outlined,
                  active: true,
                  accentColor: Theme.of(ctx).colorScheme.tertiary,
                ),
              ),
              title: Text(tr('xiaomiBatteryTroubleshooting')),
              subtitle: Text(tr('xiaomiBatteryTroubleshootingDescription')),
              onTap: () => showXiaomiTroubleshootingDialog(context),
            );
          }
        }
        return const SizedBox.shrink();
      },
    );
  }

  void showXiaomiTroubleshootingDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => buildXiaomiTroubleshootingDialog(ctx),
    );
  }

  Widget buildXiaomiTroubleshootingDialog(BuildContext context) {
    return GlassDialog(
      title: tr('xiaomiTroubleshootingTitle'),
      icon: Icons.battery_alert_outlined,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('xiaomiTroubleshootingDescription')),
          const SizedBox(height: 24),
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.94,
            child: AppFilledButton.tonalIcon(
              onPressed: () {
                AppHaptics.selectionClick();
                AppInstallService.openXiaomiAutostartSettings();
              },
              icon: const Icon(Icons.play_arrow_outlined),
              label: Text(tr('enableAutostart')),
            ),
          ),
          const SizedBox(height: 8),
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.94,
            child: AppFilledButton.tonalIcon(
              onPressed: () {
                AppHaptics.selectionClick();
                AppInstallService.openXiaomiBatterySaverSettings();
              },
              icon: const Icon(Icons.battery_saver_outlined),
              label: Text(tr('disableBatterySaver')),
            ),
          ),
        ],
      ),
      actions: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: AppFilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('ok')),
          ),
        ),
      ],
    );
  }

  Widget _buildIntervalSlider(BuildContext context) {
    return Consumer<UpdateSettingsProvider>(
      builder: (context, updateSettings, child) {
        return SettingsSliderTile(
          icon: Icons.history_toggle_off_outlined,
          title: tr('bgUpdateCheckInterval'),
          value: updateSettings.updateIntervalSliderVal,
          min: 0,
          max: updateSettings.updateIntervalNodes.length.toDouble(),
          divisions: updateSettings.updateIntervalNodes.length * 20,
          labelBuilder: (_) {
            // Startup skips the label (translations aren't loaded yet), so
            // the badge stayed blank until the slider was first dragged.
            if (updateSettings.updateIntervalLabel.isEmpty) {
              updateSettings.processIntervalSliderValue(
                updateSettings.updateIntervalSliderVal,
                notify: false,
              );
            }
            return updateSettings.updateIntervalLabel;
          },
          onChanged: (value) {
            updateSettings.updateIntervalSliderVal = value;
            updateSettings.processIntervalSliderValue(value);
            onIntervalLabelChange(false);
          },
          onChangeEnd: (_) => onIntervalLabelChange(true),
        );
      },
    );
  }

  /// What background runs may do while a condition (Wi-Fi, charging) is
  /// unmet: nothing, check only, or check and install (upstream #3370).
  Widget _buildBgGuardTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required BgGuardMode Function(UpdateSettingsProvider) getValue,
    required void Function(UpdateSettingsProvider, BgGuardMode) setValue,
  }) {
    final updateSettings = context.watch<UpdateSettingsProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: buildSettingsIconBadge(context, icon),
          title: Text(title),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<BgGuardMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: BgGuardMode.nothing,
                  label: Text(tr('bgGuardNothing')),
                ),
                ButtonSegment(
                  value: BgGuardMode.checksOnly,
                  label: Text(tr('bgGuardChecksOnly')),
                ),
                ButtonSegment(
                  value: BgGuardMode.checksAndUpdates,
                  label: Text(tr('bgGuardChecksAndUpdates')),
                ),
              ],
              selected: {getValue(updateSettings)},
              onSelectionChanged: (value) {
                AppHaptics.selectionClick();
                setValue(updateSettings, value.first);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildScheduleOptions(BuildContext context) {
    return Consumer2<UpdateSettingsProvider, PlusSettingsProvider>(
      builder: (context, updateSettings, plusSettings, child) {
        return Column(
          children: [
            if (_matches(tr('checkUpdateOnDetailPage')))
              SwitchListTile.adaptive(
                secondary: buildSettingsIconBadge(
                  context,
                  Icons.description_outlined,
                  active: updateSettings.checkUpdateOnDetailPage,
                ),
                title: Text(tr('checkUpdateOnDetailPage')),
                value: updateSettings.checkUpdateOnDetailPage,
                onChanged: (value) {
                  value ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                  updateSettings.checkUpdateOnDetailPage = value;
                },
              ),
            if (plusSettings.enableAllPlusFeatures &&
                (_matches(
                      tr('plusEnableUpdateSchedule'),
                      desc: tr('plusEnableUpdateScheduleDescription'),
                    ) ||
                    _matches(tr('updateSchedule')))) ...[
              SwitchListTile.adaptive(
                secondary: buildSettingsIconBadge(
                  context,
                  Icons.schedule_outlined,
                  active: updateSettings.useUpdateSchedule,
                ),
                title: Text(tr('plusEnableUpdateSchedule')),
                subtitle: Text(
                  updateSettings.useUpdateSchedule
                      ? updateSettings.getScheduleDescription()
                      : tr('plusEnableUpdateScheduleDescription'),
                ),
                value: updateSettings.useUpdateSchedule,
                onChanged: (v) {
                  v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                  plusSettings.plusEnableUpdateSchedule = v;
                  updateSettings.useUpdateSchedule = v;
                },
              ),
              if (updateSettings.useUpdateSchedule)
                ConnectedSettingContainer(
                  child: ListTile(
                    leading: buildSettingsIconBadge(
                      context,
                      Icons.edit_calendar_rounded,
                      active: true,
                    ),
                    title: Text(tr('updateSchedule')),
                    subtitle: Text(updateSettings.getScheduleDescription()),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _showScheduleDialog(context, updateSettings),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  /// [more] false: release channel, source and auto-update rules ("What to
  /// update"); true: the beta system update scanner (Updates → More…).
  Widget _buildPerformanceAndSources(
    BuildContext context, {
    required bool more,
  }) {
    return Consumer3<
      UpdateSettingsProvider,
      ViewSettingsProvider,
      PlusSettingsProvider
    >(
      builder: (context, updateSettings, viewSettings, plusSettings, child) {
        return Column(
          children: [
            if (!more && _matches(tr('releaseChannel'), isAdvanced: true))
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    leading: buildSettingsIconBadge(
                      context,
                      Icons.history_outlined,
                    ),
                    title: Text(tr('releaseChannel')),
                    subtitle: Text(tr('obtainiumReleaseChannelDescription')),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<String>(
                        segments: [
                          ButtonSegment(
                            value: 'latest',
                            label: Text(tr('latest')),
                            icon: const Icon(Icons.new_releases_outlined),
                          ),
                          ButtonSegment(
                            value: 'dev',
                            label: Text(tr('dev')),
                            icon: const Icon(Icons.bug_report_outlined),
                          ),
                        ],
                        selected: {updateSettings.obtainiumReleaseChannel},
                        onSelectionChanged: (value) {
                          final newValue = value.first;
                          if (newValue == 'dev' &&
                              updateSettings.obtainiumReleaseChannel != 'dev') {
                            showDialog(
                              context: context,
                              builder: (ctx) => GlassDialog(
                                icon: Icons.warning_amber_rounded,
                                title: tr('devChannelWarningTitle'),
                                content: Text(tr('devChannelWarningMessage')),
                                actions: [
                                  ScaleTouchWrapper(
                                    hapticOnPressDown: true,
                                    scaleDownFactor: 0.94,
                                    child: TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: Text(tr('cancel')),
                                    ),
                                  ),
                                  ScaleTouchWrapper(
                                    hapticOnPressDown: true,
                                    scaleDownFactor: 0.94,
                                    child: AppFilledButton(
                                      onPressed: () {
                                        updateSettings.obtainiumReleaseChannel =
                                            'dev';
                                        Navigator.pop(ctx);
                                      },
                                      child: Text(tr('enable')),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          } else {
                            updateSettings.obtainiumReleaseChannel = newValue;
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            Consumer<BehaviorSettingsProvider>(
              builder: (context, behaviorSettings, _) => Column(
                children: [
                  if (!more && _matches(tr('preferredUpdateSource')))
                    _buildSourceChipGrid(context, behaviorSettings),
                  if (more &&
                      plusSettings.enableAllPlusFeatures &&
                      _matches(
                        tr('plusSystemUpdateScanner'),
                        desc: tr('plusSystemUpdateScannerDescription'),
                        isAdvanced: true,
                      ))
                    SwitchListTile.adaptive(
                      secondary: buildSettingsIconBadge(
                        context,
                        Icons.system_update_alt_rounded,
                        active: plusSettings.plusEnableSystemUpdateScanner,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr('plusSystemUpdateScanner'),
                              style: Theme.of(
                                context,
                              ).listTileTheme.titleTextStyle,
                            ),
                          ),
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.tertiaryContainer,
                              borderRadius: BorderRadius.circular(
                                plusSettings.plusGlobalCornerRadius.clamp(
                                  0.0,
                                  12.0,
                                ),
                              ),
                            ),
                            child: Text(
                              tr('beta'),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onTertiaryContainer,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.5,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(tr('plusSystemUpdateScannerDescription')),
                      value: plusSettings.plusEnableSystemUpdateScanner,
                      onChanged: (v) {
                        v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                        plusSettings.plusEnableSystemUpdateScanner = v;
                      },
                    ),
                  if (!more &&
                      plusSettings.enableAllPlusFeatures &&
                      _matches(
                        tr('plusEnableAutoUpdateRules'),
                        desc: tr('plusEnableAutoUpdateRulesDescription'),
                      ))
                    SwitchListTile.adaptive(
                      secondary: buildSettingsIconBadge(
                        context,
                        Icons.rule_outlined,
                        active: plusSettings.plusEnableAutoUpdateRules,
                      ),
                      title: Text(tr('plusEnableAutoUpdateRules')),
                      subtitle: Text(
                        tr('plusEnableAutoUpdateRulesDescription'),
                      ),
                      value: plusSettings.plusEnableAutoUpdateRules,
                      onChanged: (v) {
                        v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                        plusSettings.plusEnableAutoUpdateRules = v;
                      },
                    ),
                  if (!more &&
                      plusSettings.enableAllPlusFeatures &&
                      plusSettings.plusEnableAutoUpdateRules &&
                      _matches(
                        tr('autoUpdateRules'),
                        desc: tr('autoUpdateRulesDescription'),
                      ))
                    ConnectedSettingContainer(
                      child: ListTile(
                        leading: buildSettingsIconBadge(
                          context,
                          Icons.tune_rounded,
                          active: true,
                        ),
                        title: Text(tr('autoUpdateRules')),
                        subtitle: Text(tr('autoUpdateRulesDescription')),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _showAutoUpdateRulesDialog(
                          context,
                          updateSettings,
                          viewSettings,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  static const _sourceOptions = [
    (key: 'direct', labelKey: 'direct', icon: Icons.download_outlined),
    (key: 'play_store', labelKey: 'playStore', icon: Icons.play_arrow_rounded),
    (key: 'aurora', labelKey: 'auroraStore', icon: Icons.auto_awesome_outlined),
    (key: 'github', labelKey: 'github', icon: Icons.code_rounded),
    (key: 'apkpure', labelKey: 'apkpure', icon: Icons.apps_rounded),
  ];

  Widget _buildSourceChipGrid(
    BuildContext context,
    BehaviorSettingsProvider behaviorSettings,
  ) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final animsEnabled = plusSettings.plusEnableEnhancedAnimations;
    final isCompact = plusSettings.plusUseCompactSettings;
    final radius = plusSettings.plusGlobalCornerRadius.clamp(8.0, 20.0);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompact ? 14 : 16,
        isCompact ? 4 : 8,
        isCompact ? 14 : 16,
        6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              buildSettingsIconBadge(context, Icons.store_outlined),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  tr('preferredUpdateSource'),
                  style: Theme.of(context).listTileTheme.titleTextStyle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 3-column chip grid (first row: 3, second row: 2 centered)
          Column(
            children: [
              Row(
                children: _sourceOptions.sublist(0, 3).map((src) {
                  final isSelected =
                      behaviorSettings.preferredUpdateSource == src.key;
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: src == _sourceOptions[2] ? 0 : 6,
                        bottom: 6,
                      ),
                      child: _buildSourceChip(
                        context,
                        src: src,
                        isSelected: isSelected,
                        radius: radius,
                        animsEnabled: animsEnabled,
                        isCompact: isCompact,
                        onTap: () {
                          AppHaptics.selectionClick();
                          behaviorSettings.preferredUpdateSource = src.key;
                        },
                      ),
                    ),
                  );
                }).toList(),
              ),
              Row(
                children: [
                  const Expanded(child: SizedBox()),
                  ..._sourceOptions.sublist(3).map((src) {
                    final isSelected =
                        behaviorSettings.preferredUpdateSource == src.key;
                    return Expanded(
                      flex: 2,
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: src == _sourceOptions[3] ? 0 : 6,
                        ),
                        child: _buildSourceChip(
                          context,
                          src: src,
                          isSelected: isSelected,
                          radius: radius,
                          animsEnabled: animsEnabled,
                          isCompact: isCompact,
                          onTap: () {
                            AppHaptics.selectionClick();
                            behaviorSettings.preferredUpdateSource = src.key;
                          },
                        ),
                      ),
                    );
                  }),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSourceChip(
    BuildContext context, {
    required ({String key, String labelKey, IconData icon}) src,
    required bool isSelected,
    required double radius,
    required bool animsEnabled,
    required bool isCompact,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isM3E = context
        .watch<PlusSettingsProvider>()
        .plusEnableMaterialExpressive;
    final chipShape = CardMetrics.shape(
      radius,
      expressive: isM3E,
      side: BorderSide(
        color: isSelected
            ? colorScheme.primary.withValues(alpha: 0.5)
            : colorScheme.outlineVariant.withValues(alpha: 0.3),
        width: isSelected ? 1.5 : 1.0,
      ),
    );
    return ScaleTouchWrapper(
      hapticOnPressDown: true,
      scaleDownFactor: 0.92,
      child: AnimatedContainer(
        duration: Duration(milliseconds: animsEnabled ? 180 : 0),
        curve: Curves.easeOutCubic,
        height: isCompact ? 34 : 38,
        decoration: ShapeDecoration(
          color: isSelected
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
          shape: chipShape,
        ),
        child: Material(
          color: Colors.transparent,
          shape: CardMetrics.shape(radius, expressive: isM3E),
          child: InkWell(
            customBorder: CardMetrics.shape(radius, expressive: isM3E),
            onTap: onTap,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  src.icon,
                  size: 14,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    tr(src.labelKey),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showScheduleDialog(
    BuildContext context,
    UpdateSettingsProvider settings,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        return GlassDialog(
          title: tr('updateSchedule'),
          icon: Icons.schedule_outlined,
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              final colorScheme = Theme.of(context).colorScheme;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: CardMetrics.innerDecoration(
                          base: context
                              .read<PlusSettingsProvider>()
                              .plusGlobalCornerRadius,
                          expressive: context
                              .read<PlusSettingsProvider>()
                              .plusEnableMaterialExpressive,
                          color: colorScheme.surfaceContainerHigh.withValues(
                            alpha: 0.5,
                          ),
                          borderColor: colorScheme.outlineVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('start'),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                            ),
                            Text(
                              '${settings.updateScheduleStartHour}:00',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            Slider(
                              value: settings.updateScheduleStartHour
                                  .toDouble(),
                              min: 0,
                              max: 23,
                              divisions: 23,
                              onChanged: (val) {
                                AppHaptics.selectionClick();
                                settings.updateScheduleStartHour = val.round();
                                setDialogState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: CardMetrics.innerDecoration(
                          base: context
                              .read<PlusSettingsProvider>()
                              .plusGlobalCornerRadius,
                          expressive: context
                              .read<PlusSettingsProvider>()
                              .plusEnableMaterialExpressive,
                          color: colorScheme.surfaceContainerHigh.withValues(
                            alpha: 0.5,
                          ),
                          borderColor: colorScheme.outlineVariant.withValues(
                            alpha: 0.4,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('end'),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                            ),
                            Text(
                              '${settings.updateScheduleEndHour}:00',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: colorScheme.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            Slider(
                              value: settings.updateScheduleEndHour.toDouble(),
                              min: 0,
                              max: 23,
                              divisions: 23,
                              onChanged: (val) {
                                AppHaptics.selectionClick();
                                settings.updateScheduleEndHour = val.round();
                                setDialogState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(tr('days')),
                  Wrap(
                    spacing: 4,
                    children: List.generate(7, (i) {
                      final day = i + 1;
                      final isSelected = settings.updateScheduleDays.contains(
                        day,
                      );
                      final dayNames = [
                        '',
                        tr('mon'),
                        tr('tue'),
                        tr('wed'),
                        tr('thu'),
                        tr('fri'),
                        tr('sat'),
                        tr('sun'),
                      ];
                      return FilterChip(
                        label: Text(dayNames[day]),
                        selected: isSelected,
                        onSelected: (selected) {
                          AppHaptics.selectionClick();
                          final current = List<int>.from(
                            settings.updateScheduleDays,
                          );
                          if (selected) {
                            current.add(day);
                          } else if (current.length > 1) {
                            current.remove(day);
                          }
                          settings.updateScheduleDays = current;
                          setDialogState(() {});
                        },
                      );
                    }),
                  ),
                ],
              );
            },
          ),
          actions: [
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              scaleDownFactor: 0.94,
              child: AppFilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('done')),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showAutoUpdateRulesDialog(
    BuildContext context,
    UpdateSettingsProvider updateSettings,
    ViewSettingsProvider viewSettings,
  ) {
    final appsProvider = context.read<AppsProvider>();
    final categories = viewSettings.categories.keys.toList();
    final allTags = appsProvider
        .getAppValues()
        .expand((a) => a.app.tags)
        .toSet()
        .toList();
    allTags.sort();

    showDialog(
      context: context,
      builder: (context) {
        return GlassDialog(
          title: tr('autoUpdateRules'),
          icon: Icons.rule_outlined,
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              final rules = updateSettings.autoUpdateRules;

              Widget buildRuleItem(String key, String title, bool isCategory) {
                final ruleKey = isCategory ? 'cat_$key' : 'tag_$key';
                final rule =
                    rules[ruleKey] ?? {'wifiOnly': false, 'disabled': false};

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    CheckboxListTile(
                      title: Text(tr('wifiOnly')),
                      value: rule['wifiOnly'] == true,
                      onChanged: (val) {
                        setDialogState(() {
                          rules[ruleKey] = {...rule, 'wifiOnly': val ?? false};
                          updateSettings.autoUpdateRules = rules;
                        });
                      },
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    CheckboxListTile(
                      title: Text(tr('disableBackgroundUpdates')),
                      value: rule['disabled'] == true,
                      onChanged: (val) {
                        setDialogState(() {
                          rules[ruleKey] = {...rule, 'disabled': val ?? false};
                          updateSettings.autoUpdateRules = rules;
                        });
                      },
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    const Divider(),
                  ],
                );
              }

              return SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (categories.isNotEmpty) ...[
                        _sectionHeader(context, tr('perCategoryRules')),
                        const SizedBox(height: 8),
                        ...categories.map((c) => buildRuleItem(c, c, true)),
                      ],
                      if (allTags.isNotEmpty) ...[
                        _sectionHeader(context, tr('perTagRules')),
                        const SizedBox(height: 8),
                        ...allTags.map((t) => buildRuleItem(t, t, false)),
                      ],
                      if (categories.isEmpty && allTags.isEmpty)
                        Text(
                          tr('noCategoriesOrTags'),
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          actions: [
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              scaleDownFactor: 0.94,
              child: AppFilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('done')),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _RunBgUpdateCheckNowButton extends StatefulWidget {
  const _RunBgUpdateCheckNowButton();

  @override
  State<_RunBgUpdateCheckNowButton> createState() =>
      _RunBgUpdateCheckNowButtonState();
}

class _RunBgUpdateCheckNowButtonState
    extends State<_RunBgUpdateCheckNowButton> {
  bool _isRunning = false;

  Future<void> _trigger() async {
    if (_isRunning) return;
    setState(() => _isRunning = true);
    // Read the provider before the async gap so we don't touch context after.
    final LogsProvider logs = context.read<LogsProvider>();
    await logs.add(
      'Manual background update check triggered from settings',
      level: LogLevel.info,
    );
    try {
      final String taskId = 'manual_${DateTime.now().millisecondsSinceEpoch}';
      await BackgroundUpdateService.bgUpdateCheck(taskId, null);
      await logs.add(
        'Manual background update check completed',
        level: LogLevel.info,
      );
    } catch (e) {
      unawaited(
        logs.add(
          'Manual background update check failed: $e',
          level: LogLevel.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isRunning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ScaleTouchWrapper(
        hapticOnPressDown: !_isRunning,
        scaleDownFactor: 0.96,
        child: AppFilledButton.tonal(
          onPressed: _isRunning ? null : _trigger,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            textStyle: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          // Cross-fade so the label and spinner swap without a size jump.
          child: AnimatedSwitcher(
            duration: AppMotion.duration(
              context,
              const Duration(milliseconds: 200),
            ),
            child: _isRunning
                ? const SizedBox(
                    key: ValueKey('running'),
                    width: 20,
                    height: 20,
                    child: ExpressiveCircularProgressIndicator(strokeWidth: 2),
                  )
                : Row(
                    key: const ValueKey('idle'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sync_rounded, size: 18),
                      const SizedBox(width: 8),
                      Flexible(child: Text('runBgCheckNow'.tr())),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Lets the user pick categories whose apps are skipped by update checks.
class _ExcludedCategoriesTile extends StatelessWidget {
  const _ExcludedCategoriesTile();

  @override
  Widget build(BuildContext context) {
    final excluded = context.select<SettingsProvider, Set<String>>(
      (s) => s.categoriesExcludedFromChecks,
    );
    final count = excluded.length;
    return ListTile(
      leading: buildSettingsIconBadge(
        context,
        Icons.folder_off_outlined,
        active: count > 0,
      ),
      title: Text(tr('excludedCategoriesFromChecks')),
      subtitle: Text(
        count == 0
            ? tr('excludedCategoriesFromChecksDescription')
            : excluded.join(', '),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => showDialog<void>(
        context: context,
        builder: (_) => MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(
              value: context.read<SettingsProvider>(),
            ),
            ChangeNotifierProvider<ViewSettingsProvider>.value(
              value: context.read<ViewSettingsProvider>(),
            ),
          ],
          child: const _ExcludedCategoriesDialog(),
        ),
      ),
    );
  }
}

class _ExcludedCategoriesDialog extends StatelessWidget {
  const _ExcludedCategoriesDialog();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final categories = context
        .read<ViewSettingsProvider>()
        .categories
        .keys
        .toList();
    final excluded = settings.categoriesExcludedFromChecks;
    return GlassDialog(
      title: tr('excludedCategoriesFromChecks'),
      icon: Icons.folder_off_outlined,
      content: categories.isEmpty
          ? Text(tr('noCategories'))
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final c in categories)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c),
                    value: excluded.contains(c),
                    onChanged: (v) {
                      AppHaptics.selectionClick();
                      final next = Set<String>.from(excluded);
                      v == true ? next.add(c) : next.remove(c);
                      settings.categoriesExcludedFromChecks = next;
                    },
                  ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('ok')),
        ),
      ],
    );
  }
}

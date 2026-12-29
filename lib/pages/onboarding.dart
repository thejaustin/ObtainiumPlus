import 'package:obtainium/utils/app_shapes.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/common/conditional_blur.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:obtainium/services/app_install_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/update_settings_provider.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/models/app.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';

import 'package:obtainium/providers/auth_provider.dart';
import 'package:obtainium/services/auth_service.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/haptic_utils.dart';

class OnboardingPage extends StatefulWidget {
  final VoidCallback onDone;

  const OnboardingPage({super.key, required this.onDone});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with WidgetsBindingObserver {
  final introKey = GlobalKey<IntroductionScreenState>();
  bool _isSamsung = false;
  bool _isXiaomi = false;
  bool _microGAvailable = false;

  bool _addObtainiumPlus = true;

  // Permission statuses
  bool _installGranted = false;
  bool _notifGranted = false;
  bool _batteryGranted = false;
  bool _usageGranted = false;

  final _dispenserController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkDevice();
    _checkPermissions();
  }

  @override
  void dispose() {
    _dispenserController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    bool install = false, notif = false, battery = false, usage = false;
    try {
      install = await Permission.requestInstallPackages.isGranted;
      notif = await Permission.notification.isGranted;
      battery = await Permission.ignoreBatteryOptimizations.isGranted;
      usage = await AppInstallService.isUsageAccessGranted();
    } catch (e) {
      talker.warning('Onboarding permission check failed: $e');
    }

    if (mounted) {
      setState(() {
        _installGranted = install;
        _notifGranted = notif;
        _batteryGranted = battery;
        _usageGranted = usage;
      });
    }
  }

  Future<void> _checkDevice() async {
    String manufacturer = '';
    bool microG = false;
    try {
      manufacturer = (await DeviceInfoPlugin().androidInfo).manufacturer
          .toLowerCase();
      microG = await AuthService.isMicroGAvailable();
    } catch (e) {
      talker.warning('Onboarding device check failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _isSamsung = manufacturer.contains('samsung');
      _isXiaomi = [
        'xiaomi',
        'redmi',
        'poco',
      ].any((x) => manufacturer.contains(x));
      _microGAvailable = microG;
    });
  }

  Future<void> _requestNotificationPermission() async {
    final status = await Permission.notification.status;
    if (status.isDenied || status.isLimited) {
      await Permission.notification.request();
    } else if (status.isPermanentlyDenied) {
      // If permanently denied, request() won't show anything.
      // We could optionally show a snackbar or open settings,
      // but the user wants dialogs/popups where possible.
      await openAppSettings();
    }
    await _checkPermissions();
  }

  Future<void> _requestInstallPermission() async {
    // Android doesn't allow a popup for this; it MUST go to settings.
    await AppInstallService.openInstallUnknownAppsSettings(obtainiumId);
    // Re-check will happen when the user returns to the app
  }

  Future<void> _openUsageAccess() async {
    await AppInstallService.openUsageAccessSettings();
    // This will open a new activity, so re-check will happen on resume
  }

  Future<void> _openBatteryOptimization() async {
    if (_isXiaomi) {
      // Xiaomi/MIUI often blocks the standard dialog or ignores it;
      // it's safer to open their specific settings.
      await AppInstallService.openBatteryOptimizationSettings();
    } else {
      final status = await Permission.ignoreBatteryOptimizations.status;
      if (status.isDenied) {
        // This triggers the standard Android "Allow app to ignore battery optimizations?" popup
        await Permission.ignoreBatteryOptimizations.request();
      } else {
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }
      await _checkPermissions();
    }
  }

  Future<void> _finishOnboarding() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          const Center(child: ExpressiveCircularProgressIndicator()),
    );

    try {
      final appsProvider = context.read<AppsProvider>();
      // Read before the awaits: the flag must be set even if this widget is
      // disposed mid-flow, or onboarding would show again on next launch
      final settingsProvider = context.read<SettingsProvider>();
      List<App> appsToAdd = [];

      if (_addObtainiumPlus) {
        try {
          var info = await AppInstallService.getInstalledInfo(obtainiumId);
          if (info?.versionName != null) {
            appsToAdd.add(
              App(
                obtainiumId,
                obtainiumUrl,
                'thejaustin',
                'Obtainium+',
                info!.versionName,
                info.versionName!,
                const [],
                0,
                const {
                  'versionDetection': true,
                  'apkFilterRegEx': 'fdroid',
                  'invertAPKFilter': true,
                },
                null,
                true,
              ),
            );
          }
        } catch (e) {
          talker.warning('Error adding Obtainium+ during onboarding: $e');
        }
      }

      if (appsToAdd.isNotEmpty) {
        await appsProvider.saveApps(appsToAdd, onlyIfExists: false);
      }

      // Ensure the flag is set so we don't show onboarding again
      settingsProvider.welcomeShown = true;
    } catch (e) {
      talker.warning('Error during onboarding finish: $e');
    } finally {
      if (mounted) {
        Navigator.pop(context); // Pop loading dialog
        widget.onDone();
      }
    }
  }

  void _handleFeatureTap(String feature) {
    // Navigate to the relevant page after onboarding is finished
    _finishOnboarding().then((_) {
      // The onDone callback in HomePage will handle the actual navigation if needed
      // or we can just let the user know they can find it in the + menu.
    });
  }

  Widget _buildFeatureCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    Color? iconColor,
    VoidCallback? onTap,
  }) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final enableGlass = plusSettings.plusEnableGlassmorphism;
    final colorScheme = Theme.of(context).colorScheme;

    Widget cardContent = ListTile(
      leading: Icon(icon, color: iconColor ?? colorScheme.primary),
      title: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        subtitle,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      dense: true,
      trailing: onTap != null
          ? const Icon(Icons.chevron_right, size: 18)
          : null,
    );

    Widget container = Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow.withValues(
          alpha: enableGlass ? 0.45 : 1.0,
        ),
        borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(
            alpha: enableGlass ? 0.3 : 0.1,
          ),
          width: 1,
        ),
        boxShadow: enableGlass
            ? []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
          child: cardContent,
        ),
      ),
    );

    Widget card = ClipRRect(
      borderRadius: AppShapes.of(context).borderRadiusOf(ShapeRole.card),
      child: ConditionalBlur(enabled: enableGlass, sigma: 10, child: container),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: onTap != null
          ? ScaleTouchWrapper(hapticOnPressDown: true, child: card)
          : card,
    );
  }

  Widget _buildPermissionButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool isGranted = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ScaleTouchWrapper(
        hapticOnPressDown: true,
        scaleDownFactor: 0.96,
        child: AppFilledButton.tonalIcon(
          onPressed: onPressed,
          icon: Icon(
            isGranted ? Icons.check_circle : icon,
            color: isGranted ? Theme.of(context).colorScheme.primary : null,
          ),
          label: Text(label),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            side: isGranted
                ? BorderSide(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: AppOpacity.half),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _buildFabToggle({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile.adaptive(
      secondary: Icon(icon, size: 22),
      title: Text(
        title,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      value: value,
      onChanged: (v) {
        v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
        onChanged(v);
      },
      dense: true,
      shape: AppShapes.of(context).borderOf(ShapeRole.card),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final pageDecoration = PageDecoration(
      titleTextStyle: TextStyle(
        fontSize: 28.0,
        fontWeight: FontWeight.w800,
        color: colorScheme.primary,
        letterSpacing: -0.5,
      ),
      bodyTextStyle: const TextStyle(fontSize: 15.0, height: 1.5),
      bodyPadding: const EdgeInsets.fromLTRB(24.0, 0.0, 24.0, 16.0),
      pageColor: colorScheme.surface,
      imagePadding: const EdgeInsets.only(top: 48.0, bottom: 24.0),
      imageFlex: 3,
      bodyFlex: 4,
    );

    // introduction_screen builds on material_ui, whose Scaffold does not count
    // as Flutter's: without this one, list tiles crash and snackbars show on
    // the page underneath.
    return Scaffold(
      backgroundColor: colorScheme.surface,
      // The inner Scaffold already moves the content above the keyboard.
      resizeToAvoidBottomInset: false,
      body: IntroductionScreen(
        key: introKey,
        globalBackgroundColor: colorScheme.surface,
        allowImplicitScrolling: true,
        autoScrollDuration: null,

        pages: [
          // ── 1. Welcome ──────────────────────────────────────────────────────
          PageViewModel(
            title: 'Welcome to Obtainium+',
            body:
                'The premium, high-performance way to manage Android apps directly from their source.\n\n✨ Enhanced stability\n✨ Reorganized Settings\n✨ Universal Search-as-you-type\n✨ Pro Status Dashboard',
            image: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 100,
                color: colorScheme.primary,
              ),
            ),
            decoration: pageDecoration,
          ),

          // ── 2. Add Apps ──────────────────────────────────────────────────────
          PageViewModel(
            title: 'Add Apps',
            image: Icon(
              Icons.add_circle_outline,
              size: 80,
              color: colorScheme.secondary,
            ),
            decoration: pageDecoration,
            bodyWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('onboardingAddAppsSubtitle'),
                  textAlign: TextAlign.center,
                  style: pageDecoration.bodyTextStyle,
                ),
                const SizedBox(height: 12),
                _buildFeatureCard(
                  context,
                  icon: Icons.link_outlined,
                  title: tr('addAppByUrl'),
                  subtitle: tr('onboardingPasteUrlSubtitle'),
                  onTap: () => _handleFeatureTap('addByUrl'),
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.star_border_rounded,
                  title: tr('githubStarredRepos'),
                  subtitle: tr('onboardingStarredReposSubtitle'),
                  iconColor: colorScheme.tertiary,
                  onTap: () => _handleFeatureTap('githubStarred'),
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.person_outline_rounded,
                  title: tr('githubPersonalRepos'),
                  subtitle: tr('onboardingPersonalReposSubtitle'),
                  iconColor: colorScheme.tertiary,
                  onTap: () => _handleFeatureTap('githubPersonal'),
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.install_mobile_outlined,
                  title: tr('importInstalledApps'),
                  subtitle: tr('onboardingImportInstalledSubtitle'),
                  onTap: () => _handleFeatureTap('importInstalled'),
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.cloud_sync_outlined,
                  title: tr('backupAndSync'),
                  subtitle: tr('onboardingCloudSyncSubtitle'),
                  iconColor: colorScheme.secondary,
                  onTap: () => _handleFeatureTap('importExport'),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 0),
                  child: Card(
                    color: colorScheme.primaryContainer,
                    elevation: 0,
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(
                        Icons.key_outlined,
                        size: 20,
                        color: colorScheme.onPrimaryContainer,
                      ),
                      title: Text(
                        tr('githubTokenOptional'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      subtitle: Text(
                        tr('githubTokenSettingsNote'),
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      dense: true,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── 3. Play Store & microG ─────────────────────────────────────────────
          PageViewModel(
            title: 'Play Store & microG',
            image: Icon(
              Icons.shop_outlined,
              size: 80,
              color: colorScheme.primary,
            ),
            decoration: pageDecoration,
            bodyWidget: Consumer<AuthProvider>(
              builder: (context, auth, _) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('onboardingPlayStoreSubtitle'),
                      textAlign: TextAlign.center,
                      style: pageDecoration.bodyTextStyle,
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureCard(
                      context,
                      icon: _microGAvailable
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      title: tr('status'),
                      subtitle: _microGAvailable
                          ? tr('microGDetected')
                          : tr('microGNotFound'),
                      iconColor: _microGAvailable
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.tertiary,
                    ),
                    const SizedBox(height: 4),
                    _buildPermissionButton(
                      context: context,
                      icon: Icons.account_circle_outlined,
                      label: tr('signInViaMicroG'),
                      onPressed: () async {
                        try {
                          final email = await AuthService.pickGoogleAccount();
                          if (email != null) {
                            await auth.setMicroGEmail(email);
                            await auth.refreshMicroGToken();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Linked to $email')),
                              );
                            }
                          }
                        } catch (e) {
                          String message = e.toString();
                          if (message.contains('UnregisteredOnApiConsole')) {
                            message =
                                'microG error: This app is not registered in the Google API Console. '
                                'If you are using a custom build of Obtainium+, you may need to '
                                'configure your own OAuth credentials or use anonymous dispensers.';
                          }
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(message),
                                duration: const Duration(seconds: 10),
                                action: SnackBarAction(
                                  label: 'Details',
                                  onPressed: () {
                                    if (mounted) {
                                      showDialog(
                                        context: context,
                                        builder: (ctx) => GlassDialog(
                                          title: 'microG Error',
                                          icon: Icons.error_outline,
                                          content: Text(e.toString()),
                                          actions: [
                                            ScaleTouchWrapper(
                                              hapticOnPressDown: true,
                                              scaleDownFactor: 0.94,
                                              child: AppFilledButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: const Text('OK'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    } else if (globalNavigatorKey
                                            .currentContext !=
                                        null) {
                                      showDialog(
                                        context:
                                            globalNavigatorKey.currentContext!,
                                        builder: (ctx) => GlassDialog(
                                          title: 'microG Error',
                                          icon: Icons.error_outline,
                                          content: Text(e.toString()),
                                          actions: [
                                            ScaleTouchWrapper(
                                              hapticOnPressDown: true,
                                              scaleDownFactor: 0.94,
                                              child: AppFilledButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: const Text('OK'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 12),
                    Text(
                      tr('tokenDispensers'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('dispensersProvideAnonymousTokens'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    if (auth.dispensers.isNotEmpty)
                      Card(
                        elevation: 0,
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceVariant.withValues(alpha: 0.3),
                        shape: AppShapes.of(context).borderOf(
                          ShapeRole.card,
                          side: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.outlineVariant.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Column(
                            children: auth.dispensers
                                .map(
                                  (d) => ListTile(
                                    dense: true,
                                    title: Text(
                                      d,
                                      style: const TextStyle(fontSize: 13),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: AppIconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      tooltip: tr('remove'),
                                      onPressed: () => auth.removeDispenser(d),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _dispenserController,
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        labelText: tr('addDispenserUrl'),
                        hintText: 'https://your-dispenser.com/api/auth',
                        border: OutlineInputBorder(
                          borderRadius: AppShapes.of(
                            context,
                          ).borderRadiusOf(ShapeRole.input),
                        ),
                        suffixIcon: AppIconButton(
                          icon: const Icon(Icons.add),
                          tooltip: tr('add'),
                          onPressed: () async {
                            if (_dispenserController.text.isNotEmpty) {
                              auth.addDispenser(_dispenserController.text);
                              _dispenserController.clear();
                              await _checkAndPromptBanWarnings();
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // ── 4. Permissions ────────────────────────────────────────────────────
          PageViewModel(
            title: 'Permissions',
            image: Icon(
              Icons.security_outlined,
              size: 80,
              color: colorScheme.tertiary,
            ),
            decoration: pageDecoration,
            bodyWidget: Builder(
              builder: (ctx) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    tr('onboardingPermissionsSubtitle'),
                    textAlign: TextAlign.center,
                    style: pageDecoration.bodyTextStyle,
                  ),
                  const SizedBox(height: 12),
                  _buildPermissionButton(
                    context: ctx,
                    icon: Icons.install_mobile_rounded,
                    label: tr('allowInstallingAppsSettings'),
                    onPressed: _requestInstallPermission,
                    isGranted: _installGranted,
                  ),
                  _buildPermissionButton(
                    context: ctx,
                    icon: Icons.notifications_outlined,
                    label: tr('allowNotifications'),
                    onPressed: _requestNotificationPermission,
                    isGranted: _notifGranted,
                  ),
                  _buildPermissionButton(
                    context: ctx,
                    icon: Icons.battery_saver_outlined,
                    label: tr('disableBatteryOptimisation'),
                    onPressed: _openBatteryOptimization,
                    isGranted: _batteryGranted,
                  ),
                  _buildPermissionButton(
                    context: ctx,
                    icon: Icons.track_changes_outlined,
                    label: tr('allowUsageAccessSettings'),
                    onPressed: _openUsageAccess,
                    isGranted: _usageGranted,
                  ),
                  if (_isXiaomi)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Card(
                        color: colorScheme.tertiaryContainer,
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          leading: Icon(
                            Icons.info_outline,
                            size: 20,
                            color: colorScheme.onTertiaryContainer,
                          ),
                          title: Text(
                            tr('xiaomiTip'),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          subtitle: Text(
                            tr('enableAutoStartInSecurity'),
                            style: const TextStyle(fontSize: 11),
                          ),
                          dense: true,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ── 5. Stay Updated ──────────────────────────────────────────────────
          PageViewModel(
            title: 'Stay Updated',
            image: Icon(Icons.sync_lock, size: 80, color: colorScheme.primary),
            decoration: pageDecoration,
            bodyWidget: Consumer<UpdateSettingsProvider>(
              builder: (context, settings, _) {
                // The page paints its own background, which would hide the
                // tile ripple without a Material here.
                return Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr('onboardingStayUpdatedSubtitle'),
                        textAlign: TextAlign.center,
                        style: pageDecoration.bodyTextStyle,
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile.adaptive(
                        title: Text(
                          tr('backgroundChecks'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        value: settings.updateInterval > 0,
                        onChanged: (val) {
                          val ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                          settings.updateInterval = val ? 360 : 0;
                        },
                        dense: true,
                      ),
                      if (settings.updateInterval > 0) ...[
                        const SizedBox(height: 4),
                        Slider(
                          value: settings.updateInterval.toDouble().clamp(
                            60,
                            1440,
                          ),
                          min: 60,
                          max: 1440,
                          divisions: 23,
                          label: '${(settings.updateInterval / 60).round()}h',
                          onChanged: (val) =>
                              settings.updateInterval = val.round(),
                        ),
                        Center(
                          child: Text(
                            plural(
                              'checkEveryXHours',
                              (settings.updateInterval / 60).round(),
                            ),
                            style: TextStyle(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),

          // ── 6. Confirmations ─────────────────────────────────────────────────
          PageViewModel(
            title: tr('onboardingPromptsTitle'),
            image: Icon(
              Icons.rule_rounded,
              size: 80,
              color: colorScheme.primary,
            ),
            decoration: pageDecoration,
            bodyWidget: Consumer<SettingsProvider>(
              builder: (context, settings, _) {
                Widget choice(bool fewer, String title, String subtitle) =>
                    RadioListTile<bool>.adaptive(
                      value: fewer,
                      title: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(subtitle),
                    );
                return Material(
                  type: MaterialType.transparency,
                  child: RadioGroup<bool>(
                    groupValue: settings.fewerPrompts,
                    onChanged: (fewer) {
                      if (fewer == null) return;
                      AppHaptics.selectionClick();
                      settings.fewerPrompts = fewer;
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr('onboardingPromptsSubtitle'),
                          textAlign: TextAlign.center,
                          style: pageDecoration.bodyTextStyle,
                        ),
                        const SizedBox(height: 12),
                        choice(
                          false,
                          tr('promptsAsk'),
                          tr('promptsAskDescription'),
                        ),
                        choice(
                          true,
                          tr('promptsFewer'),
                          tr('promptsFewerDescription'),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr('promptsSafetyNote'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // ── 7. Quick-Add Menu ────────────────────────────────────────────────
          PageViewModel(
            title: 'Quick-Add Menu',
            image: Icon(
              Icons.add_box_outlined,
              size: 80,
              color: colorScheme.secondary,
            ),
            decoration: pageDecoration,
            bodyWidget: Consumer<PlusSettingsProvider>(
              builder: (context, settings, _) {
                return Column(
                  children: [
                    Text(
                      tr('onboardingQuickAddSubtitle'),
                      textAlign: TextAlign.center,
                      style: pageDecoration.bodyTextStyle,
                    ),
                    const SizedBox(height: 12),
                    Card(
                      elevation: 0,
                      margin: EdgeInsets.zero,
                      color: colorScheme.surfaceContainerHigh,
                      child: Column(
                        children: [
                          _buildFabToggle(
                            context: context,
                            icon: Icons.link_outlined,
                            title: tr('addByUrl'),
                            subtitle: tr('pasteReleaseUrl'),
                            value: settings.plusFabShowAddByUrl,
                            onChanged: (val) =>
                                settings.plusFabShowAddByUrl = val,
                          ),
                          _buildFabToggle(
                            context: context,
                            icon: Icons.star_border_rounded,
                            title: tr('githubStarred'),
                            subtitle: tr('importStarredRepos'),
                            value: settings.plusFabShowGithubStarred,
                            onChanged: (val) =>
                                settings.plusFabShowGithubStarred = val,
                          ),
                          _buildFabToggle(
                            context: context,
                            icon: Icons.person_outline_rounded,
                            title: tr('githubPersonal'),
                            subtitle: tr('importOwnRepos'),
                            value: settings.plusFabShowGithubPersonalRepos,
                            onChanged: (val) =>
                                settings.plusFabShowGithubPersonalRepos = val,
                          ),
                          _buildFabToggle(
                            context: context,
                            icon: Icons.install_mobile_outlined,
                            title: tr('importInstalled'),
                            subtitle: tr('scanDevice'),
                            value: settings.plusFabShowImportInstalled,
                            onChanged: (val) =>
                                settings.plusFabShowImportInstalled = val,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // ── 8. Personalize ───────────────────────────────────────────────────
          PageViewModel(
            title: 'Personalize',
            image: Icon(
              Icons.palette_rounded,
              size: 80,
              color: colorScheme.tertiary,
            ),
            decoration: pageDecoration,
            bodyWidget: Consumer<PlusSettingsProvider>(
              builder: (context, settings, _) {
                return Column(
                  children: [
                    Text(
                      'Customize your high-performance experience.',
                      textAlign: TextAlign.center,
                      style: pageDecoration.bodyTextStyle,
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureCard(
                      context,
                      icon: Icons.density_medium_rounded,
                      title: 'Compact Mode',
                      subtitle: 'Reduce padding for higher information density',
                      iconColor: colorScheme.primary,
                      onTap: () => settings.plusUseCompactSettings =
                          !settings.plusUseCompactSettings,
                    ),
                    _buildFeatureCard(
                      context,
                      icon: Icons.info_outline_rounded,
                      title: 'Status Hub',
                      subtitle:
                          'Show summary stats at the top of the dashboard',
                      iconColor: colorScheme.secondary,
                      onTap: () => settings.plusShowStatusHub =
                          !settings.plusShowStatusHub,
                    ),
                    _buildFeatureCard(
                      context,
                      icon: Icons.blur_on_outlined,
                      title: tr('glassmorphismUI'),
                      subtitle: tr('glassmorphismSubtitle'),
                      iconColor: colorScheme.tertiary,
                      onTap: () => settings.plusEnableGlassmorphism =
                          !settings.plusEnableGlassmorphism,
                    ),
                  ],
                );
              },
            ),
          ),

          // ── 8. Advanced Features ─────────────────────────────────────────────
          PageViewModel(
            title: tr('advancedFeatures'),
            image: Icon(
              Icons.auto_awesome_motion_outlined,
              size: 80,
              color: colorScheme.secondary,
            ),
            decoration: pageDecoration,
            bodyWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('advancedFeaturesSubtitle'),
                  textAlign: TextAlign.center,
                  style: pageDecoration.bodyTextStyle,
                ),
                const SizedBox(height: 12),
                _buildFeatureCard(
                  context,
                  icon: Icons.label_outline,
                  title: tr('tagSystem'),
                  subtitle: tr('tagSystemSubtitle'),
                  iconColor: colorScheme.primary,
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.library_add_check_outlined,
                  title: tr('bulkOperations'),
                  subtitle: tr('bulkOperationsSubtitle'),
                  iconColor: colorScheme.secondary,
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.touch_app_outlined,
                  title: tr('quickActionsMenu'),
                  subtitle: tr('quickActionsMenuSubtitle'),
                  iconColor: colorScheme.tertiary,
                ),
                _buildFeatureCard(
                  context,
                  icon: Icons.rule_outlined,
                  title: tr('autoUpdateRulesOnboarding'),
                  subtitle: tr('autoUpdateRulesOnboardingSubtitle'),
                  iconColor: colorScheme.error,
                ),
              ],
            ),
          ),
        ],

        onChange: (index) => AppHaptics.selectionClick(),
        onDone: _finishOnboarding,
        onSkip: _finishOnboarding,
        showSkipButton: true,
        skipOrBackFlex: 0,
        nextFlex: 0,
        showBackButton: false,
        back: const Icon(Icons.arrow_back),
        skip: ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.92,
          child: Text(
            tr('skip'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        next: ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.90,
          child: const Icon(Icons.arrow_forward),
        ),
        done: ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.92,
          child: Text(
            tr('done'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        curve: Curves.fastLinearToSlowEaseIn,
        // Edge-to-edge: keep Skip / dots / next above the system nav bar
        // (three-button navigation covered them, #330).
        controlsMargin: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        controlsPadding: const EdgeInsets.fromLTRB(8.0, 4.0, 8.0, 4.0),
        dotsDecorator: DotsDecorator(
          size: const Size(10.0, 10.0),
          color: colorScheme.onSurfaceVariant,
          activeSize: const Size(22.0, 10.0),
          // The default 6 overflows the controls row with this many pages.
          spacing: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
          activeShape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(25.0)),
          ),
          activeColor: colorScheme.primary,
        ),
      ),
    );
  }

  Future<void> _checkAndPromptBanWarnings() async {
    final plusSettings = context.read<PlusSettingsProvider>();
    if (!plusSettings.plusEnableBanWarnings) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => GlassDialog(
          title: tr('plusEnableBanWarnings'),
          icon: Icons.warning_amber_rounded,
          content: Text(
            '${tr('plusEnableBanWarningsDescription')}\n\nWould you like to enable Dispenser Ban Warnings now for extra protection?',
          ),
          actions: [
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              scaleDownFactor: 0.94,
              child: TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('cancel')),
              ),
            ),
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              scaleDownFactor: 0.94,
              child: AppFilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('enable')),
              ),
            ),
          ],
        ),
      );
      if (confirm == true) {
        plusSettings.plusEnableBanWarnings = true;
      }
    }
  }
}

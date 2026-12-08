import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/app_localizations_delegates.dart';
import 'package:obtainium/utils/crash_tracker.dart';
import 'package:obtainium/utils/startup_repair_service.dart';
import 'package:obtainium/utils/crash_analytics.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class ErrorApp extends StatefulWidget {
  final String error;
  final String stackTrace;

  const ErrorApp({super.key, required this.error, required this.stackTrace});

  @override
  State<ErrorApp> createState() => _ErrorAppState();
}

class _ErrorAppState extends State<ErrorApp> {
  bool _showRepair = false;

  @override
  void initState() {
    super.initState();
    AppHaptics.heavyImpact();
    _checkCrashLoop();
  }

  Future<void> _checkCrashLoop() async {
    try {
      final loop = await CrashAnalytics.isInCrashLoop();
      if (mounted) setState(() => _showRepair = loop);
    } catch (_) {
      // Storage may be what failed; just skip the repair panel.
    }
  }

  Future<void> _reportToGitHub() async {
    await Sentry.captureMessage('User Feedback Triggered');
    final Uri url = Uri.parse(
      'https://github.com/thejaustin/ObtainiumPlus/issues/new?template=crash_report.md&logs=${Uri.encodeComponent(_truncate("${widget.error}\n\n${widget.stackTrace}"))}',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _followIssue() async {
    final String urlStr = await CrashTracker.getSpecificIssueUrl();
    final Uri url = Uri.parse(urlStr);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // Shown when startup failed, so nothing (EasyLocalization, providers)
      // can be assumed initialised.
      localizationsDelegates: appLocalizationsDelegates(
        GlobalMaterialLocalizations.delegates,
      ),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.red,
          brightness: Brightness.dark,
        ),
      ),
      home: Material(
        color: Colors.red.shade900,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) {
                return Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, 30 * (1 - value)),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Startup Recovery',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              AppIconButton(
                                icon: const Icon(
                                  Icons.bug_report_outlined,
                                  color: Colors.white,
                                ),
                                onPressed: _reportToGitHub,
                                tooltip: _t(
                                  'reportOnGitHub',
                                  'Report on GitHub',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Obtainium+ encountered a persistent problem during launch. You can try to repair the app below:',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Repair Actions Card
                          Card(
                            color: Colors.black26,
                            elevation: 0,
                            shape: AppShapes.of(
                              context,
                            ).borderOf(ShapeRole.card),
                            child: Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: Column(
                                children: [
                                  _buildRepairTile(
                                    context,
                                    icon: Icons.image_not_supported_outlined,
                                    title: 'Clear Icon Cache',
                                    subtitle:
                                        'Fixes crashes related to broken images',
                                    onTap: () async {
                                      await StartupRepairService.clearIconCache();
                                      if (context.mounted)
                                        _showRepairComplete(context);
                                    },
                                  ),
                                  _buildRepairTile(
                                    context,
                                    icon: Icons.layers_clear_outlined,
                                    title: 'Clear Provider State',
                                    subtitle: 'Resets corrupted app list data',
                                    onTap: () async {
                                      await StartupRepairService.clearProviderStates();
                                      if (context.mounted)
                                        _showRepairComplete(context);
                                    },
                                  ),
                                  _buildRepairTile(
                                    context,
                                    icon: Icons.restart_alt_outlined,
                                    title: 'Factory Reset',
                                    subtitle:
                                        'Wipe all settings (Highly effective)',
                                    isDestructive: true,
                                    onTap: () async {
                                      await StartupRepairService.factoryReset();
                                      if (context.mounted)
                                        _showRepairComplete(context);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: 24),
                          const Text(
                            'Technical Details:',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: double.maxFinite,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: SelectableText(
                              widget.error,
                              style: const TextStyle(
                                color: Colors.yellowAccent,
                                fontSize: 12,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppElevatedButton.icon(
                                onPressed: _reportToGitHub,
                                icon: const Icon(Icons.launch_outlined),
                                label: Text(
                                  _t('reportOnGitHub', 'Report on GitHub'),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: Colors.red.shade900,
                                ),
                              ),
                              const SizedBox(width: 12),
                              AppOutlinedButton.icon(
                                onPressed: _followIssue,
                                icon: const Icon(
                                  Icons.notifications_active_outlined,
                                  color: Colors.white70,
                                ),
                                label: Text(
                                  _t('followIssue', 'Follow issue'),
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: Colors.white54),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: SingleChildScrollView(
                                child: SelectableText(
                                  widget.stackTrace,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRepairTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    return ListTile(
      leading: Icon(
        icon,
        color: isDestructive ? Colors.orangeAccent : Colors.white70,
      ),
      title: Text(
        title,
        style: TextStyle(
          color: isDestructive ? Colors.orangeAccent : Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: Colors.white54, fontSize: 12),
      ),
      onTap: () => _confirmRepair(context, title, onTap),
      trailing: const Icon(Icons.chevron_right, color: Colors.white24),
    );
  }

  void _confirmRepair(
    BuildContext context,
    String action,
    VoidCallback onConfirm,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(action),
        icon: Icon(Icons.build_circle_outlined),
        content: Text('Are you sure you want to proceed with: $action?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          AppFilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              onConfirm();
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  void _showRepairComplete(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Repair Successful'),
        icon: Icon(Icons.check_circle_outline_rounded),
        content: const Text(
          'The repair action has been applied. Please restart Obtainium+ to see if the issue is resolved.',
        ),
        actions: [
          AppFilledButton(
            onPressed: () => SystemNavigator.pop(),
            child: const Text('Close App'),
          ),
        ],
      ),
    );
  }
}

/// tr() with an English fallback: startup may fail before translations load.
String _t(String key, String fallback) {
  try {
    final value = tr(key);
    return value == key ? fallback : value;
  } catch (_) {
    return fallback;
  }
}

String _truncate(String text) =>
    text.length <= 4000 ? text : '${text.substring(0, 4000)}\n…(truncated)';

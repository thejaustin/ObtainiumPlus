import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/custom_app_bar.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/models/app.dart';
import 'package:flutter/services.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/haptic_utils.dart';

class MicroGHubPage extends StatefulWidget {
  const MicroGHubPage({super.key});

  @override
  State<MicroGHubPage> createState() => _MicroGHubPageState();
}

class _MicroGHubPageState extends State<MicroGHubPage> {
  static const _platform = MethodChannel('dev.thejaustin.obtainiumplus/native');
  String _selectedProvider = 'Official (microG Project)';
  bool _installGmsCore = true;
  bool _installGsfProxy = true;
  bool _installFakeStore = false;
  bool _isRooted = false;
  bool _isDownloading = false;

  final Map<String, String> _providers = {
    'Official (microG Project)': 'microg/GmsCore',
    'ReVanced (GmsCore)': 'ReVanced/GmsCore',
  };

  @override
  void initState() {
    super.initState();
    _checkRootStatus();
  }

  Future<void> _checkRootStatus() async {
    try {
      final bool rooted = await _platform
          .invokeMethod('isRooted')
          .timeout(const Duration(seconds: 15));
      if (mounted) {
        setState(() {
          _isRooted = rooted;
        });
      }
    } catch (e) {
      talker.error('Failed to check root status: $e');
    }
  }

  Future<void> _startDeployment() async {
    final appsProvider = context.read<AppsProvider>();
    setState(() {
      _isDownloading = true;
    });

    try {
      final List<String> urls = [];
      final String repoPrefix = _providers[_selectedProvider]!;

      if (_installGmsCore) urls.add('https://github.com/$repoPrefix');
      if (_installGsfProxy) urls.add('https://github.com/microg/GsfProxy');
      if (_installFakeStore) urls.add('https://github.com/microg/FakeStore');

      if (urls.isEmpty) {
        throw Exception(tr('noComponentsSelected'));
      }

      final errors = await appsProvider.addAppsByURL(urls);

      if (errors.isNotEmpty && errors.length == urls.length) {
        throw Exception(
          '${tr('deploymentError')}: ${errors.map((e) => e[1]).join(", ")}',
        );
      }

      await Future.delayed(const Duration(milliseconds: 500));

      final List<String> addedAppIds = [];
      appsProvider.apps.forEach((id, appInMemory) {
        if (urls.contains(appInMemory.app.url)) {
          addedAppIds.add(id);
        }
      });

      if (addedAppIds.isNotEmpty) {
        await appsProvider.downloadAndInstallLatestApps(
          addedAppIds,
          mounted ? context : null,
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr('deploymentStartedMessage'))));
        if (addedAppIds.isEmpty) {
          setState(() => _isDownloading = false);
        }
      }
    } catch (e) {
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => GlassDialog(
            title: tr('deploymentError'),
            icon: Icons.error_outline,
            content: Text(e.toString().replaceFirst('Exception: ', '')),
            actions: [
              ScaleTouchWrapper(
                hapticOnPressDown: true,
                scaleDownFactor: 0.94,
                child: AppFilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('close')),
                ),
              ),
            ],
          ),
        );
        setState(() => _isDownloading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appsProvider = context.watch<AppsProvider>();
    final animsEnabled = context
        .watch<PlusSettingsProvider>()
        .plusEnableEnhancedAnimations;

    // Calculate overall progress from selected components
    double overallProgress = 0;
    int trackedCount = 0;

    if (_isDownloading) {
      final List<String> urls = [];
      final String repoPrefix = _providers[_selectedProvider]!;
      if (_installGmsCore) urls.add('https://github.com/$repoPrefix');
      if (_installGsfProxy) urls.add('https://github.com/microg/GsfProxy');
      if (_installFakeStore) urls.add('https://github.com/microg/FakeStore');

      for (var url in urls) {
        final app = appsProvider.apps.values.firstWhere(
          (a) => a.app.url == url,
          orElse: () => AppInMemory(
            App('', '', '', '', null, '', [], 0, const {}, null, false),
            null,
            null,
            null,
          ),
        );
        if (app.app.id.isNotEmpty) {
          overallProgress += app.downloadProgress ?? 0;
          trackedCount++;
        }
      }
      if (trackedCount > 0) {
        overallProgress /= trackedCount;
      }
    }

    final plusSettings = context.watch<PlusSettingsProvider>();
    final isM3E = plusSettings.plusEnableMaterialExpressive;
    final baseRadius = plusSettings.plusOverrideIndividualCornerRadius
        ? plusSettings.plusSettingsCornerRadius
        : plusSettings.plusGlobalCornerRadius;
    final cardRadius = CardMetrics.card(baseRadius);

    final screenWidth = MediaQuery.sizeOf(context).width;
    final double adaptiveMargin = screenWidth > 1040
        ? ((screenWidth - 1040) / 2).clamp(16.0, double.infinity)
        : 16.0;

    return Scaffold(
      body: CustomScrollView(
        physics: plusSettings.scrollPhysics,
        slivers: [
          CustomAppBar(title: tr('microGHub')),
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: adaptiveMargin,
              vertical: 16,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildInfoCard(cs, cardRadius, isM3E),
                const SizedBox(height: 24),
                _buildProviderSection(
                  cs,
                  context,
                  animsEnabled,
                  cardRadius,
                  isM3E,
                ),
                const SizedBox(height: 24),
                _buildComponentsSection(cs, cardRadius, isM3E),
                const SizedBox(height: 24),
                _buildOptionsSection(cs, cardRadius, isM3E),
                const SizedBox(height: 32),
                if (_isDownloading)
                  _buildProgressSection(
                    cs,
                    overallProgress,
                    trackedCount,
                    cardRadius,
                    isM3E,
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: ScaleTouchWrapper(
                      hapticOnPressDown: true,
                      scaleDownFactor: 0.97,
                      child: AppFilledButton.icon(
                        onPressed: () {
                          AppHaptics.selectionClick();
                          _startDeployment();
                        },
                        icon: const Icon(Icons.download_for_offline_outlined),
                        label: Text(tr('startDeployment')),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(60),
                          shape: CardMetrics.shape(
                            cardRadius,
                            expressive: isM3E,
                          ),
                          elevation: 4,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 40),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressSection(
    ColorScheme cs,
    double overallProgress,
    int trackedCount,
    double cardRadius,
    bool isM3E,
  ) {
    return Card(
      elevation: 0,
      color: cs.primaryContainer.withValues(alpha: 0.3),
      shape: CardMetrics.shape(cardRadius, expressive: isM3E),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              '${tr('deployingComponents')} ${(overallProgress * 100).toInt()}%',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            ExpressiveProgressIndicator(
              value: overallProgress > 0 ? overallProgress : null,
              height: 8,
              color: cs.primary,
            ),
            if (overallProgress >= 1.0 ||
                (trackedCount > 0 && overallProgress == 0))
              Padding(
                padding: const EdgeInsets.only(top: 20),
                child: ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.96,
                  child: AppFilledButton(
                    onPressed: () {
                      AppHaptics.selectionClick();
                      setState(() => _isDownloading = false);
                    },
                    child: Text(tr('done')),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(ColorScheme cs, double cardRadius, bool isM3E) {
    return Card(
      elevation: 0,
      color: cs.primaryContainer.withValues(alpha: AppOpacity.medium),
      shape: CardMetrics.shape(
        cardRadius,
        expressive: isM3E,
        side: BorderSide(color: cs.primary.withValues(alpha: 0.22)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(Icons.hub_outlined, color: cs.primary, size: 28),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('microGHub'),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: cs.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr('microGHubInfo'),
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.onSecondaryContainer.withValues(alpha: 0.8),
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

  Widget _buildProviderSection(
    ColorScheme cs,
    BuildContext context,
    bool animsEnabled,
    double cardRadius,
    bool isM3E,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8.0),
          child: Text(
            tr('selectProvider'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(height: 16),
        ..._providers.keys.map((String value) {
          final isSelected = _selectedProvider == value;
          final tileShape = CardMetrics.shape(
            cardRadius,
            expressive: isM3E,
            side: BorderSide(
              color: isSelected
                  ? cs.primary
                  : cs.outline.withValues(alpha: 0.12),
              width: isSelected ? 2 : 1,
            ),
          );
          return AnimatedContainer(
            duration: Duration(milliseconds: animsEnabled ? 200 : 0),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: ShapeDecoration(
              color: isSelected
                  ? cs.primaryContainer.withValues(alpha: 0.5)
                  : cs.surfaceContainerHighest.withValues(alpha: 0.3),
              shape: tileShape,
              shadows: isSelected
                  ? [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: 0.1),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: Material(
              type: MaterialType.transparency,
              shape: CardMetrics.shape(cardRadius, expressive: isM3E),
              clipBehavior: Clip.antiAlias,
              child: RadioListTile<String>(
                title: Text(
                  value,
                  style: TextStyle(
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected
                        ? cs.onPrimaryContainer
                        : cs.onSurfaceVariant,
                  ),
                ),
                subtitle: Text(
                  value.contains('Official')
                      ? 'github.com/microg'
                      : 'github.com/ReVanced',
                  style: TextStyle(
                    fontSize: 11,
                    color: isSelected
                        ? cs.onPrimaryContainer.withValues(alpha: 0.7)
                        : cs.onSurfaceVariant.withValues(alpha: 0.5),
                  ),
                ),
                value: value,
                groupValue: _selectedProvider,
                onChanged: (val) {
                  if (val != null) {
                    AppHaptics.selectionClick();
                    setState(() => _selectedProvider = val);
                  }
                },
                controlAffinity: ListTileControlAffinity.trailing,
                activeColor: cs.primary,
                shape: CardMetrics.shape(cardRadius, expressive: isM3E),
              ),
            ),
          );
        }).toList(),
      ],
    );
  }

  Widget _buildComponentsSection(
    ColorScheme cs,
    double cardRadius,
    bool isM3E,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8.0),
          child: Text(
            tr('componentsToInstall'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _buildComponentTile(
          cs,
          tr('gmsCore'),
          tr('gmsCoreDescription'),
          _installGmsCore,
          (v) => setState(() => _installGmsCore = v!),
          cardRadius,
          isM3E,
        ),
        _buildComponentTile(
          cs,
          tr('gsfProxy'),
          tr('gsfProxyDescription'),
          _installGsfProxy,
          (v) => setState(() => _installGsfProxy = v!),
          cardRadius,
          isM3E,
        ),
        _buildComponentTile(
          cs,
          tr('fakeStore'),
          tr('fakeStoreDescription'),
          _installFakeStore,
          (v) => setState(() => _installFakeStore = v!),
          cardRadius,
          isM3E,
        ),
      ],
    );
  }

  Widget _buildComponentTile(
    ColorScheme cs,
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool?> onChanged,
    double cardRadius,
    bool isM3E,
  ) {
    final tileShape = CardMetrics.shape(
      cardRadius,
      expressive: isM3E,
      side: BorderSide(
        color: cs.outlineVariant.withValues(
          alpha: Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.65,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.surfaceContainerLow,
        shape: tileShape,
        clipBehavior: Clip.antiAlias,
        child: CheckboxListTile(
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
          value: value,
          onChanged: (v) {
            if (v != null) {
              v ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
              onChanged(v);
            }
          },
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          shape: tileShape,
          checkboxShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionsSection(ColorScheme cs, double cardRadius, bool isM3E) {
    final tileShape = CardMetrics.shape(
      cardRadius,
      expressive: isM3E,
      side: BorderSide(
        color: cs.outlineVariant.withValues(
          alpha: Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.65,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8.0),
          child: Text(
            tr('deploymentOptions'),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Material(
          color: cs.surfaceContainerLow,
          shape: tileShape,
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile.adaptive(
            title: Text(
              tr('officialMicroGRoot'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              _isRooted ? tr('rootAvailable') : tr('rootNotDetected'),
            ),
            value: _isRooted,
            onChanged: _isRooted ? (val) {} : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            secondary: Icon(
              _isRooted
                  ? Icons.verified_user
                  : Icons.no_encryption_gmailerrorred,
              color: _isRooted ? cs.primary : cs.error,
            ),
            shape: tileShape,
          ),
        ),
      ],
    );
  }
}

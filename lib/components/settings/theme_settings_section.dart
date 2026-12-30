import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/components/settings/settings_slider_tile.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:obtainium/components/settings/expressive_settings_group.dart';
import 'package:obtainium/components/settings/settings_feature_toggle.dart';
import 'package:obtainium/providers/native_provider.dart';
import 'package:obtainium/providers/theme_settings_provider.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/providers/view_settings_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/utils/locale_constants.dart';
import 'package:provider/provider.dart';
import 'package:obtainium/components/settings/connected_setting_container.dart';
import 'package:obtainium/components/settings/visual_theme_selector.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/theme_style.dart';
import 'package:obtainium/utils/card_tint.dart';

/// Theme & Colors settings section widget
/// PERFORMANCE: Extracted to reduce unnecessary rebuilds
class ThemeSettingsSection extends StatelessWidget {
  final Future<AndroidDeviceInfo>? androidInfoFuture;
  final Map<ColorSwatch<Object>, String> colorsNameMap;
  final String? searchQuery;
  final bool? showAdvancedSettings;
  final String? subCategory;

  const ThemeSettingsSection({
    super.key,
    required this.androidInfoFuture,
    required this.colorsNameMap,
    this.searchQuery,
    this.showAdvancedSettings,
    this.subCategory,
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
    final themeSettings = context.watch<ThemeSettingsProvider>();
    final plusSettings = context.watch<PlusSettingsProvider>();
    // In a subpage each group gets its open label; while searching the
    // matching rows are listed without labels, as everywhere else.
    String? label(String key) => isSearching ? null : tr(key);

    final themeWidgets = <Widget>[
      if (_matches(tr('theme'), desc: tr('themeDescription')))
        plusSettings.plusSettingsUseVisualThemePicker
            ? const VisualThemeSelector(embedded: true)
            : _buildThemeSegmented(context),
      if (_matches(tr('followSystemThemeExplanation')))
        _buildFollowSystemExplanation(context),
      if (_matches(tr('themePresets'), desc: tr('themePresetsDescription')))
        _buildThemePresets(context),
      if (_matches(tr('useBlackTheme'), desc: tr('useBlackThemeDescription')) &&
          !plusSettings.plusSettingsUseVisualThemePicker &&
          themeSettings.theme != ThemeSettings.light)
        buildFeatureToggle<ThemeSettingsProvider>(
          context,
          icon: Icons.dark_mode_outlined,
          title: tr('useBlackTheme'),
          subtitle: tr('useBlackThemeDescription'),
          value: (s) => s.useBlackTheme,
          onChanged: (s, v) => s.useBlackTheme = v,
        ),
    ];

    final colourWidgets = <Widget>[
      if (_matches(tr('useMaterialYou'))) _buildMaterialYouToggle(context),
      if (_matches(
        tr('matchSystemMaterialStyle'),
        desc: tr('matchSystemMaterialStyleSubtitle'),
      ))
        _buildMatchSystemMaterialStyleToggle(context),
      if (_matches(tr('themeStyle'))) _buildThemeStyleDropdown(context),
      if (_matches(tr('buttonStyle'))) _buildButtonStyleSelector(context),
      if (_matches(tr('colour')) || _matches(tr('selectColourShade')))
        _buildColorPicker(context),
    ];

    // Design system: the only home of these two (the Look & motion hub
    // card and the Obtainium+ sheet link here).
    final designWidgets = <Widget>[
      if ((_matches(tr('designSystemThemeStyle')) ||
          _matches(
            tr('obtainiumPlusTheme'),
            desc: tr('obtainiumPlusThemeDescription'),
          ) ||
          _matches(
            tr('materialExpressiveTheme'),
            desc: tr('materialExpressiveThemeDescription'),
          ) ||
          _matches(
            tr('plusMaterialExpressive'),
            desc: tr('plusMaterialExpressiveDescription'),
          )))
        _buildDesignSystemSelector(context),
      if (_matches(
        tr('glassmorphismUI'),
        desc: tr('glassmorphismUIDescription'),
      ))
        buildFeatureToggle<PlusSettingsProvider>(
          context,
          icon: Icons.blur_on_rounded,
          title: tr('glassmorphismUI'),
          subtitle: tr('glassmorphismUIDescription'),
          value: (s) => s.plusEnableGlassmorphism,
          onChanged: (s, v) => s.plusEnableGlassmorphism = v,
        ),
      if (_matches(tr('cardTint'), desc: tr('cardTintDescription')))
        _buildCardTint(context),
    ];

    final textWidgets = <Widget>[
      if (_matches(tr('useSystemFont'))) _buildSystemFontToggle(context),
      if (_matches(tr('language'))) _buildLanguagePicker(context),
      if (_matches(tr('machineTranslations')))
        _buildMachineTranslationsToggle(context),
      if (_matches(
            tr('navigationLabels'),
            desc: tr('navigationLabelsDescription'),
          ) ||
          _matches(
            tr('plusNavBarAlwaysShowLabels'),
            desc: tr('plusNavBarAlwaysShowLabelsDescription'),
          ))
        _buildNavigationLabelSegmented(context),
    ];

    final shapeWidgets = <Widget>[
      _buildCornerRadiusPreview(context, plusSettings),
      if (_matches(tr('plusGlobalCornerRadius')))
        SettingsSliderTile(
          icon: Icons.rounded_corner_rounded,
          title: tr('plusGlobalCornerRadius'),
          value: plusSettings.plusGlobalCornerRadius,
          defaultValue: 28.0,
          min: 0,
          max: 40,
          divisions: 160,
          labelBuilder: (v) => '${v.toStringAsFixed(1)}px',
          onChanged: (val) => plusSettings.plusGlobalCornerRadius = val,
        ),
      if (_matches(tr('shapeFamily')))
        _buildShapeFamilyPicker(
          context,
          title: tr('shapeFamily'),
          selected: plusSettings.plusShapeFamily,
          onSelected: (f) => plusSettings.plusShapeFamily = f!,
        ),
      if (_matches(
        tr('plusOverrideIndividualCornerRadius'),
        desc: tr('plusOverrideIndividualCornerRadiusDescription'),
      ))
        buildFeatureToggle<PlusSettingsProvider>(
          context,
          icon: Icons.tune_rounded,
          title: tr('plusOverrideIndividualCornerRadius'),
          subtitle: tr('plusOverrideIndividualCornerRadiusDescription'),
          value: (s) => s.plusOverrideIndividualCornerRadius,
          onChanged: (s, v) => s.plusOverrideIndividualCornerRadius = v,
        ),
      if (plusSettings.plusOverrideIndividualCornerRadius &&
          (_matches(tr('plusHomeCornerRadius')) ||
              _matches(tr('plusSettingsCornerRadius'))))
        ConnectedSettingContainer(
          child: Column(
            children: [
              if (_matches(tr('plusHomeCornerRadius')))
                SettingsSliderTile(
                  icon: Icons.home_max_rounded,
                  title: tr('plusHomeCornerRadius'),
                  value: plusSettings.plusHomeCornerRadius,
                  defaultValue: 28.0,
                  min: 0,
                  max: 40,
                  divisions: 40,
                  labelBuilder: (v) => '${v.toInt()}px',
                  onChanged: (val) => plusSettings.plusHomeCornerRadius = val,
                ),
              if (_matches(tr('plusSettingsCornerRadius')))
                SettingsSliderTile(
                  icon: Icons.settings_suggest_rounded,
                  title: tr('plusSettingsCornerRadius'),
                  value: plusSettings.plusSettingsCornerRadius,
                  defaultValue: 24.0,
                  min: 0,
                  max: 40,
                  divisions: 40,
                  labelBuilder: (v) => '${v.toInt()}px',
                  onChanged: (val) =>
                      plusSettings.plusSettingsCornerRadius = val,
                ),
            ],
          ),
        ),
      if (plusSettings.plusOverrideIndividualCornerRadius)
        ConnectedSettingContainer(
          child: Column(
            children: [
              for (final role in ShapeRole.values)
                _buildShapeRoleTile(context, plusSettings, role),
            ],
          ),
        ),
    ];

    // "More…" of Look & motion: rarely changed layout switches.
    final moreWidgets = <Widget>[
      if (_matches(
        tr('plusOneHandedMode'),
        desc: tr('plusOneHandedModeDescription'),
      ))
        buildFeatureToggle<PlusSettingsProvider>(
          context,
          icon: Icons.swipe_down_rounded,
          title: tr('plusOneHandedMode'),
          subtitle: tr('plusOneHandedModeDescription'),
          value: (s) => s.plusEnableOneHandedMode,
          onChanged: (s, v) => s.plusEnableOneHandedMode = v,
        ),
      if (_matches(
        tr('plusTopUILayout'),
        desc: tr('plusTopUILayoutDescription'),
        isAdvanced: true,
      ))
        buildFeatureToggle<PlusSettingsProvider>(
          context,
          icon: Icons.vertical_align_top_rounded,
          title: tr('plusTopUILayout'),
          subtitle: tr('plusTopUILayoutDescription'),
          value: (s) => s.plusTopUILayout,
          onChanged: (s, v) => s.plusTopUILayout = v,
        ),
    ];

    final showTheme = subCategory == null || subCategory == 'theme';
    final showShapes = subCategory == null || subCategory == 'shapes';
    final showMore = subCategory == null || subCategory == 'more';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTheme && themeWidgets.isNotEmpty)
          ExpressiveSettingsGroup(
            title: label('theme'),
            persistKey: 'look.theme',
            icon: Icons.palette_rounded,
            helpText: tr('appearanceHelp'),
            children: themeWidgets,
          ),
        if (showTheme && colourWidgets.isNotEmpty)
          ExpressiveSettingsGroup(
            title: label('colour'),
            persistKey: 'look.colour',
            icon: Icons.color_lens_outlined,
            children: colourWidgets,
          ),
        if (showTheme && designWidgets.isNotEmpty)
          ExpressiveSettingsGroup(
            title: label('designSystemThemeStyle'),
            persistKey: 'look.designSystem',
            icon: Icons.brush_rounded,
            children: designWidgets,
          ),
        if (showTheme && textWidgets.isNotEmpty)
          ExpressiveSettingsGroup(
            title: label('settingsGroupTextLanguage'),
            persistKey: 'look.textLanguage',
            icon: Icons.translate_rounded,
            children: textWidgets,
          ),
        if (showShapes && shapeWidgets.length > 1)
          ExpressiveSettingsGroup(
            title: label('plusShapesAndCorners'),
            persistKey: 'plusShapesAndCorners',
            icon: Icons.rounded_corner_rounded,
            helpText: tr('shapesHelp'),
            onReset: () {
              AppHaptics.heavyImpact();
              plusSettings.plusGlobalCornerRadius = 28.0;
              plusSettings.plusHomeCornerRadius = 28.0;
              plusSettings.plusSettingsCornerRadius = 24.0;
              plusSettings.plusOverrideIndividualCornerRadius = false;
            },
            children: shapeWidgets,
          ),
        if (showMore && moreWidgets.isNotEmpty)
          ExpressiveSettingsGroup(
            title: label('settingsMore'),
            persistKey: 'look.more',
            icon: Icons.more_horiz_rounded,
            children: moreWidgets,
          ),
      ],
    );
  }

  Widget _buildShapeFamilyPicker(
    BuildContext context, {
    required String title,
    required ShapeFamily? selected,
    required ValueChanged<ShapeFamily?> onSelected,
    bool allowInherit = false,
  }) {
    final names = {
      ShapeFamily.rounded: tr('shapeFamily_rounded'),
      ShapeFamily.squircle: tr('shapeFamily_squircle'),
      ShapeFamily.bevel: tr('shapeFamily_bevel'),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          SegmentedButton<ShapeFamily?>(
            showSelectedIcon: false,
            segments: [
              if (allowInherit)
                ButtonSegment(value: null, label: Text(tr('shapeInherit'))),
              for (final f in ShapeFamily.values)
                ButtonSegment(value: f, label: Text(names[f]!)),
            ],
            selected: {selected},
            onSelectionChanged: (v) => onSelected(v.first),
          ),
        ],
      ),
    );
  }

  Widget _buildShapeRoleTile(
    BuildContext context,
    PlusSettingsProvider plus,
    ShapeRole role,
  ) {
    final override = plus.shapeRadiusOverride(role);
    final shown = override ?? plus.plusGlobalCornerRadius * role.defaultScale;
    return Column(
      children: [
        SettingsSliderTile(
          icon: Icons.crop_square_rounded,
          title: tr('shapeRole_${role.name}'),
          subtitle: override == null ? tr('shapeInherit') : null,
          value: shown.clamp(0.0, 64.0),
          defaultValue: plus.plusGlobalCornerRadius * role.defaultScale,
          min: 0,
          max: 64,
          divisions: 256,
          labelBuilder: (v) => '${v.toStringAsFixed(1)}px',
          onChanged: (v) => plus.setShapeRadiusOverride(role, v),
        ),
        _buildShapeFamilyPicker(
          context,
          title: tr('shapeFamily'),
          selected: plus.shapeFamilyOverride(role),
          allowInherit: true,
          onSelected: (f) => plus.setShapeFamilyOverride(role, f),
        ),
        if (override != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => plus.setShapeRadiusOverride(role, null),
              child: Text(tr('shapeResetRadius')),
            ),
          ),
      ],
    );
  }

  Widget _buildCornerRadiusPreview(
    BuildContext context,
    PlusSettingsProvider settings,
  ) {
    if (searchQuery != null && searchQuery!.isNotEmpty)
      return const SizedBox.shrink();

    final radius = settings.plusGlobalCornerRadius;
    final isM3E = settings.plusEnableMaterialExpressive;
    final colorScheme = Theme.of(context).colorScheme;

    final animsEnabled = settings.plusEnableEnhancedAnimations;
    final dur = Duration(milliseconds: animsEnabled ? 250 : 0);
    const curve = Curves.easeOutCubic;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Icon tile — large square morphing shape
              AnimatedContainer(
                duration: dur,
                curve: curve,
                width: 76,
                height: 76,
                decoration: ShapeDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colorScheme.primaryContainer,
                      colorScheme.primaryContainer.withValues(alpha: 0.7),
                    ],
                  ),
                  shape: CardMetrics.shape(
                    radius,
                    expressive: isM3E,
                    side: BorderSide(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: Theme.of(context).brightness == Brightness.dark
                            ? 0.35
                            : 0.65,
                      ),
                      width: 1.0,
                    ),
                  ),
                ),
                child: Center(
                  child: Icon(
                    Icons.apps_rounded,
                    color: colorScheme.onPrimaryContainer,
                    size: 28,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Card tile — wide morphing shape
                  AnimatedContainer(
                    duration: dur,
                    curve: curve,
                    width: 160,
                    height: 52,
                    decoration: ShapeDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      shape: CardMetrics.shape(
                        radius,
                        expressive: isM3E,
                        side: BorderSide(
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.3,
                          ),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: AnimatedContainer(
                            duration: dur,
                            curve: curve,
                            width: 28,
                            height: 28,
                            decoration: ShapeDecoration(
                              color: colorScheme.secondaryContainer,
                              shape: CardMetrics.shape(
                                (radius * 0.6).clamp(4, 20),
                                expressive: isM3E,
                              ),
                            ),
                            child: Icon(
                              Icons.download_rounded,
                              size: 16,
                              color: colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                        // Flexible: the mock tile is fixed-width and the
                        // labels overflowed it at large text sizes.
                        Flexible(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'App Name',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              Text(
                                'v1.0.0',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Chip — pill morphing shape
                  AnimatedContainer(
                    duration: dur,
                    curve: curve,
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: ShapeDecoration(
                      color: colorScheme.primaryContainer.withValues(
                        alpha: 0.5,
                      ),
                      shape: CardMetrics.shape(
                        radius.clamp(0, 20),
                        expressive: isM3E,
                        side: BorderSide(
                          color: colorScheme.primary.withValues(alpha: 0.2),
                        ),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        'Update',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr('cornerRadiusPreview'),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildButtonStyleSelector(BuildContext context) {
    final plusSettings = context.watch<PlusSettingsProvider>();
    final current = plusSettings.plusButtonStyleMode;
    final themeSettings = context.watch<ThemeSettingsProvider>();
    // Only the M3E ThemeBuilder path carries this; plain Obtainium style and
    // "Match system Material style" use stock themes.
    final available =
        plusSettings.plusEnableMaterialExpressive &&
        themeSettings.themeStyle.isExpressive &&
        !(themeSettings.useMaterialYou &&
            themeSettings.matchSystemMaterialStyle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: buildSettingsIconBadge(
            context,
            Icons.smart_button_rounded,
            active: available,
          ),
          title: Text(
            tr('buttonStyle'),
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            available
                ? tr('buttonStyleDesc_${current.name}')
                : tr('buttonStyleNeedsM3E'),
          ),
        ),
        RadioGroup<ButtonStyleMode>(
          groupValue: current,
          onChanged: (ButtonStyleMode? next) {
            if (!available || next == null || next == current) return;
            AppHaptics.toggleOn();
            plusSettings.plusButtonStyleMode = next;
          },
          child: Column(
            children: [
              for (final mode in ButtonStyleMode.values)
                RadioListTile<ButtonStyleMode>(
                  value: mode,
                  enabled: available,
                  title: Text(tr('buttonStyleName_${mode.name}')),
                  subtitle: Text(tr('buttonStyleDesc_${mode.name}')),
                ),
            ],
          ),
        ),
        if (available && current == ButtonStyleMode.pressMorph)
          SettingsSliderTile(
            icon: Icons.touch_app_rounded,
            title: tr('buttonMorphDepth'),
            value: plusSettings.plusButtonMorphDepth,
            defaultValue: 0.5,
            min: 0.2,
            max: 0.9,
            divisions: 14,
            labelBuilder: (v) => '${(v * 100).round()}%',
            onChanged: (val) => plusSettings.plusButtonMorphDepth = val,
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildDesignSystemSelector(BuildContext context) {
    final themeSettings = context.watch<ThemeSettingsProvider>();
    final plusSettings = context.read<PlusSettingsProvider>();
    final current = themeSettings.themeStyle;
    final scheme = Theme.of(context).colorScheme;
    String name(AppThemeStyle s) => tr('themeStyleName_${s.name}');
    String desc(AppThemeStyle s) => tr('themeStyleDesc_${s.name}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: buildSettingsIconBadge(
            context,
            current.isExpressive
                ? Icons.brush_rounded
                : Icons.auto_awesome_rounded,
            active: true,
          ),
          title: Text(
            tr('designSystemThemeStyle'),
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(desc(current)),
        ),
        RadioGroup<AppThemeStyle>(
          groupValue: current,
          onChanged: (AppThemeStyle? next) {
            if (next == null || next == current) return;
            AppHaptics.toggleOn();
            // A style is a preset: it sets the granular toggles to its
            // defaults, which stay individually editable afterwards.
            plusSettings.plusEnableMaterialExpressive = next.isExpressive;
            plusSettings.plusEnableGlassmorphism = next.presetGlassmorphism;
            plusSettings.plusEnableEnhancedAnimations =
                next.presetEnhancedAnimations;
            plusSettings.plusGlobalCornerRadius = next.presetCornerRadius;
            themeSettings.themeStyle = next;
          },
          child: Column(
            children: [
              for (final style in AppThemeStyle.values)
                RadioListTile<AppThemeStyle>(
                  value: style,
                  title: Text(name(style)),
                  subtitle: Text(desc(style)),
                  secondary: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(radius: 8, backgroundColor: scheme.primary),
                      const SizedBox(width: 4),
                      CircleAvatar(
                        radius: 8,
                        backgroundColor: style.isPlus
                            ? applyPlusAccent(scheme, style).tertiary
                            : scheme.secondary,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildThemeSegmented(BuildContext context) {
    return Consumer<ThemeSettingsProvider>(
      builder: (context, settings, child) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: buildSettingsIconBadge(context, Icons.palette_outlined),
              title: Text(tr('theme')),
              subtitle: Text(tr('themeDescription')),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SegmentedButton<ThemeSettings>(
                segments: [
                  ButtonSegment(
                    value: ThemeSettings.system,
                    label: Text(tr('followSystem')),
                    icon: const Icon(Icons.settings_suggest_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeSettings.light,
                    label: Text(tr('light')),
                    icon: const Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeSettings.dark,
                    label: Text(tr('dark')),
                    icon: const Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: {settings.theme},
                onSelectionChanged: (Set<ThemeSettings> newSelection) {
                  AppHaptics.selectionClick();
                  settings.theme = newSelection.first;
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildThemePresets(BuildContext context) {
    final presets = [
      ('Obtainium', const Color(0xFF6438B5)),
      ('Material', const Color(0xFF0B57D0)),
      ('Oceanic', const Color(0xFF006874)),
      ('Forest', const Color(0xFF2E6B27)),
      ('Ruby', const Color(0xFFB3261E)),
      ('Sunset', const Color(0xFF984061)),
      ('Amber', const Color(0xFFE8710A)),
      ('Midnight', const Color(0xFF3F51B5)),
      ('Slate', const Color(0xFF4E5D6C)),
      ('Coral', const Color(0xFFFF4040)),
      ('Cosmic', const Color(0xFF7C4DFF)),
      ('Sakura', const Color(0xFFE91E63)),
      ('Aurora', const Color(0xFF00BFA5)),
      ('Solar', const Color(0xFFFF6D00)),
    ];

    return Consumer<ThemeSettingsProvider>(
      builder: (context, settings, child) {
        if (settings.useMaterialYou) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: buildSettingsIconBadge(
                context,
                Icons.color_lens_outlined,
              ),
              title: Text(tr('themePresets')),
              subtitle: Text(tr('themePresetsDescription')),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                children: presets.map((preset) {
                  final name = preset.$1;
                  final color = preset.$2;
                  final isSelected = settings.themeColor.value == color.value;

                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: ChoiceChip(
                      label: Text(name),
                      avatar: CircleAvatar(backgroundColor: color, radius: 10),
                      selected: isSelected,
                      onSelected: (selected) {
                        if (selected) {
                          AppHaptics.selectionClick();
                          settings.themeColor = color;
                        }
                      },
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          context
                              .watch<PlusSettingsProvider>()
                              .plusGlobalCornerRadius,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildNavigationLabelSegmented(BuildContext context) {
    return Consumer<ViewSettingsProvider>(
      builder: (context, settings, child) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: buildSettingsIconBadge(
                context,
                Icons.label_important_outlined,
              ),
              title: Text(tr('navigationLabels')),
              subtitle: Text(tr('navigationLabelsDescription')),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SegmentedButton<NavigationDestinationLabelBehavior>(
                segments: [
                  ButtonSegment(
                    value: NavigationDestinationLabelBehavior.alwaysShow,
                    label: Text(tr('alwaysShow')),
                  ),
                  ButtonSegment(
                    value: NavigationDestinationLabelBehavior.onlyShowSelected,
                    label: Text(tr('onlyShowSelected')),
                  ),
                  ButtonSegment(
                    value: NavigationDestinationLabelBehavior.alwaysHide,
                    label: Text(tr('neverShow')),
                  ),
                ],
                selected: {settings.navigationLabelBehavior},
                onSelectionChanged:
                    (Set<NavigationDestinationLabelBehavior> newSelection) {
                      AppHaptics.selectionClick();
                      settings.navigationLabelBehavior = newSelection.first;
                    },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFollowSystemExplanation(BuildContext context) {
    return Consumer<ThemeSettingsProvider>(
      builder: (context, settings, child) {
        if (settings.theme != ThemeSettings.system) {
          return const SizedBox.shrink();
        }
        return FutureBuilder<AndroidDeviceInfo>(
          future: androidInfoFuture,
          builder: (ctx, snapshot) {
            if ((snapshot.data?.version.sdkInt ?? 30) >= 29) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 8.0,
              ),
              child: Text(
                tr('followSystemThemeExplanation'),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildMaterialYouToggle(BuildContext context) {
    return FutureBuilder<AndroidDeviceInfo>(
      future: androidInfoFuture,
      builder: (ctx, snapshot) {
        if ((snapshot.data?.version.sdkInt ?? 0) < 31) {
          return const SizedBox.shrink();
        }
        return Consumer<ThemeSettingsProvider>(
          builder: (context, settings, child) {
            return SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.auto_awesome_outlined,
                active: settings.useMaterialYou,
              ),
              title: Text(tr('useMaterialYou')),
              value: settings.useMaterialYou,
              onChanged: (value) {
                value ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                settings.useMaterialYou = value;
              },
            );
          },
        );
      },
    );
  }

  Widget _buildMatchSystemMaterialStyleToggle(BuildContext context) {
    return Consumer<ThemeSettingsProvider>(
      builder: (context, settings, child) {
        if (!settings.useMaterialYou) {
          return const SizedBox.shrink();
        }
        return SwitchListTile.adaptive(
          secondary: buildSettingsIconBadge(
            context,
            Icons.settings_suggest_outlined,
            active: settings.matchSystemMaterialStyle,
          ),
          title: Text(tr('matchSystemMaterialStyle')),
          subtitle: Text(tr('matchSystemMaterialStyleSubtitle')),
          value: settings.matchSystemMaterialStyle,
          onChanged: (value) {
            value ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
            settings.matchSystemMaterialStyle = value;
          },
        );
      },
    );
  }

  Widget _buildCardTint(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final labels = {
      AppCardTint.standard: tr('cardTintStandard'),
      AppCardTint.tinted: tr('cardTintTinted'),
      AppCardTint.vivid: tr('cardTintVivid'),
    };
    return Consumer<PlusSettingsProvider>(
      builder: (context, settings, _) {
        final tint = settings.plusAppCardTint;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: buildSettingsIconBadge(context, Icons.format_color_fill),
              title: Text(tr('cardTint')),
              subtitle: Text(tr('cardTintDescription')),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: AnimatedContainer(
                duration: Duration(
                  milliseconds: settings.plusEnableEnhancedAnimations ? 200 : 0,
                ),
                key: const ValueKey('cardTintPreview'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tint.apply(cs.surfaceContainerLow, cs),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: cs.primaryContainer,
                      child: Icon(Icons.apps_rounded, color: cs.primary),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Obtainium+',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<AppCardTint>(
                  segments: [
                    for (final t in AppCardTint.values)
                      ButtonSegment(value: t, label: Text(labels[t]!)),
                  ],
                  selected: {tint},
                  onSelectionChanged: (v) {
                    AppHaptics.selectionClick();
                    settings.plusAppCardTint = v.first;
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildThemeStyleDropdown(BuildContext context) {
    return Consumer<ThemeSettingsProvider>(
      builder: (context, settings, child) {
        if (settings.useMaterialYou && settings.matchSystemMaterialStyle) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: buildSettingsIconBadge(context, Icons.style_outlined),
              title: Text(tr('themeStyle')),
              subtitle: settings.useMaterialYou
                  ? Text(
                      'Shapes the color palette generated from your system wallpaper',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    )
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<DynamicSchemeVariant>(
                    segments: DynamicSchemeVariant.values.map((v) {
                      String name =
                          v.name.substring(0, 1).toUpperCase() +
                          v.name
                              .substring(1)
                              .replaceAllMapped(
                                RegExp(r'(?=[A-Z])'),
                                (Match m) => ' ',
                              );
                      return ButtonSegment(value: v, label: Text(name));
                    }).toList(),
                    selected: {settings.themeVariant},
                    onSelectionChanged: (value) {
                      AppHaptics.selectionClick();
                      settings.themeVariant = value.first;
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildColorPicker(BuildContext context) {
    final List<({String name, Color color})> presetColors = const [
      (name: 'Purple', color: Color(0xFF6438B5)),
      (name: 'Ocean', color: Color(0xFF0288D1)),
      (name: 'Teal', color: Color(0xFF00897B)),
      (name: 'Sunset', color: Color(0xFFF4511E)),
      (name: 'Rose', color: Color(0xFFD81B60)),
      (name: 'Amber', color: Color(0xFFFFB300)),
    ];

    return Consumer<ThemeSettingsProvider>(
      builder: (context, settings, child) {
        if (settings.useMaterialYou) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: buildSettingsIconBadge(
                context,
                Icons.color_lens_outlined,
              ),
              title: Text(tr('selectX', args: [tr('colour').toLowerCase()])),
              subtitle: Text(ColorTools.nameThatColor(settings.themeColor)),
              trailing: ColorIndicator(
                width: 32,
                height: 32,
                borderRadius: 16,
                color: settings.themeColor,
                onSelect: () async {
                  AppHaptics.lightImpact();
                  final Color colorBeforeDialog = settings.themeColor;
                  if (!(await _showColorPickerDialog(context, settings))) {
                    settings.themeColor = colorBeforeDialog;
                  }
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 4.0,
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: presetColors.map((preset) {
                    final bool isSelected =
                        settings.themeColor.value == preset.color.value;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: ActionChip(
                        avatar: CircleAvatar(
                          backgroundColor: preset.color,
                          radius: 8,
                        ),
                        label: Text(preset.name),
                        backgroundColor: isSelected
                            ? Theme.of(context).colorScheme.primaryContainer
                            : Theme.of(context).colorScheme.surfaceContainer,
                        labelStyle: TextStyle(
                          color: isSelected
                              ? Theme.of(context).colorScheme.onPrimaryContainer
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontSize: 12,
                        ),
                        onPressed: () {
                          AppHaptics.selectionClick();
                          settings.themeColor = preset.color;
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<bool> _showColorPickerDialog(
    BuildContext context,
    ThemeSettingsProvider settings,
  ) async {
    return ColorPicker(
      color: settings.themeColor,
      onColorChanged: (Color color) => settings.themeColor = color,
      width: 40,
      height: 40,
      borderRadius: 4,
      spacing: 5,
      runSpacing: 5,
      wheelDiameter: 155,
      heading: Text(
        tr('selectX', args: [tr('colour').toLowerCase()]),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subheading: Text(
        tr('selectColourShade'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      showMaterialName: true,
      showColorName: true,
      showColorCode: true,
      colorCodeHasColor: true,
      selectedPickerTypeColor: Theme.of(context).colorScheme.primary,
      pickersEnabled: const <ColorPickerType, bool>{
        ColorPickerType.both: false,
        ColorPickerType.primary: true,
        ColorPickerType.wheel: true,
      },
      customColorSwatchesAndNames: colorsNameMap,
    ).showPickerDialog(
      context,
      constraints: const BoxConstraints(
        minHeight: 480,
        minWidth: 300,
        maxWidth: 320,
      ),
    );
  }

  Widget _buildSystemFontToggle(BuildContext context) {
    return FutureBuilder<AndroidDeviceInfo>(
      future: androidInfoFuture,
      builder: (ctx, snapshot) {
        if ((snapshot.data?.version.sdkInt ?? 0) < 34) {
          return const SizedBox.shrink();
        }
        return Consumer<ThemeSettingsProvider>(
          builder: (context, settings, child) {
            return SwitchListTile.adaptive(
              secondary: buildSettingsIconBadge(
                context,
                Icons.font_download_outlined,
                active: settings.useSystemFont,
              ),
              title: Text(tr('useSystemFont')),
              value: settings.useSystemFont,
              onChanged: (useSystemFont) {
                useSystemFont ? AppHaptics.toggleOn() : AppHaptics.toggleOff();
                if (useSystemFont) {
                  NativeFeatures.loadSystemFont().then(
                    (val) {
                      settings.useSystemFont = true;
                    },
                    onError: (e) {
                      talker.warning('loadSystemFont failed: $e');
                    },
                  );
                } else {
                  settings.useSystemFont = false;
                }
              },
            );
          },
        );
      },
    );
  }

  Widget _buildLanguagePicker(BuildContext context) {
    return Consumer<SettingsProvider>(
      builder: (context, settings, child) {
        final currentLocale = context.locale;
        final matchedLocaleEntry = supportedLocales.firstWhere(
          (entry) => entry.key.languageCode == currentLocale.languageCode,
          orElse: () => supportedLocales.first,
        );
        return ListTile(
          leading: buildSettingsIconBadge(context, Icons.language_outlined),
          title: Text(tr('language')),
          subtitle: Text(matchedLocaleEntry.value),
          onTap: () {
            AppHaptics.selectionClick();
            _showLanguagePicker(context, settings);
          },
        );
      },
    );
  }

  Widget _buildMachineTranslationsToggle(BuildContext context) {
    return Selector<SettingsProvider, bool>(
      selector: (_, s) => s.useMachineTranslations,
      builder: (context, enabled, _) => SwitchListTile(
        secondary: buildSettingsIconBadge(context, Icons.translate_outlined),
        title: Text(tr('machineTranslations')),
        subtitle: Text(tr('machineTranslationsDesc')),
        value: enabled,
        onChanged: (v) {
          AppHaptics.selectionClick();
          context.read<SettingsProvider>().useMachineTranslations = v;
        },
      ),
    );
  }

  void _showLanguagePicker(BuildContext context, SettingsProvider settings) {
    showDialog(
      context: context,
      builder: (context) {
        return GlassDialog(
          title: tr('language'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.5,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: supportedLocales.length,
              itemBuilder: (context, index) {
                final entry = supportedLocales[index];
                final isSelected =
                    context.locale.languageCode == entry.key.languageCode;
                return ListTile(
                  title: Text(entry.value),
                  trailing: isSelected
                      ? Icon(
                          Icons.check_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  onTap: () {
                    AppHaptics.selectionClick();
                    settings.forcedLocale = entry.key;
                    context.setLocale(entry.key);
                    Navigator.pop(context);
                  },
                );
              },
            ),
          ),
          actions: [
            ScaleTouchWrapper(
              hapticOnPressDown: true,
              scaleDownFactor: 0.94,
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('close')),
              ),
            ),
          ],
        );
      },
    );
  }
}

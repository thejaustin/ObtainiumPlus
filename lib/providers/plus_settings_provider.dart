import 'package:obtainium/models/settings_block.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/safe_prefs.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PlusSettingsProvider with ChangeNotifier {
  SharedPreferences? _prefs;
  final Map<String, Object?> _cache = {};
  bool _notifyScheduled = false;

  void _scheduleNotify() {
    if (!_notifyScheduled) {
      _notifyScheduled = true;
      Future.microtask(() {
        _notifyScheduled = false;
        notifyListeners();
      });
    }
  }

  Future<void> initializeSettings(SharedPreferences prefs) async {
    _prefs = prefs;
    _cache.clear();
    _syncHaptics();
    notifyListeners();
  }

  void clearCache() {
    _cache.clear();
    _syncHaptics();
    _scheduleNotify();
  }

  bool _getBool(String key, {required bool defaultValue}) {
    final cached = _cache[key];
    if (cached is bool) return cached;
    final val = _prefs?.safeBool(key) ?? defaultValue;
    _cache[key] = val;
    return val;
  }

  void _setBool(String key, bool val) {
    _cache[key] = val;
    _prefs?.setBool(key, val);
    _scheduleNotify();
  }

  String _getString(String key, {required String defaultValue}) {
    final cached = _cache[key];
    if (cached is String) return cached;
    final val = _prefs?.safeString(key) ?? defaultValue;
    _cache[key] = val;
    return val;
  }

  void _setString(String key, String val) {
    _cache[key] = val;
    _prefs?.setString(key, val);
    _scheduleNotify();
  }

  String? _getNullableString(String key) {
    if (_cache.containsKey(key)) {
      return _cache[key] as String?;
    }
    final val = _prefs?.safeString(key);
    _cache[key] = val;
    return val;
  }

  void _setNullableString(String key, String? val) {
    _cache[key] = val;
    if (val == null) {
      _prefs?.remove(key);
    } else {
      _prefs?.setString(key, val);
    }
    _scheduleNotify();
  }

  int _getInt(String key, {required int defaultValue}) {
    final cached = _cache[key];
    if (cached is int) return cached;
    final val = _prefs?.safeInt(key) ?? defaultValue;
    _cache[key] = val;
    return val;
  }

  void _setInt(String key, int val) {
    _cache[key] = val;
    _prefs?.setInt(key, val);
    _scheduleNotify();
  }

  T _getEnum<T extends Enum>(
    String key,
    List<T> values, {
    required T defaultValue,
  }) {
    final cached = _cache[key];
    if (cached is T) return cached;
    final val = _prefs?.safeEnum(key, values) ?? defaultValue;
    _cache[key] = val;
    return val;
  }

  void _setEnum<T extends Enum>(String key, T val) {
    _cache[key] = val;
    _prefs?.setInt(key, val.index);
    _scheduleNotify();
  }

  double _getDouble(String key, {required double defaultValue}) {
    final cached = _cache[key];
    if (cached is double) return cached;
    final val = _prefs?.safeDouble(key) ?? defaultValue;
    _cache[key] = val;
    return val;
  }

  void _setDouble(String key, double val) {
    _cache[key] = val;
    _prefs?.setDouble(key, val);
    _scheduleNotify();
  }

  List<String> _getStringList(
    String key, {
    required List<String> defaultValue,
  }) {
    final cached = _cache[key];
    if (cached is List<String>) return cached;
    final val = _prefs?.safeStringList(key) ?? defaultValue;
    _cache[key] = val;
    return val;
  }

  void _setStringList(String key, List<String> val) {
    _cache[key] = val;
    _prefs?.setStringList(key, val);
    _scheduleNotify();
  }

  // Obtainium+ Features (Master Toggle)
  bool get enableAllPlusFeatures =>
      _getBool('enableAllPlusFeatures', defaultValue: true);
  set enableAllPlusFeatures(bool val) => _setBool('enableAllPlusFeatures', val);

  // Visual & UI Enhancements
  bool get plusEnableOneHandedMode =>
      _getBool('plusEnableOneHandedMode', defaultValue: true);
  set plusEnableOneHandedMode(bool val) =>
      _setBool('plusEnableOneHandedMode', val);

  bool get plusEnableGridView =>
      _getBool('plusEnableGridView', defaultValue: true);
  set plusEnableGridView(bool val) => _setBool('plusEnableGridView', val);

  bool get plusEnableQuickFilters =>
      _getBool('plusEnableQuickFilters', defaultValue: false);
  set plusEnableQuickFilters(bool val) =>
      _setBool('plusEnableQuickFilters', val);

  bool get plusEnableIconCaching =>
      _getBool('plusEnableIconCaching', defaultValue: true);
  set plusEnableIconCaching(bool val) => _setBool('plusEnableIconCaching', val);

  bool get plusEnableEnhancedAnimations =>
      _getBool('plusEnableEnhancedAnimations', defaultValue: true);
  set plusEnableEnhancedAnimations(bool val) =>
      _setBool('plusEnableEnhancedAnimations', val);

  bool get plusEnableMaterialExpressive =>
      _getBool('plusEnableMaterialExpressive', defaultValue: true);
  set plusEnableMaterialExpressive(bool val) =>
      _setBool('plusEnableMaterialExpressive', val);

  bool get plusEnableMaterial3Expressive => plusEnableMaterialExpressive;
  set plusEnableMaterial3Expressive(bool val) =>
      plusEnableMaterialExpressive = val;

  bool get plusDevUseThirdPartyLoadingIndicator =>
      _getBool('plusDevUseThirdPartyLoadingIndicator', defaultValue: false);
  set plusDevUseThirdPartyLoadingIndicator(bool val) =>
      _setBool('plusDevUseThirdPartyLoadingIndicator', val);

  bool get plusShowChangelogAfterUpdate =>
      _getBool('plusShowChangelogAfterUpdate', defaultValue: true);
  set plusShowChangelogAfterUpdate(bool val) =>
      _setBool('plusShowChangelogAfterUpdate', val);

  String get plusLastSeenVersion =>
      _getString('plusLastSeenVersion', defaultValue: '');
  set plusLastSeenVersion(String val) => _setString('plusLastSeenVersion', val);

  bool get plusShowStatusHub =>
      _getBool('plusShowStatusHub', defaultValue: true);
  set plusShowStatusHub(bool val) => _setBool('plusShowStatusHub', val);

  bool get plusUseCompactSettings =>
      _getBool('plusUseCompactSettings', defaultValue: false);
  set plusUseCompactSettings(bool val) =>
      _setBool('plusUseCompactSettings', val);

  // Settings Layout Style (M3 Expressive Compact Grid vs Classic One UI Grouped)
  SettingsLayoutMode get plusSettingsLayoutMode {
    final val = _getString(
      'plusSettingsLayoutMode',
      defaultValue: 'm3eCompactGrid',
    );
    if (val == 'classicGrouped') return SettingsLayoutMode.classicGrouped;
    return SettingsLayoutMode.m3eCompactGrid;
  }

  set plusSettingsLayoutMode(SettingsLayoutMode mode) {
    _setString('plusSettingsLayoutMode', mode.name);
    // When changing layout mode, align granular defaults
    if (mode == SettingsLayoutMode.classicGrouped) {
      _setBool('plusSettingsUseGridToggles', false);
      _setBool('plusSettingsUseVisualThemePicker', false);
      _setBool('plusSettingsUseSubmenuHub', false);
    } else {
      _setBool('plusSettingsUseGridToggles', true);
      _setBool('plusSettingsUseVisualThemePicker', true);
      _setBool('plusSettingsUseSubmenuHub', true);
    }
  }

  // Granular toggles to customize / bring back elements of the old UI
  bool get plusSettingsUseGridToggles => _getBool(
    'plusSettingsUseGridToggles',
    defaultValue: plusSettingsLayoutMode == SettingsLayoutMode.m3eCompactGrid,
  );
  set plusSettingsUseGridToggles(bool val) =>
      _setBool('plusSettingsUseGridToggles', val);

  bool get plusSettingsUseVisualThemePicker => _getBool(
    'plusSettingsUseVisualThemePicker',
    defaultValue: plusSettingsLayoutMode == SettingsLayoutMode.m3eCompactGrid,
  );
  set plusSettingsUseVisualThemePicker(bool val) =>
      _setBool('plusSettingsUseVisualThemePicker', val);

  bool get plusSettingsUseSubmenuHub => _getBool(
    'plusSettingsUseSubmenuHub',
    defaultValue: plusSettingsLayoutMode == SettingsLayoutMode.m3eCompactGrid,
  );
  set plusSettingsUseSubmenuHub(bool val) =>
      _setBool('plusSettingsUseSubmenuHub', val);

  bool get plusSettingsUseHeroCards =>
      _getBool('plusSettingsUseHeroCards', defaultValue: true);
  set plusSettingsUseHeroCards(bool val) =>
      _setBool('plusSettingsUseHeroCards', val);

  /// Where the Settings category bar sits (Visual Lab). Replaces the old
  /// `plusSettingsBottomNavBar` bool, which is read only to migrate: absent
  /// (or type-flipped) new key → old `false` means [SettingsNavPlacement.top],
  /// anything else [SettingsNavPlacement.bottom].
  SettingsNavPlacement get plusSettingsNavPlacement {
    const key = 'plusSettingsNavPlacement';
    final cached = _cache[key];
    if (cached is SettingsNavPlacement) return cached;
    final stored = _prefs?.safeEnum(key, SettingsNavPlacement.values);
    final val =
        stored ??
        ((_prefs?.safeBool('plusSettingsBottomNavBar') ?? true)
            ? SettingsNavPlacement.bottom
            : SettingsNavPlacement.top);
    _cache[key] = val;
    return val;
  }

  set plusSettingsNavPlacement(SettingsNavPlacement val) =>
      _setEnum('plusSettingsNavPlacement', val);

  /// Compatibility shim for the pre-Visual-Lab bool: maps onto
  /// [plusSettingsNavPlacement] (never the old key).
  @Deprecated('Use plusSettingsNavPlacement')
  bool get plusSettingsBottomNavBar =>
      plusSettingsNavPlacement != SettingsNavPlacement.top;
  @Deprecated('Use plusSettingsNavPlacement')
  set plusSettingsBottomNavBar(bool val) => plusSettingsNavPlacement = val
      ? SettingsNavPlacement.bottom
      : SettingsNavPlacement.top;

  // ── Visual Lab (developer options). Every default is the shipped look. ──

  SettingsBrowseStyle get plusLabSettingsBrowseStyle => _getEnum(
    'plusLabSettingsBrowseStyle',
    SettingsBrowseStyle.values,
    defaultValue: SettingsBrowseStyle.tabs,
  );
  set plusLabSettingsBrowseStyle(SettingsBrowseStyle val) =>
      _setEnum('plusLabSettingsBrowseStyle', val);

  SettingsAppBarActionsStyle get plusLabSettingsAppBarActions => _getEnum(
    'plusLabSettingsAppBarActions',
    SettingsAppBarActionsStyle.values,
    defaultValue: SettingsAppBarActionsStyle.icons,
  );
  set plusLabSettingsAppBarActions(SettingsAppBarActionsStyle val) =>
      _setEnum('plusLabSettingsAppBarActions', val);

  bool get plusLabShowSettingsHero =>
      _getBool('plusLabShowSettingsHero', defaultValue: true);
  set plusLabShowSettingsHero(bool val) =>
      _setBool('plusLabShowSettingsHero', val);

  bool get plusLabShowHeroTopicChips =>
      _getBool('plusLabShowHeroTopicChips', defaultValue: true);
  set plusLabShowHeroTopicChips(bool val) =>
      _setBool('plusLabShowHeroTopicChips', val);

  SettingsHeaderSize get plusLabSettingsHeaderSize => _getEnum(
    'plusLabSettingsHeaderSize',
    SettingsHeaderSize.values,
    defaultValue: SettingsHeaderSize.large,
  );
  set plusLabSettingsHeaderSize(SettingsHeaderSize val) =>
      _setEnum('plusLabSettingsHeaderSize', val);

  /// Max lines for setting descriptions in compact density (1–3).
  int get plusLabCompactDescriptionLines =>
      _getInt('plusLabCompactDescriptionLines', defaultValue: 2).clamp(1, 3);
  set plusLabCompactDescriptionLines(int val) =>
      _setInt('plusLabCompactDescriptionLines', val.clamp(1, 3));

  AppCardTint get plusAppCardTint => _getEnum(
    'plusAppCardTint',
    AppCardTint.values,
    defaultValue: AppCardTint.standard,
  );
  set plusAppCardTint(AppCardTint val) => _setEnum('plusAppCardTint', val);

  NavBarBlurStrength get plusLabNavBarBlur => _getEnum(
    'plusLabNavBarBlur',
    NavBarBlurStrength.values,
    defaultValue: NavBarBlurStrength.strong,
  );
  set plusLabNavBarBlur(NavBarBlurStrength val) =>
      _setEnum('plusLabNavBarBlur', val);

  /// Writes every Visual Lab option's default explicitly (removing the
  /// placement key would re-run the old-bool migration).
  void resetVisualLab() {
    plusSettingsNavPlacement = SettingsNavPlacement.bottom;
    plusLabSettingsAppBarActions = SettingsAppBarActionsStyle.icons;
    plusLabShowSettingsHero = true;
    plusLabShowHeroTopicChips = true;
    plusLabSettingsHeaderSize = SettingsHeaderSize.large;
    plusLabCompactDescriptionLines = 2;
    plusLabNavBarBlur = NavBarBlurStrength.strong;
    resetExpressiveKit();
  }

  // ── Expressive settings kit (previews, all opt-in). Every default is the
  // shipped look and feel; the corner radii only apply to the segmented
  // group style. ──

  static const double groupOuterRadiusMax = 28;
  static const double groupOuterRadiusDefault = 16;
  static const double groupInnerRadiusDefault = 4;

  SettingsGroupStyle get plusSettingsGroupStyle => _getEnum(
    'plusSettingsGroupStyle',
    SettingsGroupStyle.values,
    defaultValue: SettingsGroupStyle.card,
  );
  set plusSettingsGroupStyle(SettingsGroupStyle val) =>
      _setEnum('plusSettingsGroupStyle', val);

  /// Outer corners of a segmented group (M3E list spec: 16 dp), 0–28.
  double get plusSettingsGroupOuterRadius => _getDouble(
    'plusSettingsGroupOuterRadius',
    defaultValue: groupOuterRadiusDefault,
  ).clamp(0.0, groupOuterRadiusMax);
  set plusSettingsGroupOuterRadius(double val) => _setDouble(
    'plusSettingsGroupOuterRadius',
    val.clamp(0.0, groupOuterRadiusMax),
  );

  /// Inner (joined) corners of a segmented group (M3E list spec: 4 dp),
  /// never larger than the outer radius.
  double get plusSettingsGroupInnerRadius => _getDouble(
    'plusSettingsGroupInnerRadius',
    defaultValue: groupInnerRadiusDefault,
  ).clamp(0.0, plusSettingsGroupOuterRadius);
  set plusSettingsGroupInnerRadius(double val) => _setDouble(
    'plusSettingsGroupInnerRadius',
    val.clamp(0.0, groupOuterRadiusMax),
  );

  SettingsSwitchStyle get plusSwitchStyle => _getEnum(
    'plusSwitchStyle',
    SettingsSwitchStyle.values,
    defaultValue: SettingsSwitchStyle.classic,
  );
  set plusSwitchStyle(SettingsSwitchStyle val) =>
      _setEnum('plusSwitchStyle', val);

  bool get plusIconMorphOnToggle =>
      _getBool('plusIconMorphOnToggle', defaultValue: false);
  set plusIconMorphOnToggle(bool val) => _setBool('plusIconMorphOnToggle', val);

  IconMorphShape get plusIconMorphShape => _getEnum(
    'plusIconMorphShape',
    IconMorphShape.values,
    defaultValue: IconMorphShape.squircle,
  );
  set plusIconMorphShape(IconMorphShape val) =>
      _setEnum('plusIconMorphShape', val);

  IconMorphStyle get plusIconMorphStyle => _getEnum(
    'plusIconMorphStyle',
    IconMorphStyle.values,
    defaultValue: IconMorphStyle.morph,
  );
  set plusIconMorphStyle(IconMorphStyle val) =>
      _setEnum('plusIconMorphStyle', val);

  /// Low-end option: keep position springs, skip shape morphs.
  bool get plusReduceShapeMorphs =>
      _getBool('plusReduceShapeMorphs', defaultValue: false);
  set plusReduceShapeMorphs(bool val) => _setBool('plusReduceShapeMorphs', val);

  HapticIntensity get plusHapticIntensity => _getEnum(
    'plusHapticIntensity',
    HapticIntensity.values,
    defaultValue: HapticIntensity.standard,
  );
  set plusHapticIntensity(HapticIntensity val) {
    _setEnum('plusHapticIntensity', val);
    _syncHaptics();
  }

  /// Also respect Android's system "touch feedback" setting.
  bool get plusHapticFollowSystem =>
      _getBool('plusHapticFollowSystem', defaultValue: false);
  set plusHapticFollowSystem(bool val) {
    _setBool('plusHapticFollowSystem', val);
    _syncHaptics();
  }

  /// Use Android's own haptic constants (TOGGLE_ON/OFF, SEGMENT_TICK).
  bool get plusNativeHaptics =>
      _getBool('plusNativeHaptics', defaultValue: false);
  set plusNativeHaptics(bool val) {
    _setBool('plusNativeHaptics', val);
    _syncHaptics();
  }

  /// Pushes the haptic options into [AppHaptics]' statics (it is called
  /// from places with no BuildContext).
  void _syncHaptics() {
    AppHaptics.intensity = plusHapticIntensity;
    AppHaptics.useNative = plusNativeHaptics;
    AppHaptics.followSystem = plusHapticFollowSystem;
    AppHaptics.watchSystemSetting(plusHapticFollowSystem);
  }

  /// Settings-page extras (previews, all off by default).
  /// Predictive back (gesture pops) on settings subpages.
  bool get plusSettingsPredictiveBack =>
      _getBool('plusSettingsPredictiveBack', defaultValue: false);
  set plusSettingsPredictiveBack(bool val) =>
      _setBool('plusSettingsPredictiveBack', val);

  /// Tapping a search result jumps to its row and highlights it.
  bool get plusSettingsSearchJump =>
      _getBool('plusSettingsSearchJump', defaultValue: false);
  set plusSettingsSearchJump(bool val) =>
      _setBool('plusSettingsSearchJump', val);

  /// Look & motion hub cards show the current values.
  bool get plusSettingsLiveSummaries =>
      _getBool('plusSettingsLiveSummaries', defaultValue: false);
  set plusSettingsLiveSummaries(bool val) =>
      _setBool('plusSettingsLiveSummaries', val);

  /// Writes every expressive-kit option's default explicitly.
  void resetExpressiveKit() {
    plusSettingsPredictiveBack = false;
    plusSettingsSearchJump = false;
    plusSettingsLiveSummaries = false;
    plusSettingsGroupStyle = SettingsGroupStyle.card;
    plusSettingsGroupOuterRadius = groupOuterRadiusDefault;
    plusSettingsGroupInnerRadius = groupInnerRadiusDefault;
    plusSwitchStyle = SettingsSwitchStyle.classic;
    plusIconMorphOnToggle = false;
    plusIconMorphShape = IconMorphShape.squircle;
    plusIconMorphStyle = IconMorphStyle.morph;
    plusReduceShapeMorphs = false;
    plusHapticIntensity = HapticIntensity.standard;
    plusHapticFollowSystem = false;
    plusNativeHaptics = false;
  }

  bool get plusShowAdvancedSettings =>
      _getBool('plusShowAdvancedSettings', defaultValue: true);
  set plusShowAdvancedSettings(bool val) =>
      _setBool('plusShowAdvancedSettings', val);

  bool get plusEnableExperimentalCustomization =>
      _getBool('plusEnableExperimentalCustomization', defaultValue: false);
  set plusEnableExperimentalCustomization(bool val) =>
      _setBool('plusEnableExperimentalCustomization', val);

  bool get plusEnableUpdateOwnership =>
      _getBool('plusEnableUpdateOwnership', defaultValue: true);
  set plusEnableUpdateOwnership(bool val) =>
      _setBool('plusEnableUpdateOwnership', val);

  bool get plusEnableUserPreapproval =>
      _getBool('plusEnableUserPreapproval', defaultValue: true);
  set plusEnableUserPreapproval(bool val) =>
      _setBool('plusEnableUserPreapproval', val);

  bool get plusEnableSmartRetries =>
      _getBool('plusEnableSmartRetries', defaultValue: true);
  set plusEnableSmartRetries(bool val) =>
      _setBool('plusEnableSmartRetries', val);

  bool get plusDeduplicateRecents =>
      _getBool('plusDeduplicateRecents', defaultValue: true);
  set plusDeduplicateRecents(bool val) =>
      _setBool('plusDeduplicateRecents', val);

  bool get plusEnableBouncyPhysics =>
      _getBool('plusEnableBouncyPhysics', defaultValue: true);
  set plusEnableBouncyPhysics(bool val) =>
      _setBool('plusEnableBouncyPhysics', val);

  bool get plusEnableGlassmorphism =>
      _getBool('plusEnableGlassmorphism', defaultValue: true);
  set plusEnableGlassmorphism(bool val) =>
      _setBool('plusEnableGlassmorphism', val);

  /// Long app descriptions start collapsed on the app page.
  bool get plusEnablePopupSlider =>
      _getBool('plusEnablePopupSlider', defaultValue: false);
  set plusEnablePopupSlider(bool val) => _setBool('plusEnablePopupSlider', val);

  /// Button look under the M3E theme (see [ButtonStyleMode]). The new looks are
  /// opt-in.
  ButtonStyleMode get plusButtonStyleMode {
    final str = _getString(
      'plusButtonStyleMode',
      defaultValue: ButtonStyleMode.standard.name,
    );
    return ButtonStyleMode.values.firstWhere(
      (e) => e.name == str,
      orElse: () => ButtonStyleMode.standard,
    );
  }

  set plusButtonStyleMode(ButtonStyleMode val) =>
      _setString('plusButtonStyleMode', val.name);

  /// How far press-morph buttons tighten their corners while pressed:
  /// 0.2 = barely, 0.9 = nearly square. Pressed radius = rest * (1 - depth).
  double get plusButtonMorphDepth =>
      _getDouble('plusButtonMorphDepth', defaultValue: 0.5).clamp(0.2, 0.9);
  set plusButtonMorphDepth(double val) =>
      _setDouble('plusButtonMorphDepth', val);

  /// Visual presentation style for app description and about info
  AppDescriptionStyle get plusAppDescriptionStyle {
    final str = _getString(
      'plusAppDescriptionStyle',
      defaultValue: AppDescriptionStyle.obtainiumPlus.name,
    );
    return AppDescriptionStyle.values.firstWhere(
      (e) => e.name == str,
      orElse: () => AppDescriptionStyle.obtainiumPlus,
    );
  }

  set plusAppDescriptionStyle(AppDescriptionStyle val) =>
      _setString('plusAppDescriptionStyle', val.name);

  bool get plusEnableResponsiveAppLayout =>
      _getBool('plusEnableResponsiveAppLayout', defaultValue: false);
  set plusEnableResponsiveAppLayout(bool val) =>
      _setBool('plusEnableResponsiveAppLayout', val);

  // Modern UI Toggles
  bool get plusEnableModernAppPage =>
      _getBool('plusEnableModernAppPage', defaultValue: true);
  set plusEnableModernAppPage(bool val) =>
      _setBool('plusEnableModernAppPage', val);

  bool get plusEnableModernAddAppPage =>
      _getBool('plusEnableModernAddAppPage', defaultValue: true);
  set plusEnableModernAddAppPage(bool val) =>
      _setBool('plusEnableModernAddAppPage', val);

  bool get plusEnableModernAppListTile =>
      _getBool('plusEnableModernAppListTile', defaultValue: true);
  set plusEnableModernAppListTile(bool val) =>
      _setBool('plusEnableModernAppListTile', val);

  // Feature Discovery
  bool get plusEnableDiscover =>
      _getBool('plusEnableDiscover', defaultValue: true);
  set plusEnableDiscover(bool val) => _setBool('plusEnableDiscover', val);

  bool get plusDiscoverSuggestions =>
      _getBool('plusDiscoverSuggestions', defaultValue: true);
  set plusDiscoverSuggestions(bool val) =>
      _setBool('plusDiscoverSuggestions', val);

  // Advanced Logic
  bool get plusEnableAdvancedSorting =>
      _getBool('plusEnableAdvancedSorting', defaultValue: true);
  set plusEnableAdvancedSorting(bool val) =>
      _setBool('plusEnableAdvancedSorting', val);

  bool get plusEnableCategoryReorder =>
      _getBool('plusEnableCategoryReorder', defaultValue: true);
  set plusEnableCategoryReorder(bool val) =>
      _setBool('plusEnableCategoryReorder', val);

  bool get plusEnableUpdateSchedule =>
      _getBool('plusEnableUpdateSchedule', defaultValue: true);
  set plusEnableUpdateSchedule(bool val) =>
      _setBool('plusEnableUpdateSchedule', val);

  bool get plusEnableSystemUpdateScanner =>
      _getBool('plusEnableSystemUpdateScanner', defaultValue: false);
  set plusEnableSystemUpdateScanner(bool val) =>
      _setBool('plusEnableSystemUpdateScanner', val);

  bool get plusEnableHomeDashboard =>
      _getBool('plusEnableHomeDashboard', defaultValue: true);
  set plusEnableHomeDashboard(bool val) =>
      _setBool('plusEnableHomeDashboard', val);

  bool get plusShowAppBarSearch =>
      _getBool('plusShowAppBarSearch', defaultValue: true);
  set plusShowAppBarSearch(bool val) => _setBool('plusShowAppBarSearch', val);

  bool get plusShowDashboardSearch =>
      _getBool('plusShowDashboardSearch', defaultValue: true);
  set plusShowDashboardSearch(bool val) =>
      _setBool('plusShowDashboardSearch', val);

  bool get plusShowFloatingSearch =>
      _getBool('plusShowFloatingSearch', defaultValue: true);
  set plusShowFloatingSearch(bool val) =>
      _setBool('plusShowFloatingSearch', val);

  bool get plusEnableSwipeActions =>
      _getBool('plusEnableSwipeActions', defaultValue: true);
  set plusEnableSwipeActions(bool val) =>
      _setBool('plusEnableSwipeActions', val);

  bool get plusEnableExpressiveProgress =>
      _getBool('plusEnableExpressiveProgress', defaultValue: true);
  set plusEnableExpressiveProgress(bool val) =>
      _setBool('plusEnableExpressiveProgress', val);

  // Range-bound prefs are clamped at the getter: imported/stale values can
  // be arbitrary, and out-of-range ones break the Sliders bound to them.
  double get plusGlobalCornerRadius =>
      _getDouble('plusGlobalCornerRadius', defaultValue: 28.0).clamp(0.0, 40.0);
  set plusGlobalCornerRadius(double val) =>
      _setDouble('plusGlobalCornerRadius', val);

  double get plusHomeCornerRadius =>
      _getDouble('plusHomeCornerRadius', defaultValue: 28.0).clamp(0.0, 40.0);
  set plusHomeCornerRadius(double val) =>
      _setDouble('plusHomeCornerRadius', val);

  double get plusSettingsCornerRadius => _getDouble(
    'plusSettingsCornerRadius',
    defaultValue: 24.0,
  ).clamp(0.0, 40.0);
  set plusSettingsCornerRadius(double val) =>
      _setDouble('plusSettingsCornerRadius', val);

  bool get plusOverrideIndividualCornerRadius =>
      _getBool('plusOverrideIndividualCornerRadius', defaultValue: false);
  set plusOverrideIndividualCornerRadius(bool val) =>
      _setBool('plusOverrideIndividualCornerRadius', val);

  ShapeFamily get plusShapeFamily => _getEnum(
    'plusShapeFamily',
    ShapeFamily.values,
    defaultValue: ShapeFamily.squircle,
  );
  set plusShapeFamily(ShapeFamily val) => _setEnum('plusShapeFamily', val);

  /// Per-element radius; null means "inherit the global radius".
  double? shapeRadiusOverride(ShapeRole role) {
    final v = _getDouble('plusShapeRadius_${role.name}', defaultValue: -1);
    return v < 0 ? null : v.clamp(0.0, 64.0);
  }

  void setShapeRadiusOverride(ShapeRole role, double? val) =>
      _setDouble('plusShapeRadius_${role.name}', val ?? -1);

  /// Per-element family; null means "inherit the global family".
  ShapeFamily? shapeFamilyOverride(ShapeRole role) {
    final i = _getInt('plusShapeFamily_${role.name}', defaultValue: -1);
    return i >= 0 && i < ShapeFamily.values.length
        ? ShapeFamily.values[i]
        : null;
  }

  void setShapeFamilyOverride(ShapeRole role, ShapeFamily? val) =>
      _setInt('plusShapeFamily_${role.name}', val?.index ?? -1);

  /// Resolved shapes for the theme. Per-element overrides only apply while
  /// the "individual corner radius" switch is on.
  AppShapes get appShapes {
    final custom = plusOverrideIndividualCornerRadius;
    return AppShapes(
      radius: plusGlobalCornerRadius,
      family: plusShapeFamily,
      radiusOverrides: custom
          ? {
              for (final r in ShapeRole.values)
                if (shapeRadiusOverride(r) case final v?) r: v,
            }
          : const {},
      familyOverrides: custom
          ? {
              for (final r in ShapeRole.values)
                if (shapeFamilyOverride(r) case final v?) r: v,
            }
          : const {},
    );
  }

  bool get plusTopUILayout => _getBool('plusTopUILayout', defaultValue: false);
  set plusTopUILayout(bool val) => _setBool('plusTopUILayout', val);

  // Developer Mode & UI Comparison
  bool get plusDeveloperMode =>
      _getBool('plusDeveloperMode', defaultValue: false);
  set plusDeveloperMode(bool val) => _setBool('plusDeveloperMode', val);

  bool get plusShowLegacyUIComparison =>
      _getBool('plusShowLegacyUIComparison', defaultValue: false);
  set plusShowLegacyUIComparison(bool val) =>
      _setBool('plusShowLegacyUIComparison', val);

  bool get playStoreVerifiedOnly =>
      _getBool('playStoreVerifiedOnly', defaultValue: true);
  set playStoreVerifiedOnly(bool val) => _setBool('playStoreVerifiedOnly', val);

  bool get playStoreExcludeSystemApps =>
      _getBool('playStoreExcludeSystemApps', defaultValue: false);
  set playStoreExcludeSystemApps(bool val) =>
      _setBool('playStoreExcludeSystemApps', val);

  bool get playStoreNoAdsFilter =>
      _getBool('playStoreNoAdsFilter', defaultValue: false);
  set playStoreNoAdsFilter(bool val) => _setBool('playStoreNoAdsFilter', val);

  int get playStoreMinDownloads =>
      _getInt('playStoreMinDownloads', defaultValue: 0).clamp(0, 1000000);
  set playStoreMinDownloads(int val) => _setInt('playStoreMinDownloads', val);

  bool get requireVPNForPlayStore =>
      _getBool('requireVPNForPlayStore', defaultValue: false);
  set requireVPNForPlayStore(bool val) =>
      _setBool('requireVPNForPlayStore', val);

  bool get autoDiscardTokens =>
      _getBool('autoDiscardTokens', defaultValue: true);
  set autoDiscardTokens(bool val) => _setBool('autoDiscardTokens', val);

  bool get plusPreferQuotaFreeRegistries =>
      _getBool('plusPreferQuotaFreeRegistries', defaultValue: true);
  set plusPreferQuotaFreeRegistries(bool val) =>
      _setBool('plusPreferQuotaFreeRegistries', val);

  // Quick-Add FAB menu item visibility
  bool get plusFabShowSearch =>
      _getBool('plusFabShowSearch', defaultValue: true);
  set plusFabShowSearch(bool val) => _setBool('plusFabShowSearch', val);

  bool get plusFabShowAddByUrl =>
      _getBool('plusFabShowAddByUrl', defaultValue: true);
  set plusFabShowAddByUrl(bool val) => _setBool('plusFabShowAddByUrl', val);

  // Niche bulk-import power-tools — off by default so the everyday Add
  // menu stays to Search/Add-by-URL/Import-installed; still toggleable
  // back on in Settings for anyone who uses them.
  bool get plusFabShowGithubStarred =>
      _getBool('plusFabShowGithubStarred', defaultValue: false);
  set plusFabShowGithubStarred(bool val) =>
      _setBool('plusFabShowGithubStarred', val);

  bool get plusFabShowGithubPersonalRepos =>
      _getBool('plusFabShowGithubPersonalRepos', defaultValue: false);
  set plusFabShowGithubPersonalRepos(bool val) =>
      _setBool('plusFabShowGithubPersonalRepos', val);

  bool get plusFabShowImportInstalled =>
      _getBool('plusFabShowImportInstalled', defaultValue: true);
  set plusFabShowImportInstalled(bool val) =>
      _setBool('plusFabShowImportInstalled', val);

  bool get plusEnableNotificationDigest =>
      _getBool('plusEnableNotificationDigest', defaultValue: false);
  set plusEnableNotificationDigest(bool val) =>
      _setBool('plusEnableNotificationDigest', val);

  bool get plusEnableNotificationQuietHours =>
      _getBool('plusEnableNotificationQuietHours', defaultValue: false);
  set plusEnableNotificationQuietHours(bool val) =>
      _setBool('plusEnableNotificationQuietHours', val);

  int get plusNotificationQuietHoursStart =>
      _getInt('plusNotificationQuietHoursStart', defaultValue: 22);
  set plusNotificationQuietHoursStart(int val) =>
      _setInt('plusNotificationQuietHoursStart', val);

  int get plusNotificationQuietHoursEnd =>
      _getInt('plusNotificationQuietHoursEnd', defaultValue: 7);
  set plusNotificationQuietHoursEnd(int val) =>
      _setInt('plusNotificationQuietHoursEnd', val);

  bool get plusEnableMicroGHub =>
      _getBool('plusEnableMicroGHub', defaultValue: true);
  set plusEnableMicroGHub(bool val) => _setBool('plusEnableMicroGHub', val);

  bool get plusEnableStandaloneInstaller =>
      _getBool('plusEnableStandaloneInstaller', defaultValue: true);
  set plusEnableStandaloneInstaller(bool val) =>
      _setBool('plusEnableStandaloneInstaller', val);

  bool get plusShowTagsInList =>
      _getBool('plusShowTagsInList', defaultValue: true);
  set plusShowTagsInList(bool val) => _setBool('plusShowTagsInList', val);

  bool get plusEnableTags => _getBool('plusEnableTags', defaultValue: true);
  set plusEnableTags(bool val) => _setBool('plusEnableTags', val);

  bool get plusEnableAutoUpdateRules =>
      _getBool('plusEnableAutoUpdateRules', defaultValue: true);
  set plusEnableAutoUpdateRules(bool val) =>
      _setBool('plusEnableAutoUpdateRules', val);

  bool get plusEnableNotificationEnhancements =>
      _getBool('plusEnableNotificationEnhancements', defaultValue: true);
  set plusEnableNotificationEnhancements(bool val) =>
      _setBool('plusEnableNotificationEnhancements', val);

  bool get backupEncryptionEnabled =>
      _getBool('backupEncryptionEnabled', defaultValue: false);
  set backupEncryptionEnabled(bool val) =>
      _setBool('backupEncryptionEnabled', val);

  List<String> get plusPinnedAppsOrder =>
      _getStringList('plusPinnedAppsOrder', defaultValue: const []);
  set plusPinnedAppsOrder(List<String> val) =>
      _setStringList('plusPinnedAppsOrder', val);

  bool get plusEnableBanWarnings =>
      _getBool('plusEnableBanWarnings', defaultValue: false);
  set plusEnableBanWarnings(bool val) => _setBool('plusEnableBanWarnings', val);

  int get plusBanWarningThreshold =>
      _getInt('plusBanWarningThreshold', defaultValue: 5).clamp(1, 50);
  set plusBanWarningThreshold(int val) =>
      _setInt('plusBanWarningThreshold', val);

  String? get plusDefaultStorePackage =>
      _getNullableString('plusDefaultStorePackage');
  set plusDefaultStorePackage(String? val) =>
      _setNullableString('plusDefaultStorePackage', val);

  String? get plusDefaultStoreName =>
      _getNullableString('plusDefaultStoreName');
  set plusDefaultStoreName(String? val) =>
      _setNullableString('plusDefaultStoreName', val);

  bool get plusEnableBottomNavBar =>
      _getBool('plusEnableBottomNavBar', defaultValue: true);
  set plusEnableBottomNavBar(bool val) =>
      _setBool('plusEnableBottomNavBar', val);

  bool get plusEnableFAB => _getBool('plusEnableFAB', defaultValue: true);
  set plusEnableFAB(bool val) => _setBool('plusEnableFAB', val);

  // ── Visual Polish Toggles (all additive — never remove existing behaviour) ──

  /// Float the bottom nav bar as a pill-shaped frosted dock (vs. flat edge bar).
  bool get plusFloatingNavBar =>
      _getBool('plusFloatingNavBar', defaultValue: false);
  set plusFloatingNavBar(bool val) => _setBool('plusFloatingNavBar', val);

  /// Auto-hide the bottom navigation bar when scrolling down and restore it when scrolling up.
  bool get plusHideBottomBarOnScroll =>
      _getBool('plusHideBottomBarOnScroll', defaultValue: false);
  set plusHideBottomBarOnScroll(bool val) =>
      _setBool('plusHideBottomBarOnScroll', val);

  /// Always show labels on all nav-bar destinations (vs. selected-only).
  bool get plusNavBarAlwaysShowLabels =>
      _getBool('plusNavBarAlwaysShowLabels', defaultValue: false);
  set plusNavBarAlwaysShowLabels(bool val) =>
      _setBool('plusNavBarAlwaysShowLabels', val);

  /// Show a prominent thicker border on pinned-app tiles instead of relying
  /// solely on the pin icon, giving a subtle but instantly-readable highlight.
  bool get plusPinnedBorderAccent =>
      _getBool('plusPinnedBorderAccent', defaultValue: true);
  set plusPinnedBorderAccent(bool val) =>
      _setBool('plusPinnedBorderAccent', val);

  /// Draw a left-edge category-color accent ribbon on list tiles to make
  /// categorised apps immediately identifiable at a glance.
  bool get plusCategoryAccentRibbon =>
      _getBool('plusCategoryAccentRibbon', defaultValue: false);
  set plusCategoryAccentRibbon(bool val) =>
      _setBool('plusCategoryAccentRibbon', val);

  /// Replace the small circular download icon on updatable tiles with an
  /// expressive pill chip showing the target version (e.g. "↓ 2.4.0").
  bool get plusUpdateExpressiveBadge =>
      _getBool('plusUpdateExpressiveBadge', defaultValue: false);
  set plusUpdateExpressiveBadge(bool val) =>
      _setBool('plusUpdateExpressiveBadge', val);

  /// On grid tiles, put the update action in a slim pill around the app's
  /// name instead of a badge or a version pill. Wins over
  /// [plusUpdateExpressiveBadge] there.
  bool get plusUpdateTitlePill =>
      _getBool('plusUpdateTitlePill', defaultValue: true);
  set plusUpdateTitlePill(bool val) => _setBool('plusUpdateTitlePill', val);

  /// How many lines an app's name may use in the grid and the list.
  int get plusAppNameLines =>
      _getInt('plusAppNameLines', defaultValue: 2).clamp(1, 3);
  set plusAppNameLines(int val) => _setInt('plusAppNameLines', val.clamp(1, 3));

  /// Add a subtle rim border to app icons so icons with transparent or white
  /// backgrounds don't dissolve into the card background.
  bool get plusIconRimBorder =>
      _getBool('plusIconRimBorder', defaultValue: false);
  set plusIconRimBorder(bool val) => _setBool('plusIconRimBorder', val);

  /// Show a contextual status subtitle under the large OneUI header title
  /// (e.g. "18 apps · 3 updates ready") that fades as the header collapses.
  bool get plusHeaderContextSubtitle =>
      _getBool('plusHeaderContextSubtitle', defaultValue: true);
  set plusHeaderContextSubtitle(bool val) =>
      _setBool('plusHeaderContextSubtitle', val);

  /// Display the App Detail install/update bar as a floating pill capsule
  /// hovering above the nav bar instead of a pinned full-width strip.
  bool get plusFloatingActionBar =>
      _getBool('plusFloatingActionBar', defaultValue: false);
  set plusFloatingActionBar(bool val) => _setBool('plusFloatingActionBar', val);

  /// Use fully-rounded pill (StadiumBorder) filter chips on the tag filter bar
  /// instead of the default rounded-rectangle shape.
  bool get plusExpressiveFilterChips =>
      _getBool('plusExpressiveFilterChips', defaultValue: true);
  set plusExpressiveFilterChips(bool val) =>
      _setBool('plusExpressiveFilterChips', val);

  /// Use balanced 1:1 square tiles in multi-column app grids instead of taller
  /// portrait cards.
  bool get plusGridSquareTiles =>
      _getBool('plusGridSquareTiles', defaultValue: true);
  set plusGridSquareTiles(bool val) => _setBool('plusGridSquareTiles', val);

  /// Render app grid tiles in a clean, cardless launcher style where unselected
  /// and up-to-date apps float directly on the surface without outer card borders.
  bool get plusGridCardlessStyle =>
      _getBool('plusGridCardlessStyle', defaultValue: true);
  set plusGridCardlessStyle(bool val) => _setBool('plusGridCardlessStyle', val);

  /// Project a soft Smart Launcher 6-style radial color glow behind app icons
  /// on grid and list tiles.
  bool get plusGridAmbientIconHalo =>
      _getBool('plusGridAmbientIconHalo', defaultValue: true);
  set plusGridAmbientIconHalo(bool val) =>
      _setBool('plusGridAmbientIconHalo', val);

  /// Show the repository source icon badge next to version pills on app tiles.
  bool get plusGridShowSourceBadge =>
      _getBool('plusGridShowSourceBadge', defaultValue: true);
  set plusGridShowSourceBadge(bool val) =>
      _setBool('plusGridShowSourceBadge', val);

  /// High-performance GPU rasterization and pipeline optimization for flagship devices.
  bool get plusHardwareAcceleration =>
      _getBool('plusHardwareAcceleration', defaultValue: true);
  set plusHardwareAcceleration(bool val) =>
      _setBool('plusHardwareAcceleration', val);

  /// Parallelize disk cache warm-up and mount the app grid on frame 1 without skeleton tile shimmer.
  bool get plusFastLaunchPhase1 =>
      _getBool('plusFastLaunchPhase1', defaultValue: true);
  set plusFastLaunchPhase1(bool val) => _setBool('plusFastLaunchPhase1', val);

  /// Isolate tile repaints into GPU hardware layers to prevent cross-tile rasterization invalidation.
  bool get plusGridRepaintBoundaries =>
      _getBool('plusGridRepaintBoundaries', defaultValue: true);
  set plusGridRepaintBoundaries(bool val) =>
      _setBool('plusGridRepaintBoundaries', val);

  /// Maximum in-memory icon texture cache entries for zero-latency scrolling.
  int get plusMaxIconMemoryEntries =>
      _getInt('plusMaxIconMemoryEntries', defaultValue: 500).clamp(100, 2000);
  set plusMaxIconMemoryEntries(int val) =>
      _setInt('plusMaxIconMemoryEntries', val);

  /// Layout configuration for customizable settings blocks.
  String get plusSettingsLayoutJson =>
      _getString('plusSettingsLayoutJson', defaultValue: '');
  set plusSettingsLayoutJson(String val) =>
      _setString('plusSettingsLayoutJson', val);

  SettingsLayoutConfiguration get settingsLayoutConfig =>
      SettingsLayoutConfiguration.decode(plusSettingsLayoutJson);

  void updateSettingsLayoutConfig(SettingsLayoutConfiguration config) {
    plusSettingsLayoutJson = config.encode();
  }

  bool isSettingsBlockPinned(String idOrKey) {
    if (idOrKey.isEmpty) return false;
    final config = settingsLayoutConfig;
    if (config.isPinned(idOrKey)) return true;
    for (final blockId in config.pinnedBlocks) {
      final desc = SettingsBlockRegistry.findById(blockId);
      if (desc != null && desc.matchesKey(idOrKey)) return true;
    }
    return false;
  }

  bool isSettingsBlockHidden(String idOrKey) {
    if (idOrKey.isEmpty) return false;
    final config = settingsLayoutConfig;
    if (config.isHidden(idOrKey)) return true;
    for (final blockId in config.hiddenBlocks) {
      final desc = SettingsBlockRegistry.findById(blockId);
      if (desc != null && desc.matchesKey(idOrKey)) return true;
    }
    return false;
  }

  void togglePinSettingsBlock(String id) {
    final current = settingsLayoutConfig;
    final updated = Set<String>.from(current.pinnedBlocks);
    if (updated.contains(id)) {
      updated.remove(id);
    } else {
      updated.add(id);
    }
    updateSettingsLayoutConfig(current.copyWith(pinnedBlocks: updated));
  }

  void toggleHideSettingsBlock(String id) {
    final current = settingsLayoutConfig;
    final updated = Set<String>.from(current.hiddenBlocks);
    if (updated.contains(id)) {
      updated.remove(id);
    } else {
      updated.add(id);
    }
    updateSettingsLayoutConfig(current.copyWith(hiddenBlocks: updated));
  }

  void resetSettingsLayout() {
    plusSettingsLayoutJson = '';
  }

  ScrollPhysics get scrollPhysics => plusEnableBouncyPhysics
      ? const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
      : const AlwaysScrollableScrollPhysics();
}

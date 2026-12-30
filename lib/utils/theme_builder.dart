import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:obtainium/models/settings_enums.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/material_ui_bridge.dart';

/// Utility class for building Material 3 themes with consistent styling
class ThemeBuilder {
  ThemeBuilder._();

  /// Builds a ThemeData instance with the app's Material 3 design system
  static ThemeData buildTheme({
    required ColorScheme colorScheme,
    required bool useSystemFont,
    bool plusEnableMaterialExpressive = true,
    double? cornerRadius,
    bool matchSystemMaterialStyle = false,
    bool isTV = false,
    ButtonStyleMode buttonStyleMode = ButtonStyleMode.standard,
    bool animateButtons = true,
    double buttonMorphDepth = 0.5,
  }) {
    // "Match system Material style": follow the device look as closely as
    // possible — the (untouched) dynamic colour scheme, the system font, and
    // stock Material 3 component shapes/elevations/motion. This is a
    // presentation-time override only: the user's other saved toggles are
    // simply not applied while it is on and take effect again when it is
    // turned off.
    if (matchSystemMaterialStyle) {
      return ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        fontFamily: 'SystemFont',
        // The custom theme's segmented-button label is `inherit: true`; the
        // stock one is `inherit: false`, and Material animates between them on
        // a theme change (TextStyle.lerp asserts on mismatched inherit).
        segmentedButtonTheme: const SegmentedButtonThemeData(
          style: ButtonStyle(
            textStyle: WidgetStatePropertyAll(
              TextStyle(
                fontFamily: 'SystemFont',
                fontSize: 14,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.1,
                height: 1.43,
              ),
            ),
          ),
        ),
        // Same mismatch for every button label (custom: inherit true).
        elevatedButtonTheme: const ElevatedButtonThemeData(style: _stockButton),
        filledButtonTheme: const FilledButtonThemeData(style: _stockButton),
        textButtonTheme: const TextButtonThemeData(style: _stockButton),
        outlinedButtonTheme: const OutlinedButtonThemeData(style: _stockButton),
        sliderTheme: const SliderThemeData(year2023: false),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          year2023: false,
        ),
        focusColor: isTV ? colorScheme.primary.withValues(alpha: 0.4) : null,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
      );
    }
    final tvFocus = _TvFocus(isTV, colorScheme);
    // Component themes (buttons, chips, dialogs...) apply their text styles
    // in place of the text theme, so each needs the family set explicitly.
    final fontFamily = useSystemFont ? 'SystemFont' : 'Montserrat';
    final morph =
        plusEnableMaterialExpressive &&
            buttonStyleMode != ButtonStyleMode.standard
        ? _ButtonMorph(
            animated: animateButtons,
            pressedScale: pressedButtonScale(
              expressive: plusEnableMaterialExpressive,
              mode: buttonStyleMode,
              depth: buttonMorphDepth,
            ),
          )
        : null;
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      focusColor: isTV ? colorScheme.primary.withValues(alpha: 0.4) : null,
      canvasColor: colorScheme.surfaceContainerHigh,
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: plusEnableMaterialExpressive ? 6 : 3,
        shape: _shape(
          plusEnableMaterialExpressive,
          plusEnableMaterialExpressive ? 20 : 14,
          BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.35),
            width: 0.8,
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: ShapeDecoration(
          color: colorScheme.inverseSurface,
          shape: _shape(
            plusEnableMaterialExpressive,
            plusEnableMaterialExpressive ? 12 : 8,
          ),
        ),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          color: colorScheme.onInverseSurface,
          fontSize: 12,
          fontWeight: plusEnableMaterialExpressive
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: colorScheme.error,
        textColor: colorScheme.onError,
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 11,
          fontWeight: plusEnableMaterialExpressive
              ? FontWeight.w700
              : FontWeight.w600,
        ),
      ),
      fontFamily: fontFamily,
      // M3 sparkle ripple is the expressive touch feedback; shader-based, so
      // it also avoids the clipped-ripple artifacts of the legacy ink splash
      splashFactory: plusEnableMaterialExpressive
          ? InkSparkle.splashFactory
          : InkRipple.splashFactory,
      inputDecorationTheme: _buildInputDecorationTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        cornerRadius,
        fontFamily: fontFamily,
      ),
      dropdownMenuTheme: _buildDropdownMenuTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      textTheme: _buildTextTheme(
        useSystemFont,
        colorScheme,
        plusEnableMaterialExpressive,
      ),
      cardTheme: _buildCardTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        cornerRadius,
      ),
      listTileTheme: _buildListTileTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        cornerRadius,
        fontFamily: fontFamily,
      ),
      switchTheme: _buildSwitchTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        tvFocus,
      ),
      sliderTheme: _buildSliderTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: colorScheme.primary,
        collapsedIconColor: colorScheme.onSurfaceVariant,
      ),
      floatingActionButtonTheme: _buildFabTheme(
        colorScheme,
        plusEnableMaterialExpressive,
      ),
      iconButtonTheme: tvFocus.enabled
          ? IconButtonThemeData(style: tvFocus.buttonStyle(0.5))
          : null,
      checkboxTheme: tvFocus.enabled
          ? CheckboxThemeData(overlayColor: tvFocus.overlay(0.5))
          : null,
      radioTheme: tvFocus.enabled
          ? RadioThemeData(overlayColor: tvFocus.overlay(0.5))
          : null,
      segmentedButtonTheme: _buildSegmentedButtonTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        cornerRadius,
        tvFocus,
        fontFamily: fontFamily,
      ),
      menuButtonTheme: tvFocus.enabled
          ? MenuButtonThemeData(style: tvFocus.buttonStyle(0.35))
          : null,
      dialogTheme: _buildDialogTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        cornerRadius,
        fontFamily: fontFamily,
      ),
      bottomSheetTheme: _buildBottomSheetTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        cornerRadius,
      ),
      navigationBarTheme: _buildNavigationBarTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      appBarTheme: _buildAppBarTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      searchBarTheme: _buildSearchBarTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      extensions: [
        if (plusEnableMaterialExpressive &&
            buttonStyleMode == ButtonStyleMode.expressiveWidgets)
          MaterialUiButtons(tvFocusOverlay: tvFocus.overlay(0.4)),
      ],
      elevatedButtonTheme: _buildElevatedButtonTheme(
        cornerRadius,
        plusEnableMaterialExpressive,
        tvFocus,
        fontFamily: fontFamily,
        morph: morph,
      ),
      filledButtonTheme: _buildFilledButtonTheme(
        cornerRadius,
        plusEnableMaterialExpressive,
        tvFocus,
        fontFamily: fontFamily,
        morph: morph,
      ),
      textButtonTheme: _buildTextButtonTheme(
        cornerRadius,
        plusEnableMaterialExpressive,
        tvFocus,
        fontFamily: fontFamily,
        morph: morph,
      ),
      outlinedButtonTheme: _buildOutlinedButtonTheme(
        cornerRadius,
        plusEnableMaterialExpressive,
        tvFocus,
        fontFamily: fontFamily,
        morph: morph,
      ),
      chipTheme: _buildChipTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      dividerTheme: _buildDividerTheme(colorScheme),
      snackBarTheme: _buildSnackBarTheme(
        colorScheme,
        plusEnableMaterialExpressive,
        fontFamily: fontFamily,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
        linearTrackColor: colorScheme.surfaceContainerHighest,
        circularTrackColor: colorScheme.surfaceContainerHighest,
        refreshBackgroundColor: colorScheme.surfaceContainerHigh,
        strokeWidth: 3.0,
        year2023: false,
      ),
      iconTheme: IconThemeData(
        color: colorScheme.onSurface,
        opacity: 1.0,
        size: 24,
      ),
      primaryIconTheme: IconThemeData(
        color: colorScheme.onPrimary,
        opacity: 1.0,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// Builds InputDecorationTheme with enhanced contrast and Material 3 styling
  static InputDecorationTheme _buildInputDecorationTheme(
    ColorScheme colorScheme,
    bool expressive,
    double? cornerRadius, {
    String? fontFamily,
  }) {
    final borderRadius =
        cornerRadius ?? (expressive ? AppConstants.defaultBorderRadius : 12.0);
    return InputDecorationTheme(
      filled: true,
      fillColor: colorScheme.surfaceContainerHigh,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        borderSide: BorderSide(
          color: colorScheme.onSurfaceVariant.withValues(
            alpha: AppOpacity.half,
          ),
          width: AppConstants.enabledBorderWidth,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        borderSide: BorderSide(
          color: colorScheme.onSurfaceVariant.withValues(
            alpha: AppOpacity.half,
          ),
          width: AppConstants.enabledBorderWidth,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        borderSide: BorderSide(
          color: colorScheme.primary,
          width: AppConstants.focusedBorderWidth,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppConstants.inputHorizontalPadding,
        vertical: AppConstants.inputVerticalPadding,
      ),
      labelStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onSurface,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  /// Builds custom text theme with improved readability and spacing
  static TextTheme _buildTextTheme(
    bool useSystemFont,
    ColorScheme colorScheme,
    bool expressive,
  ) {
    final baseTextTheme = colorScheme.brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;
    final fontFamily = useSystemFont ? 'SystemFont' : 'Montserrat';

    if (!expressive) {
      return baseTextTheme.copyWith(
        displayLarge: baseTextTheme.displayLarge?.copyWith(
          fontFamily: fontFamily,
        ),
        displayMedium: baseTextTheme.displayMedium?.copyWith(
          fontFamily: fontFamily,
        ),
        displaySmall: baseTextTheme.displaySmall?.copyWith(
          fontFamily: fontFamily,
        ),
        headlineLarge: baseTextTheme.headlineLarge?.copyWith(
          fontFamily: fontFamily,
        ),
        headlineMedium: baseTextTheme.headlineMedium?.copyWith(
          fontFamily: fontFamily,
        ),
        headlineSmall: baseTextTheme.headlineSmall?.copyWith(
          fontFamily: fontFamily,
        ),
        titleLarge: baseTextTheme.titleLarge?.copyWith(fontFamily: fontFamily),
        titleMedium: baseTextTheme.titleMedium?.copyWith(
          fontFamily: fontFamily,
        ),
        titleSmall: baseTextTheme.titleSmall?.copyWith(fontFamily: fontFamily),
        bodyLarge: baseTextTheme.bodyLarge?.copyWith(fontFamily: fontFamily),
        bodyMedium: baseTextTheme.bodyMedium?.copyWith(fontFamily: fontFamily),
        bodySmall: baseTextTheme.bodySmall?.copyWith(fontFamily: fontFamily),
        labelLarge: baseTextTheme.labelLarge?.copyWith(fontFamily: fontFamily),
        labelMedium: baseTextTheme.labelMedium?.copyWith(
          fontFamily: fontFamily,
        ),
        labelSmall: baseTextTheme.labelSmall?.copyWith(fontFamily: fontFamily),
      );
    }

    return baseTextTheme.copyWith(
      displayLarge: baseTextTheme.displayLarge?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        height: 1.12,
      ),
      displayMedium: baseTextTheme.displayMedium?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.15,
      ),
      displaySmall: baseTextTheme.displaySmall?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        height: 1.18,
      ),
      headlineLarge: baseTextTheme.headlineLarge?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        height: 1.2,
      ),
      headlineMedium: baseTextTheme.headlineMedium?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        height: 1.22,
      ),
      headlineSmall: baseTextTheme.headlineSmall?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.15,
        height: 1.25,
      ),
      titleLarge: baseTextTheme.titleLarge?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
      ),
      titleMedium: baseTextTheme.titleMedium?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.05,
      ),
      titleSmall: baseTextTheme.titleSmall?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.05,
      ),
      bodyLarge: baseTextTheme.bodyLarge?.copyWith(
        fontFamily: fontFamily,
        letterSpacing: 0.2,
      ),
      bodyMedium: baseTextTheme.bodyMedium?.copyWith(
        fontFamily: fontFamily,
        letterSpacing: 0.2,
      ),
      bodySmall: baseTextTheme.bodySmall?.copyWith(
        fontFamily: fontFamily,
        letterSpacing: 0.35,
      ),
      labelLarge: baseTextTheme.labelLarge?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.1,
      ),
      labelMedium: baseTextTheme.labelMedium?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ),
      labelSmall: baseTextTheme.labelSmall?.copyWith(
        fontFamily: fontFamily,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ),
    );
  }

  /// Builds DropdownMenuThemeData with consistent text styling and squircle menu
  static DropdownMenuThemeData _buildDropdownMenuTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return DropdownMenuThemeData(
      textStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onSurface,
        fontSize: 16,
        fontWeight: expressive ? FontWeight.w600 : FontWeight.w500,
      ),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(
          colorScheme.surfaceContainerHigh,
        ),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          _shape(
            expressive,
            expressive ? 20 : 14,
            BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
        ),
      ),
    );
  }

  /// CardThemeData with M3 tonal elevation, subtle border contrast, and configurable radius
  static CardThemeData _buildCardTheme(
    ColorScheme colorScheme,
    bool expressive,
    double? cornerRadius,
  ) {
    final borderSide = BorderSide(
      color: colorScheme.outlineVariant.withValues(
        alpha: colorScheme.brightness == Brightness.dark ? 0.35 : 0.65,
      ),
      width: 0.8,
    );
    return CardThemeData(
      color: colorScheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: _shape(
        expressive,
        cornerRadius ?? (expressive ? 24 : 12),
        borderSide,
      ),
      clipBehavior: Clip.antiAlias,
    );
  }

  /// ListTileThemeData with proper M3 styling and configurable radius
  static ListTileThemeData _buildListTileTheme(
    ColorScheme colorScheme,
    bool expressive,
    double? cornerRadius, {
    required String fontFamily,
  }) {
    return ListTileThemeData(
      iconColor: colorScheme.onSurfaceVariant,
      // Montserrat runs wide: without tighter tracking, setting titles wrap
      // to two or three lines and outweigh the section headers above them.
      // inherit: false like Material's own defaults: ListTile animates
      // between its theme style and the default, and TextStyle.lerp throws
      // when the two disagree on `inherit` (seen while typing in search).
      titleTextStyle: TextStyle(
        inherit: false,
        textBaseline: TextBaseline.alphabetic,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamily: fontFamily,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: colorScheme.onSurface,
      ),
      subtitleTextStyle: TextStyle(
        inherit: false,
        textBaseline: TextBaseline.alphabetic,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamily: fontFamily,
        fontSize: 13,
        height: 1.35,
        letterSpacing: 0.1,
        color: colorScheme.onSurfaceVariant,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      visualDensity: VisualDensity.standard,
      shape: _shape(
        expressive,
        cornerRadius != null
            ? (cornerRadius * 0.66).clamp(8.0, 16.0)
            : (expressive ? 16 : 12),
      ),
    );
  }

  /// Builds SwitchThemeData using M3 / M3E color tokens
  static SwitchThemeData _buildSwitchTheme(
    ColorScheme colorScheme,
    bool expressive,
    _TvFocus tvFocus,
  ) {
    return SwitchThemeData(
      overlayColor: tvFocus.overlay(0.5),
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colorScheme.onSurface.withValues(alpha: 0.38);
        }
        if (states.contains(WidgetState.selected)) {
          return colorScheme.onPrimary;
        }
        return expressive ? colorScheme.onSurfaceVariant : colorScheme.outline;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colorScheme.surfaceContainerHighest.withValues(alpha: 0.38);
        }
        if (states.contains(WidgetState.selected)) {
          return colorScheme.primary;
        }
        return colorScheme.surfaceContainerHighest;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Colors.transparent;
        }
        return expressive
            ? colorScheme.outlineVariant.withValues(alpha: 0.85)
            : colorScheme.outline;
      }),
      trackOutlineWidth: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return 0.0;
        }
        return expressive ? 1.5 : 2.0;
      }),
      thumbIcon: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return Icon(
            Icons.check_rounded,
            size: 16,
            color: colorScheme.primary,
          );
        }
        return Icon(
          Icons.close_rounded,
          size: 16,
          color: colorScheme.surfaceContainerHighest,
        );
      }),
    );
  }

  /// Builds SliderThemeData with M3 tonal track and thumb
  static SliderThemeData _buildSliderTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return SliderThemeData(
      // Opts into the M3 Expressive slider (16dp track, bar handle with gap)
      // when Material 3 Expressive is active; uses sleek classic track in
      // Obtainium+ Theme mode.
      // ignore: deprecated_member_use
      year2023: !expressive,
      showValueIndicator: ShowValueIndicator.onDrag,
      activeTrackColor: colorScheme.primary,
      inactiveTrackColor: colorScheme.surfaceContainerHighest,
      thumbColor: colorScheme.primary,
      overlayColor: colorScheme.primary.withValues(alpha: AppOpacity.hint),
      valueIndicatorColor: colorScheme.primaryContainer,
      valueIndicatorTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onPrimaryContainer,
      ),
    );
  }

  /// Builds SegmentedButtonThemeData with expressive squircles or classic pills
  static SegmentedButtonThemeData _buildSegmentedButtonTheme(
    ColorScheme colorScheme,
    bool expressive,
    double? cornerRadius,
    _TvFocus tvFocus, {
    String? fontFamily,
  }) {
    final radius = (cornerRadius ?? (expressive ? 16.0 : 12.0)).clamp(
      10.0,
      20.0,
    );
    return SegmentedButtonThemeData(
      style: ButtonStyle(
        overlayColor: tvFocus.overlay(0.45),
        shape: WidgetStateProperty.all(
          _shape(
            expressive,
            radius,
            BorderSide(
              color: colorScheme.outlineVariant.withValues(
                alpha: colorScheme.brightness == Brightness.dark ? 0.45 : 0.7,
              ),
            ),
          ),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colorScheme.primaryContainer;
          }
          return colorScheme.surfaceContainerLow;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colorScheme.onPrimaryContainer;
          }
          return colorScheme.onSurfaceVariant;
        }),
        textStyle: WidgetStateProperty.resolveWith((states) {
          return TextStyle(
            fontFamily: fontFamily,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            fontSize: 13,
          );
        }),
      ),
    );
  }

  /// DialogThemeData with M3 surface container high and configurable radius
  static DialogThemeData _buildDialogTheme(
    ColorScheme colorScheme,
    bool expressive,
    double? cornerRadius, {
    String? fontFamily,
  }) {
    return DialogThemeData(
      backgroundColor: colorScheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: _shape(expressive, cornerRadius ?? (expressive ? 32 : 28)),
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onSurface,
        fontSize: 24,
        fontWeight: expressive ? FontWeight.w600 : FontWeight.w400,
      ),
      contentTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onSurfaceVariant,
        fontSize: 14,
      ),
    );
  }

  /// BottomSheetThemeData with M3 surface container low and configurable radius
  static BottomSheetThemeData _buildBottomSheetTheme(
    ColorScheme colorScheme,
    bool expressive,
    double? cornerRadius,
  ) {
    final radius = cornerRadius ?? (expressive ? 32 : 28);
    return BottomSheetThemeData(
      backgroundColor: colorScheme.surfaceContainerLow,
      modalBackgroundColor: colorScheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 1,
      shape: expressive
          ? RoundedSuperellipseBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
            )
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
            ),
      dragHandleColor: colorScheme.onSurfaceVariant.withValues(
        alpha: AppOpacity.moderate,
      ),
      dragHandleSize: Size(expressive ? 40 : 32, 4),
      showDragHandle: true,
    );
  }

  /// Builds NavigationBarThemeData with proper M3 icon/label theming
  static NavigationBarThemeData _buildNavigationBarTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return NavigationBarThemeData(
      backgroundColor: colorScheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      indicatorColor: colorScheme.primaryContainer,
      indicatorShape: expressive
          ? RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16))
          : const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return IconThemeData(color: colorScheme.onPrimaryContainer);
        }
        return IconThemeData(color: colorScheme.onSurfaceVariant);
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(
            fontFamily: fontFamily,
            color: colorScheme.onSurface,
            fontSize: 12,
            fontWeight: expressive ? FontWeight.w700 : FontWeight.w500,
          );
        }
        return TextStyle(
          fontFamily: fontFamily,
          color: colorScheme.onSurfaceVariant,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        );
      }),
    );
  }

  /// Builds AppBarTheme for consistent app bar styling
  static AppBarTheme _buildAppBarTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return AppBarTheme(
      backgroundColor: colorScheme.surface,
      foregroundColor: colorScheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onSurface,
        fontSize: 22,
        fontWeight: expressive ? FontWeight.w700 : FontWeight.w600,
        letterSpacing: expressive ? -0.2 : 0.15,
      ),
    );
  }

  /// Builds SearchBarThemeData with proper elevation and shape
  static SearchBarThemeData _buildSearchBarTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return SearchBarThemeData(
      elevation: WidgetStateProperty.all(0),
      backgroundColor: WidgetStateProperty.all(
        colorScheme.surfaceContainerHigh,
      ),
      shape: WidgetStateProperty.resolveWith((states) {
        final isFocused = states.contains(WidgetState.focused);
        return _shape(
          expressive,
          isFocused ? 18.0 : 28.0,
          BorderSide(
            color: isFocused
                ? colorScheme.primary
                : colorScheme.outlineVariant.withValues(alpha: 0.3),
            width: isFocused ? 1.5 : 1.0,
          ),
        );
      }),
      hintStyle: WidgetStateProperty.all(
        TextStyle(fontFamily: fontFamily, color: colorScheme.onSurfaceVariant),
      ),
      textStyle: WidgetStateProperty.all(
        TextStyle(fontFamily: fontFamily, color: colorScheme.onSurface),
      ),
    );
  }

  /// Builds ChipThemeData for consistent chip styling (M3E squircle vs classic M3)
  static ChipThemeData _buildChipTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return ChipThemeData(
      backgroundColor: colorScheme.surfaceContainerLow,
      selectedColor: colorScheme.primaryContainer,
      disabledColor: colorScheme.onSurface.withValues(alpha: AppOpacity.hint),
      labelStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onSurfaceVariant,
        fontWeight: expressive ? FontWeight.w600 : FontWeight.w500,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onPrimaryContainer,
        fontWeight: expressive ? FontWeight.w700 : FontWeight.w500,
      ),
      shape: expressive
          ? RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12))
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(
        color: expressive
            ? colorScheme.outlineVariant.withValues(alpha: 0.55)
            : colorScheme.outline.withValues(alpha: AppOpacity.half),
      ),
    );
  }

  /// Builds DividerThemeData with outlineVariant color
  static DividerThemeData _buildDividerTheme(ColorScheme colorScheme) {
    return DividerThemeData(
      color: colorScheme.outlineVariant,
      thickness: 1,
      space: 1,
    );
  }

  /// Builds SnackBarThemeData with inverse surface colors and M3 floating shape
  static SnackBarThemeData _buildSnackBarTheme(
    ColorScheme colorScheme,
    bool expressive, {
    String? fontFamily,
  }) {
    return SnackBarThemeData(
      backgroundColor: colorScheme.inverseSurface,
      contentTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: colorScheme.onInverseSurface,
      ),
      actionTextColor: colorScheme.inversePrimary,
      shape: _shape(expressive, 16),
      behavior: SnackBarBehavior.floating,
      elevation: 4,
    );
  }

  /// Stock M3 button label, spelled out with `inherit: true` so it can be
  /// animated against the custom theme's button labels.
  static const ButtonStyle _stockButton = ButtonStyle(
    textStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: 'SystemFont',
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
        height: 1.43,
      ),
    ),
  );

  static ElevatedButtonThemeData _buildElevatedButtonTheme(
    double? cornerRadius,
    bool expressive,
    _TvFocus tvFocus, {
    String? fontFamily,
    _ButtonMorph? morph,
  }) {
    return ElevatedButtonThemeData(
      style:
          ElevatedButton.styleFrom(
            overlayColor: tvFocus.enabled ? tvFocus.color(0.4) : null,
            textStyle: TextStyle(
              fontFamily: fontFamily,
              fontWeight: expressive ? FontWeight.w700 : FontWeight.w600,
              letterSpacing: expressive ? 0.1 : 0.2,
            ),
            shape: cornerRadius != null
                ? _shape(expressive, cornerRadius.clamp(0.0, 24.0))
                : const StadiumBorder(),
          ).copyWith(
            shape: _pressMorphShape(morph, cornerRadius),
            animationDuration: morph?.animated == false ? Duration.zero : null,
          ),
    );
  }

  static FilledButtonThemeData _buildFilledButtonTheme(
    double? cornerRadius,
    bool expressive,
    _TvFocus tvFocus, {
    String? fontFamily,
    _ButtonMorph? morph,
  }) {
    return FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            overlayColor: tvFocus.enabled ? tvFocus.color(0.4) : null,
            textStyle: TextStyle(
              fontFamily: fontFamily,
              fontWeight: expressive ? FontWeight.w700 : FontWeight.w600,
              letterSpacing: expressive ? 0.1 : 0.2,
            ),
            shape: cornerRadius != null
                ? _shape(expressive, cornerRadius.clamp(0.0, 24.0))
                : const StadiumBorder(),
          ).copyWith(
            shape: _pressMorphShape(morph, cornerRadius),
            animationDuration: morph?.animated == false ? Duration.zero : null,
          ),
    );
  }

  static TextButtonThemeData _buildTextButtonTheme(
    double? cornerRadius,
    bool expressive,
    _TvFocus tvFocus, {
    String? fontFamily,
    _ButtonMorph? morph,
  }) {
    return TextButtonThemeData(
      style:
          TextButton.styleFrom(
            overlayColor: tvFocus.enabled ? tvFocus.color(0.4) : null,
            textStyle: TextStyle(
              fontFamily: fontFamily,
              fontWeight: expressive ? FontWeight.w700 : FontWeight.w600,
              letterSpacing: expressive ? 0.1 : 0.2,
            ),
            shape: cornerRadius != null
                ? _shape(expressive, cornerRadius.clamp(0.0, 24.0))
                : const StadiumBorder(),
          ).copyWith(
            shape: _pressMorphShape(morph, cornerRadius),
            animationDuration: morph?.animated == false ? Duration.zero : null,
          ),
    );
  }

  static OutlinedButtonThemeData _buildOutlinedButtonTheme(
    double? cornerRadius,
    bool expressive,
    _TvFocus tvFocus, {
    String? fontFamily,
    _ButtonMorph? morph,
  }) {
    return OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            overlayColor: tvFocus.enabled ? tvFocus.color(0.4) : null,
            textStyle: TextStyle(
              fontFamily: fontFamily,
              fontWeight: expressive ? FontWeight.w700 : FontWeight.w600,
              letterSpacing: expressive ? 0.1 : 0.2,
            ),
            shape: cornerRadius != null
                ? _shape(expressive, cornerRadius.clamp(0.0, 24.0))
                : const StadiumBorder(),
          ).copyWith(
            shape: _pressMorphShape(morph, cornerRadius),
            animationDuration: morph?.animated == false ? Duration.zero : null,
          ),
    );
  }

  static FloatingActionButtonThemeData _buildFabTheme(
    ColorScheme colorScheme,
    bool expressive,
  ) {
    return FloatingActionButtonThemeData(
      backgroundColor: colorScheme.primaryContainer,
      foregroundColor: colorScheme.onPrimaryContainer,
      shape: _shape(expressive, expressive ? 20 : 16),
      elevation: 4,
      focusElevation: 6,
      hoverElevation: 8,
      highlightElevation: 6,
    );
  }

  /// Pressed button radius as a fraction of the rest radius; 1 means no morph.
  /// Also feeds applyAppShapes, which rebuilds the button shapes.
  static double pressedButtonScale({
    required bool expressive,
    required ButtonStyleMode mode,
    required double depth,
  }) {
    if (!expressive) return 1;
    return switch (mode) {
      ButtonStyleMode.standard => 1,
      ButtonStyleMode.pressMorph => 1 - depth.clamp(0.2, 0.9),
      // The depth slider only shows for pressMorph; a hidden value must not
      // change this mode.
      ButtonStyleMode.expressiveWidgets => 0.5,
    };
  }

  /// M3E buttons rest on the user's shape and morph to a tighter corner while
  /// pressed. Both ends use the same border class so only the radius lerps;
  /// mixing StadiumBorder with a superellipse would snap at t=0.5.
  static WidgetStateProperty<OutlinedBorder?>? _pressMorphShape(
    _ButtonMorph? morph,
    double? cornerRadius,
  ) {
    if (morph == null) return null;
    final rest = (cornerRadius ?? 24).clamp(0.0, 24.0);
    final pressed = rest * morph.pressedScale;
    if (pressed == rest) return null;
    return WidgetStateProperty.resolveWith(
      (states) =>
          _shape(true, states.contains(WidgetState.pressed) ? pressed : rest),
    );
  }

  /// Squircle corners in expressive mode, plain rounded corners otherwise.
  static OutlinedBorder _shape(
    bool expressive,
    double radius, [
    BorderSide side = BorderSide.none,
  ]) {
    final borderRadius = BorderRadius.circular(radius);
    return expressive
        ? RoundedSuperellipseBorder(borderRadius: borderRadius, side: side)
        : RoundedRectangleBorder(borderRadius: borderRadius, side: side);
  }
}

/// Press-morph settings for the M3E button themes.
class _ButtonMorph {
  const _ButtonMorph({required this.animated, required this.pressedScale});
  final bool animated;

  /// Pressed radius as a fraction of the rest radius.
  final double pressedScale;
}

/// Strong focus overlays for TV, where the D-pad focus highlight is the only
/// cursor; the stock 12% overlay is invisible from across a room.
class _TvFocus {
  const _TvFocus(this.enabled, this.colorScheme);

  final bool enabled;
  final ColorScheme colorScheme;

  Color color(double alpha) => colorScheme.primary.withValues(alpha: alpha);

  WidgetStateProperty<Color?>? overlay(double alpha) {
    if (!enabled) return null;
    final focused = color(alpha);
    return WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.focused)) return focused;
      if (states.contains(WidgetState.hovered)) {
        return focused.withValues(alpha: alpha * 0.4);
      }
      return null;
    });
  }

  ButtonStyle buttonStyle(double alpha) =>
      ButtonStyle(overlayColor: overlay(alpha));
}

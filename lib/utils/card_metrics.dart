import 'dart:math';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:obtainium/utils/app_shapes.dart';

/// One radius system for the cards that compartmentalize apps —
/// dashboard sub-cards, app grid tiles, Discover results, app icons.
///
/// Everything derives from the user's corner-radius setting so the whole
/// app scales together; previously each card picked its own factor and
/// clamp (0.5/0.7/0.75, clamps of 8–20, 10–24, 12–24…) and the grid tile
/// ignored the setting entirely.
class CardMetrics {
  /// Corner family chosen in settings, published by the theme build so the
  /// context-free [shape] helper (134 call sites) honours it. Null means
  /// "legacy": [shape] falls back to its `expressive` flag.
  static ShapeFamily? activeFamily;

  /// Outer radius for compact cards (grid tiles, discover results,
  /// dashboard sub-cards). Follows the user's value across its full range;
  /// [cardFor] still caps by extent for measured tiles.
  static double card(double base) => base.clamp(0.0, 40.0);

  /// Radius for elements nested one level inside a card (app icons,
  /// thumbnails, inner buttons) — reads as concentric with [card].
  static double inner(double base) => (base * 0.5).clamp(0.0, 20.0);

  /// Radius for pill-shaped elements (segmented filter bars, capsule chips, badges)
  /// adhering to Material 3 Expressive guidelines.
  static double pill([double base = 28.0]) => base.clamp(0.0, 40.0);

  /// Radius for pill/capsule shaped elements (badges, indicator chips, micro-pills).
  /// Using a large constant (100.0) ensures complete semicircular capsule caps.
  static const double pillRadius = 100.0;

  /// Outer radius for cards whose size is driven by a measured extent
  /// (e.g. grid tiles sized by column count): the user's radius, kept
  /// proportional to the card so tight layouts stay card-shaped.
  static double cardFor(double base, double extent) =>
      min(card(base), extent * 0.25);

  /// Returns a continuous-curvature squircle ([RoundedSuperellipseBorder]) when
  /// [expressive] (Material 3 Expressive) is enabled, or a classic circular-arc
  /// [RoundedRectangleBorder] when Obtainium+ Theme is active.
  static OutlinedBorder shape(
    double radius, {
    bool expressive = true,
    BorderSide side = BorderSide.none,
  }) {
    final borderRadius = BorderRadius.circular(radius);
    switch (activeFamily) {
      case ShapeFamily.rounded:
        return RoundedRectangleBorder(borderRadius: borderRadius, side: side);
      case ShapeFamily.squircle:
        return RoundedSuperellipseBorder(
          borderRadius: borderRadius,
          side: side,
        );
      case ShapeFamily.bevel:
        return BeveledRectangleBorder(borderRadius: borderRadius, side: side);
      case null:
        break;
    }
    return expressive
        ? RoundedSuperellipseBorder(borderRadius: borderRadius, side: side)
        : RoundedRectangleBorder(borderRadius: borderRadius, side: side);
  }

  /// Decoration for a tonal box nested inside a dialog or card (time pickers,
  /// inline status messages): [inner] radius from the user's [base] corner
  /// setting, squircle when [expressive].
  static ShapeDecoration innerDecoration({
    required double base,
    required bool expressive,
    required Color color,
    Color? borderColor,
  }) => ShapeDecoration(
    color: color,
    shape: shape(
      inner(base),
      expressive: expressive,
      side: borderColor == null
          ? BorderSide.none
          : BorderSide(color: borderColor),
    ),
  );
}

/// Standardized Material 3 Expressive layout calculations for app grids.
class GridMetrics {
  /// Calculates responsive column counts adapting to screen width breakpoints.
  ///
  /// In cardless launcher mode ([cardless] = true), provides dense launcher-style
  /// grid columns (4 on portrait phones, matching Hail and One UI Home).
  /// In carded mode ([cardless] = false), reserves wider columns (2 on portrait phones)
  /// for roomy cards with detailed metadata and status badges.
  static int adaptiveColumns(
    BuildContext context, {
    int preferred = 0,
    bool cardless = false,
  }) {
    if (preferred > 0) return preferred;
    final width = MediaQuery.of(context).size.width;
    if (cardless) {
      if (width >= 1200) return 8;
      if (width >= 900) return 7;
      if (width >= 700) return 6;
      if (width >= 500) return 5;
      return 4;
    }
    if (width >= 1200) return 6;
    if (width >= 900) return 5;
    if (width >= 700) return 4;
    if (width >= 500) return 3;
    return 2;
  }

  /// Returns a 1:1 square aspect ratio when [squareTiles] is true (default),
  /// or a portrait card aspect ratio when [squareTiles] is false.
  static double childAspectRatio({
    required int columnCount,
    required bool hasExtraDetails,
    bool squareTiles = true,
  }) {
    if (columnCount <= 1) return 2.2;
    if (squareTiles) return 1.0;
    if (columnCount == 2) {
      return hasExtraDetails ? 0.88 : 0.95;
    }
    if (columnCount == 3) {
      return hasExtraDetails ? 0.82 : 0.90;
    }
    return hasExtraDetails ? 0.78 : 0.86;
  }

  /// Convenience alias for [childAspectRatio].
  static double gridAspectRatio(
    int columnCount, {
    bool hasExtraDetails = true,
    bool squareTiles = true,
  }) => childAspectRatio(
    columnCount: columnCount,
    hasExtraDetails: hasExtraDetails,
    squareTiles: squareTiles,
  );
}

/// Grid whose tiles grow to fit app names of more than one line.
///
/// Tiles below [compactHeight] only have room for one line, so every further
/// line adds [lineHeight]. Roomier tiles already fit two.
class AppGridDelegate extends SliverGridDelegateWithFixedCrossAxisCount {
  const AppGridDelegate({
    required super.crossAxisCount,
    required super.childAspectRatio,
    required this.titleLines,
    required this.lineHeight,
  }) : super(mainAxisSpacing: 12, crossAxisSpacing: 12);

  AppGridDelegate.of(
    BuildContext context, {
    required int columnCount,
    required double aspectRatio,
    required int titleLines,
  }) : this(
         crossAxisCount: columnCount,
         childAspectRatio: aspectRatio,
         titleLines: titleLines,
         lineHeight: lineHeightOf(context),
       );

  final int titleLines;
  final double lineHeight;

  static const double compactHeight = 128;

  /// Height of one line of a small tile's name at the user's text size.
  static double lineHeightOf(BuildContext context) =>
      lineHeightFor(MediaQuery.textScalerOf(context));

  /// Rounded, because text is laid out in lines of whole pixels.
  static double lineHeightFor(TextScaler scaler) =>
      (scaler.scale(10.5) * 1.18).roundToDouble();

  /// Height a small tile gains for its extra name lines.
  static double extraHeight(int titleLines, double lineHeight) =>
      (titleLines - 1) * lineHeight;

  /// Least height that fits the icon and one name line in its update pill.
  ///
  /// 18 is the padding and gaps around them. The icon is 32, or 60% of the
  /// width less 8 on wider tiles, where the second value takes over.
  static double _minSmallHeight(double lineHeight) => min(
    max(18 + 32 + lineHeight, (18 - 4.8 + lineHeight) / 0.4),
    compactHeight - 1,
  );

  static double tileHeight(double base, int titleLines, double lineHeight) {
    final extra = extraHeight(titleLines, lineHeight);
    if (base < compactHeight) {
      return max(base, _minSmallHeight(lineHeight)) + extra;
    }
    // Stay above the tallest small tile, so a tile can tell which it is.
    return max(
      base + max(0, titleLines - 2) * lineHeight,
      compactHeight + extra,
    );
  }

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = max(
      0.0,
      (constraints.crossAxisExtent - crossAxisSpacing * (crossAxisCount - 1)) /
          crossAxisCount,
    );
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: crossAxisCount,
      mainAxisSpacing: mainAxisSpacing,
      crossAxisSpacing: crossAxisSpacing,
      mainAxisExtent: tileHeight(
        width / childAspectRatio,
        titleLines,
        lineHeight,
      ),
    ).getLayout(constraints);
  }

  @override
  bool shouldRelayout(AppGridDelegate oldDelegate) =>
      oldDelegate.titleLines != titleLines ||
      oldDelegate.lineHeight != lineHeight ||
      super.shouldRelayout(oldDelegate);
}

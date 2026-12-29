import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// An app's name under its icon. Shrinks slightly when that keeps its longest
/// word whole, instead of breaking the word across two lines.
class AppNameText extends StatelessWidget {
  const AppNameText(
    this.name, {
    required this.maxLines,
    required this.style,
    super.key,
  });

  final String name;
  final int maxLines;
  final TextStyle style;

  static const double _minScale = 0.85;

  @override
  Widget build(BuildContext context) {
    Widget text(int lines, double scale) => Text(
      name,
      maxLines: lines,
      textAlign: TextAlign.center,
      // Hug the wrapped lines, so the pill's arrow stays next to them.
      textWidthBasis: TextWidthBasis.longestLine,
      overflow: TextOverflow.ellipsis,
      style: scale == 1
          ? style
          : style.copyWith(fontSize: style.fontSize! * scale),
    );
    if (maxLines == 1) return text(1, 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final effective = DefaultTextStyle.of(context).style.merge(style);
        double widthOf(String word) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: effective),
            textDirection: ui.TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final w = painter.width;
          painter.dispose();
          return w;
        }

        final words = name.trim().split(RegExp(r'\s+')).map(widthOf).toList();
        final longest = words.reduce(math.max);
        // A hair under the exact fit, so rounding can't break the word.
        final scale = longest <= width ? 1.0 : width / longest * 0.99;
        if (scale >= _minScale) return text(maxLines, scale);
        // Even shrunk, the first word would be cut in two: end it with "…".
        return text(words.first * _minScale > width ? 1 : maxLines, _minScale);
      },
    );
  }
}

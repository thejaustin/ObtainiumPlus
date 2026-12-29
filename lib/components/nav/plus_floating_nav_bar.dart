import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/pages/home.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/motion.dart';

/// Floating pill nav bar with a stretchy morphing indicator and icon bounce.
///
/// Replaces the plain NavigationBar in floating mode. The indicator pill's
/// leading and trailing edges animate independently — the leading edge of
/// the move direction travels first (fast easeOut), the lagging edge follows
/// after a 25% delay, creating a natural stretch-and-snap effect.
class PlusFloatingNavBar extends StatefulWidget {
  final List<NavigationPageItem> pages;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;
  final bool animationsEnabled;
  final bool alwaysShowLabels;
  final bool hideLabels;
  final Map<int, int> badges;

  const PlusFloatingNavBar({
    super.key,
    required this.pages,
    required this.currentIndex,
    required this.onDestinationSelected,
    required this.animationsEnabled,
    required this.alwaysShowLabels,
    this.hideLabels = false,
    this.badges = const {},
  });

  static const double _pillHeight = 36;
  static const double _verticalPadding = 8;
  static const double _pillMargin = 6;
  static const double _iconSize = 24;
  static const double _labelGap = 2;

  /// Labels shrink together down to this before they are cut off with "…".
  static const double _minLabelScale = 0.85;

  /// Corner radius of the selected pill, concentric with a bar whose corners
  /// are [barRadius].
  static double pillRadius(double barRadius) => math
      .max(barRadius - _verticalPadding, barRadius * 0.5)
      .clamp(0.0, _pillHeight / 2);

  @override
  State<PlusFloatingNavBar> createState() => _PlusFloatingNavBarState();
}

class _PlusFloatingNavBarState extends State<PlusFloatingNavBar>
    with TickerProviderStateMixin {
  late final AnimationController _leftCtrl;
  late final AnimationController _rightCtrl;
  late Animation<double> _leftAnim;
  late Animation<double> _rightAnim;

  late final List<AnimationController> _bounceCtrl;
  late final List<Animation<double>> _bounceAnim;

  int _prevIndex = 0;

  @override
  void initState() {
    super.initState();
    final n = widget.pages.length;
    final frac = 1.0 / n;
    final initL = widget.currentIndex * frac;
    final initR = (widget.currentIndex + 1) * frac;

    _leftCtrl = AnimationController(vsync: this);
    _rightCtrl = AnimationController(vsync: this);
    _leftAnim = AlwaysStoppedAnimation(initL);
    _rightAnim = AlwaysStoppedAnimation(initR);
    _prevIndex = widget.currentIndex;

    _bounceCtrl = List.generate(
      n,
      (_) => AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 480),
      ),
    );
    _bounceAnim = List.generate(n, (i) => AlwaysStoppedAnimation(1.0));
  }

  @override
  void didUpdateWidget(PlusFloatingNavBar old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      _animatePill(widget.currentIndex);
      _bounce(widget.currentIndex);
    }
  }

  void _animatePill(int newIndex) {
    final n = widget.pages.length;
    final frac = 1.0 / n;
    final curL = _leftAnim.value;
    final curR = _rightAnim.value;
    final newL = newIndex * frac;
    final newR = (newIndex + 1) * frac;
    final goRight = newIndex > _prevIndex;
    final dur = widget.animationsEnabled
        ? AppMotion.spatial.duration
        : const Duration(milliseconds: 120);

    _leftCtrl.duration = dur;
    _rightCtrl.duration = dur;

    // Leading edge rides the M3E spatial spring (slight overshoot); the
    // lagging edge starts later on the same spring, giving the stretch.
    final Curve lead = widget.animationsEnabled
        ? AppMotion.spatial
        : Curves.easeOutCubic;
    final lag = Interval(0.22, 1.0, curve: lead);

    if (goRight) {
      _rightAnim = Tween(
        begin: curR,
        end: newR,
      ).animate(CurvedAnimation(parent: _rightCtrl, curve: lead));
      _leftAnim = Tween(
        begin: curL,
        end: newL,
      ).animate(CurvedAnimation(parent: _leftCtrl, curve: lag));
    } else {
      _leftAnim = Tween(
        begin: curL,
        end: newL,
      ).animate(CurvedAnimation(parent: _leftCtrl, curve: lead));
      _rightAnim = Tween(
        begin: curR,
        end: newR,
      ).animate(CurvedAnimation(parent: _rightCtrl, curve: lag));
    }

    _leftCtrl.forward(from: 0);
    _rightCtrl.forward(from: 0);
    _prevIndex = newIndex;
  }

  void _bounce(int i) {
    if (!widget.animationsEnabled) return;
    _bounceAnim[i] = TweenSequence<double>(
      [
        TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.24), weight: 30),
        TweenSequenceItem(tween: Tween(begin: 1.24, end: 0.88), weight: 30),
        TweenSequenceItem(tween: Tween(begin: 0.88, end: 1.0), weight: 40),
      ],
    ).animate(CurvedAnimation(parent: _bounceCtrl[i], curve: Curves.easeInOut));
    _bounceCtrl[i].forward(from: 0);
  }

  @override
  void dispose() {
    _leftCtrl.dispose();
    _rightCtrl.dispose();
    for (final c in _bounceCtrl) {
      c.dispose();
    }
    super.dispose();
  }

  /// One scale for every label, so the longest one fits its tab, and the real
  /// line height of the label font (large text and tall system fonts need more
  /// room than a fixed height gives).
  ({double scale, double lineHeight}) _measureLabels(
    BuildContext context,
    TextStyle style,
    double slotWidth,
  ) {
    var widest = 0.0;
    var lineHeight = 0.0;
    for (final page in widget.pages) {
      final painter = TextPainter(
        text: TextSpan(text: tr(page.title), style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      lineHeight = math.max(lineHeight, painter.height);
      painter.dispose();
    }
    final scale = widest <= slotWidth || widest == 0
        ? 1.0
        : (slotWidth / widest * 0.99).clamp(
            PlusFloatingNavBar._minLabelScale,
            1.0,
          );
    return (scale: scale, lineHeight: lineHeight.ceilToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shapes = AppShapes.of(context);
    final pillShape = shapes
        .copyWith(
          radiusOverrides: {
            ...shapes.radiusOverrides,
            ShapeRole.card: PlusFloatingNavBar.pillRadius(
              shapes.radiusOf(ShapeRole.card),
            ),
          },
        )
        .borderOf(ShapeRole.card);
    final labelStyle = DefaultTextStyle.of(context).style.merge(
      Theme.of(
        context,
      ).textTheme.labelSmall!.copyWith(fontWeight: FontWeight.w600),
    );
    final n = widget.pages.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        const pillH = PlusFloatingNavBar._pillHeight;
        const vPad = PlusFloatingNavBar._verticalPadding;
        const iconSize = PlusFloatingNavBar._iconSize;
        const labelGap = PlusFloatingNavBar._labelGap;
        final totalW = constraints.maxWidth;
        final labels = widget.hideLabels
            ? (scale: 1.0, lineHeight: 0.0)
            : _measureLabels(context, labelStyle, totalW / n - 8);
        final barH =
            vPad * 2 +
            pillH +
            (widget.hideLabels ? 0 : labelGap + labels.lineHeight);
        final fade = Duration(milliseconds: widget.animationsEnabled ? 180 : 0);

        final row = Row(
          children: List.generate(n, (i) {
            final sel = i == widget.currentIndex;
            final showLabel =
                !widget.hideLabels && (sel || widget.alwaysShowLabels);
            final badgeCount = widget.badges[i] ?? 0;
            final title = tr(widget.pages[i].title);
            final iconWidget = Icon(
              sel
                  ? (widget.pages[i].selectedIcon ?? widget.pages[i].icon)
                  : widget.pages[i].icon,
              size: iconSize,
              color: sel ? cs.onPrimaryContainer : cs.onSurfaceVariant,
            );
            void select() {
              AppHaptics.selectionClick();
              widget.onDestinationSelected(i);
            }

            return Expanded(
              // One stop per tab for screen readers: the visible label and
              // badge are folded into it instead of being read again.
              child: Semantics(
                container: true,
                label: title,
                value: badgeCount > 0 ? '$badgeCount' : null,
                selected: sel,
                button: true,
                onTap: select,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: select,
                    child: SizedBox(
                      height: barH,
                      child: Stack(
                        children: [
                          // Without a visible label the icon sits in the
                          // middle of the bar, not above an empty label row.
                          AnimatedPositioned(
                            duration: fade,
                            curve: Curves.easeOutCubic,
                            left: 0,
                            right: 0,
                            top: showLabel
                                ? vPad + (pillH - iconSize) / 2
                                : (barH - iconSize) / 2,
                            child: Center(
                              heightFactor: 1,
                              child: AnimatedBuilder(
                                animation: _bounceCtrl[i],
                                builder: (context, child) => Transform.scale(
                                  scale: _bounceAnim[i].value,
                                  child: child,
                                ),
                                child: badgeCount > 0
                                    ? Badge.count(
                                        count: badgeCount,
                                        child: iconWidget,
                                      )
                                    : iconWidget,
                              ),
                            ),
                          ),
                          if (!widget.hideLabels)
                            Positioned(
                              left: 4,
                              right: 4,
                              top: vPad + pillH + labelGap,
                              height: labels.lineHeight,
                              child: AnimatedOpacity(
                                duration: fade,
                                opacity: showLabel ? 1.0 : 0.0,
                                child: AnimatedDefaultTextStyle(
                                  duration: fade,
                                  style: labelStyle.copyWith(
                                    fontSize:
                                        labelStyle.fontSize! * labels.scale,
                                    // Below the pill, so on the bar's colour.
                                    color: sel
                                        ? cs.onSurface
                                        : cs.onSurfaceVariant,
                                    fontWeight: sel
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    softWrap: false,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        );

        return AnimatedBuilder(
          animation: Listenable.merge([_leftCtrl, _rightCtrl]),
          child: row,
          builder: (context, row) {
            const margin = PlusFloatingNavBar._pillMargin;
            final pillL = lerpDouble(0, totalW, _leftAnim.value)! + margin;
            final pillR = lerpDouble(0, totalW, _rightAnim.value)! - margin;
            final pillW = (pillR - pillL).clamp(48.0, double.infinity);

            return SizedBox(
              height: barH,
              child: Stack(
                children: [
                  // Stretchy indicator pill
                  // Directional so the pill tracks the mirrored Row in RTL.
                  Positioned.directional(
                    textDirection: Directionality.of(context),
                    start: pillL,
                    top: vPad,
                    child: Container(
                      key: const ValueKey('nav_pill'),
                      width: pillW,
                      height: pillH,
                      decoration: ShapeDecoration(
                        color: cs.primaryContainer,
                        shape: pillShape,
                      ),
                    ),
                  ),
                  row!,
                ],
              ),
            );
          },
        );
      },
    );
  }
}

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Stops a tap landing on the wrong list item when content above the list
/// changes height (e.g. the update-check banner collapsing) and moves it.
///
/// Wrap what sits above the list in [LayoutShiftSource] and the list in
/// [SliverLayoutShiftGuard], sharing one controller. [value] is true while the
/// list is moving and for [settle] after the last size change.
class LayoutShiftController extends ValueNotifier<bool> {
  LayoutShiftController({this.settle = const Duration(milliseconds: 300)})
    : super(false);

  final Duration settle;
  Timer? _timer;
  bool _disposed = false;

  /// Safe to call during layout: listeners are notified after the frame.
  void markShifted() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      value = true;
      _timer?.cancel();
      _timer = Timer(settle, () => value = false);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Reports every size change of [child] (not its first layout).
class LayoutShiftSource extends StatelessWidget {
  const LayoutShiftSource({
    super.key,
    required this.controller,
    required this.child,
  });

  final LayoutShiftController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        controller.markShifted();
        return true;
      },
      child: SizeChangedLayoutNotifier(child: child),
    );
  }
}

/// Ignores new taps on [sliver] while the list is moving. Scrolling still
/// works, and a press that began before the move completes on its own item.
class SliverLayoutShiftGuard extends StatelessWidget {
  const SliverLayoutShiftGuard({
    super.key,
    required this.controller,
    required this.sliver,
  });

  final LayoutShiftController controller;
  final Widget sliver;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: controller,
      child: sliver,
      builder: (context, shifting, child) =>
          SliverIgnorePointer(ignoring: shifting, sliver: child),
    );
  }
}

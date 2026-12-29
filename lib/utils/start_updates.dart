import 'dart:async';

import 'package:flutter/material.dart';
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/main.dart';
import 'package:obtainium/providers/apps_provider.dart';

extension StartUpdates on AppsProvider {
  /// Starts updating [appIds] from a button and shows any failure.
  ///
  /// Tiles replace their button with a progress view while downloading, so the
  /// button's [context] is usually gone by the time an install fails. Prompts
  /// and errors therefore use the app's navigator instead.
  void startUpdates(List<String> appIds, BuildContext context) {
    final navigator = globalNavigatorKey.currentContext ?? context;
    unawaited(
      reportFailure(downloadAndInstallLatestApps(appIds, navigator), navigator),
    );
  }
}

/// Waits for [work] and shows its error, if any, on [context].
@visibleForTesting
Future<void> reportFailure(Future<Object?> work, BuildContext context) async {
  try {
    await work;
  } catch (e) {
    if (context.mounted) showError(e, context);
  }
}

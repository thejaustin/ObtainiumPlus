import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';

/// Asks before downloading a release Android will most likely refuse because
/// it is signed with another key than the installed app. Pops true to try it
/// anyway, which is right only for apps that changed keys properly.
class DifferentSignerDialog extends StatelessWidget {
  const DifferentSignerDialog({super.key, required this.appName});

  final String appName;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(tr('differentSignerTitle')),
      content: Text(tr('differentSignerBody', args: [appName])),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(tr('tryAnyway')),
        ),
        AppFilledButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('dontInstall')),
        ),
      ],
    );
  }
}

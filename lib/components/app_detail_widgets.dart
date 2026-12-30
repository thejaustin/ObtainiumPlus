import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/components/glass_dialog.dart';
import 'package:obtainium/components/ui_widgets.dart';
import 'package:obtainium/custom_errors.dart';
import 'package:obtainium/utils/locale_utils.dart';
import 'package:obtainium/providers/apps_provider.dart';
import 'package:obtainium/providers/settings_provider.dart';
import 'package:obtainium/providers/source_provider.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:provider/provider.dart';

String appInstalledVersionText(App? app) {
  final installed = app?.installedVersion;
  if (installed == null) return tr('notInstalled');
  final upToDate = installed == app?.latestVersion;
  return '$installed ${tr('installed')}${upToDate ? ' / ${tr('latest')}' : ''}';
}

class AppInfoDialog extends StatelessWidget {
  final AppInMemory app;
  final AppsProvider appsProvider;

  const AppInfoDialog({
    super.key,
    required this.app,
    required this.appsProvider,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final isTV = context.read<SettingsProvider>().isTV;
    return GlassDialog(
      title: app.name,
      icon: Icons.info_outline_rounded,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (app.icon != null)
            Center(child: AppIcon(bytes: app.icon, size: 64, radius: 16))
          else
            const SizedBox.shrink(),
          const SizedBox(height: 14),
          Text(
            app.name,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(
            tr('byX', args: [app.author]),
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Tooltip(
            message: tr('copyToClipboard'),
            child: GestureDetector(
              onLongPress: () {
                copyToClipboard(context, app.app.url);
              },
              child: LinkText(
                text: app.app.url,
                url: app.app.url,
                style: textTheme.labelSmall,
              ),
            ),
          ),
          Text(
            app.app.id,
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Text(appInstalledVersionText(app.app), style: textTheme.bodyMedium),
          Text(
            tr(
              'lastUpdateCheckX',
              args: [
                app.app.lastUpdateCheck
                        ?.toLocal()
                        .toString()
                        .split('.')
                        .first ??
                    tr('never'),
              ],
            ),
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: AppFilledButton.tonal(
            autofocus: isTV,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('continue')),
          ),
        ),
      ],
    );
  }
}

class AppFilePicker extends StatefulWidget {
  const AppFilePicker({
    super.key,
    required this.app,
    this.initVal,
    this.archs,
    this.pickAnyAsset = false,
    this.apkAbis = const {},
  });

  final App app;
  final MapEntry<String, String>? initVal;
  final List<String>? archs;
  final bool pickAnyAsset;
  final Map<String, List<String>> apkAbis;

  @override
  State<AppFilePicker> createState() => _AppFilePickerState();
}

class _AppFilePickerState extends State<AppFilePicker> {
  MapEntry<String, String>? fileUrl;

  String? _abiLabel(String url) {
    final abis = widget.apkAbis[url];
    if (abis == null) return null;
    return abis.isEmpty
        ? tr('universalApk')
        : tr('apkAbi', args: [list2FriendlyString(abis)]);
  }

  @override
  Widget build(BuildContext context) {
    final isTV = context.read<SettingsProvider>().isTV;
    var urlsToSelectFrom = widget.app.apkUrls;
    if (widget.pickAnyAsset) {
      urlsToSelectFrom = [...urlsToSelectFrom, ...widget.app.otherAssetUrls];
    }
    fileUrl ??=
        widget.initVal ??
        (urlsToSelectFrom.isNotEmpty ? urlsToSelectFrom.first : null);
    return GlassDialog(
      title: widget.pickAnyAsset
          ? tr('selectX', args: [lowerCaseIfEnglish(tr('releaseAsset'))])
          : tr('pickAnAPK'),
      icon: Icons.download_rounded,
      content: fileUrl == null
          ? const SizedBox.shrink()
          : RadioGroup<String>(
              groupValue: fileUrl!.value,
              onChanged: (String? val) {
                setState(() {
                  fileUrl = urlsToSelectFrom.isNotEmpty
                      ? urlsToSelectFrom.firstWhere(
                          (e) => e.value == val,
                          orElse: () => urlsToSelectFrom.first,
                        )
                      : fileUrl;
                });
              },
              child: Column(
                children: [
                  if (urlsToSelectFrom.length > 1)
                    Text(
                      tr(
                        'appHasMoreThanOnePackage',
                        args: [widget.app.finalName],
                      ),
                    ),
                  const SizedBox(height: 16),
                  if (isTV)
                    ...urlsToSelectFrom.asMap().entries.map((entry) {
                      final abiLabel = _abiLabel(entry.value.value);
                      return ListTile(
                        autofocus: entry.key == 0,
                        leading: Radio<String>(value: entry.value.value),
                        title: Text(entry.value.key),
                        subtitle: abiLabel == null ? null : Text(abiLabel),
                        selected: fileUrl?.value == entry.value.value,
                        onTap: () {
                          setState(() {
                            fileUrl = entry.value;
                          });
                        },
                      );
                    })
                  else
                    ...urlsToSelectFrom.map((u) {
                      final abiLabel = _abiLabel(u.value);
                      return RadioListTile<String>(
                        title: Text(u.key),
                        subtitle: abiLabel == null ? null : Text(abiLabel),
                        value: u.value,
                      );
                    }),
                  if (widget.archs != null) const SizedBox(height: 16),
                  if (widget.archs != null)
                    Text(
                      widget.archs!.length == 1
                          ? tr('deviceSupportsXArch', args: [widget.archs![0]])
                          : tr('deviceSupportsFollowingArchs') +
                                list2FriendlyString(
                                  widget.archs!.map((e) => '\'$e\'').toList(),
                                ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                ],
              ),
            ),
      actions: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () {
              Navigator.of(context).pop(null);
            },
            child: Text(tr('cancel')),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: fileUrl != null,
          scaleDownFactor: 0.94,
          child: AppFilledButton(
            autofocus: isTV && urlsToSelectFrom.isEmpty,
            onPressed: fileUrl != null
                ? () {
                    AppHaptics.selectionClick();
                    Navigator.of(context).pop(fileUrl);
                  }
                : null,
            child: Text(tr('continue')),
          ),
        ),
      ],
    );
  }
}

class APKOriginWarningDialog extends StatefulWidget {
  const APKOriginWarningDialog({
    super.key,
    required this.sourceUrl,
    required this.apkUrl,
  });

  final String sourceUrl;
  final String apkUrl;

  @override
  State<APKOriginWarningDialog> createState() => _APKOriginWarningDialogState();
}

class _APKOriginWarningDialogState extends State<APKOriginWarningDialog> {
  bool _dontShowAgain = false;

  @override
  Widget build(BuildContext context) {
    final isTV = context.read<SettingsProvider>().isTV;
    return GlassDialog(
      title: tr('warning'),
      icon: Icons.warning_amber_rounded,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'sourceIsXButPackageFromYPrompt',
              args: [
                Uri.parse(widget.sourceUrl).host,
                Uri.parse(widget.apkUrl).host,
              ],
            ),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            autofocus: isTV,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _dontShowAgain,
            onChanged: (v) => setState(() => _dontShowAgain = v ?? false),
            title: Text(tr('dontShowAgain')),
          ),
        ],
      ),
      actions: [
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: TextButton(
            onPressed: () {
              Navigator.of(context).pop(null);
            },
            child: Text(tr('cancel')),
          ),
        ),
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: AppFilledButton(
            autofocus: !isTV,
            onPressed: () {
              final sp = context.read<SettingsProvider>();
              AppHaptics.selectionClick();
              if (_dontShowAgain) {
                sp.hideAPKOriginWarning = true;
              }
              Navigator.of(context).pop(true);
            },
            child: Text(tr('continue')),
          ),
        ),
      ],
    );
  }
}

/// Warns that the downloaded APK's signing certificate does not match the
/// expected hash (user-provided) or the installed app's certificate. Pops
/// `true` to install anyway; hard blocks only allow cancelling.
class SigningCertMismatchDialog extends StatelessWidget {
  const SigningCertMismatchDialog({
    super.key,
    required this.appName,
    required this.expectedHashes,
    required this.actualHashes,
    required this.hardBlock,
  });

  final String appName;
  final List<String> expectedHashes;
  final List<String> actualHashes;

  /// A user-provided expected hash did not match, so the install is refused
  /// without offering an "install anyway" escape hatch.
  final bool hardBlock;

  @override
  Widget build(BuildContext context) {
    final isTV = context.read<SettingsProvider>().isTV;
    final textTheme = Theme.of(context).textTheme;

    Widget hashBlock(String label, List<String> hashes) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: textTheme.labelMedium),
        if (hashes.isEmpty)
          Text(tr('none'), style: textTheme.bodySmall)
        else
          for (final hash in hashes) Text(hash, style: textTheme.bodySmall),
      ],
    );

    return AlertDialog(
      scrollable: true,
      title: Text(tr('signingCertMismatchTitle')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hardBlock
                ? tr('signingCertMismatchHardBlockBody', args: [appName])
                : tr('signingCertMismatchWarningBody', args: [appName]),
          ),
          const SizedBox(height: 12),
          hashBlock(tr('expectedSigningCertHash'), expectedHashes),
          const SizedBox(height: 8),
          hashBlock(tr('actualSigningCertHash'), actualHashes),
        ],
      ),
      actions: [
        if (!hardBlock)
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.94,
            child: TextButton(
              onPressed: () {
                AppHaptics.selectionClick();
                Navigator.of(context).pop(false);
              },
              child: Text(tr('dontInstall')),
            ),
          ),
        ScaleTouchWrapper(
          hapticOnPressDown: true,
          scaleDownFactor: 0.94,
          child: AppFilledButton(
            autofocus: !isTV,
            onPressed: () {
              AppHaptics.selectionClick();
              Navigator.of(context).pop(!hardBlock);
            },
            child: Text(hardBlock ? tr('ok') : tr('installAnyway')),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:obtainium/utils/app_shapes.dart';
import 'package:flutter/services.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/logger.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:obtainium/utils/page_storage_utils.dart';

class TalkerScreen extends StatefulWidget {
  final Talker talker;
  const TalkerScreen({super.key, required this.talker});

  @override
  State<TalkerScreen> createState() => _TalkerScreenState();
}

class _TalkerScreenState extends State<TalkerScreen> {
  String _searchQuery = '';
  String _filterType = 'ALL';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Filter logs
    final filteredLogs = widget.talker.history
        .where((entry) {
          final matchesSearch =
              entry.message.toLowerCase().contains(
                _searchQuery.toLowerCase(),
              ) ||
              entry.title.toLowerCase().contains(_searchQuery.toLowerCase());
          if (_filterType == 'ALL') return matchesSearch;
          if (_filterType == 'EXCEPTION') {
            return matchesSearch &&
                (entry.title == 'EXCEPTION' || entry.title == 'ERROR');
          }
          return matchesSearch && entry.title == _filterType;
        })
        .toList()
        .reversed
        .toList();

    Color getTitleColor(String title) {
      switch (title) {
        case 'INFO':
          return colorScheme.primary;
        case 'WARNING':
          return colorScheme.tertiary;
        case 'ERROR':
        case 'EXCEPTION':
          return colorScheme.error;
        case 'DEBUG':
          return colorScheme.secondary;
        default:
          return colorScheme.primary;
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('diagnosticsLogViewer')),
        actions: [
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.88,
            child: AppIconButton(
              icon: const Icon(Icons.copy_rounded),
              tooltip: tr('copyAllToClipboard'),
              onPressed: () {
                final text = widget.talker.history
                    .map(
                      (e) =>
                          '[${e.timestamp.toIso8601String()}] [${e.title}] ${e.message}',
                    )
                    .join('\n');
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('allLogsCopiedToClipboard'))),
                );
              },
            ),
          ),
          ScaleTouchWrapper(
            hapticOnPressDown: true,
            scaleDownFactor: 0.88,
            child: AppIconButton(
              icon: const Icon(Icons.delete_sweep_rounded),
              tooltip: tr('clearHistory'),
              onPressed: () {
                setState(() {
                  widget.talker.clear();
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('logHistoryCleared'))),
                );
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter & Search bar
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Card(
              elevation: 0,
              shape: AppShapes.of(context).borderOf(
                ShapeRole.card,
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12.0,
                  vertical: 4.0,
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        decoration: InputDecoration(
                          hintText: tr('searchLogs'),
                          border: InputBorder.none,
                        ),
                        onChanged: (val) {
                          setState(() {
                            _searchQuery = val;
                          });
                        },
                      ),
                    ),
                    DropdownMenu<String>(
                      key: ValueKey(_filterType),
                      initialSelection: _filterType,
                      inputDecorationTheme: const InputDecorationTheme(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(),
                      ),
                      onSelected: (val) {
                        if (val != null) {
                          setState(() {
                            _filterType = val;
                          });
                        }
                      },
                      dropdownMenuEntries: [
                        DropdownMenuEntry(value: 'ALL', label: tr('all')),
                        DropdownMenuEntry(value: 'INFO', label: tr('info')),
                        DropdownMenuEntry(
                          value: 'WARNING',
                          label: tr('warning'),
                        ),
                        DropdownMenuEntry(
                          value: 'EXCEPTION',
                          label: tr('errors'),
                        ),
                        DropdownMenuEntry(value: 'DEBUG', label: tr('debug')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Logs list
          Expanded(
            child: filteredLogs.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.receipt_long_rounded,
                          size: 64,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr('noLogsMatchesTheFilter'),
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24.0),
                    itemCount: filteredLogs.length,
                    itemBuilder: (context, index) {
                      final log = filteredLogs[index];
                      final titleColor = getTitleColor(log.title);

                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12.0,
                          vertical: 4.0,
                        ),
                        elevation: 0,
                        color: colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.3,
                        ),
                        shape: AppShapes.of(context).borderOf(ShapeRole.card),
                        child: ExpansionTile(
                          key: PageStorageKey<String>(
                            'talker_log:${log.timestamp.millisecondsSinceEpoch}:$index',
                          ),
                          onExpansionChanged: (_) =>
                              AppHaptics.selectionClick(),
                          expansionAnimationStyle: AnimationStyle(
                            curve: Easing.emphasizedDecelerate,
                            reverseCurve: Easing.emphasizedAccelerate,
                            duration: const Duration(milliseconds: 250),
                          ),
                          leading: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: titleColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: titleColor.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              log.title,
                              style: TextStyle(
                                color: titleColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 10,
                              ),
                            ),
                          ),
                          title: Text(
                            log.message.split('\n').first,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Montserrat',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            '${log.timestamp.hour.toString().padLeft(2, '0')}:${log.timestamp.minute.toString().padLeft(2, '0')}:${log.timestamp.second.toString().padLeft(2, '0')}.${log.timestamp.millisecond.toString().padLeft(3, '0')}',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12.0),
                              child: SelectableText(
                                log.message,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ].withOwnPageStorage(),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

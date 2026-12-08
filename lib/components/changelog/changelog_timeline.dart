import 'dart:convert';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:obtainium/components/common/app_buttons.dart';
import 'package:http/http.dart';
import 'package:obtainium/components/changelog/changelog_parser.dart';
import 'package:obtainium/components/common/expressive_progress_indicator.dart';
import 'package:obtainium/components/common/scale_touch_wrapper.dart';
import 'package:obtainium/providers/plus_settings_provider.dart';
import 'package:obtainium/utils/app_constants.dart';
import 'package:obtainium/utils/card_metrics.dart';
import 'package:obtainium/utils/haptic_utils.dart';
import 'package:obtainium/utils/version_utils.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher_string.dart';

const _repo = 'thejaustin/ObtainiumPlus';
const releasesPageUrl = 'https://github.com/$_repo/releases';

/// Fixed section order inside a release.
const _kindOrder = [
  ChangeKind.feature,
  ChangeKind.perf,
  ChangeKind.ui,
  ChangeKind.fix,
  ChangeKind.docs,
  ChangeKind.other,
];
const _perPage = 30;

/// Session cache so reopening the sheet doesn't spend the unauthenticated
/// GitHub quota (60 requests/hour) again.
class _ReleaseCache {
  static final List<ChangelogRelease> releases = [];
  static int nextPage = 1;
  static bool exhausted = false;
  static DateTime? fetchedAt;

  /// Releases from an expired cache, kept so a failed refresh can still show
  /// them (marked "saved copy") instead of an empty error page.
  static List<ChangelogRelease> stale = [];

  /// Kind filter chosen earlier this session; survives reopening the sheet.
  static Set<ChangeKind> lastFilter = {};

  /// Bumped by [reset] so a fetch started before a reset is discarded.
  static int generation = 0;

  static bool get fresh =>
      releases.isNotEmpty &&
      fetchedAt != null &&
      DateTime.now().difference(fetchedAt!) < const Duration(minutes: 20);

  static void reset() {
    releases.clear();
    nextPage = 1;
    exhausted = false;
    fetchedAt = null;
    stale = [];
    lastFilter = {};
    generation++;
  }
}

Future<List<Object?>> _fetchPage(int page) async {
  final override = ChangelogTimeline.debugFetchPage;
  if (override != null) return override(page);
  final uri = Uri.parse(
    'https://api.github.com/repos/$_repo/releases?per_page=$_perPage&page=$page',
  );
  Future<Response> once() => get(
    uri,
    headers: {'Accept': 'application/vnd.github+json'},
  ).timeout(const Duration(seconds: 10));
  // A request right after launch can fail while the network is still coming
  // up; one quiet retry beats showing an error screen for that.
  final Response res;
  try {
    res = await once();
  } catch (_) {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    return _decodePage(await once());
  }
  return _decodePage(res);
}

List<Object?> _decodePage(Response res) {
  if (res.statusCode != 200) {
    throw Exception('GitHub returned ${res.statusCode}');
  }
  final decoded = jsonDecode(res.body);
  if (decoded is! List) throw const FormatException('Unexpected response');
  return decoded;
}

String _bare(String v) => v.trim().replaceFirst(RegExp(r'^[vV]'), '');

/// Vertical timeline of every Obtainium+ release, newest first, paging in
/// older releases as you scroll. Each release lists its changes grouped by
/// kind; filter chips narrow the whole history to one kind.
/// Inspired by Morphe Manager's timeline changelog.
class ChangelogTimeline extends StatefulWidget {
  /// Pass the [DraggableScrollableSheet] controller when hosted in a sheet.
  final ScrollController? scrollController;
  final String installedVersion;

  /// The version the user last saw; releases after it are marked "New".
  final String? sinceVersion;
  final Widget? header;

  /// Test hook: replaces the GitHub request for one page of releases.
  @visibleForTesting
  static Future<List<Object?>> Function(int page)? debugFetchPage;

  /// Test hook: drops the session cache.
  @visibleForTesting
  static void debugResetCache() => _ReleaseCache.reset();

  const ChangelogTimeline({
    super.key,
    required this.installedVersion,
    this.sinceVersion,
    this.scrollController,
    this.header,
  });

  @override
  State<ChangelogTimeline> createState() => _ChangelogTimelineState();
}

enum _LoadState { idle, loading, failed }

class _ChangelogTimelineState extends State<ChangelogTimeline> {
  ScrollController? _ownController;
  ScrollController get _controller =>
      widget.scrollController ?? (_ownController ??= ScrollController());

  _LoadState _state = _LoadState.idle;
  final Set<ChangeKind> _filter = {..._ReleaseCache.lastFilter};
  bool _cached = false; // showing a saved copy after a failed refresh
  final Set<String> _toggled = {}; // releases flipped from their default
  bool _showTop = false;
  bool _showPre = false; // pre-releases are hidden unless asked for

  List<ChangelogRelease> get _releases => _ReleaseCache.releases;

  @override
  void initState() {
    super.initState();
    if (!_ReleaseCache.fresh) {
      final old = List<ChangelogRelease>.of(_releases);
      final keepFilter = _ReleaseCache.lastFilter;
      _ReleaseCache.reset();
      _ReleaseCache.lastFilter = keepFilter;
      _ReleaseCache.stale = old;
      _loadMore();
    }
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_state == _LoadState.loading || _ReleaseCache.exhausted) return;
    setState(() => _state = _LoadState.loading);
    try {
      // Two timelines (e.g. the post-update sheet and the settings page)
      // can share the cache; never skip or double-count a page.
      final requested = _ReleaseCache.nextPage;
      final generation = _ReleaseCache.generation;
      final page = await _fetchPage(requested);
      if (generation != _ReleaseCache.generation) {
        if (mounted) setState(() => _state = _LoadState.idle);
        return;
      }
      final known = _releases.map((r) => r.tag).toSet();
      final fresh = page
          .map(ChangelogRelease.fromGitHub)
          .whereType<ChangelogRelease>()
          .where((r) => !known.contains(r.tag))
          .toList();
      _releases
        ..addAll(fresh)
        // The API orders by creation, not publish date; undated entries last.
        ..sort((a, b) {
          final ad = a.publishedAt, bd = b.publishedAt;
          if (ad == null && bd == null) return 0;
          if (ad == null) return 1;
          if (bd == null) return -1;
          return bd.compareTo(ad);
        });
      _ReleaseCache.nextPage = math.max(_ReleaseCache.nextPage, requested + 1);
      _ReleaseCache.fetchedAt = DateTime.now();
      if (page.length < _perPage) _ReleaseCache.exhausted = true;
      _cached = false;
      _ReleaseCache.stale = [];
      if (mounted) setState(() => _state = _LoadState.idle);
    } catch (_) {
      if (_releases.isEmpty && _ReleaseCache.stale.isNotEmpty) {
        _releases.addAll(_ReleaseCache.stale);
        _cached = true;
      }
      if (mounted) setState(() => _state = _LoadState.failed);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n.metrics.extentAfter < 900 && _state == _LoadState.idle) {
      _loadMore();
    }
    final showTop = n.metrics.pixels > 1200;
    if (showTop != _showTop) setState(() => _showTop = showTop);
    return false;
  }

  void _scrollToTop(bool anims) {
    AppHaptics.selectionClick();
    if (!_controller.hasClients) return;
    if (anims) {
      _controller.animateTo(
        0,
        duration: const Duration(milliseconds: 450),
        curve: AppConstants.expressiveDecelerate,
      );
    } else {
      _controller.jumpTo(0);
    }
  }

  static final Object _youAreHere = Object();

  void _setFilter(void Function() change) {
    setState(() {
      change();
      _ReleaseCache.lastFilter = {..._filter};
    });
  }

  void _retryFresh() {
    AppHaptics.selectionClick();
    final keep = List<ChangelogRelease>.of(_releases);
    _ReleaseCache.reset();
    _ReleaseCache.stale = keep;
    _releases.clear();
    _loadMore();
  }

  bool _isInstalled(ChangelogRelease r) =>
      _bare(r.tag) == _bare(widget.installedVersion);

  /// Newer than the installed build: the user hasn't got these yet.
  bool _isAvailable(ChangelogRelease r) {
    final cmp = compareVersionStrings(
      _bare(r.tag),
      _bare(widget.installedVersion),
    );
    return cmp != null && cmp > 0;
  }

  bool _isNew(ChangelogRelease r) {
    final since = widget.sinceVersion;
    if (since == null || since.isEmpty) return false;
    final tag = _bare(r.tag);
    final afterSeen = compareVersionStrings(tag, _bare(since));
    final upToInstalled = compareVersionStrings(
      tag,
      _bare(widget.installedVersion),
    );
    return afterSeen != null &&
        afterSeen > 0 &&
        (upToInstalled == null || upToInstalled <= 0);
  }

  bool get _hasPrereleases =>
      _releases.any((r) => r.isPrerelease && r.sections.isNotEmpty);

  /// Releases worth showing: something user-facing, or the one installed.
  /// Pre-releases only when asked for (or when they are the installed one).
  List<ChangelogRelease> get _meaningful => _releases
      .where(
        (r) =>
            _isInstalled(r) ||
            (r.sections.isNotEmpty && (_showPre || !r.isPrerelease)),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final plus = context.watch<PlusSettingsProvider>();
    final anims = plus.plusEnableEnhancedAnimations;
    final radius = plus.plusGlobalCornerRadius;
    final meaningful = _meaningful;
    final latestTag = meaningful.isNotEmpty ? meaningful.first.tag : null;

    final shown = <ChangelogRelease>[];
    for (final r in meaningful) {
      if (_filter.isEmpty) {
        shown.add(r);
        continue;
      }
      final kept = r.sections.where((s) => _filter.contains(s.kind)).toList();
      if (kept.isNotEmpty) {
        shown.add(
          ChangelogRelease(
            tag: r.tag,
            publishedAt: r.publishedAt,
            isPrerelease: r.isPrerelease,
            sections: kept,
          ),
        );
      }
    }

    if (_releases.isEmpty) {
      return switch (_state) {
        _LoadState.failed => _ErrorState(
          onRetry: () {
            AppHaptics.selectionClick();
            _loadMore();
          },
        ),
        _ => _TimelineSkeleton(animsEnabled: anims, radius: radius),
      };
    }

    final footerOpen = _state != _LoadState.idle || !_ReleaseCache.exhausted;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    // Day headers between releases; grouped from what's shown so they
    // follow the filter. Undated releases (sorted last) get no header.
    final entries = <Object>[];
    DateTime? lastDay;
    var sawAvailable = false, markerAdded = false;
    for (final r in shown) {
      final local = r.publishedAt?.toLocal();
      if (local != null) {
        final day = DateTime(local.year, local.month, local.day);
        if (day != lastDay) entries.add(day);
        lastDay = day;
      }
      if (sawAvailable && !_isAvailable(r) && !markerAdded) {
        entries.add(_youAreHere);
        markerAdded = true;
      }
      if (_isAvailable(r)) sawAvailable = true;
      entries.add(r);
    }
    final now = DateTime.now();
    final lastRelease = shown.isEmpty ? null : shown.last;

    final list = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CustomScrollView(
        controller: _controller,
        physics: plus.scrollPhysics,
        slivers: [
          if (widget.header != null) SliverToBoxAdapter(child: widget.header),
          SliverToBoxAdapter(
            child: _SummaryCard(
              releases: meaningful,
              installedVersion: widget.installedVersion,
              isNew: _isNew,
              isAvailable: _isAvailable,
              radius: radius,
            ),
          ),
          SliverToBoxAdapter(child: _buildFilters(context, meaningful)),
          if (_cached)
            SliverToBoxAdapter(child: _CachedHint(onRetry: _retryFresh)),
          if (shown.isEmpty && _state == _LoadState.idle)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Icon(
                      Icons.filter_list_off_rounded,
                      size: 32,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('changelogNoMatches'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_filter.isNotEmpty)
                      TextButton(
                        onPressed: () => _setFilter(_filter.clear),
                        child: Text(tr('changelogFilterAll')),
                      ),
                  ],
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 16, 0),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate((context, i) {
                final entry = entries[i];
                if (identical(entry, _youAreHere)) return const _YouAreHere();
                if (entry is DateTime) {
                  return _DayHeader(
                    label: changelogDayLabel(
                      entry,
                      now,
                      context.locale.toLanguageTag(),
                    ),
                    isFirst: i == 0,
                  );
                }
                final r = entry as ChangelogRelease;
                final collapsible = r.changeCount > 0;
                final defaultOpen =
                    !collapsible ||
                    r.tag == latestTag ||
                    _isNew(r) ||
                    _isAvailable(r);
                final open = _toggled.contains(r.tag)
                    ? !defaultOpen
                    : defaultOpen;
                return _ReleaseRow(
                  key: ValueKey(r.tag),
                  release: r,
                  isFirst: i == 0,
                  isLast: identical(r, lastRelease) && !footerOpen,
                  isLatest: r.tag == latestTag,
                  isInstalled: _isInstalled(r),
                  isNew: _isNew(r),
                  isAvailable: _isAvailable(r),
                  expanded: open,
                  collapsible: collapsible,
                  animsEnabled: anims,
                  radius: radius,
                  onToggle: () {
                    AppHaptics.segmentTick();
                    setState(() {
                      if (!_toggled.remove(r.tag)) _toggled.add(r.tag);
                    });
                  },
                );
              }, childCount: entries.length),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + bottomInset),
              child: _buildFooter(context),
            ),
          ),
        ],
      ),
    );

    return Stack(
      children: [
        list,
        PositionedDirectional(
          end: 16,
          bottom: 16 + bottomInset,
          child: IgnorePointer(
            ignoring: !_showTop,
            child: AnimatedScale(
              scale: _showTop ? 1 : 0,
              duration: Duration(milliseconds: anims ? 200 : 0),
              curve: AppConstants.expressiveDecelerate,
              child: FloatingActionButton.small(
                heroTag: null,
                tooltip: tr('changelogScrollToTop'),
                onPressed: () => _scrollToTop(anims),
                child: const Icon(Icons.vertical_align_top_rounded),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilters(BuildContext context, List<ChangelogRelease> all) {
    final present = ChangeKind.values
        .where((k) => all.any((r) => r.count(k) > 0))
        .toList();
    final hasPre = _hasPrereleases;
    if (present.length < 2 && !hasPre) return const SizedBox(height: 8);
    // (a remembered filter whose kind is gone shows the empty state + "All")
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          FilterChip(
            label: Text(tr('changelogFilterAll')),
            selected: _filter.isEmpty,
            showCheckmark: false,
            onSelected: (_) {
              AppHaptics.segmentTick();
              _setFilter(_filter.clear);
            },
          ),
          for (final k in present.length < 2 ? <ChangeKind>[] : present) ...[
            const SizedBox(width: 8),
            FilterChip(
              avatar: Icon(kindIcon(k), size: 16),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(kindLabel(k)),
                  const SizedBox(width: 6),
                  Text(
                    '${all.fold<int>(0, (n, r) => n + r.count(k))}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              selected: _filter.contains(k),
              showCheckmark: false,
              onSelected: (_) {
                AppHaptics.segmentTick();
                _setFilter(() {
                  if (!_filter.remove(k)) _filter.add(k);
                });
              },
            ),
          ],
          if (hasPre) ...[
            const SizedBox(width: 8),
            FilterChip(
              avatar: const Icon(Icons.science_outlined, size: 16),
              label: Text(tr('changelogPrereleases')),
              selected: _showPre,
              showCheckmark: false,
              onSelected: (_) {
                AppHaptics.segmentTick();
                setState(() => _showPre = !_showPre);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    switch (_state) {
      case _LoadState.loading:
        return const Center(
          child: SizedBox(
            width: 32,
            height: 32,
            child: ExpressiveCircularProgressIndicator(),
          ),
        );
      case _LoadState.failed:
        return Column(
          children: [
            Text(
              tr('changelogLoadOlderFailed'),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            AppOutlinedButton.icon(
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(tr('retry')),
              onPressed: () {
                AppHaptics.selectionClick();
                _loadMore();
              },
            ),
          ],
        );
      case _LoadState.idle:
        if (!_ReleaseCache.exhausted) {
          return Center(
            child: TextButton.icon(
              icon: const Icon(Icons.history_rounded, size: 18),
              label: Text(tr('changelogLoadOlder')),
              onPressed: () {
                AppHaptics.selectionClick();
                _loadMore();
              },
            ),
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.flag_rounded, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                tr('changelogAllLoaded'),
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        );
    }
  }
}

String kindLabel(ChangeKind k) => switch (k) {
  ChangeKind.feature => tr('changelogKindFeatures'),
  ChangeKind.perf => tr('changelogKindSpeed'),
  ChangeKind.fix => tr('changelogKindFixes'),
  ChangeKind.ui => tr('changelogKindDesign'),
  ChangeKind.docs => tr('changelogKindDocs'),
  ChangeKind.other => tr('changelogKindOther'),
};

IconData kindIcon(ChangeKind k) => switch (k) {
  ChangeKind.feature => Icons.bolt_rounded,
  ChangeKind.perf => Icons.speed_rounded,
  ChangeKind.fix => Icons.build_circle_outlined,
  ChangeKind.ui => Icons.palette_outlined,
  ChangeKind.docs => Icons.translate_rounded,
  ChangeKind.other => Icons.tune_rounded,
};

(Color, Color) _kindColors(ColorScheme cs, ChangeKind k) => switch (k) {
  ChangeKind.feature => (cs.primaryContainer, cs.onPrimaryContainer),
  ChangeKind.perf => (cs.secondaryContainer, cs.onSecondaryContainer),
  ChangeKind.fix => (cs.tertiaryContainer, cs.onTertiaryContainer),
  ChangeKind.ui => (cs.secondaryContainer, cs.onSecondaryContainer),
  _ => (cs.surfaceContainerHighest, cs.onSurfaceVariant),
};

/// "Today", "Yesterday", a weekday within the last week, else a date
/// (year only when it isn't this year). Pure so tests can pin [now].
String changelogDayLabel(DateTime day, DateTime now, String locale) {
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(day.year, day.month, day.day);
  // Calendar-day difference, immune to DST hour shifts.
  final diff = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  if (diff == 0) return tr('changelogToday');
  if (diff == 1) return tr('changelogYesterday');
  String fmt(DateFormat Function(String) f, String fallback) {
    try {
      return f(locale).format(d);
    } catch (_) {
      // Locale without intl date symbols.
      return DateFormat(fallback).format(d);
    }
  }

  if (diff > 1 && diff < 7) return fmt(DateFormat.EEEE, 'EEEE');
  if (d.year == now.year) return fmt(DateFormat.MMMMd, 'MMMM d');
  return fmt(DateFormat.yMMMMd, 'yyyy-MM-dd');
}

// ─── Summary ────────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final List<ChangelogRelease> releases;
  final String installedVersion;
  final bool Function(ChangelogRelease) isNew;
  final bool Function(ChangelogRelease) isAvailable;
  final double radius;

  const _SummaryCard({
    required this.releases,
    required this.installedVersion,
    required this.isNew,
    required this.isAvailable,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    if (releases.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final latest = releases.first;
    final newOnes = releases.where(isNew).toList();
    // Behind: talk about what an update brings, not what's already here.
    final available = releases.where(isAvailable).toList();
    final pool = available.isNotEmpty
        ? available
        : (newOnes.isNotEmpty ? newOnes : [latest]);

    final tally = [
      for (final k in ChangeKind.values)
        if (pool.fold(0, (n, r) => n + r.count(k)) case final n when n > 0)
          (k, n),
    ];

    final installed = _bare(installedVersion);
    final cmp = compareVersionStrings(installed, _bare(latest.tag));
    final behind = cmp != null && cmp < 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              cs.primaryContainer.withValues(alpha: 0.75),
              cs.tertiaryContainer.withValues(alpha: 0.45),
            ],
          ),
          shape: CardMetrics.shape(CardMetrics.card(radius)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (behind) ...[
                  _VersionPill(
                    label: 'v$installed',
                    bg: cs.surface.withValues(alpha: 0.7),
                    fg: cs.onSurface,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ],
                _VersionPill(
                  label: latest.tag,
                  bg: cs.primary,
                  fg: cs.onPrimary,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              available.isNotEmpty
                  ? plural('changelogAvailableCount', available.length)
                  : newOnes.isNotEmpty
                  ? plural('changelogNewReleaseCount', newOnes.length)
                  : (behind ? latest.tag : tr('changelogUpToDate')),
              style: text.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.onPrimaryContainer,
              ),
            ),
            if (tally.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (k, n) in tally) _KindTag(kind: k, count: n),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VersionPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _VersionPill({required this.label, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: fg,
            fontFamily: 'monospace',
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

// ─── Release row ────────────────────────────────────────────────────────────

const double _railWidth = 28;
const double _nodeY = 24;

class _ReleaseRow extends StatelessWidget {
  final ChangelogRelease release;
  final bool isFirst;
  final bool isLast;
  final bool isLatest;
  final bool isInstalled;
  final bool isNew;
  final bool isAvailable;
  final bool expanded;
  final bool collapsible;
  final bool animsEnabled;
  final double radius;
  final VoidCallback onToggle;

  const _ReleaseRow({
    super.key,
    required this.release,
    required this.isFirst,
    required this.isLast,
    required this.isLatest,
    required this.isInstalled,
    required this.isNew,
    required this.isAvailable,
    required this.expanded,
    required this.collapsible,
    required this.animsEnabled,
    required this.radius,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final active = isLatest || isInstalled || isNew || isAvailable;
    final node = active ? cs.primary : cs.outline;
    final r = release;
    // The day header carries the date; rows show the time.
    final meta = [
      if (r.publishedAt != null) _time(context, r.publishedAt!),
      if (r.changeCount > 1) plural('changelogChangeCount', r.changeCount),
    ].join(' · ');

    final card = Material(
      color: active
          ? cs.surfaceContainer
          : cs.surfaceContainerLow.withValues(alpha: 0.9),
      shape: CardMetrics.shape(
        CardMetrics.card(radius),
        side: BorderSide(
          color: active
              ? cs.primary.withValues(alpha: 0.35)
              : cs.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: collapsible ? expanded : null,
            child: InkWell(
              onTap: collapsible ? onToggle : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                r.tag,
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              ..._badges(cs),
                            ],
                          ),
                          if (meta.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  meta,
                                  style: text.labelSmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (collapsible)
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: Duration(
                          milliseconds: animsEnabled ? 220 : 0,
                        ),
                        curve: AppConstants.expressiveDecelerate,
                        child: Icon(
                          Icons.expand_more_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: Duration(milliseconds: animsEnabled ? 260 : 0),
            curve: AppConstants.expressiveDecelerate,
            alignment: Alignment.topCenter,
            child: _buildBody(context, cs, text),
          ),
        ],
      ),
    );

    return Stack(
      children: [
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: _railWidth,
          child: CustomPaint(
            painter: _RailPainter(
              rail: cs.outlineVariant,
              node: node,
              filled: active,
              isFirst: isFirst,
              isLast: isLast,
            ),
          ),
        ),
        if (isLatest && animsEnabled)
          const PositionedDirectional(
            start: 0,
            top: _nodeY - _railWidth / 2,
            width: _railWidth,
            height: _railWidth,
            child: _PulseHalo(),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: _railWidth + 8,
            bottom: 12,
          ),
          child: card,
        ),
      ],
    );
  }

  static String _time(BuildContext context, DateTime at) {
    final local = at.toLocal();
    try {
      return DateFormat.jm(context.locale.toLanguageTag()).format(local);
    } catch (_) {
      return DateFormat('HH:mm').format(local);
    }
  }

  List<Widget> _badges(ColorScheme cs) {
    final wanted = <(String, Color, Color)>[
      if (isInstalled)
        (
          tr('changelogBadgeInstalled'),
          cs.tertiaryContainer,
          cs.onTertiaryContainer,
        ),
      if (isLatest)
        (tr('changelogBadgeLatest'), cs.primary, cs.onPrimary)
      else if (isAvailable)
        (
          tr('changelogBadgeAvailable'),
          cs.primaryContainer,
          cs.onPrimaryContainer,
        )
      else if (isNew)
        (
          tr('changelogBadgeNew'),
          cs.secondaryContainer,
          cs.onSecondaryContainer,
        ),
      if (release.isPrerelease)
        (
          tr('changelogBadgePrerelease'),
          cs.errorContainer,
          cs.onErrorContainer,
        ),
    ];
    return [
      for (final (label, bg, fg) in wanted.take(2))
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
    ];
  }

  Widget _buildBody(BuildContext context, ColorScheme cs, TextTheme text) {
    final r = release;
    if (r.sections.isEmpty) return const SizedBox(width: double.infinity);

    // Collapsed: just icon + count chips in the fixed kind order.
    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in _kindOrder)
                if (r.count(k) > 0)
                  _KindTag(kind: k, count: r.count(k), compact: true),
            ],
          ),
        ),
      );
    }

    final children = <Widget>[];
    // A single-category release needs no category header; the entries speak
    // for themselves.
    final showHeaders = _kindOrder.where((k) => r.count(k) > 0).length > 1;
    for (final k in _kindOrder) {
      final items = [
        for (final s in r.sections)
          if (s.kind == k) ...s.items,
      ];
      if (items.isEmpty) continue;
      final (bg, fg) = _kindColors(cs, k);
      if (showHeaders) {
        children.add(
          Padding(
            padding: EdgeInsets.only(top: children.isEmpty ? 2 : 8, bottom: 2),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: ShapeDecoration(
                    color: bg,
                    shape: CardMetrics.shape(8),
                  ),
                  child: Icon(kindIcon(k), size: 13, color: fg),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    kindLabel(k),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${items.length}',
                  style: text.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        );
      }
      for (final item in items) {
        children.add(
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 24),
            child: _ChangeLine(text: item),
          ),
        );
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

/// Small tonal "kind" label used in a single-kind release's header.
class _KindTag extends StatelessWidget {
  final ChangeKind kind;
  final int? count;

  /// Icon + count only (collapsed release summaries).
  final bool compact;

  const _KindTag({required this.kind, this.count, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (bg, fg) = _kindColors(cs, kind);
    return Semantics(
      label: '${kindLabel(kind)} ${count ?? ''}'.trim(),
      excludeSemantics: compact,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(5, 2, 8, 2),
        decoration: ShapeDecoration(color: bg, shape: CardMetrics.shape(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(kindIcon(kind), size: 12, color: fg),
            const SizedBox(width: 4),
            if (!compact) ...[
              const SizedBox(width: 4),
              Text(
                kindLabel(kind),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (count != null) ...[
              const SizedBox(width: 4),
              Text(
                '$count',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: compact ? fg : fg.withValues(alpha: 0.75),
                  fontWeight: compact ? FontWeight.w700 : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Day label sitting on the rail between releases.
class _DayHeader extends StatelessWidget {
  final String label;
  final bool isFirst;

  const _DayHeader({required this.label, required this.isFirst});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 36,
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: _railWidth,
            child: CustomPaint(
              painter: _RailLinePainter(
                color: cs.outlineVariant,
                fromCenter: isFirst,
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: _railWidth + 8),
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailLinePainter extends CustomPainter {
  final Color color;
  final bool fromCenter;

  _RailLinePainter({required this.color, required this.fromCenter});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(cx, fromCenter ? size.height / 2 : 0),
      Offset(cx, size.height),
      paint,
    );
    // Small tick marking the day boundary on the rail.
    canvas.drawCircle(Offset(cx, size.height / 2), 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RailLinePainter old) =>
      old.color != color || old.fromCenter != fromCenter;
}

@visibleForTesting
(String, String) changelogHeadlineAndBody(String text) =>
    _ChangeLine.headlineAndBody(text);

/// One change: a bold one-line headline over a single muted description line
/// that expands on tap. Entries without a "**Title** — body" shape use their
/// first sentence as the headline. `**bold**`, `` `code` `` and `#123` render
/// inline; the first issue reference becomes a chip that opens GitHub.
class _ChangeLine extends StatefulWidget {
  final String text;

  const _ChangeLine({required this.text});

  @override
  State<_ChangeLine> createState() => _ChangeLineState();

  // `@login` credits a contributor or an idea's source by their GitHub
  // profile; emails and paths before the @ don't count.
  static final _tokens = RegExp(
    r'\*\*(.+?)\*\*|`([^`]+)`|#(\d+)\b|(?<![\w@/.])@([A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?)',
  );
  static final _headline = RegExp(
    r'^\*\*([^*]+)\*\*\s*[—–:-]\s+(.+)$',
    dotAll: true,
  );
  static final _sentenceEnd = RegExp(r'(?<=[.!?])\s+(?=\S)');

  /// Splits "**Title** — description" so the title can lead the entry.
  @visibleForTesting
  static (String?, String) splitHeadline(String text) {
    final m = _headline.firstMatch(text.trim());
    return m == null ? (null, text) : (m.group(1)!.trim(), m.group(2)!.trim());
  }

  /// Headline + description for display: an explicit title, else the first
  /// sentence (the rest, if any, becomes the description).
  @visibleForTesting
  static (String, String) headlineAndBody(String text) {
    final (title, body) = splitHeadline(text);
    if (title != null) return (title, body);
    final t = text.trim();
    final m = _sentenceEnd.firstMatch(t);
    if (m == null) return (t, '');
    return (t.substring(0, m.start).trim(), t.substring(m.end).trim());
  }
}

class _ChangeLineState extends State<_ChangeLine> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _spans(String text, TextStyle? base, ColorScheme cs) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _ChangeLine._tokens.allMatches(text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: text.substring(last, m.start)));
      }
      if (m.group(1) != null) {
        spans.add(
          TextSpan(
            text: m.group(1),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      } else if (m.group(2) != null) {
        spans.add(
          TextSpan(
            text: m.group(2),
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: (base?.fontSize ?? 14) - 1,
              backgroundColor: cs.surfaceContainerHighest,
            ),
          ),
        );
      } else if (m.group(4) != null) {
        final login = m.group(4)!;
        final tap = TapGestureRecognizer()
          ..onTap = () {
            AppHaptics.selectionClick();
            launchUrlString(
              'https://github.com/$login',
              mode: LaunchMode.externalApplication,
            );
          };
        _recognizers.add(tap);
        spans.add(
          TextSpan(
            text: '@$login',
            recognizer: tap,
            style: TextStyle(
              color: cs.tertiary,
              fontWeight: FontWeight.w600,
              backgroundColor: cs.tertiary.withValues(alpha: 0.10),
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: '#${m.group(3)}',
            style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600),
          ),
        );
      }
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final text = widget.text;
    final (headline, body) = _ChangeLine.headlineAndBody(text);
    final firstIssue = _ChangeLine._tokens
        .allMatches(text)
        .map((m) => m.group(3))
        .whereType<String>()
        .firstOrNull;

    final headStyle = textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.3,
      color: cs.onSurface,
    );
    final bodyStyle = textTheme.bodySmall?.copyWith(
      height: 1.35,
      color: cs.onSurfaceVariant,
    );
    final hasBody = body.isNotEmpty;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(style: headStyle, children: _spans(headline, headStyle, cs)),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (hasBody)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text.rich(
              TextSpan(style: bodyStyle, children: _spans(body, bodyStyle, cs)),
            ),
          ),
      ],
    );

    // Entries are a sentence or two, so they show in full: no per-line
    // expander to open.
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 4, top: 4, bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: content),
          if (firstIssue != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: _IssueChip(number: firstIssue),
            ),
        ],
      ),
    );
  }
}

class _IssueChip extends StatelessWidget {
  final String number;

  const _IssueChip({required this.number});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
        onTap: () {
          AppHaptics.selectionClick();
          launchUrlString(
            'https://github.com/$_repo/issues/$number',
            mode: LaunchMode.externalApplication,
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(CardMetrics.pillRadius),
          ),
          child: Text(
            '#$number',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  final Color rail;
  final Color node;
  final bool filled;
  final bool isFirst;
  final bool isLast;

  _RailPainter({
    required this.rail,
    required this.node,
    required this.filled,
    required this.isFirst,
    required this.isLast,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final top = isFirst ? _nodeY : 0.0;
    final bottom = isLast ? _nodeY : size.height;
    if (bottom > top) {
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, bottom),
        Paint()
          ..color = rail
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(
      Offset(cx, _nodeY),
      10,
      Paint()..color = node.withValues(alpha: 0.18),
    );
    if (filled) {
      canvas.drawCircle(Offset(cx, _nodeY), 6, Paint()..color = node);
    } else {
      canvas.drawCircle(
        Offset(cx, _nodeY),
        5,
        Paint()
          ..color = node
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.rail != rail ||
      old.node != node ||
      old.filled != filled ||
      old.isFirst != isFirst ||
      old.isLast != isLast;
}

/// Breathing halo on the latest release's node. Only built when animations
/// are enabled.
class _PulseHalo extends StatefulWidget {
  const _PulseHalo();

  @override
  State<_PulseHalo> createState() => _PulseHaloState();
}

class _PulseHaloState extends State<_PulseHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Center(
            child: Container(
              width: 20 + 10 * t,
              height: 20 + 10 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.22 * (1 - t) + 0.04),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final VoidCallback onRetry;

  const _ErrorState({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              tr('changelogFetchFailed'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.94,
                  child: AppOutlinedButton.icon(
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: Text(tr('retry')),
                    onPressed: onRetry,
                  ),
                ),
                ScaleTouchWrapper(
                  hapticOnPressDown: true,
                  scaleDownFactor: 0.94,
                  child: AppFilledButton.tonalIcon(
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('GitHub'),
                    onPressed: () => launchUrlString(
                      releasesPageUrl,
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Boundary between releases the user hasn't installed and the ones they have.
class _YouAreHere extends StatelessWidget {
  const _YouAreHere();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 44,
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: _railWidth,
            child: CustomPaint(
              painter: _RailLinePainter(
                color: cs.outlineVariant,
                fromCenter: false,
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: _railWidth + 8),
              child: Row(
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: cs.tertiaryContainer,
                        borderRadius: BorderRadius.circular(
                          CardMetrics.pillRadius,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.my_location_rounded,
                            size: 14,
                            color: cs.onTertiaryContainer,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              tr('changelogYouAreHere'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: cs.onTertiaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(
                      indent: 8,
                      endIndent: 0,
                      thickness: 2,
                      color: cs.tertiaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hint that the visible releases are a saved copy because refreshing failed.
class _CachedHint extends StatelessWidget {
  final VoidCallback onRetry;
  const _CachedHint({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              tr('changelogCachedHint'),
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          AppIconButton(
            icon: const Icon(Icons.refresh_rounded, size: 18),
            tooltip: tr('retry'),
            visualDensity: VisualDensity.compact,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// Calm placeholder rows while the first page loads; pulses only when
/// animations are enabled.
class _TimelineSkeleton extends StatefulWidget {
  final bool animsEnabled;
  final double radius;
  const _TimelineSkeleton({required this.animsEnabled, required this.radius});

  @override
  State<_TimelineSkeleton> createState() => _TimelineSkeletonState();
}

class _TimelineSkeletonState extends State<_TimelineSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animsEnabled) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_TimelineSkeleton old) {
    super.didUpdateWidget(old);
    if (widget.animsEnabled && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.animsEnabled && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(h / 2),
      ),
    );
    return Semantics(
      label: tr('loading'),
      child: ExcludeSemantics(
        child: FadeTransition(
          opacity: Tween<double>(begin: 1, end: 0.45).animate(_c),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: 7),
                          decoration: BoxDecoration(
                            color: cs.onSurface.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: ShapeDecoration(
                              color: cs.surfaceContainerLow,
                              shape: CardMetrics.shape(
                                CardMetrics.card(widget.radius),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                bar(96, 14),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    bar(48, 22),
                                    const SizedBox(width: 6),
                                    bar(48, 22),
                                    const SizedBox(width: 6),
                                    bar(48, 22),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

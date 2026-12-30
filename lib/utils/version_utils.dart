List<String> generateStandardVersionRegExStrings() {
  var basics = [
    '[0-9]+',
    '[0-9]+\\.[0-9]+',
    '[0-9]+\\.[0-9]+\\.[0-9]+',
    '[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+',
  ];
  var prefixes = ['[vV]?', '[pP]?', 'dev-', 'stable-'];
  var preSuffixes = ['-', '\\.r', '\\.', '_'];
  var suffixes = [
    'alpha',
    'beta',
    'ose',
    '[0-9]+',
    '[pP][0-9]+',
    '[rR][cC][0-9]+',
    '[rR][0-9]+',
    '[vV][0-9]+',
    'shizukuplus',
    'fork',
    'plus',
  ];
  var finals = ['\\+[0-9]+', '[0-9]+', '-shizukuplus', '-plus', '-fork'];
  List<String> results = [];
  for (var b in basics) {
    for (var pre in prefixes) {
      results.add('$pre$b');
      for (var f in finals) {
        results.add('$pre$b$f');
        for (var p in preSuffixes) {
          results.add('$pre$b$p$f');
        }
      }
      for (var p in preSuffixes) {
        for (var s in suffixes) {
          results.add('$pre$b$s');
          results.add('$pre$b$p$s');
          for (var f in finals) {
            results.add('$pre$b$s$f');
            results.add('$pre$b$p$s$f');
          }
        }
      }
    }
  }
  return results;
}

List<String> standardVersionRegExStrings =
    generateStandardVersionRegExStrings();

/// One standard version pattern, compiled the first time it is needed.
class _StandardFormat {
  _StandardFormat(this.pattern)
    : _literals = pattern
          .split(RegExp(r'\[[^\]]*\][+?]?'))
          .map((part) => part.replaceAll(r'\', ''))
          .where((part) => part.isNotEmpty)
          .toList();

  final String pattern;

  /// Fixed text every match contains ('-', 'beta', ...). Checking it first
  /// rules out most patterns without compiling or running a regex.
  final List<String> _literals;

  late final RegExp? _strict = _compile('^$pattern\$');
  late final RegExp? _loose = _compile(pattern);

  static RegExp? _compile(String source) {
    try {
      return RegExp(source);
    } catch (_) {
      // Skip patterns that fail to compile (e.g. adjacent quantifiers from
      // certain basic+suffix+final combinations). Fixes OBTAINIUMPLUS-1.
      return null;
    }
  }

  bool matches(String shape, bool strict) {
    for (final literal in _literals) {
      if (!shape.contains(literal)) return false;
    }
    return (strict ? _strict : _loose)?.hasMatch(shape) ?? false;
  }
}

final List<_StandardFormat> _standardFormats = [
  for (final pattern in standardVersionRegExStrings.toSet())
    _StandardFormat(pattern),
];

final RegExp _digitRunRegExp = RegExp('[0-9]+');
final Map<String, Set<String>> _strictFormatCache = {};
final Map<String, Set<String>> _looseFormatCache = {};
const int _maxFormatCacheSize = 2048;

/// The shape of [version]: which digits it has doesn't matter to the standard
/// formats, only how many are in a row. No format has more than three
/// `[0-9]+` next to each other, so longer runs match exactly like three.
String _versionShape(String version) => version.replaceAllMapped(
  _digitRunRegExp,
  (m) => '000'.substring(0, (m.end - m.start).clamp(1, 3)),
);

/// The standard formats [version] matches. If not [strict], a substring match
/// is enough. The returned set is shared and can't be modified.
///
/// There are thousands of formats and this runs several times per app before
/// the first frame, so results are kept per version shape. Without that, a
/// list of 166 apps kept the screen black for several seconds on every start.
Set<String> findStandardFormatsForVersion(String version, bool strict) {
  final cache = strict ? _strictFormatCache : _looseFormatCache;
  final shape = _versionShape(version);
  final cached = cache[shape];
  if (cached != null) return cached;
  if (cache.length >= _maxFormatCacheSize) cache.clear();
  return cache[shape] = Set.unmodifiable({
    for (final format in _standardFormats)
      if (format.matches(shape, strict)) format.pattern,
  });
}

MapEntry<bool, String>? reconcileVersionDifferences(
  String templateVersion,
  String comparisonVersion, {
  bool aggressive = false,
}) {
  if (aggressive) {
    if (templateVersion == comparisonVersion) {
      return MapEntry(true, comparisonVersion);
    }
    if (normalizeVersion(templateVersion) ==
        normalizeVersion(comparisonVersion)) {
      return MapEntry(true, comparisonVersion);
    }
  }
  // Returns null if the versions don't share a common standard format
  // Returns <true, comparisonVersion> if they share a common format and are equal
  // Returns <false, templateVersion> if they share a common format but are not equal
  // templateVersion must fully match a standard format, while comparisonVersion can have a substring match
  var templateVersionFormats = findStandardFormatsForVersion(
    templateVersion,
    true,
  );
  var comparisonVersionFormats = findStandardFormatsForVersion(
    comparisonVersion,
    true,
  );
  if (comparisonVersionFormats.isEmpty) {
    comparisonVersionFormats = findStandardFormatsForVersion(
      comparisonVersion,
      false,
    );
  }
  var commonStandardFormats = templateVersionFormats.intersection(
    comparisonVersionFormats,
  );
  if (commonStandardFormats.isEmpty) {
    return null;
  }
  for (String pattern in commonStandardFormats) {
    if (doStringsMatchUnderRegEx(pattern, comparisonVersion, templateVersion)) {
      return MapEntry(true, comparisonVersion);
    }
  }
  return MapEntry(false, templateVersion);
}

final RegExp _versionOrderingTokenRegExp = RegExp('[0-9]+|[^0-9]+');

// Splits a version into numeric (int) and non-numeric (String) run tokens
// after normalization. Returns null if the string contains no number at all
// or a digit run too long to be a real version component.
List<Object>? _versionOrderingTokens(String version) {
  var v = normalizeVersion(version.trim()).toLowerCase();
  List<Object> tokens = [];
  bool hasNumber = false;
  for (var match in _versionOrderingTokenRegExp.allMatches(v)) {
    var part = match.group(0)!;
    if (part.codeUnitAt(0) >= 0x30 && part.codeUnitAt(0) <= 0x39) {
      var n = int.tryParse(part);
      if (n == null) {
        return null;
      }
      tokens.add(n);
      hasNumber = true;
    } else {
      tokens.add(part);
    }
  }
  if (!hasNumber) {
    return null;
  }
  return tokens;
}

// Drops trailing '.0' segments ('1.4.0' -> '1.4') but only down to
// [targetLength] — stripping unconditionally would turn same-length pairs
// like '1.10.0' vs '1.9.5' into a bogus structural mismatch.
void _stripTrailingZeroSegments(List<Object> tokens, int targetLength) {
  while (tokens.length > targetLength &&
      tokens.length >= 2 &&
      tokens.last == 0 &&
      tokens[tokens.length - 2] == '.') {
    tokens.removeRange(tokens.length - 2, tokens.length);
  }
}

bool _isPureDotSeparatedNumeric(List<Object> tokens) {
  for (int i = 0; i < tokens.length; i++) {
    if (i.isEven && tokens[i] is! int) return false;
    if (i.isOdd && tokens[i] != '.') return false;
  }
  return true;
}

void _padTrailingZeroSegments(List<Object> tokens, int targetLength) {
  if (!_isPureDotSeparatedNumeric(tokens)) return;
  while (tokens.length < targetLength) {
    tokens.add('.');
    tokens.add(0);
  }
}

// Best-effort semantic ordering of two version strings.
// Returns a negative number if version1 is older than version2, zero if they
// are semantically equal, a positive number if version1 is newer, or null
// when the strings don't share a comparable shape — callers must treat null
// as "unknown" and keep their pre-existing behavior.
// Deliberately conservative: numeric segments compare numerically
// ('1.4.3' < '1.4.10', '1.4.3-p36' < '1.4.3-p41') but any structural
// difference in the non-numeric parts (dates vs semver, differing suffixes,
// hashes, extra segments beyond trailing zeros) yields null so genuine
// updates for oddly-versioned apps are never suppressed.
int? compareVersionStrings(String version1, String version2) {
  var tokens1 = _versionOrderingTokens(version1);
  var tokens2 = _versionOrderingTokens(version2);
  if (tokens1 == null || tokens2 == null) {
    return null;
  }
  if (tokens1.length != tokens2.length) {
    _stripTrailingZeroSegments(tokens1, tokens2.length);
    _stripTrailingZeroSegments(tokens2, tokens1.length);
    if (tokens1.length != tokens2.length &&
        _isPureDotSeparatedNumeric(tokens1) &&
        _isPureDotSeparatedNumeric(tokens2)) {
      if (tokens1.length < tokens2.length) {
        _padTrailingZeroSegments(tokens1, tokens2.length);
      } else {
        _padTrailingZeroSegments(tokens2, tokens1.length);
      }
    }
    if (tokens1.length != tokens2.length) {
      return null;
    }
  }
  int result = 0;
  for (var i = 0; i < tokens1.length; i++) {
    var t1 = tokens1[i];
    var t2 = tokens2[i];
    if (t1 is int && t2 is int) {
      if (result == 0 && t1 != t2) {
        result = t1 < t2 ? -1 : 1;
      }
    } else if (t1 != t2) {
      // Keep scanning the whole skeleton even after a numeric difference —
      // any non-numeric mismatch means the pair is not confidently orderable
      return null;
    }
  }
  return result;
}

/// Orders two versions by their leading numeric core (`1.2.3` in
/// `v1.2.3-fdroid (45)`), for pairs [compareVersionStrings] can't order
/// because only one side carries a suffix or label. Installed version names
/// often do (`-gplay`, ` (123)`, `-arm64-v8a`) while release tags don't.
///
/// Conservative: null unless both cores have at least two dotted segments,
/// only letters (a label like `v` or `release-`) precede them, and both use
/// the same scheme (not one date-based `2024.10.5` and one `3.2.0`). Equal
/// cores return 0; the suffix still decides those, so callers treat 0 as
/// unknown ordering.
int? compareVersionCores(String version1, String version2) {
  final core1 = _leadingNumericCore(version1);
  final core2 = _leadingNumericCore(version2);
  if (core1 == null || core2 == null) return null;
  if ((core1.first >= 1000) != (core2.first >= 1000)) return null;
  final length = core1.length > core2.length ? core1.length : core2.length;
  for (var i = 0; i < length; i++) {
    final a = i < core1.length ? core1[i] : 0;
    final b = i < core2.length ? core2[i] : 0;
    if (a != b) return a < b ? -1 : 1;
  }
  return 0;
}

final _numericCorePattern = RegExp(r'\d+(?:\.\d+)+');
final _coreLabelPattern = RegExp(r'^[A-Za-z][A-Za-z _-]*$');

List<int>? _leadingNumericCore(String version) {
  final match = _numericCorePattern.firstMatch(version.trim());
  if (match == null) return null;
  final prefix = version.trim().substring(0, match.start);
  if (prefix.isNotEmpty && !_coreLabelPattern.hasMatch(prefix)) return null;
  final parts = <int>[];
  for (final segment in match.group(0)!.split('.')) {
    final n = int.tryParse(segment);
    if (n == null) return null;
    parts.add(n);
  }
  return parts;
}

String normalizeVersion(String version) {
  // Remove leading 'v' or 'p' (case-insensitive) followed by a digit
  // e.g. v1.2.3 -> 1.2.3, p100 -> 100
  var vPrefixed = RegExp(r'^[vV](?=[0-9])');
  var pPrefixed = RegExp(r'^[pP](?=[0-9])');
  return version.replaceFirst(vPrefixed, '').replaceFirst(pPrefixed, '');
}

bool doStringsMatchUnderRegEx(String pattern, String value1, String value2) {
  var r = RegExp(pattern);
  var m1 = r.firstMatch(value1);
  var m2 = r.firstMatch(value2);
  if (m1 != null && m2 != null) {
    var v1 = value1.substring(m1.start, m1.end);
    var v2 = value2.substring(m2.start, m2.end);
    if (v1 == v2) return true;
    // Try normalized matching
    return normalizeVersion(v1) == normalizeVersion(v2);
  }
  return false;
}

import 'dart:async';
import 'dart:collection';
import '../models/bilinguax_config.dart';

typedef LoadShortCacheCallback = Future<Map<String, String>?> Function();
typedef SaveShortCacheCallback = Future<void> Function(Map<String, String> entries);

/// Two-bucket LRU translation cache safe for MV3 service workers (zero DOM deps).
///
/// - **Short-phrase bucket** (`<= 6` words and `<= 48` chars): LRU up to 1,000
///   entries, persisted via optional callbacks (e.g. `chrome.storage.local`).
///   Protects frequent subtitle phrases ("Yes", "I can see", "Thank you") from
///   being evicted by bursts of unique long posts.
/// - **Long-text bucket**: in-memory LRU up to 500 entries for posts, comments,
///   and articles.
///
/// Keys are normalized (provider-scoped, collapsed whitespace, lowercased,
/// leading/trailing light punctuation stripped while preserving `?`) so
/// `"Yes."`, `"YES!"`, and `"yes"` share a single cache entry.
class TranslationCache {
  TranslationCache({
    this.shortMaxEntries = 1000,
    this.longMaxEntries = 500,
    this.shortMaxWords = 6,
    this.shortMaxChars = 48,
    this.saveDebounce = const Duration(milliseconds: 500),
    this.loadShort,
    this.saveShort,
  });

  final int shortMaxEntries;
  final int longMaxEntries;
  final int shortMaxWords;
  final int shortMaxChars;
  final Duration saveDebounce;
  final LoadShortCacheCallback? loadShort;
  final SaveShortCacheCallback? saveShort;

  static final RegExp _wsPattern = RegExp(r'\s+');
  static final RegExp _leadingTrim = RegExp(r'^[\s\-—–.,!…]+');
  static final RegExp _trailingTrim = RegExp(r'[\s.,!…]+$');

  final LinkedHashMap<String, String> _short = LinkedHashMap<String, String>();
  final LinkedHashMap<String, String> _long = LinkedHashMap<String, String>();

  Future<void>? _loadFuture;
  Timer? _saveTimer;
  bool _dirty = false;

  int get shortSize => _short.length;
  int get longSize => _long.length;
  int get totalSize => _short.length + _long.length;

  /// Normalizes a provider + target language + raw source text into a collision-safe lookup key.
  /// Keeps legacy `${provider.id}::$canonical` format for [TargetLanguage.zhTW] so
  /// existing persisted short-phrase caches remain valid across upgrades.
  /// Preserves `?` so interrogatives ("Yes?") stay distinct from statements ("Yes.").
  String normalizeKey(
    TranslateProvider provider,
    String rawText, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) {
    final collapsed = rawText.replaceAll(_wsPattern, ' ').trim().toLowerCase();
    if (collapsed.isEmpty) return '';
    final stripped = collapsed.replaceAll(_leadingTrim, '').replaceAll(_trailingTrim, '').trim();
    final canonical = stripped.isNotEmpty ? stripped : collapsed;
    if (target == TargetLanguage.zhTW) {
      return '${provider.id}::$canonical';
    }
    return '${provider.id}::${target.id}::$canonical';
  }

  /// Returns true when [rawText] belongs in the persistent short-phrase bucket.
  bool isShortPhrase(String rawText) {
    final collapsed = rawText.replaceAll(_wsPattern, ' ').trim();
    if (collapsed.isEmpty || collapsed.length > shortMaxChars) return false;
    final words = collapsed.split(' ').where((w) => w.isNotEmpty).length;
    return words <= shortMaxWords;
  }

  /// Loads persisted short-phrase entries once, without overwriting newer writes.
  Future<void> ensureLoaded() {
    if (loadShort == null) return Future<void>.value();
    return _loadFuture ??= _hydrate();
  }

  Future<void> _hydrate() async {
    try {
      final loaded = await loadShort!();
      if (loaded == null || loaded.isEmpty) return;

      // Preserve any entries already written while storage hydration was in flight.
      final freshEntries = Map<String, String>.from(_short);
      _short.clear();

      for (final entry in loaded.entries) {
        if (entry.key.isEmpty || entry.value.isEmpty) continue;
        if (!freshEntries.containsKey(entry.key)) {
          _short[entry.key] = entry.value;
        }
      }
      for (final entry in freshEntries.entries) {
        _short[entry.key] = entry.value;
      }
      _evictExcess(_short, shortMaxEntries);
    } catch (_) {
      // Storage read errors should never block translation requests.
    }
  }

  /// Looks up a translation and promotes it to MRU position on hit.
  String? get(
    TranslateProvider provider,
    String rawText, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) {
    final key = normalizeKey(provider, rawText, target: target);
    if (key.isEmpty) return null;

    final bucket = isShortPhrase(rawText) ? _short : _long;
    final value = bucket.remove(key);
    if (value != null) {
      // Re-insert at tail to maintain exact LRU recency order.
      bucket[key] = value;
      return value;
    }
    return null;
  }

  /// Stores a translation in the short-phrase or long-text LRU bucket.
  void put(
    TranslateProvider provider,
    String rawText,
    String translation, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) {
    final key = normalizeKey(provider, rawText, target: target);
    final value = translation.trim();
    if (key.isEmpty || value.isEmpty) return;

    if (isShortPhrase(rawText)) {
      _short.remove(key);
      _short[key] = value;
      _evictExcess(_short, shortMaxEntries);
      _scheduleSave();
    } else {
      _long.remove(key);
      _long[key] = value;
      _evictExcess(_long, longMaxEntries);
    }
  }

  void _evictExcess(LinkedHashMap<String, String> bucket, int maxEntries) {
    while (bucket.length > maxEntries) {
      bucket.remove(bucket.keys.first);
    }
  }

  void _scheduleSave() {
    if (saveShort == null) return;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, () {
      _saveTimer = null;
      unawaited(flush());
    });
  }

  /// Immediately persists dirty short-phrase entries.
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_dirty || saveShort == null) return;
    _dirty = false;
    try {
      await saveShort!(Map<String, String>.from(_short));
    } catch (_) {
      // Ignore transient quota/storage errors; in-memory cache stays valid.
    }
  }

  Map<String, String> exportShortEntries() => Map<String, String>.from(_short);
}

import 'dart:async';
import '../models/bilinguax_config.dart';

typedef LoadStatsCallback = Future<Map<String, Object?>?> Function();
typedef SaveStatsCallback = Future<void> Function(Map<String, Object?> data);

/// Daily usage tracker for outbound translation API requests and cache hits.
///
/// Safe for MV3 service workers (zero DOM dependencies). Resets automatically
/// when the local stats day rolls over at [rolloverHour]:00 (default 4:00 AM)
/// and persists via optional debounced callbacks (e.g. `chrome.storage.local`).
class DailyStats {
  static const int defaultRolloverHour = 4;

  DailyStats({
    this.saveDebounce = const Duration(milliseconds: 400),
    this.rolloverHour = defaultRolloverHour,
    this.load,
    this.save,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _date = formatStatsDate(_clock(), rolloverHour: rolloverHour);
  }

  final Duration saveDebounce;
  final int rolloverHour;
  final LoadStatsCallback? load;
  final SaveStatsCallback? save;
  final DateTime Function() _clock;

  String _date = '';
  int _apiRequests = 0;
  int _cacheHits = 0;
  int _shortCacheHits = 0;
  int _longCacheHits = 0;
  int _translatedItems = 0;
  int _charsSent = 0;
  int _googleRequests = 0;
  int _bingRequests = 0;
  int _mymemoryRequests = 0;
  int _errors = 0;

  Future<void>? _loadFuture;
  Timer? _saveTimer;
  bool _dirty = false;

  static String formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Returns the local stats day (`YYYY-MM-DD`) using [rolloverHour]:00 as the
  /// daily cutoff (times before [rolloverHour]:00 belong to the previous day).
  static String formatStatsDate(
    DateTime dt, {
    int rolloverHour = defaultRolloverHour,
  }) {
    final shifted = dt.hour < rolloverHour
        ? DateTime(dt.year, dt.month, dt.day - 1)
        : DateTime(dt.year, dt.month, dt.day);
    return formatDate(shifted);
  }

  static int _readInt(Map<Object?, Object?> map, String key) {
    final val = map[key];
    if (val is int) return val < 0 ? 0 : val;
    if (val is num) return val < 0 ? 0 : val.toInt();
    return 0;
  }

  void _rolloverIfNeeded() {
    final today = formatStatsDate(_clock(), rolloverHour: rolloverHour);
    if (_date == today) return;
    _date = today;
    _apiRequests = 0;
    _cacheHits = 0;
    _shortCacheHits = 0;
    _longCacheHits = 0;
    _translatedItems = 0;
    _charsSent = 0;
    _googleRequests = 0;
    _bingRequests = 0;
    _mymemoryRequests = 0;
    _errors = 0;
  }

  String get date {
    _rolloverIfNeeded();
    return _date;
  }

  int get apiRequests {
    _rolloverIfNeeded();
    return _apiRequests;
  }

  int get cacheHits {
    _rolloverIfNeeded();
    return _cacheHits;
  }

  int get shortCacheHits {
    _rolloverIfNeeded();
    return _shortCacheHits;
  }

  int get longCacheHits {
    _rolloverIfNeeded();
    return _longCacheHits;
  }

  int get translatedItems {
    _rolloverIfNeeded();
    return _translatedItems;
  }

  int get charsSent {
    _rolloverIfNeeded();
    return _charsSent;
  }

  int get googleRequests {
    _rolloverIfNeeded();
    return _googleRequests;
  }

  int get bingRequests {
    _rolloverIfNeeded();
    return _bingRequests;
  }

  int get mymemoryRequests {
    _rolloverIfNeeded();
    return _mymemoryRequests;
  }

  int get errors {
    _rolloverIfNeeded();
    return _errors;
  }

  int get totalLookups => cacheHits + translatedItems;

  int get hitRatePercent {
    final total = totalLookups;
    if (total == 0) return 0;
    return ((_cacheHits * 100) / total).round().clamp(0, 100);
  }

  Future<void> ensureLoaded() {
    if (load == null) return Future<void>.value();
    return _loadFuture ??= _hydrate();
  }

  Future<void> _hydrate() async {
    try {
      final stored = await load!();
      if (stored == null) return;
      _rolloverIfNeeded();
      final storedDate = stored['date'];
      if (storedDate != _date) return;

      // Merge by adding stored counts to any counters recorded while loading.
      _apiRequests += _readInt(stored, 'apiRequests');
      _cacheHits += _readInt(stored, 'cacheHits');
      _shortCacheHits += _readInt(stored, 'shortCacheHits');
      _longCacheHits += _readInt(stored, 'longCacheHits');
      _translatedItems += _readInt(stored, 'translatedItems');
      _charsSent += _readInt(stored, 'charsSent');
      _googleRequests += _readInt(stored, 'googleRequests');
      _bingRequests += _readInt(stored, 'bingRequests');
      _mymemoryRequests += _readInt(stored, 'mymemoryRequests');
      _errors += _readInt(stored, 'errors');
    } catch (_) {
      // Never block translation requests if stats storage fails.
    }
  }

  void recordBatch({
    required TranslateProvider provider,
    required int apiCalls,
    required int translatedItems,
    required int charsSent,
    required int shortCacheHits,
    required int longCacheHits,
  }) {
    _rolloverIfNeeded();
    final addedHits = shortCacheHits + longCacheHits;
    if (apiCalls == 0 && translatedItems == 0 && addedHits == 0) return;

    _apiRequests += apiCalls;
    _translatedItems += translatedItems;
    _charsSent += charsSent;
    _shortCacheHits += shortCacheHits;
    _longCacheHits += longCacheHits;
    _cacheHits += addedHits;
    switch (provider) {
      case TranslateProvider.bing:
        _bingRequests += apiCalls;
      case TranslateProvider.mymemory:
        _mymemoryRequests += apiCalls;
      case TranslateProvider.google:
        _googleRequests += apiCalls;
    }
    _scheduleSave();
  }

  void recordError() {
    _rolloverIfNeeded();
    _errors += 1;
    _scheduleSave();
  }

  Future<void> resetToday() async {
    await ensureLoaded();
    _date = formatStatsDate(_clock(), rolloverHour: rolloverHour);
    _apiRequests = 0;
    _cacheHits = 0;
    _shortCacheHits = 0;
    _longCacheHits = 0;
    _translatedItems = 0;
    _charsSent = 0;
    _googleRequests = 0;
    _bingRequests = 0;
    _mymemoryRequests = 0;
    _errors = 0;
    _dirty = true;
    await flush();
  }

  Map<String, Object> snapshotMap() {
    _rolloverIfNeeded();
    return {
      'date': _date,
      'apiRequests': _apiRequests,
      'cacheHits': _cacheHits,
      'shortCacheHits': _shortCacheHits,
      'longCacheHits': _longCacheHits,
      'translatedItems': _translatedItems,
      'charsSent': _charsSent,
      'googleRequests': _googleRequests,
      'bingRequests': _bingRequests,
      'mymemoryRequests': _mymemoryRequests,
      'errors': _errors,
      'totalLookups': totalLookups,
      'hitRatePercent': hitRatePercent,
    };
  }

  void _scheduleSave() {
    if (save == null) return;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, () {
      _saveTimer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_dirty || save == null) return;
    _dirty = false;
    try {
      await save!(snapshotMap());
    } catch (_) {
      // Ignore transient storage errors.
    }
  }
}

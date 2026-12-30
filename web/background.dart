import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/core/chrome_api.dart';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/services/daily_stats.dart';
import 'package:bilinguax/services/translation_cache.dart';
import 'package:bilinguax/services/translator.dart';

const String _shortCacheStorageKey = 'bilinguax_short_cache_v1';
const String _dailyStatsStorageKey = 'bilinguax_daily_stats_v1';
const int _maxBatchChars = 4500;

final TranslationCache _cache = TranslationCache(
  shortMaxEntries: 1000,
  longMaxEntries: 500,
  loadShort: _loadShortCache,
  saveShort: _saveShortCache,
);

final DailyStats _stats = DailyStats(
  load: _loadDailyStats,
  save: _saveDailyStats,
);

final Map<TranslateProvider, TranslatorService> _translators =
    <TranslateProvider, TranslatorService>{};

/// Deduplicates concurrent uncached requests for identical `(provider, target, text)`
/// across overlapping scans, tabs, or caption prefetches.
final Map<String, Future<String?>> _inFlightByKey = <String, Future<String?>>{};

Future<Map<String, String>?> _loadShortCache() async {
  final raw = await ChromeApi.localStorageGet([_shortCacheStorageKey]);
  if (raw == null) return null;
  final bucket = raw[_shortCacheStorageKey];
  if (bucket is! Map) return null;

  final out = <String, String>{};
  for (final entry in bucket.entries) {
    final k = entry.key;
    final v = entry.value;
    if (k is String && v is String && k.isNotEmpty && v.isNotEmpty) {
      out[k] = v;
    }
  }
  return out;
}

Future<void> _saveShortCache(Map<String, String> entries) async {
  await ChromeApi.localStorageSet({_shortCacheStorageKey: entries});
}

Future<Map<String, Object?>?> _loadDailyStats() async {
  final raw = await ChromeApi.localStorageGet([_dailyStatsStorageKey]);
  if (raw == null) return null;
  final stored = raw[_dailyStatsStorageKey];
  if (stored is! Map) return null;

  final out = <String, Object?>{};
  for (final entry in stored.entries) {
    if (entry.key is String) {
      out[entry.key as String] = entry.value;
    }
  }
  return out;
}

Future<void> _saveDailyStats(Map<String, Object?> data) async {
  await ChromeApi.localStorageSet({_dailyStatsStorageKey: data});
}

Map<String, Object> _statsResponsePayload() {
  return {
    'ok': true,
    'stats': _stats.snapshotMap(),
    'shortCacheSize': _cache.shortSize,
    'shortCacheMax': _cache.shortMaxEntries,
    'longCacheSize': _cache.longSize,
    'longCacheMax': _cache.longMaxEntries,
  };
}

TranslatorService _getTranslator(TranslateProvider provider) {
  return _translators.putIfAbsent(provider, () => createTranslator(provider));
}

Future<Map<String, Object?>> _handleBatch(
  List<String> rawTexts,
  TranslateProvider provider,
  TargetLanguage target,
) async {
  final watch = Stopwatch()..start();
  await _cache.ensureLoaded();
  await _stats.ensureLoaded();

  final results = List<String?>.filled(rawTexts.length, null);
  final uncachedUnique = <String>[];
  final uncachedKeys = <String>[];
  final uncachedKeySet = <String>{};
  final awaitingInFlight = <String, Future<String?>>{};
  var shortCacheHits = 0;
  var longCacheHits = 0;

  for (var i = 0; i < rawTexts.length; i++) {
    final text = rawTexts[i].trim();
    if (text.isEmpty) continue;
    final cached = _cache.get(provider, text, target: target);
    if (cached != null) {
      results[i] = cached;
      if (_cache.isShortPhrase(text)) {
        shortCacheHits += 1;
      } else {
        longCacheHits += 1;
      }
      continue;
    }

    final normKey = _cache.normalizeKey(provider, text, target: target);
    if (normKey.isEmpty) continue;

    final inflight = _inFlightByKey[normKey];
    if (inflight != null) {
      awaitingInFlight[normKey] = inflight;
    } else if (uncachedKeySet.add(normKey)) {
      uncachedUnique.add(text);
      uncachedKeys.add(normKey);
    }
  }

  final maxItems = provider == TranslateProvider.mymemory
      ? 9
      : (provider == TranslateProvider.bing ? 25 : 30);
  final chunks = chunkTextsForBatch(
    uncachedUnique,
    maxItems: maxItems,
    maxChars: _maxBatchChars,
  );

  // Register completers for all newly dispatched keys so concurrent callers join them.
  final keyCompleters = <String, Completer<String?>>{};
  for (final key in uncachedKeys) {
    final completer = Completer<String?>();
    keyCompleters[key] = completer;
    _inFlightByKey[key] = completer.future;
  }

  final translator = _getTranslator(provider);
  var apiCalls = 0;
  var charsSent = 0;
  var translatedCount = 0;
  String? partialError;
  final echoedResults = <String, String>{};

  try {
    for (final chunk in chunks) {
      apiCalls += provider == TranslateProvider.mymemory ? chunk.length : 1;
      for (final item in chunk) {
        charsSent += item.length;
      }
      try {
        final translatedChunk = await translator.translateBatch(chunk, target: target);
        for (var j = 0; j < chunk.length; j++) {
          final sourceText = chunk[j];
          final translatedText = translatedChunk[j];
          final normKey = _cache.normalizeKey(provider, sourceText, target: target);
          if (isUntranslatedEcho(sourceText, translatedText, target)) {
            BilinguaXLogger.warn(
              'background',
              'Skipped caching untranslated echo [${provider.id}:${target.id}]: '
                  '"${BilinguaXLogger.snippet(sourceText)}"',
            );
            echoedResults[normKey] = translatedText;
            final c = keyCompleters.remove(normKey);
            if (c != null && !c.isCompleted) c.complete(null);
          } else {
            _cache.put(provider, sourceText, translatedText, target: target);
            translatedCount += 1;
            final c = keyCompleters.remove(normKey);
            if (c != null && !c.isCompleted) c.complete(translatedText);
          }
        }
      } catch (err) {
        _stats.recordError();
        partialError ??= err.toString();
        BilinguaXLogger.error(
          'background',
          'Chunk failed [${provider.id}:${target.id}] (${chunk.length} item(s))',
          err,
        );
        for (final sourceText in chunk) {
          final normKey = _cache.normalizeKey(provider, sourceText, target: target);
          final c = keyCompleters.remove(normKey);
          if (c != null && !c.isCompleted) c.complete(null);
        }
      }
    }
  } finally {
    for (final entry in keyCompleters.entries) {
      if (!entry.value.isCompleted) {
        entry.value.complete(null);
      }
    }
    for (final key in uncachedKeys) {
      _inFlightByKey.remove(key);
    }
  }

  // Wait for any keys that were already being translated by another concurrent batch.
  final joinedResults = <String, String?>{};
  if (awaitingInFlight.isNotEmpty) {
    final entries = awaitingInFlight.entries.toList();
    final resolved = await Future.wait(entries.map((e) => e.value));
    for (var i = 0; i < entries.length; i++) {
      joinedResults[entries[i].key] = resolved[i];
    }
  }

  var resolvedCount = 0;
  for (var i = 0; i < rawTexts.length; i++) {
    if (results[i] != null) {
      resolvedCount += 1;
      continue;
    }
    final text = rawTexts[i].trim();
    if (text.isEmpty) continue;
    final cached = _cache.get(provider, text, target: target);
    if (cached != null) {
      results[i] = cached;
      resolvedCount += 1;
    } else {
      final normKey = _cache.normalizeKey(provider, text, target: target);
      if (echoedResults.containsKey(normKey)) {
        results[i] = null;
      } else if (joinedResults.containsKey(normKey)) {
        results[i] = joinedResults[normKey];
        if (results[i] != null) resolvedCount += 1;
      }
    }
  }

  final cachedCount = shortCacheHits + longCacheHits;
  _stats.recordBatch(
    provider: provider,
    apiCalls: apiCalls,
    translatedItems: translatedCount,
    charsSent: charsSent,
    shortCacheHits: shortCacheHits,
    longCacheHits: longCacheHits,
  );

  watch.stop();
  BilinguaXLogger.info(
    'background',
    'BATCH [${provider.id}:${target.id}] requested=${rawTexts.length} resolved=$resolvedCount '
        'cached=$cachedCount (short=$shortCacheHits long=$longCacheHits) '
        'uniqueMiss=${uncachedUnique.length} joined=${awaitingInFlight.length} '
        'apiCalls=$apiCalls chars=$charsSent in ${watch.elapsedMilliseconds}ms '
        '(cache: short=${_cache.shortSize}/${_cache.shortMaxEntries} '
        'long=${_cache.longSize}/${_cache.longMaxEntries}; '
        'today: api=${_stats.apiRequests} hit=${_stats.hitRatePercent}%)',
  );

  // If every single uncached chunk failed and nothing resolved, surface as failure.
  if (resolvedCount == 0 && partialError != null) {
    return {
      'ok': false,
      'error': partialError,
    };
  }

  return {
    'ok': true,
    'translations': results,
    'cachedCount': cachedCount,
    'apiCalls': apiCalls,
    if (partialError != null) 'error': partialError,
  };
}

void main() {
  ChromeApi.addRuntimeMessageListener((message, _sender, sendResponse) {
    final map = (message as JSObject?)?.dartify();
    if (map is! Map) return false.toJS;

    if (map['enableLogging'] is bool) {
      BilinguaXLogger.enabled = map['enableLogging'] as bool;
    }

    final action = map['action'];
    if (action == 'setLogging') {
      BilinguaXLogger.info('background', 'Diagnostic logging updated: ${BilinguaXLogger.enabled}');
      sendResponse.callAsFunction(null, {'ok': true}.jsify());
      return false.toJS;
    }

    if (action == 'getDailyStats') {
      Future.wait([_cache.ensureLoaded(), _stats.ensureLoaded()]).then((_) {
        sendResponse.callAsFunction(null, _statsResponsePayload().jsify());
      }).catchError((Object err) {
        sendResponse.callAsFunction(null, {'ok': false, 'error': err.toString()}.jsify());
      });
      return true.toJS;
    }

    if (action == 'resetDailyStats') {
      _stats.resetToday().then((_) {
        sendResponse.callAsFunction(null, _statsResponsePayload().jsify());
      }).catchError((Object err) {
        sendResponse.callAsFunction(null, {'ok': false, 'error': err.toString()}.jsify());
      });
      return true.toJS;
    }

    if (action == 'translateBatch') {
      final rawList = map['texts'];
      final provider = TranslateProvider.fromId(map['provider'] as String?);
      final target = TargetLanguage.fromId(map['targetLanguage'] as String?);
      if (rawList is! List || rawList.isEmpty) {
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translations': <String>[], 'cachedCount': 0, 'apiCalls': 0}.jsify(),
        );
        return false.toJS;
      }

      final texts = rawList.map((item) => (item as Object?)?.toString() ?? '').toList();
      _handleBatch(texts, provider, target).then((payload) {
        sendResponse.callAsFunction(null, payload.jsify());
      }).catchError((Object err) {
        _stats.recordError();
        BilinguaXLogger.error('background', 'BATCH FAILED [${provider.id}:${target.id}]', err);
        sendResponse.callAsFunction(
          null,
          {'ok': false, 'error': err.toString()}.jsify(),
        );
      });
      return true.toJS;
    }

    if (action != 'translate') return false.toJS;

    final text = (map['text'] as String? ?? '').trim();
    final provider = TranslateProvider.fromId(map['provider'] as String?);
    final target = TargetLanguage.fromId(map['targetLanguage'] as String?);
    if (text.isEmpty) {
      BilinguaXLogger.warn('background', 'Received empty translate text');
      sendResponse.callAsFunction(null, {'ok': false, 'error': 'Empty text'}.jsify());
      return false.toJS;
    }

    _handleBatch([text], provider, target).then((payload) {
      if (payload['ok'] != true) {
        sendResponse.callAsFunction(
          null,
          {'ok': false, 'error': payload['error'] ?? 'Translation failed'}.jsify(),
        );
        return;
      }
      final list = payload['translations'] as List<String?>;
      final translated = list.isNotEmpty ? list.first : null;
      if (translated == null || translated.isEmpty) {
        sendResponse.callAsFunction(null, {'ok': false, 'error': 'Empty translation'}.jsify());
        return;
      }
      sendResponse.callAsFunction(
        null,
        {
          'ok': true,
          'translatedText': translated,
          'cached': (payload['cachedCount'] as int) > 0,
        }.jsify(),
      );
    }).catchError((Object err) {
      _stats.recordError();
      BilinguaXLogger.error('background', 'FAILED [${provider.id}]', err);
      sendResponse.callAsFunction(
        null,
        {'ok': false, 'error': err.toString()}.jsify(),
      );
    });

    return true.toJS;
  });
}

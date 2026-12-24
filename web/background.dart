import 'dart:js_interop';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/services/daily_stats.dart';
import 'package:bilinguax/services/translation_cache.dart';
import 'package:bilinguax/services/translator.dart';

@JS('chrome.runtime.onMessage.addListener')
external void _onMessageAddListener(JSFunction listener);

@JS('chrome.storage.local.get')
external JSPromise<JSObject?> _localStorageGet(JSAny? keys);

@JS('chrome.storage.local.set')
external JSPromise<JSAny?> _localStorageSet(JSAny? items);

const String _shortCacheStorageKey = 'bilinguax_short_cache_v1';
const String _dailyStatsStorageKey = 'bilinguax_daily_stats_v1';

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

Future<Map<String, String>?> _loadShortCache() async {
  final res = await _localStorageGet([_shortCacheStorageKey].jsify()).toDart;
  final raw = res?.dartify();
  if (raw is! Map) return null;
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
  await _localStorageSet({_shortCacheStorageKey: entries}.jsify()).toDart;
}

Future<Map<String, Object?>?> _loadDailyStats() async {
  final res = await _localStorageGet([_dailyStatsStorageKey].jsify()).toDart;
  final raw = res?.dartify();
  if (raw is! Map) return null;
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
  await _localStorageSet({_dailyStatsStorageKey: data}.jsify()).toDart;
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

Future<Map<String, Object>> _handleBatch(
  List<String> rawTexts,
  TranslateProvider provider,
  TargetLanguage target,
) async {
  final watch = Stopwatch()..start();
  await _cache.ensureLoaded();
  await _stats.ensureLoaded();

  final results = List<String?>.filled(rawTexts.length, null);
  final uncachedUnique = <String>[];
  final uncachedNormalizedKeys = <String>{};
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
    } else {
      final normKey = _cache.normalizeKey(provider, text, target: target);
      if (normKey.isNotEmpty && uncachedNormalizedKeys.add(normKey)) {
        uncachedUnique.add(text);
      }
    }
  }

  final maxItems = provider == TranslateProvider.mymemory
      ? 9
      : (provider == TranslateProvider.bing ? 25 : 30);
  final maxChars = provider == TranslateProvider.bing ? 4500 : 4500;
  final chunks = chunkTextsForBatch(
    uncachedUnique,
    maxItems: maxItems,
    maxChars: maxChars,
  );

  final translator = _getTranslator(provider);
  var apiCalls = 0;
  var charsSent = 0;

  final echoedResults = <String, String>{};
  for (final chunk in chunks) {
    apiCalls += provider == TranslateProvider.mymemory ? chunk.length : 1;
    for (final item in chunk) {
      charsSent += item.length;
    }
    final translatedChunk = await translator.translateBatch(chunk, target: target);
    for (var j = 0; j < chunk.length; j++) {
      final sourceText = chunk[j];
      final translatedText = translatedChunk[j];
      if (isUntranslatedEcho(sourceText, translatedText, target)) {
        BilinguaXLogger.warn(
          'background',
          'Skipped caching untranslated echo [${provider.id}:${target.id}]: "${BilinguaXLogger.snippet(sourceText)}"',
        );
        echoedResults[_cache.normalizeKey(provider, sourceText, target: target)] =
            translatedText;
      } else {
        _cache.put(provider, sourceText, translatedText, target: target);
      }
    }
  }

  for (var i = 0; i < rawTexts.length; i++) {
    if (results[i] != null) continue;
    final text = rawTexts[i].trim();
    if (text.isEmpty) continue;
    final cached = _cache.get(provider, text, target: target);
    if (cached != null) {
      results[i] = cached;
    } else {
      final normKey = _cache.normalizeKey(provider, text, target: target);
      if (echoedResults.containsKey(normKey)) {
        results[i] = null;
      }
    }
  }

  final cachedCount = shortCacheHits + longCacheHits;
  _stats.recordBatch(
    provider: provider,
    apiCalls: apiCalls,
    translatedItems: uncachedUnique.length,
    charsSent: charsSent,
    shortCacheHits: shortCacheHits,
    longCacheHits: longCacheHits,
  );

  watch.stop();
  BilinguaXLogger.info(
    'background',
    'BATCH [${provider.id}:${target.id}] requested=${rawTexts.length} cached=$cachedCount '
        '(short=$shortCacheHits long=$longCacheHits) '
        'uniqueMiss=${uncachedUnique.length} apiCalls=$apiCalls chars=$charsSent '
        'in ${watch.elapsedMilliseconds}ms '
        '(cache: short=${_cache.shortSize}/${_cache.shortMaxEntries} '
        'long=${_cache.longSize}/${_cache.longMaxEntries}; '
        'today: api=${_stats.apiRequests} hit=${_stats.hitRatePercent}%)',
  );

  return {
    'ok': true,
    'translations': results,
    'cachedCount': cachedCount,
    'apiCalls': apiCalls,
  };
}

void main() {
  _onMessageAddListener(
    ((JSAny? message, JSAny? _sender, JSFunction sendResponse) {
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

      // Return true to keep Chrome's async response channel open.
      return true.toJS;
    }).toJS,
  );
}

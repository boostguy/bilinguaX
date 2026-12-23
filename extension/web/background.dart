import 'dart:js_interop';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/services/translator.dart';

@JS('chrome.runtime.onMessage.addListener')
external void _onMessageAddListener(JSFunction listener);

final Map<String, String> _cache = <String, String>{};
final Map<TranslateProvider, TranslatorService> _translators =
    <TranslateProvider, TranslatorService>{};
const int _maxCacheEntries = 400;

TranslatorService _getTranslator(TranslateProvider provider) {
  return _translators.putIfAbsent(provider, () => createTranslator(provider));
}

void _putCache(String key, String value) {
  if (_cache.length >= _maxCacheEntries) {
    _cache.remove(_cache.keys.first);
  }
  _cache[key] = value;
}

Future<Map<String, Object>> _handleBatch(
  List<String> rawTexts,
  TranslateProvider provider,
) async {
  final watch = Stopwatch()..start();
  final results = List<String?>.filled(rawTexts.length, null);
  final uncachedUnique = <String>[];
  final uncachedSet = <String>{};
  var cachedCount = 0;

  for (var i = 0; i < rawTexts.length; i++) {
    final text = rawTexts[i].trim();
    if (text.isEmpty) continue;
    final key = '${provider.id}::$text';
    final cached = _cache[key];
    if (cached != null) {
      results[i] = cached;
      cachedCount += 1;
    } else if (uncachedSet.add(text)) {
      uncachedUnique.add(text);
    }
  }

  final maxItems = provider == TranslateProvider.bing ? 40 : 30;
  final maxChars = provider == TranslateProvider.bing ? 9000 : 4500;
  final chunks = chunkTextsForBatch(
    uncachedUnique,
    maxItems: maxItems,
    maxChars: maxChars,
  );

  final translator = _getTranslator(provider);
  var apiCalls = 0;

  for (final chunk in chunks) {
    apiCalls += 1;
    final translatedChunk = await translator.translateBatchToTraditionalChinese(chunk);
    for (var j = 0; j < chunk.length; j++) {
      _putCache('${provider.id}::${chunk[j]}', translatedChunk[j]);
    }
  }

  for (var i = 0; i < rawTexts.length; i++) {
    if (results[i] != null) continue;
    final text = rawTexts[i].trim();
    if (text.isEmpty) continue;
    results[i] = _cache['${provider.id}::$text'];
  }

  watch.stop();
  BilinguaXLogger.info(
    'background',
    'BATCH [${provider.id}] requested=${rawTexts.length} cached=$cachedCount '
        'uniqueMiss=${uncachedUnique.length} apiCalls=$apiCalls '
        'in ${watch.elapsedMilliseconds}ms (cache=${_cache.length}/$_maxCacheEntries)',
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

      if (action == 'translateBatch') {
        final rawList = map['texts'];
        final provider = TranslateProvider.fromId(map['provider'] as String?);
        if (rawList is! List || rawList.isEmpty) {
          sendResponse.callAsFunction(
            null,
            {'ok': true, 'translations': <String>[], 'cachedCount': 0, 'apiCalls': 0}.jsify(),
          );
          return false.toJS;
        }

        final texts = rawList.map((item) => (item as Object?)?.toString() ?? '').toList();
        _handleBatch(texts, provider).then((payload) {
          sendResponse.callAsFunction(null, payload.jsify());
        }).catchError((Object err) {
          BilinguaXLogger.error('background', 'BATCH FAILED [${provider.id}]', err);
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
      if (text.isEmpty) {
        BilinguaXLogger.warn('background', 'Received empty translate text');
        sendResponse.callAsFunction(null, {'ok': false, 'error': 'Empty text'}.jsify());
        return false.toJS;
      }

      _handleBatch([text], provider).then((payload) {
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

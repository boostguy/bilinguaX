import 'dart:js_interop';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/services/translator.dart';

@JS('chrome.runtime.onMessage.addListener')
external void _onMessageAddListener(JSFunction listener);

final Map<String, String> _cache = <String, String>{};
const int _maxCacheEntries = 400;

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

      if (action != 'translate') return false.toJS;

      final text = (map['text'] as String? ?? '').trim();
      final provider = TranslateProvider.fromId(map['provider'] as String?);
      if (text.isEmpty) {
        BilinguaXLogger.warn('background', 'Received empty translate text');
        sendResponse.callAsFunction(null, {'ok': false, 'error': 'Empty text'}.jsify());
        return false.toJS;
      }

      final cacheKey = '${provider.id}::$text';
      final cached = _cache[cacheKey];
      if (cached != null) {
        BilinguaXLogger.info(
          'background',
          'Cache HIT [${provider.id}] (${_cache.length}/$_maxCacheEntries): "${BilinguaXLogger.snippet(text)}"',
        );
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translatedText': cached, 'cached': true}.jsify(),
        );
        return false.toJS;
      }

      BilinguaXLogger.info(
        'background',
        'Cache MISS [${provider.id}]; dispatching API call for "${BilinguaXLogger.snippet(text)}"',
      );
      final watch = Stopwatch()..start();

      createTranslator(provider).translateToTraditionalChinese(text).then((translated) {
        watch.stop();
        if (_cache.length >= _maxCacheEntries) {
          _cache.remove(_cache.keys.first);
        }
        _cache[cacheKey] = translated;
        BilinguaXLogger.info(
          'background',
          'OK [${provider.id}] in ${watch.elapsedMilliseconds}ms (cache=${_cache.length})',
        );
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translatedText': translated, 'cached': false}.jsify(),
        );
      }).catchError((Object err) {
        watch.stop();
        BilinguaXLogger.error(
          'background',
          'FAILED [${provider.id}] after ${watch.elapsedMilliseconds}ms',
          err,
        );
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

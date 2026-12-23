import 'dart:js_interop';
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

      final action = map['action'];
      if (action != 'translate') return false.toJS;

      final text = (map['text'] as String? ?? '').trim();
      final provider = TranslateProvider.fromId(map['provider'] as String?);
      if (text.isEmpty) {
        sendResponse.callAsFunction(null, {'ok': false, 'error': 'Empty text'}.jsify());
        return false.toJS;
      }

      final cacheKey = '${provider.id}::$text';
      final cached = _cache[cacheKey];
      if (cached != null) {
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translatedText': cached, 'cached': true}.jsify(),
        );
        return false.toJS;
      }

      createTranslator(provider).translateToTraditionalChinese(text).then((translated) {
        if (_cache.length >= _maxCacheEntries) {
          _cache.remove(_cache.keys.first);
        }
        _cache[cacheKey] = translated;
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translatedText': translated, 'cached': false}.jsify(),
        );
      }).catchError((Object err) {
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

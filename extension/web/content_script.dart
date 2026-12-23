import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/core/dom_filter.dart';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/observers/mutation_watcher.dart';
import 'package:web/web.dart' as web;

@JS('chrome.runtime.sendMessage')
external JSPromise<JSAny?> _sendMessage(JSAny? payload);

@JS('chrome.storage.sync.get')
external JSPromise<JSObject?> _storageGet(JSAny? defaults);

@JS('chrome.runtime.onMessage.addListener')
external void _onMessage(JSFunction listener);

BilinguaXConfig _config = const BilinguaXConfig();
late final MutationWatcher _watcher;
bool _isScanning = false;
bool _isTranslated = false;

Future<BilinguaXConfig> _loadConfig() async {
  try {
    final result = await _storageGet(const BilinguaXConfig().toMap().jsify()).toDart;
    final raw = result?.dartify();
    if (raw is Map) {
      return BilinguaXConfig.fromMap(raw);
    }
  } catch (err) {
    BilinguaXLogger.warn('content', 'Storage unavailable, using defaults: $err');
  }
  return const BilinguaXConfig();
}

Future<String?> _requestTranslation(String text, TranslateProvider provider) async {
  try {
    final res = await _sendMessage({
      'action': 'translate',
      'text': text,
      'provider': provider.id,
      'enableLogging': _config.enableLogging,
    }.jsify()).toDart;
    final map = res?.dartify();
    if (map is Map && map['ok'] == true && map['translatedText'] is String) {
      final cached = map['cached'] == true ? ' (cache)' : '';
      BilinguaXLogger.info(
        'content',
        'Translated$cached [${provider.id}]: "${BilinguaXLogger.snippet(text)}" -> "${BilinguaXLogger.snippet(map['translatedText'] as String)}"',
      );
      return map['translatedText'] as String;
    }
    BilinguaXLogger.warn(
      'content',
      'Translation response failed [${provider.id}]: $map',
    );
  } catch (err) {
    BilinguaXLogger.error('content', 'sendMessage(translate) threw an error', err);
    return null;
  }
  return null;
}

void _appendTranslation(web.Element source, String translatedText) {
  if (source.querySelector('.${DomFilter.translationClass}') != null) return;

  final tag = _config.appendTag.tagName;
  final node = web.document.createElement(tag)
    ..className = DomFilter.translationClass
    ..textContent = translatedText;

  if (node is web.HTMLElement) {
    node.setAttribute('lang', 'zh-Hant');
    node.setAttribute('data-bilinguax-provider', _config.provider.id);
    node.style.opacity = _config.translationOpacity.toStringAsFixed(2);
    node.style.fontSize = '${(_config.translationFontScale * 100).round()}%';
  }

  // Never replace the original English words; append cleanly directly beneath.
  if (DomFilter.isSubtitleNode(source)) {
    node.classList.add('bilinguax-subtitle');
    source.parentElement?.appendChild(node);
  } else {
    source.insertAdjacentElement('afterend', node);
  }
}

int _countInjectedNodes() {
  return web.document.querySelectorAll('.${DomFilter.translationClass}').length;
}

int _clearInjectedNodes() {
  final injected = web.document.querySelectorAll('.${DomFilter.translationClass}');
  final clearedCount = injected.length;
  for (var i = injected.length - 1; i >= 0; i--) {
    injected.item(i)?.parentNode?.removeChild(injected.item(i)!);
  }
  final processed = web.document.querySelectorAll('[${DomFilter.processedAttr}]');
  for (var i = 0; i < processed.length; i++) {
    final el = processed.item(i);
    if (el is web.Element) {
      el.removeAttribute(DomFilter.processedAttr);
    }
  }
  _isTranslated = false;
  BilinguaXLogger.info('content', 'Show Origin: cleared $clearedCount injected node(s).');
  return clearedCount;
}

Future<int> _scanPage({String trigger = 'auto'}) async {
  if (_isScanning || !_config.enabled) {
    BilinguaXLogger.info(
      'content',
      'Skip scan ($trigger): scanning=$_isScanning enabled=${_config.enabled}',
    );
    return _countInjectedNodes();
  }
  _isScanning = true;
  final watch = Stopwatch()..start();
  var translatedNow = 0;
  var skipped = 0;
  var failed = 0;

  try {
    final hostname = web.window.location.hostname;
    final site = DomFilter.detectSite(hostname);
    final candidates = DomFilter.queryCandidates(web.document, site, _config);

    BilinguaXLogger.info(
      'content',
      'Scan start ($trigger) host=$hostname site=${site.name} provider=${_config.provider.id} '
          'tag=<${_config.appendTag.tagName}> minWords=${_config.minWords} candidates=${candidates.length}',
    );

    for (final element in candidates) {
      final verdict = DomFilter.evaluate(element, _config);
      final rawText = (element.textContent ?? '').trim();

      if (!verdict.shouldTranslate) {
        skipped += 1;
        BilinguaXLogger.info(
          'filter',
          'SKIP <${element.tagName.toLowerCase()}> (${verdict.wordCount}w) reason="${verdict.reason}" '
              'text="${BilinguaXLogger.snippet(rawText)}"',
        );
        continue;
      }

      BilinguaXLogger.info(
        'filter',
        'MATCH <${element.tagName.toLowerCase()}> (${verdict.wordCount}w) text="${BilinguaXLogger.snippet(rawText)}"',
      );
      element.setAttribute(DomFilter.processedAttr, 'true');

      final translated = await _requestTranslation(rawText, _config.provider);
      if (translated != null && translated.isNotEmpty) {
        _appendTranslation(element, translated);
        translatedNow += 1;
      } else {
        failed += 1;
        element.removeAttribute(DomFilter.processedAttr);
      }
    }

    final totalInjected = _countInjectedNodes();
    _isTranslated = totalInjected > 0;
    watch.stop();

    BilinguaXLogger.info(
      'content',
      'Scan done ($trigger) in ${watch.elapsedMilliseconds}ms: '
          'added=$translatedNow failed=$failed skipped=$skipped totalInjected=$totalInjected',
    );
    return totalInjected;
  } finally {
    _isScanning = false;
  }
}

Future<void> main() async {
  _config = await _loadConfig();
  BilinguaXLogger.enabled = _config.enableLogging;
  BilinguaXLogger.info(
    'content',
    'Loaded config: enabled=${_config.enabled} provider=${_config.provider.id} '
        'tag=<${_config.appendTag.tagName}> minWords=${_config.minWords} logging=${_config.enableLogging}',
  );

  _watcher = MutationWatcher(
    onMutation: () {
      if (!_config.enabled) return;
      BilinguaXLogger.info('observer', 'DOM mutation detected; triggering rescan');
      unawaited(_scanPage(trigger: 'mutation'));
    },
  );

  _onMessage(
    ((JSAny? message, JSAny? _sender, JSFunction sendResponse) {
      final map = (message as JSObject?)?.dartify();
      if (map is! Map) return false.toJS;

      final action = map['action'];

      if (action == 'getStatus') {
        final count = _countInjectedNodes();
        _isTranslated = count > 0;
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translated': _isTranslated, 'count': count}.jsify(),
        );
        return false.toJS;
      }

      if (action == 'setLogging') {
        final enabled = map['enableLogging'] == true;
        _config = _config.copyWith(enableLogging: enabled);
        BilinguaXLogger.enabled = enabled;
        BilinguaXLogger.info('content', 'Diagnostic logging enabled.');
        sendResponse.callAsFunction(null, {'ok': true}.jsify());
        return false.toJS;
      }

      if (action == 'showOrigin') {
        final cleared = _clearInjectedNodes();
        _config = _config.copyWith(enabled: false);
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translated': false, 'cleared': cleared}.jsify(),
        );
        return false.toJS;
      }

      if (action == 'translate' || action == 'configUpdated') {
        if (map['config'] is Map) {
          _config = BilinguaXConfig.fromMap(map['config'] as Map);
          BilinguaXLogger.enabled = _config.enableLogging;
        }
        _clearInjectedNodes();
        if (action == 'translate') {
          _config = _config.copyWith(enabled: true);
        }

        if (!_config.enabled) {
          sendResponse.callAsFunction(
            null,
            {'ok': true, 'translated': false, 'count': 0}.jsify(),
          );
          return false.toJS;
        }

        _scanPage(trigger: 'popup:$action').then((count) {
          sendResponse.callAsFunction(
            null,
            {'ok': true, 'translated': count > 0, 'count': count}.jsify(),
          );
        }).catchError((Object err) {
          BilinguaXLogger.error('content', 'Popup-triggered scan failed', err);
          sendResponse.callAsFunction(
            null,
            {'ok': false, 'error': err.toString()}.jsify(),
          );
        });
        return true.toJS;
      }

      return false.toJS;
    }).toJS,
  );

  final body = web.document.body;
  if (body != null) {
    _watcher.start(body);
  }
  await _scanPage(trigger: 'initial');
}

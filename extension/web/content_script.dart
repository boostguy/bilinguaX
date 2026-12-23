import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/core/dom_filter.dart';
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

Future<BilinguaXConfig> _loadConfig() async {
  try {
    final result = await _storageGet(const BilinguaXConfig().toMap().jsify()).toDart;
    final raw = result?.dartify();
    if (raw is Map) {
      return BilinguaXConfig.fromMap(raw);
    }
  } catch (_) {
    // Fallback to default configuration when storage is unavailable.
  }
  return const BilinguaXConfig();
}

Future<String?> _requestTranslation(String text, TranslateProvider provider) async {
  try {
    final res = await _sendMessage({
      'action': 'translate',
      'text': text,
      'provider': provider.id,
    }.jsify()).toDart;
    final map = res?.dartify();
    if (map is Map && map['ok'] == true && map['translatedText'] is String) {
      return map['translatedText'] as String;
    }
  } catch (_) {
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

void _clearInjectedNodes() {
  final injected = web.document.querySelectorAll('.${DomFilter.translationClass}');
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
}

Future<void> _scanPage() async {
  if (_isScanning || !_config.enabled) return;
  _isScanning = true;
  try {
    final site = DomFilter.detectSite(web.window.location.hostname);
    final candidates = DomFilter.queryCandidates(web.document, site, _config);

    for (final element in candidates) {
      final verdict = DomFilter.evaluate(element, _config);
      if (!verdict.shouldTranslate) continue;

      final text = (element.textContent ?? '').trim();
      element.setAttribute(DomFilter.processedAttr, 'true');

      final translated = await _requestTranslation(text, _config.provider);
      if (translated != null && translated.isNotEmpty) {
        _appendTranslation(element, translated);
      }
    }
  } finally {
    _isScanning = false;
  }
}

Future<void> main() async {
  _config = await _loadConfig();
  _watcher = MutationWatcher(onMutation: () => unawaited(_scanPage()));

  _onMessage(
    ((JSAny? message, JSAny? _sender, JSFunction _sendResponse) {
      final map = (message as JSObject?)?.dartify();
      if (map is Map && map['action'] == 'configUpdated' && map['config'] is Map) {
        _config = BilinguaXConfig.fromMap(map['config'] as Map);
        _clearInjectedNodes();
        if (_config.enabled) {
          unawaited(_scanPage());
        }
      }
    }).toJS,
  );

  final body = web.document.body;
  if (body != null) {
    _watcher.start(body);
  }
  await _scanPage();
}

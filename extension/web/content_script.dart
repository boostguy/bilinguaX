import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/core/dom_filter.dart';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/observers/mutation_watcher.dart';
import 'package:bilinguax/services/video_caption_hook.dart';
import 'package:web/web.dart' as web;

@JS('chrome.runtime.id')
external String? get _runtimeId;

@JS('chrome.runtime.sendMessage')
external JSPromise<JSAny?> _sendMessage(JSAny? payload);

@JS('chrome.storage.sync.get')
external JSPromise<JSObject?> _storageGet(JSAny? defaults);

@JS('chrome.runtime.onMessage.addListener')
external void _onMessage(JSFunction listener);

BilinguaXConfig _config = const BilinguaXConfig();
late final MutationWatcher _watcher;
late final VideoCaptionHook _captionHook;
bool _isScanning = false;
bool _isTranslated = false;
bool _contextInvalidated = false;

bool _isExtensionContextValid() {
  if (_contextInvalidated) return false;
  try {
    return _runtimeId != null && _runtimeId!.isNotEmpty;
  } catch (_) {
    return false;
  }
}

bool _isInvalidatedError(Object err) {
  return err.toString().toLowerCase().contains('extension context invalidated');
}

void _handleContextInvalidated([Object? err]) {
  if (_contextInvalidated) return;
  _contextInvalidated = true;
  _watcher.stop();
  BilinguaXLogger.warn(
    'content',
    'Extension context invalidated (extension was reloaded). '
        'Stopped observer — refresh this tab to resume BilinguaX.'
        '${err != null ? " ($err)" : ""}',
  );
}

Future<BilinguaXConfig> _loadConfig() async {
  if (!_isExtensionContextValid()) {
    _handleContextInvalidated();
    return const BilinguaXConfig();
  }
  try {
    final result = await _storageGet(const BilinguaXConfig().toMap().jsify()).toDart;
    final raw = result?.dartify();
    if (raw is Map) {
      return BilinguaXConfig.fromMap(raw);
    }
  } catch (err) {
    if (_isInvalidatedError(err)) {
      _handleContextInvalidated(err);
    } else {
      BilinguaXLogger.warn('content', 'Storage unavailable, using defaults: $err');
    }
  }
  return const BilinguaXConfig();
}

Future<List<String?>?> _requestBatchTranslation(
  List<String> texts,
  TranslateProvider provider,
) async {
  if (texts.isEmpty) return const <String?>[];
  if (!_isExtensionContextValid()) {
    _handleContextInvalidated();
    return null;
  }
  try {
    final res = await _sendMessage({
      'action': 'translateBatch',
      'texts': texts,
      'provider': provider.id,
      'enableLogging': _config.enableLogging,
    }.jsify()).toDart;
    final map = res?.dartify();
    if (map is Map && map['ok'] == true && map['translations'] is List) {
      final rawList = map['translations'] as List;
      final cachedCount = map['cachedCount'] is int ? map['cachedCount'] as int : 0;
      final apiCalls = map['apiCalls'] is int ? map['apiCalls'] as int : 0;
      BilinguaXLogger.info(
        'content',
        'Batch [${provider.id}] resolved ${rawList.length} item(s): cached=$cachedCount apiCalls=$apiCalls',
      );
      return rawList
          .map((item) => item is String && item.trim().isNotEmpty ? item.trim() : null)
          .toList();
    }
    BilinguaXLogger.warn(
      'content',
      'Batch translation failed [${provider.id}]: $map',
    );
  } catch (err) {
    if (_isInvalidatedError(err)) {
      _handleContextInvalidated(err);
      return null;
    }
    BilinguaXLogger.error('content', 'sendMessage(translateBatch) threw an error', err);
    return null;
  }
  return null;
}

void _appendTranslation(web.Element source, String translatedText) {
  if (source.querySelector('.${DomFilter.translationClass}') != null) return;
  if (source.nextElementSibling?.classList.contains(DomFilter.translationClass) == true) {
    return;
  }

  final isSubtitle = DomFilter.isSubtitleNode(source);
  final node = web.document.createElement('div')
    ..className = DomFilter.translationClass
    ..textContent = translatedText;

  if (node is web.HTMLElement) {
    node.setAttribute('lang', 'zh-Hant');
    node.setAttribute('data-bilinguax-provider', _config.provider.id);
    node.style.opacity = isSubtitle ? '1' : _config.translationOpacity.toStringAsFixed(2);
    node.style.fontSize = isSubtitle
        ? '${_config.subtitleFontSize}px'
        : '${(_config.translationFontScale * 100).round()}%';
  }

  // Never replace the original English words; append cleanly directly beneath.
  if (isSubtitle) {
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
  _captionHook.clearOverlays(web.document);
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
  if (!_isExtensionContextValid()) {
    _handleContextInvalidated();
    return 0;
  }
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
    if (site == TargetSite.x) {
      _captionHook.scanVideos(web.document);
    }
    final candidates = DomFilter.queryCandidates(web.document, site, _config);

    BilinguaXLogger.info(
      'content',
      'Scan start ($trigger) host=$hostname site=${site.name} provider=${_config.provider.id} '
          'minWords=${_config.minWords} candidates=${candidates.length}',
    );

    final eligible = <(web.Element, String)>[];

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
        'QUEUE <${element.tagName.toLowerCase()}> (${verdict.wordCount}w) text="${BilinguaXLogger.snippet(rawText)}"',
      );
      element.setAttribute(DomFilter.processedAttr, 'true');
      eligible.add((element, rawText));
    }

    if (eligible.isNotEmpty) {
      final texts = eligible.map((entry) => entry.$2).toList();
      final translations = await _requestBatchTranslation(texts, _config.provider);

      if (_contextInvalidated || translations == null) {
        for (final entry in eligible) {
          entry.$1.removeAttribute(DomFilter.processedAttr);
        }
        failed = eligible.length;
      } else {
        for (var i = 0; i < eligible.length; i++) {
          final element = eligible[i].$1;
          final translated = i < translations.length ? translations[i] : null;
          if (translated != null && translated.isNotEmpty) {
            _appendTranslation(element, translated);
            translatedNow += 1;
          } else {
            failed += 1;
            element.removeAttribute(DomFilter.processedAttr);
          }
        }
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
  } catch (err) {
    if (_isInvalidatedError(err)) {
      _handleContextInvalidated(err);
    } else {
      BilinguaXLogger.error('content', 'Unexpected scan error ($trigger)', err);
    }
    return _countInjectedNodes();
  } finally {
    _isScanning = false;
  }
}

Future<void> main() async {
  _captionHook = VideoCaptionHook(
    getConfig: () => _config,
    isContextValid: _isExtensionContextValid,
    translateCue: (text) async {
      final list = await _requestBatchTranslation([text], _config.provider);
      return list != null && list.isNotEmpty ? list.first : null;
    },
  );

  _watcher = MutationWatcher(
    onMutation: () {
      if (!_isExtensionContextValid()) {
        _handleContextInvalidated();
        return;
      }
      if (!_config.enabled) return;
      BilinguaXLogger.info('observer', 'DOM mutation detected; triggering rescan');
      unawaited(_scanPage(trigger: 'mutation'));
    },
  );

  _config = await _loadConfig();
  if (_contextInvalidated) return;

  BilinguaXLogger.enabled = _config.enableLogging;
  BilinguaXLogger.info(
    'content',
    'Loaded config: enabled=${_config.enabled} provider=${_config.provider.id} '
        'minWords=${_config.minWords} subtitleFontSize=${_config.subtitleFontSize}px '
        'logging=${_config.enableLogging}',
  );

  _onMessage(
    ((JSAny? message, JSAny? _sender, JSFunction sendResponse) {
      if (!_isExtensionContextValid()) {
        _handleContextInvalidated();
        return false.toJS;
      }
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

      if (action == 'setSubtitleSize') {
        final rawSize = map['subtitleFontSize'];
        final size = rawSize is num ? rawSize.toInt().clamp(14, 36) : 24;
        _config = _config.copyWith(subtitleFontSize: size);
        final subs = web.document.querySelectorAll('.${DomFilter.translationClass}.bilinguax-subtitle');
        for (var i = 0; i < subs.length; i++) {
          final el = subs.item(i);
          if (el is web.HTMLElement) {
            el.style.fontSize = '${size}px';
          }
        }
        BilinguaXLogger.info(
          'content',
          'Updated subtitle font size to ${size}px across ${subs.length} node(s).',
        );
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'subtitleFontSize': size}.jsify(),
        );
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
          if (!_isExtensionContextValid()) return;
          sendResponse.callAsFunction(
            null,
            {'ok': true, 'translated': count > 0, 'count': count}.jsify(),
          );
        }).catchError((Object err) {
          if (_isInvalidatedError(err)) {
            _handleContextInvalidated(err);
            return;
          }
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

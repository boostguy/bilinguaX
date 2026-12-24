import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/core/dom_filter.dart';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/core/system_locale.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/observers/mutation_watcher.dart';
import 'package:bilinguax/services/translator.dart';
import 'package:bilinguax/services/video_caption_hook.dart';
import 'package:bilinguax/services/youtube_caption_hook.dart';
import 'package:web/web.dart' as web;

@JS('chrome.runtime.id')
external String? get _runtimeId;

@JS('chrome.runtime.sendMessage')
external JSPromise<JSAny?> _sendMessage(JSAny? payload);

@JS('chrome.storage.sync.get')
external JSPromise<JSObject?> _storageGet(JSAny? defaults);

@JS('chrome.runtime.onMessage.addListener')
external void _onMessage(JSFunction listener);

const String _hiddenOrigAttr = 'data-bilinguax-hidden-orig';
const String _prevDisplayAttr = 'data-bilinguax-prev-display';
const String _origSigAttr = 'data-bilinguax-orig-sig';

BilinguaXConfig _config = const BilinguaXConfig();
DomainPolicy _sitePolicy = DomainPolicy.manual;
late final MutationWatcher _watcher;
late final VideoCaptionHook _captionHook;
late final YouTubeCaptionHook _ytCaptionHook;
class _BatchResult {
  final List<String?>? translations;
  final String? error;

  const _BatchResult(this.translations, [this.error]);
}

class _ScanResult {
  final int count;
  final int failed;
  final int skippedTarget;
  final String? error;

  const _ScanResult({
    required this.count,
    this.failed = 0,
    this.skippedTarget = 0,
    this.error,
  });
}

bool _isScanning = false;
bool _rescanPending = false;
Future<_ScanResult>? _activeScanFuture;
int _scanGeneration = 0;
TranslateProvider? _activeScanProvider;
TargetLanguage? _activeScanTarget;
_ScanResult _lastScanResult = const _ScanResult(count: 0);
bool _isTranslated = false;
bool _manualActive = false;
bool _contextInvalidated = false;

void _stopWatchers() {
  _watcher.stop();
  _ytCaptionHook.stop();
}

void _startWatchers() {
  final body = web.document.body;
  if (body != null) {
    _watcher.start(body);
  }
}

bool _isExcludedPage() {
  return DomFilter.isExcludedPage(
    web.window.location.hostname,
    web.window.location.pathname,
  );
}

bool _shouldAutoTranslate() {
  if (_sitePolicy == DomainPolicy.blacklisted) return false;
  if (_isExcludedPage()) return false;
  if (_sitePolicy == DomainPolicy.whitelisted) return _config.enabled;
  return _manualActive && _config.enabled;
}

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
  _stopWatchers();
  BilinguaXLogger.warn(
    'content',
    'Extension context invalidated (extension was reloaded). '
        'Stopped observer — refresh this tab to resume BilinguaX.'
        '${err != null ? " ($err)" : ""}',
  );
}

Future<BilinguaXConfig> _loadConfig() async {
  final osDefault = detectSystemTargetLanguage();
  if (!_isExtensionContextValid()) {
    _handleContextInvalidated();
    return BilinguaXConfig(targetLanguage: osDefault);
  }
  try {
    final result = await _storageGet(BilinguaXConfig.storageKeys.jsify()).toDart;
    final raw = result?.dartify();
    if (raw is Map) {
      return BilinguaXConfig.fromMap(raw, defaultTargetLanguage: osDefault);
    }
  } catch (err) {
    if (_isInvalidatedError(err)) {
      _handleContextInvalidated(err);
    } else {
      BilinguaXLogger.warn('content', 'Storage unavailable, using defaults: $err');
    }
  }
  return BilinguaXConfig(targetLanguage: osDefault);
}

Future<_BatchResult> _requestBatchTranslationResult(
  List<String> texts,
  TranslateProvider provider,
  TargetLanguage target,
) async {
  if (texts.isEmpty) return const _BatchResult(<String?>[]);
  if (!_isExtensionContextValid()) {
    _handleContextInvalidated();
    return const _BatchResult(null, 'Extension context invalidated');
  }
  try {
    final res = await _sendMessage({
      'action': 'translateBatch',
      'texts': texts,
      'provider': provider.id,
      'targetLanguage': target.id,
      'enableLogging': _config.enableLogging,
    }.jsify()).toDart;
    final map = res?.dartify();
    if (map is Map && map['ok'] == true && map['translations'] is List) {
      final rawList = map['translations'] as List;
      final cachedCount = map['cachedCount'] is int ? map['cachedCount'] as int : 0;
      final apiCalls = map['apiCalls'] is int ? map['apiCalls'] as int : 0;
      BilinguaXLogger.info(
        'content',
        'Batch [${provider.id}:${target.id}] resolved ${rawList.length} item(s): cached=$cachedCount apiCalls=$apiCalls',
      );
      return _BatchResult(
        rawList
            .map((item) => item is String && item.trim().isNotEmpty ? item.trim() : null)
            .toList(),
      );
    }
    final errMsg = map is Map && map['error'] != null
        ? map['error'].toString()
        : 'Unexpected translation response';
    BilinguaXLogger.warn(
      'content',
      'Batch translation failed [${provider.id}:${target.id}]: $map',
    );
    return _BatchResult(null, errMsg);
  } catch (err) {
    if (_isInvalidatedError(err)) {
      _handleContextInvalidated(err);
      return const _BatchResult(null, 'Extension context invalidated');
    }
    BilinguaXLogger.error('content', 'sendMessage(translateBatch) threw an error', err);
    return _BatchResult(null, err.toString());
  }
}

Future<List<String?>?> _requestBatchTranslation(
  List<String> texts,
  TranslateProvider provider,
  TargetLanguage target,
) async {
  final result = await _requestBatchTranslationResult(texts, provider, target);
  return result.translations;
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
    node.setAttribute('lang', _config.targetLanguage.htmlLang);
    if (_config.targetLanguage.isRtl) {
      node.setAttribute('dir', 'rtl');
    } else {
      node.removeAttribute('dir');
    }
    node.setAttribute('data-bilinguax-provider', _config.provider.id);
    node.setAttribute('data-bilinguax-target', _config.targetLanguage.id);
    node.style.opacity = isSubtitle ? '1' : _config.translationOpacity.toStringAsFixed(2);
    node.style.fontSize = isSubtitle
        ? '${_config.subtitleFontSize}px'
        : '${(_config.translationFontScale * 100).round()}%';
  }

  // Never replace the original text; append cleanly directly beneath.
  // For list items (<li>), append inside so HTML stays valid and bullet alignment is preserved.
  if (isSubtitle) {
    node.classList.add('bilinguax-subtitle');
    source.parentElement?.appendChild(node);
  } else if (source.tagName.toUpperCase() == 'LI') {
    node.classList.add('bilinguax-list-item');
    source.appendChild(node);
  } else {
    source.insertAdjacentElement('afterend', node);
  }
}

final RegExp _interleavedBreakPattern = RegExp(r'\n[ \t\u00a0]*\n+');

bool _fragmentHasContent(web.DocumentFragment frag) {
  final children = frag.childNodes;
  for (var i = 0; i < children.length; i++) {
    final child = children.item(i);
    if (child == null) continue;
    if (child.nodeType == web.Node.ELEMENT_NODE) return true;
    if (child.nodeType == web.Node.TEXT_NODE && (child.textContent ?? '').trim().isNotEmpty) {
      return true;
    }
  }
  return false;
}

void _trimFragmentEdgeWhitespace(web.DocumentFragment frag) {
  while (frag.firstChild != null) {
    final first = frag.firstChild!;
    if (first.nodeType != web.Node.TEXT_NODE) break;
    final trimmedLeft = (first.textContent ?? '').replaceFirst(RegExp(r'^\s+'), '');
    if (trimmedLeft.isEmpty) {
      frag.removeChild(first);
    } else {
      first.textContent = trimmedLeft;
      break;
    }
  }
  while (frag.lastChild != null) {
    final last = frag.lastChild!;
    if (last.nodeType != web.Node.TEXT_NODE) break;
    final trimmedRight = (last.textContent ?? '').replaceFirst(RegExp(r'\s+$'), '');
    if (trimmedRight.isEmpty) {
      frag.removeChild(last);
    } else {
      last.textContent = trimmedRight;
      break;
    }
  }
}

List<web.DocumentFragment> _splitSourceIntoParagraphFragments(web.Element source) {
  final buckets = <web.DocumentFragment>[];
  var current = web.document.createDocumentFragment();
  var prevWasBr = false;

  void flush() {
    if (_fragmentHasContent(current)) {
      _trimFragmentEdgeWhitespace(current);
      buckets.add(current);
      current = web.document.createDocumentFragment();
    }
    prevWasBr = false;
  }

  void walk(web.Node node) {
    final children = node.childNodes;
    for (var i = 0; i < children.length; i++) {
      final child = children.item(i);
      if (child == null) continue;

      if (child.nodeType == web.Node.TEXT_NODE) {
        final raw = (child.textContent ?? '')
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n');
        final parts = raw.split(_interleavedBreakPattern);
        for (var p = 0; p < parts.length; p++) {
          if (p > 0) {
            flush();
          }
          if (parts[p].isNotEmpty) {
            current.appendChild(web.document.createTextNode(parts[p]));
            if (parts[p].trim().isNotEmpty) {
              prevWasBr = false;
            }
          }
        }
        continue;
      }

      if (child.nodeType == web.Node.ELEMENT_NODE && child is web.Element) {
        final tag = child.tagName.toUpperCase();
        if (tag == 'BR') {
          if (prevWasBr) {
            flush();
          } else {
            prevWasBr = true;
            current.appendChild(child.cloneNode(false));
          }
          continue;
        }
        final innerRaw = (child.textContent ?? '')
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n');
        if (tag == 'SPAN' && _interleavedBreakPattern.hasMatch(innerRaw)) {
          walk(child);
          continue;
        }
        prevWasBr = false;
        current.appendChild(child.cloneNode(true));
      }
    }
  }

  walk(source);
  flush();
  return buckets;
}

String _textSignature(String text) {
  final head = text.length > 32 ? text.substring(0, 32) : text;
  final tail = text.length > 32 ? text.substring(text.length - 32) : text;
  return '${text.length}|$head|$tail';
}

void _resetElementTranslation(web.Element source) {
  final next = source.nextElementSibling;
  if (next != null && next.classList.contains(DomFilter.translationClass)) {
    next.remove();
  }
  final nested = source.querySelector('.${DomFilter.translationClass}');
  if (nested != null) {
    nested.remove();
  }
  if (source is web.HTMLElement && source.getAttribute(_hiddenOrigAttr) == 'true') {
    source.style.display = source.getAttribute(_prevDisplayAttr) ?? '';
    source.removeAttribute(_prevDisplayAttr);
    source.removeAttribute(_hiddenOrigAttr);
  }
  source.removeAttribute(DomFilter.processedAttr);
  source.removeAttribute(_origSigAttr);
}

void _proxyClonedButtons(web.Element source, web.Element container) {
  final origButtons = source.querySelectorAll('button');
  final clonedButtons = container.querySelectorAll('button');
  final count = origButtons.length < clonedButtons.length
      ? origButtons.length
      : clonedButtons.length;
  for (var i = 0; i < count; i++) {
    final orig = origButtons.item(i);
    final clone = clonedButtons.item(i);
    if (orig is! web.HTMLElement || clone is! web.HTMLElement) continue;
    clone.addEventListener(
      'click',
      ((web.Event event) {
        event.preventDefault();
        event.stopPropagation();
        _resetElementTranslation(source);
        orig.click();
        Timer(const Duration(milliseconds: 120), () {
          if (_isExtensionContextValid() && _config.enabled) {
            unawaited(_scanPage(trigger: 'showMore'));
          }
        });
      }).toJS,
    );
  }
}

void _appendInterleavedTranslation(
  web.Element source,
  List<String> origParagraphs,
  List<String?> translatedParagraphs,
) {
  if (source.nextElementSibling?.classList.contains(DomFilter.translationClass) == true) {
    return;
  }

  final sourceClasses = (source.getAttribute('class') ?? '').trim();
  final container = web.document.createElement('div')
    ..className = sourceClasses.isNotEmpty
        ? '$sourceClasses ${DomFilter.translationClass} bilinguax-interleaved'
        : '${DomFilter.translationClass} bilinguax-interleaved';
  if (container is! web.HTMLElement) return;
  container.setAttribute(DomFilter.processedAttr, 'true');
  container.setAttribute('data-bilinguax-mode', 'interleaved');
  container.setAttribute('data-bilinguax-provider', _config.provider.id);
  container.setAttribute('data-bilinguax-target', _config.targetLanguage.id);

  final dirAttr = source.getAttribute('dir');
  if (dirAttr != null && dirAttr.isNotEmpty) {
    container.setAttribute('dir', dirAttr);
  }
  final sourceLang = source.getAttribute('lang');

  final fragments = _splitSourceIntoParagraphFragments(source);
  final useFragments = fragments.length == origParagraphs.length;

  final opacityStr = _config.translationOpacity.toStringAsFixed(2);
  final fontSizeStr = '${(_config.translationFontScale * 100).round()}%';

  for (var i = 0; i < origParagraphs.length; i++) {
    final origDiv = web.document.createElement('div')
      ..className = 'bilinguax-orig-para';
    if (origDiv is web.HTMLElement && sourceLang != null && sourceLang.isNotEmpty) {
      origDiv.setAttribute('lang', sourceLang);
    }
    if (useFragments) {
      origDiv.appendChild(fragments[i]);
    } else {
      origDiv.textContent = origParagraphs[i];
    }
    container.appendChild(origDiv);

    final zh = i < translatedParagraphs.length ? translatedParagraphs[i] : null;
    if (zh != null && zh.isNotEmpty) {
      final zhDiv = web.document.createElement('div')
        ..className = 'bilinguax-para-zh'
        ..textContent = zh;
      if (zhDiv is web.HTMLElement) {
        zhDiv.setAttribute('lang', _config.targetLanguage.htmlLang);
        if (_config.targetLanguage.isRtl) {
          zhDiv.setAttribute('dir', 'rtl');
        } else {
          zhDiv.removeAttribute('dir');
        }
        zhDiv.style.opacity = opacityStr;
        zhDiv.style.fontSize = fontSizeStr;
      }
      container.appendChild(zhDiv);
    }
  }

  // Forward clicks on cloned Show More / Show Less buttons to React's real hidden button.
  if (useFragments) {
    _proxyClonedButtons(source, container);
  }

  // Keep the original X DOM node intact (hidden) so React never throws and Show Origin restores it losslessly.
  if (source is web.HTMLElement) {
    source.setAttribute(_prevDisplayAttr, source.style.display);
    source.setAttribute(_hiddenOrigAttr, 'true');
    source.style.display = 'none';
  }
  source.insertAdjacentElement('afterend', container);
}

int _countInjectedNodes() {
  return web.document.querySelectorAll('.${DomFilter.translationClass}').length;
}

int _clearInjectedNodes() {
  _captionHook.clearOverlays(web.document);
  final ytCleared = _ytCaptionHook.clearOverlays(web.document);

  final hidden = web.document.querySelectorAll('[$_hiddenOrigAttr]');
  for (var i = 0; i < hidden.length; i++) {
    final el = hidden.item(i);
    if (el is web.HTMLElement) {
      el.style.display = el.getAttribute(_prevDisplayAttr) ?? '';
      el.removeAttribute(_prevDisplayAttr);
      el.removeAttribute(_hiddenOrigAttr);
    }
  }

  final injected = web.document.querySelectorAll('.${DomFilter.translationClass}');
  final clearedCount = ytCleared + injected.length;
  for (var i = injected.length - 1; i >= 0; i--) {
    injected.item(i)?.parentNode?.removeChild(injected.item(i)!);
  }
  final processed = web.document.querySelectorAll('[${DomFilter.processedAttr}]');
  for (var i = 0; i < processed.length; i++) {
    final el = processed.item(i);
    if (el is web.Element) {
      el.removeAttribute(DomFilter.processedAttr);
      el.removeAttribute(_origSigAttr);
    }
  }
  _scanGeneration += 1;
  _isTranslated = false;
  BilinguaXLogger.info('content', 'Show Origin: cleared $clearedCount injected node(s).');
  return clearedCount;
}

Map<String, Object?> _scanResponsePayload(_ScanResult result) {
  final ok = result.count > 0 || result.failed == 0;
  return {
    'ok': ok,
    'policy': _sitePolicy.id,
    'translated': result.count > 0,
    'count': result.count,
    'failed': result.failed,
    'skippedTarget': result.skippedTarget,
    'targetLabel': _config.targetLanguage.label,
    if (result.error != null) 'error': result.error,
  };
}

Future<_ScanResult> _scanPage({
  String trigger = 'auto',
  bool waitForInFlight = false,
}) async {
  if (!_isExtensionContextValid()) {
    _handleContextInvalidated();
    return const _ScanResult(count: 0, error: 'Extension context invalidated');
  }
  if (!_config.enabled || !_shouldAutoTranslate()) {
    return _ScanResult(count: _countInjectedNodes());
  }
  if (_isScanning) {
    _rescanPending = true;
    BilinguaXLogger.info('content', 'Scan already running; queued follow-up ($trigger)');
    if (!waitForInFlight) {
      return _ScanResult(count: _countInjectedNodes());
    }
    var latest = _lastScanResult;
    for (var i = 0; i < 4; i++) {
      final inflight = _activeScanFuture;
      if (inflight == null) break;
      latest = await inflight;
      if (!_isScanning && !_rescanPending) break;
    }
    return latest;
  }
  final future = _runScan(trigger: trigger);
  _activeScanFuture = future;
  return future;
}

Future<_ScanResult> _runScan({required String trigger}) async {
  _isScanning = true;
  _rescanPending = false;
  final myGen = _scanGeneration;
  final scanProvider = _config.provider;
  final scanTarget = _config.targetLanguage;
  _activeScanProvider = scanProvider;
  _activeScanTarget = scanTarget;
  final watch = Stopwatch()..start();
  var translatedNow = 0;
  var skipped = 0;
  var skippedTarget = 0;
  var failed = 0;
  String? lastError;

  try {
    final hostname = web.window.location.hostname;
    final site = DomFilter.detectSite(hostname);
    if (_isExcludedPage()) {
      BilinguaXLogger.info('content', 'Page excluded (x.com/notifications); skipping scan.');
      return _ScanResult(count: _countInjectedNodes());
    }
    if (site == TargetSite.x) {
      _captionHook.scanVideos(web.document);
    } else if (site == TargetSite.youtube) {
      _ytCaptionHook.attachAndSync(web.document);
    }
    final candidates = DomFilter.queryCandidates(web.document, site, _config);

    BilinguaXLogger.info(
      'content',
      'Scan start ($trigger) host=$hostname site=${site.name} provider=${scanProvider.id} '
          'minWords=${_config.minWords} candidates=${candidates.length}',
    );

    // Each queued entry maps a DOM element to its paragraph list and batch index per paragraph (-1 = skip translating).
    final queued = <(web.Element, List<String>, List<int>)>[];
    final batchedTexts = <String>[];

    for (final element in candidates) {
      final isXPost = DomFilter.isXPostNode(element);
      final rawText = DomFilter.readCleanText(element);
      final currentSig = _textSignature(rawText);

      // Re-translate X posts whose text expanded/changed (e.g. after clicking Show more).
      if (isXPost &&
          !element.classList.contains(DomFilter.translationClass) &&
          element.getAttribute(DomFilter.processedAttr) == 'true') {
        final prevSig = element.getAttribute(_origSigAttr);
        if (prevSig != null && prevSig.isNotEmpty && prevSig != currentSig) {
          BilinguaXLogger.info('content', 'X post text changed (Show more/less); re-translating.');
          _resetElementTranslation(element);
        }
      }

      final verdict = DomFilter.evaluate(element, _config);

      if (!verdict.shouldTranslate) {
        skipped += 1;
        if (verdict.reason.startsWith('Already ') && verdict.reason != 'Already translated') {
          skippedTarget += 1;
        }
        BilinguaXLogger.info(
          'filter',
          'SKIP <${element.tagName.toLowerCase()}> (${verdict.wordCount}w) reason="${verdict.reason}" '
              'text="${BilinguaXLogger.snippet(rawText)}"',
        );
        continue;
      }

      final isSubtitle = DomFilter.isSubtitleNode(element);
      final langHint = (element.getAttribute('lang') ??
              element.closest('[lang]')?.getAttribute('lang') ??
              '')
          .trim()
          .toLowerCase();
      final splitRaw = !isSubtitle && isXPost
          ? DomFilter.splitParagraphs(rawText)
          : <String>[rawText];
      final effectiveParagraphs = splitRaw.length >= 2 ? splitRaw : <String>[rawText];

      final batchIndices = <int>[];
      var queuedForElement = 0;
      for (final para in effectiveParagraphs) {
        final skipPara = effectiveParagraphs.length >= 2 &&
            (DomFilter.isLinkOnlyParagraph(para) ||
                DomFilter.countTranslatableUnits(para, langHint: langHint) == 0 ||
                DomFilter.isAlreadyTargetLanguage(para, scanTarget, langHint: langHint));
        if (skipPara) {
          batchIndices.add(-1);
        } else {
          batchIndices.add(batchedTexts.length);
          batchedTexts.add(para);
          queuedForElement += 1;
        }
      }

      if (queuedForElement == 0) {
        skipped += 1;
        continue;
      }

      BilinguaXLogger.info(
        'filter',
        'QUEUE <${element.tagName.toLowerCase()}> (${verdict.wordCount}w, ${effectiveParagraphs.length}p, translate=$queuedForElement) '
            'text="${BilinguaXLogger.snippet(rawText)}"',
      );
      element.setAttribute(DomFilter.processedAttr, 'true');
      element.setAttribute(_origSigAttr, currentSig);
      queued.add((element, effectiveParagraphs, batchIndices));
    }

    if (queued.isNotEmpty) {
      final batchRes = await _requestBatchTranslationResult(
        batchedTexts,
        scanProvider,
        scanTarget,
      );

      // Ignore results from a scan invalidated by Show Origin, blacklist, or an engine switch.
      if (!_contextInvalidated && myGen != _scanGeneration) {
        BilinguaXLogger.info(
          'content',
          'Scan ($trigger) invalidated while in flight; discarding stale batch result.',
        );
        return _ScanResult(count: _countInjectedNodes());
      }

      final translations = batchRes.translations;
      if (_contextInvalidated || translations == null) {
        for (final entry in queued) {
          entry.$1.removeAttribute(DomFilter.processedAttr);
          entry.$1.removeAttribute(_origSigAttr);
        }
        failed = queued.length;
        lastError = batchRes.error ?? 'Translation request failed (${scanProvider.label})';
      } else {
        for (final entry in queued) {
          final element = entry.$1;
          final paragraphs = entry.$2;
          final indices = entry.$3;
          final slice = <String?>[];
          for (var p = 0; p < indices.length; p++) {
            final idx = indices[p];
            final candidate =
                idx >= 0 && idx < translations.length ? translations[idx] : null;
            if (candidate != null &&
                isUntranslatedEcho(paragraphs[p], candidate, scanTarget)) {
              BilinguaXLogger.warn(
                'content',
                'Discarded untranslated echo for target=${scanTarget.id}: "${BilinguaXLogger.snippet(paragraphs[p])}"',
              );
              slice.add(null);
            } else {
              slice.add(candidate);
            }
          }

          if (slice.any((item) => item != null && item.isNotEmpty)) {
            if (paragraphs.length >= 2) {
              _appendInterleavedTranslation(element, paragraphs, slice);
            } else {
              final firstZh = slice.firstWhere((item) => item != null && item.isNotEmpty, orElse: () => null);
              if (firstZh != null) {
                _appendTranslation(element, firstZh);
              }
            }
            translatedNow += 1;
          } else {
            failed += 1;
            lastError ??= 'Empty translation returned by ${scanProvider.label}';
            element.removeAttribute(DomFilter.processedAttr);
            element.removeAttribute(_origSigAttr);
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
          'added=$translatedNow failed=$failed skipped=$skipped totalInjected=$totalInjected'
          '${lastError != null ? ' error="$lastError"' : ''}',
    );
    final result = _ScanResult(
      count: totalInjected,
      failed: failed,
      skippedTarget: skippedTarget,
      error: lastError,
    );
    _lastScanResult = result;
    return result;
  } catch (err) {
    if (_isInvalidatedError(err)) {
      _handleContextInvalidated(err);
    } else {
      BilinguaXLogger.error('content', 'Unexpected scan error ($trigger)', err);
    }
    final result = _ScanResult(
      count: _countInjectedNodes(),
      failed: failed,
      skippedTarget: skippedTarget,
      error: err.toString(),
    );
    _lastScanResult = result;
    return result;
  } finally {
    _isScanning = false;
    _activeScanProvider = null;
    _activeScanTarget = null;
    if (_rescanPending && _shouldAutoTranslate() && _isExtensionContextValid()) {
      _rescanPending = false;
      final next = _runScan(trigger: 'queued');
      _activeScanFuture = next;
      unawaited(next);
    } else {
      _activeScanFuture = null;
    }
  }
}

Future<void> main() async {
  _captionHook = VideoCaptionHook(
    getConfig: () => _config,
    isContextValid: _isExtensionContextValid,
    translateCue: (text) async {
      final list = await _requestBatchTranslation(
        [text],
        _config.provider,
        _config.targetLanguage,
      );
      return list != null && list.isNotEmpty ? list.first : null;
    },
    translateBatch: (texts) => _requestBatchTranslation(
      texts,
      _config.provider,
      _config.targetLanguage,
    ),
  );

  _ytCaptionHook = YouTubeCaptionHook(
    getConfig: () => _config,
    isContextValid: _isExtensionContextValid,
    translateCue: (text) async {
      final list = await _requestBatchTranslation(
        [text],
        _config.provider,
        _config.targetLanguage,
      );
      return list != null && list.isNotEmpty ? list.first : null;
    },
    translateBatch: (texts) => _requestBatchTranslation(
      texts,
      _config.provider,
      _config.targetLanguage,
    ),
  );

  _watcher = MutationWatcher(
    onMutation: () {
      if (!_isExtensionContextValid()) {
        _handleContextInvalidated();
        return;
      }
      if (!_shouldAutoTranslate()) return;
      final site = DomFilter.detectSite(web.window.location.hostname);
      if (site == TargetSite.youtube) {
        _ytCaptionHook.attachAndSync(web.document);
      }
      BilinguaXLogger.info('observer', 'DOM mutation detected; triggering rescan');
      unawaited(_scanPage(trigger: 'mutation'));
    },
  );

  _config = await _loadConfig();
  if (_contextInvalidated) return;

  final hostname = web.window.location.hostname;
  _sitePolicy = _config.resolveDomainPolicy(hostname);
  BilinguaXLogger.enabled = _config.enableLogging;
  BilinguaXLogger.info(
    'content',
    'Loaded config: host=$hostname policy=${_sitePolicy.id} provider=${_config.provider.id} '
        'target=${_config.targetLanguage.id} minWords=${_config.minWords} '
        'whitelist=${_config.whitelistDomains.length} blacklist=${_config.blacklistDomains.length} '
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
        final excluded = _isExcludedPage();
        final count = excluded ? 0 : _countInjectedNodes();
        _isTranslated = count > 0;
        sendResponse.callAsFunction(
          null,
          {
            'ok': true,
            'translated': _isTranslated,
            'count': count,
            'excluded': excluded,
            'policy': _sitePolicy.id,
            'hostname': web.window.location.hostname,
          }.jsify(),
        );
        return false.toJS;
      }

      if (action == 'setLogging') {
        final enabled = map['enableLogging'] == true;
        _config = _config.copyWith(enableLogging: enabled);
        BilinguaXLogger.enabled = enabled;
        BilinguaXLogger.info('content', 'Diagnostic logging updated: $enabled');
        sendResponse.callAsFunction(null, {'ok': true}.jsify());
        return false.toJS;
      }

      if (action == 'showOrigin') {
        _stopWatchers();
        final cleared = _clearInjectedNodes();
        _manualActive = false;
        _config = _config.copyWith(enabled: false);
        sendResponse.callAsFunction(
          null,
          {'ok': true, 'translated': false, 'cleared': cleared}.jsify(),
        );
        return false.toJS;
      }

      if (action == 'translate' || action == 'configUpdated') {
        final prevPolicy = _sitePolicy;
        final prevProvider = _config.provider;
        final prevTarget = _config.targetLanguage;
        if (map['config'] is Map) {
          _config = BilinguaXConfig.fromMap(map['config'] as Map);
          BilinguaXLogger.enabled = _config.enableLogging;
        }
        _sitePolicy = _config.resolveDomainPolicy(web.window.location.hostname);
        final engineChanged =
            prevProvider != _config.provider || prevTarget != _config.targetLanguage;

        if (_sitePolicy == DomainPolicy.blacklisted) {
          _stopWatchers();
          _manualActive = false;
          _clearInjectedNodes();
          BilinguaXLogger.info('content', 'Domain blacklisted; translation blocked.');
          sendResponse.callAsFunction(
            null,
            {
              'ok': false,
              'blocked': true,
              'policy': _sitePolicy.id,
              'translated': false,
              'count': 0,
              'error': 'Domain is blacklisted',
            }.jsify(),
          );
          return false.toJS;
        }

        if (_isExcludedPage()) {
          if (action == 'translate') {
            BilinguaXLogger.info('content', 'Page excluded (x.com/notifications); translation skipped.');
            sendResponse.callAsFunction(
              null,
              {
                'ok': false,
                'blocked': true,
                'policy': _sitePolicy.id,
                'translated': false,
                'count': 0,
                'error': 'Translation disabled on X notifications.',
              }.jsify(),
            );
            return false.toJS;
          }
          sendResponse.callAsFunction(
            null,
            {
              'ok': true,
              'policy': _sitePolicy.id,
              'translated': false,
              'count': 0,
            }.jsify(),
          );
          return false.toJS;
        }

        if (action == 'configUpdated') {
          final isActive = _sitePolicy == DomainPolicy.whitelisted || _manualActive;
          if (isActive &&
              engineChanged &&
              (_countInjectedNodes() > 0 ||
                  _isScanning ||
                  _sitePolicy == DomainPolicy.whitelisted)) {
            _clearInjectedNodes();
            _config = _config.copyWith(enabled: true);
            _startWatchers();
            _scanPage(trigger: 'target:updated', waitForInFlight: true).then((result) {
              if (!_isExtensionContextValid()) return;
              sendResponse.callAsFunction(
                null,
                _scanResponsePayload(result).jsify(),
              );
            }).catchError((Object err) {
              if (_isInvalidatedError(err)) {
                _handleContextInvalidated(err);
                return;
              }
              sendResponse.callAsFunction(
                null,
                {'ok': false, 'error': err.toString()}.jsify(),
              );
            });
            return true.toJS;
          }
          if (_sitePolicy == DomainPolicy.whitelisted) {
            _config = _config.copyWith(enabled: true);
            _startWatchers();
            if (prevPolicy != DomainPolicy.whitelisted || _countInjectedNodes() == 0) {
              _scanPage(trigger: 'whitelist:updated', waitForInFlight: true).then((result) {
                if (!_isExtensionContextValid()) return;
                sendResponse.callAsFunction(
                  null,
                  _scanResponsePayload(result).jsify(),
                );
              }).catchError((Object err) {
                if (_isInvalidatedError(err)) {
                  _handleContextInvalidated(err);
                  return;
                }
                sendResponse.callAsFunction(
                  null,
                  {'ok': false, 'error': err.toString()}.jsify(),
                );
              });
              return true.toJS;
            }
          } else if (prevPolicy == DomainPolicy.whitelisted) {
            // Moved off whitelist -> stop auto-translating until user manually clicks Translate.
            _stopWatchers();
            _manualActive = false;
            _clearInjectedNodes();
          }
          final count = _countInjectedNodes();
          sendResponse.callAsFunction(
            null,
            {
              'ok': true,
              'policy': _sitePolicy.id,
              'translated': count > 0,
              'count': count,
            }.jsify(),
          );
          return false.toJS;
        }

        // Manual Translate action (allowed on both whitelisted and other sites).
        final sameEngineInFlight = _isScanning &&
            !engineChanged &&
            _activeScanProvider == _config.provider &&
            _activeScanTarget == _config.targetLanguage;
        if (!sameEngineInFlight) {
          _clearInjectedNodes();
        }
        _manualActive = true;
        _config = _config.copyWith(enabled: true);
        _startWatchers();

        _scanPage(trigger: 'popup:translate', waitForInFlight: true).then((result) {
          if (!_isExtensionContextValid()) return;
          sendResponse.callAsFunction(
            null,
            _scanResponsePayload(result).jsify(),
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

  // Only whitelisted domains start translating automatically on page load.
  if (_sitePolicy == DomainPolicy.whitelisted && _config.enabled) {
    _startWatchers();
    if (_isExcludedPage()) {
      BilinguaXLogger.info(
        'content',
        'Page excluded (x.com/notifications); watching for SPA navigation only.',
      );
    } else {
      await _scanPage(trigger: 'initial:whitelist');
    }
  } else if (_sitePolicy == DomainPolicy.blacklisted) {
    BilinguaXLogger.info('content', 'Domain "$hostname" is blacklisted; skipping all translation.');
  } else {
    BilinguaXLogger.info('content', 'Domain "$hostname" is in manual mode; waiting for user click.');
  }
}

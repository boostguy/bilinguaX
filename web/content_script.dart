import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';
import 'package:bilinguax/core/chrome_api.dart';
import 'package:bilinguax/core/dom_filter.dart';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/core/scroll_stabilizer.dart';
import 'package:bilinguax/core/system_locale.dart';
import 'package:bilinguax/core/text_analyzer.dart';
import 'package:bilinguax/core/translation_renderer.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/observers/mutation_watcher.dart';
import 'package:bilinguax/services/translator.dart';
import 'package:bilinguax/services/video_caption_hook.dart';
import 'package:bilinguax/services/youtube_caption_hook.dart';
import 'package:web/web.dart' as web;

BilinguaXConfig _config = const BilinguaXConfig();
DomainPolicy _sitePolicy = DomainPolicy.manual;
late final MutationWatcher _watcher;
late final ScrollStabilizer _stabilizer;
late final VideoCaptionHook _captionHook;
late final YouTubeCaptionHook _ytCaptionHook;

const int _pageCacheMaxEntries = 1200;
const int _injectedOnceMaxEntries = 800;
const int _maxNetworkPostsPerScan = 10;
final LinkedHashMap<String, String> _pageCache = LinkedHashMap<String, String>();
final LinkedHashSet<String> _injectedOnceSigs = LinkedHashSet<String>();
JSFunction? _showMoreClickListener;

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

class _QueuedCandidate {
  const _QueuedCandidate({
    required this.element,
    required this.isSubtitle,
    required this.paragraphs,
    required this.batchIndices,
    required this.cachedSlice,
  });

  final web.Element element;
  final bool isSubtitle;
  final List<String> paragraphs;
  final List<int> batchIndices;
  final List<String?> cachedSlice;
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

String _pageCacheKey(TranslateProvider provider, TargetLanguage target, String text) {
  return '${provider.id}::${target.id}::$text';
}

String? _readPageCache(TranslateProvider provider, TargetLanguage target, String text) {
  final key = _pageCacheKey(provider, target, text);
  final value = _pageCache.remove(key);
  if (value != null) {
    _pageCache[key] = value;
  }
  return value;
}

void _writePageCache(
  TranslateProvider provider,
  TargetLanguage target,
  String text,
  String translation,
) {
  final key = _pageCacheKey(provider, target, text);
  _pageCache.remove(key);
  _pageCache[key] = translation;
  while (_pageCache.length > _pageCacheMaxEntries) {
    _pageCache.remove(_pageCache.keys.first);
  }
}

String _injectedOnceKey(
  TranslateProvider provider,
  TargetLanguage target,
  String origSig,
) =>
    '${provider.id}::${target.id}::$origSig';

void _markInjectedOnce(
  TranslateProvider provider,
  TargetLanguage target,
  String origSig,
) {
  if (origSig.isEmpty) return;
  final key = _injectedOnceKey(provider, target, origSig);
  _injectedOnceSigs.remove(key);
  _injectedOnceSigs.add(key);
  while (_injectedOnceSigs.length > _injectedOnceMaxEntries) {
    _injectedOnceSigs.remove(_injectedOnceSigs.first);
  }
}

bool _wasInjectedOnce(
  TranslateProvider provider,
  TargetLanguage target,
  String origSig,
) {
  if (origSig.isEmpty) return false;
  final key = _injectedOnceKey(provider, target, origSig);
  if (!_injectedOnceSigs.contains(key)) return false;
  // Refresh LRU order
  _injectedOnceSigs.remove(key);
  _injectedOnceSigs.add(key);
  return true;
}

void _attachShowMoreListener() {
  if (_showMoreClickListener != null) return;
  _showMoreClickListener = ((web.Event event) {
    final target = event.target;
    if (target == null || !target.isA<web.Element>()) return;
    final btn = (target as web.Element).closest('[data-testid="tweet-text-show-more-link"]');
    if (btn == null) return;

    // Capture the sibling tweetText before X removes the "Show more" button.
    final tweetText = btn.parentElement?.querySelector('[data-testid="tweetText"]') ??
        btn.closest('article[data-testid="tweet"]')?.querySelector('[data-testid="tweetText"]');

    // Reveal hidden original node (or clear stale truncated translation) right
    // after X handles the click so expanded text is immediately visible even
    // before re-translation completes.
    Timer(const Duration(milliseconds: 50), () {
      if (tweetText == null || !tweetText.isConnected) return;
      final isHidden = tweetText.getAttribute(TranslationRenderer.hiddenOrigAttr) == 'true';
      final prevSig = tweetText.getAttribute(TranslationRenderer.origSigAttr);
      final curSig = TextAnalyzer.textSignature(DomFilter.readCleanText(tweetText));
      if ((isHidden && !btn.isConnected) ||
          (prevSig != null && prevSig.isNotEmpty && prevSig != curSig)) {
        TranslationRenderer.resetElementTranslation(tweetText);
      }
    });

    Timer(const Duration(milliseconds: 140), () {
      if (_isExtensionContextValid() && _shouldAutoTranslate()) {
        unawaited(_scanPage(trigger: 'showMore'));
      }
    });
  }).toJS;
  web.document.addEventListener(
    'click',
    _showMoreClickListener!,
    web.AddEventListenerOptions(passive: true),
  );
}

void _detachShowMoreListener() {
  if (_showMoreClickListener == null) return;
  web.document.removeEventListener('click', _showMoreClickListener!);
  _showMoreClickListener = null;
}

void _stopWatchers() {
  _watcher.stop();
  _stabilizer.stop();
  _ytCaptionHook.stop();
  _detachShowMoreListener();
}

void _startWatchers() {
  final body = web.document.body;
  if (body != null) {
    _watcher.start(body);
  }
  _stabilizer.start();
  if (DomFilter.detectSite(web.window.location.hostname) == TargetSite.x) {
    _attachShowMoreListener();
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
  return ChromeApi.isContextValid();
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
    final raw = await ChromeApi.syncStorageGet(BilinguaXConfig.storageKeys);
    if (raw != null) {
      return BilinguaXConfig.fromMap(raw, defaultTargetLanguage: osDefault);
    }
  } catch (err) {
    if (ChromeApi.isInvalidatedError(err)) {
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
    final map = await ChromeApi.sendRuntimeMessage({
      'action': 'translateBatch',
      'texts': texts,
      'provider': provider.id,
      'targetLanguage': target.id,
      'enableLogging': _config.enableLogging,
    });
    if (map is Map && map['ok'] == true && map['translations'] is List) {
      final rawList = map['translations'] as List;
      final cachedCount = map['cachedCount'] is int ? map['cachedCount'] as int : 0;
      final apiCalls = map['apiCalls'] is int ? map['apiCalls'] as int : 0;
      final partialError = map['error']?.toString();
      BilinguaXLogger.info(
        'content',
        'Batch [${provider.id}:${target.id}] resolved ${rawList.length} item(s): '
            'cached=$cachedCount apiCalls=$apiCalls',
      );
      return _BatchResult(
        rawList
            .map((item) => item is String && item.trim().isNotEmpty ? item.trim() : null)
            .toList(),
        partialError,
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
    if (ChromeApi.isInvalidatedError(err)) {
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

int _countInjectedNodes() => TranslationRenderer.countInjectedNodes(web.document);

int _clearInjectedNodes() {
  _stabilizer.clearPending();
  _injectedOnceSigs.clear();
  _captionHook.clearOverlays(web.document);
  final ytCleared = _ytCaptionHook.clearOverlays(web.document);
  final domCleared = TranslationRenderer.clearInjectedNodes(web.document);
  final clearedCount = ytCleared + domCleared;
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

bool _isManualTrigger(String trigger) {
  return trigger == 'popup:translate' ||
      trigger == 'target:updated' ||
      trigger == 'whitelist:updated' ||
      trigger == 'config:updated' ||
      trigger == 'showMore';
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

PendingDomInjection _buildDomInjection({
  required web.Element element,
  required bool isSubtitle,
  required List<String> paragraphs,
  required List<String?> slice,
  required int generation,
  required BilinguaXConfig configSnapshot,
  String origSig = '',
}) {
  return PendingDomInjection(
    element: element,
    generation: generation,
    isSubtitle: isSubtitle,
    paragraphs: paragraphs,
    apply: () {
      bool inserted;
      if (paragraphs.length >= 2) {
        inserted = TranslationRenderer.appendInterleavedTranslation(
          element,
          paragraphs,
          slice,
          configSnapshot,
          onShowMore: () {
            if (_isExtensionContextValid() && _config.enabled) {
              unawaited(_scanPage(trigger: 'showMore'));
            }
          },
        );
      } else {
        final firstTranslated = slice.firstWhere(
          (item) => item != null && item.isNotEmpty,
          orElse: () => null,
        );
        if (firstTranslated == null) return false;
        inserted = TranslationRenderer.appendTranslation(
          element,
          firstTranslated,
          configSnapshot,
        );
      }
      if (inserted && !isSubtitle && origSig.isNotEmpty) {
        _markInjectedOnce(configSnapshot.provider, configSnapshot.targetLanguage, origSig);
      }
      return inserted;
    },
  );
}

/// Synchronously restores cached translations on X virtualizer cells that were
/// previously translated, unmounted while off-screen, and just remounted by X.
///
/// Running inside the `MutationObserver` microtask (before layout/paint and
/// before X's `ResizeObserver` measures the remounted cell) ensures the cell's
/// DOM height matches the expanded height X's VirtualScroller already cached,
/// eliminating remount shrink-and-bounce scroll jumps.
void _restoreRemountedXCells(List<web.Element> addedElements) {
  if (_injectedOnceSigs.isEmpty ||
      !_isExtensionContextValid() ||
      !_shouldAutoTranslate() ||
      _isExcludedPage()) {
    return;
  }
  if (DomFilter.detectSite(web.window.location.hostname) != TargetSite.x) {
    return;
  }

  final configSnapshot = _config;
  final provider = configSnapshot.provider;
  final target = configSnapshot.targetLanguage;
  var restored = 0;

  void tryRestore(web.Element el) {
    if (!el.isConnected) return;
    if (el.getAttribute(DomFilter.processedAttr) == 'true' ||
        el.classList.contains(DomFilter.translationClass) ||
        el.closest('.${DomFilter.translationClass}') != null) {
      return;
    }
    if (el.closest('[data-testid="twitterArticleReadView"]') != null) return;

    final rawText = DomFilter.readCleanText(el);
    if (rawText.isEmpty) return;
    final sig = TextAnalyzer.textSignature(rawText);
    if (!_wasInjectedOnce(provider, target, sig)) return;

    final langHint = (el.getAttribute('lang') ??
            el.closest('[lang]')?.getAttribute('lang') ??
            '')
        .trim()
        .toLowerCase();
    final splitRaw = DomFilter.splitParagraphs(rawText);
    final paragraphs = splitRaw.length >= 2 ? splitRaw : <String>[rawText];
    final slice = <String?>[];
    var anyTranslated = false;

    for (final para in paragraphs) {
      final skipPara = paragraphs.length >= 2 &&
          (DomFilter.isLinkOnlyParagraph(para) ||
              DomFilter.countTranslatableUnits(para, langHint: langHint) == 0 ||
              DomFilter.isAlreadyTargetLanguage(para, target, langHint: langHint));
      if (skipPara) {
        slice.add(null);
        continue;
      }
      final cached = _readPageCache(provider, target, para);
      if (cached == null) {
        // Incomplete cache — let normal scan handle it rather than half-rendering.
        return;
      }
      slice.add(cached);
      anyTranslated = true;
    }
    if (!anyTranslated) return;

    el.setAttribute(DomFilter.processedAttr, 'true');
    el.setAttribute(TranslationRenderer.origSigAttr, sig);

    final ok = paragraphs.length >= 2
        ? TranslationRenderer.appendInterleavedTranslation(
            el,
            paragraphs,
            slice,
            configSnapshot,
            onShowMore: () {
              if (_isExtensionContextValid() && _config.enabled) {
                unawaited(_scanPage(trigger: 'showMore'));
              }
            },
          )
        : TranslationRenderer.appendTranslation(
            el,
            slice.firstWhere((s) => s != null && s.isNotEmpty)!,
            configSnapshot,
          );
    if (ok) {
      restored += 1;
    } else {
      TranslationRenderer.unlockElement(el);
    }
  }

  for (final root in addedElements) {
    if (!root.isConnected) continue;
    if (DomFilter.isXPostNode(root)) {
      tryRestore(root);
    }
    final nested = root.querySelectorAll('[data-testid="tweetText"]');
    for (var i = 0; i < nested.length; i++) {
      final node = nested.item(i);
      if (node is web.Element) {
        tryRestore(node);
      }
    }
  }

  if (restored > 0) {
    BilinguaXLogger.info(
      'scroll',
      'Synchronously restored $restored remounted X cell(s) before paint',
    );
  }
}

Future<_ScanResult> _runScan({required String trigger}) async {
  _isScanning = true;
  _rescanPending = false;
  final myGen = _scanGeneration;
  final configSnapshot = _config;
  final scanProvider = configSnapshot.provider;
  final scanTarget = configSnapshot.targetLanguage;
  final manual = _isManualTrigger(trigger);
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

    final rawCandidates = DomFilter.queryCandidates(web.document, site, configSnapshot);
    final candidates = _stabilizer.filterAndPrioritizeCandidates(
      rawCandidates,
      site: site,
      isManualTrigger: manual,
    );

    BilinguaXLogger.info(
      'content',
      'Scan start ($trigger) host=$hostname site=${site.name} provider=${scanProvider.id} '
          'minWords=${configSnapshot.minWords} raw=${rawCandidates.length} inWindow=${candidates.length}',
    );

    final readyFromPageCache = <PendingDomInjection>[];
    final queued = <_QueuedCandidate>[];
    final batchedTexts = <String>[];

    for (final element in candidates) {
      final isXPost = DomFilter.isXPostNode(element);
      final rawText = DomFilter.readCleanText(element);
      final currentSig = TextAnalyzer.textSignature(rawText);

      // Re-translate X posts whose text expanded/changed (e.g. after clicking Show more).
      if (isXPost &&
          !element.classList.contains(DomFilter.translationClass) &&
          element.getAttribute(DomFilter.processedAttr) == 'true') {
        final prevSig = element.getAttribute(TranslationRenderer.origSigAttr);
        if (prevSig != null && prevSig.isNotEmpty && prevSig != currentSig) {
          BilinguaXLogger.info('content', 'X post text changed (Show more/less); re-translating.');
          TranslationRenderer.resetElementTranslation(element);
        }
      }

      final verdict = DomFilter.evaluate(element, configSnapshot);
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

      final localUncached = <String>[];
      final localIndices = <int>[];
      final cachedSlice = <String?>[];
      var translatableCount = 0;

      for (final para in effectiveParagraphs) {
        final skipPara = effectiveParagraphs.length >= 2 &&
            (DomFilter.isLinkOnlyParagraph(para) ||
                DomFilter.countTranslatableUnits(para, langHint: langHint) == 0 ||
                DomFilter.isAlreadyTargetLanguage(para, scanTarget, langHint: langHint));
        if (skipPara) {
          localIndices.add(-1);
          cachedSlice.add(null);
          continue;
        }
        translatableCount += 1;
        final cached = _readPageCache(scanProvider, scanTarget, para);
        if (cached != null) {
          localIndices.add(-1);
          cachedSlice.add(cached);
        } else {
          localIndices.add(localUncached.length);
          localUncached.add(para);
          cachedSlice.add(null);
        }
      }

      if (translatableCount == 0) {
        skipped += 1;
        continue;
      }

      if (localUncached.isEmpty) {
        element.setAttribute(DomFilter.processedAttr, 'true');
        element.setAttribute(TranslationRenderer.origSigAttr, currentSig);
        readyFromPageCache.add(
          _buildDomInjection(
            element: element,
            isSubtitle: isSubtitle,
            paragraphs: effectiveParagraphs,
            slice: cachedSlice,
            generation: myGen,
            configSnapshot: configSnapshot,
            origSig: currentSig,
          ),
        );
      } else {
        if (!manual && queued.length >= _maxNetworkPostsPerScan) {
          // Keep network batches lean so visible posts finish quickly; schedule
          // a follow-up scan to preload remaining below-viewport posts.
          _rescanPending = true;
          continue;
        }
        final baseIdx = batchedTexts.length;
        batchedTexts.addAll(localUncached);
        final batchIndices = [
          for (final idx in localIndices) idx < 0 ? -1 : baseIdx + idx,
        ];
        element.setAttribute(DomFilter.processedAttr, 'true');
        element.setAttribute(TranslationRenderer.origSigAttr, currentSig);
        BilinguaXLogger.info(
          'filter',
          'QUEUE <${element.tagName.toLowerCase()}> (${verdict.wordCount}w, ${effectiveParagraphs.length}p, fetch=${localUncached.length}) '
              'text="${BilinguaXLogger.snippet(rawText)}"',
        );
        queued.add(
          _QueuedCandidate(
            element: element,
            isSubtitle: isSubtitle,
            paragraphs: effectiveParagraphs,
            batchIndices: batchIndices,
            cachedSlice: cachedSlice,
          ),
        );
      }
    }

    // Inject instant page-cache hits immediately without waiting for network I/O.
    if (readyFromPageCache.isNotEmpty) {
      translatedNow += _stabilizer.applyOrQueueBatch(
        readyFromPageCache,
        site: site,
        forceImmediate: manual,
      );
    }

    if (queued.isNotEmpty) {
      final batchRes = await _requestBatchTranslationResult(
        batchedTexts,
        scanProvider,
        scanTarget,
      );

      // Ignore results invalidated by Show Origin, blacklist, or an engine switch.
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
          TranslationRenderer.unlockElement(entry.element);
        }
        failed = queued.length;
        lastError = batchRes.error ?? 'Translation request failed (${scanProvider.label})';
      } else {
        if (batchRes.error != null) {
          lastError = batchRes.error;
        }
        final readyFromNetwork = <PendingDomInjection>[];
        for (final entry in queued) {
          final slice = List<String?>.from(entry.cachedSlice);
          for (var p = 0; p < entry.batchIndices.length; p++) {
            final idx = entry.batchIndices[p];
            if (idx < 0) continue;
            final candidate = idx < translations.length ? translations[idx] : null;
            if (candidate != null &&
                isUntranslatedEcho(entry.paragraphs[p], candidate, scanTarget)) {
              BilinguaXLogger.warn(
                'content',
                'Discarded untranslated echo for target=${scanTarget.id}: '
                    '"${BilinguaXLogger.snippet(entry.paragraphs[p])}"',
              );
              slice[p] = null;
            } else if (candidate != null && candidate.isNotEmpty) {
              _writePageCache(scanProvider, scanTarget, entry.paragraphs[p], candidate);
              slice[p] = candidate;
            } else {
              slice[p] = null;
            }
          }

          if (slice.any((item) => item != null && item.isNotEmpty)) {
            readyFromNetwork.add(
              _buildDomInjection(
                element: entry.element,
                isSubtitle: entry.isSubtitle,
                paragraphs: entry.paragraphs,
                slice: slice,
                generation: myGen,
                configSnapshot: configSnapshot,
                origSig: entry.element.getAttribute(TranslationRenderer.origSigAttr) ?? '',
              ),
            );
          } else {
            failed += 1;
            lastError ??= 'Empty translation returned by ${scanProvider.label}';
            TranslationRenderer.unlockElement(entry.element);
          }
        }

        if (readyFromNetwork.isNotEmpty) {
          translatedNow += _stabilizer.applyOrQueueBatch(
            readyFromNetwork,
            site: site,
            forceImmediate: manual,
          );
        }
      }
    }

    final totalInjected = _countInjectedNodes();
    _isTranslated = totalInjected > 0;
    watch.stop();

    BilinguaXLogger.info(
      'content',
      'Scan done ($trigger) in ${watch.elapsedMilliseconds}ms: '
          'added=$translatedNow deferred=${_stabilizer.pendingCount} '
          'failed=$failed skipped=$skipped totalInjected=$totalInjected'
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
    if (ChromeApi.isInvalidatedError(err)) {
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
    if (_rescanPending &&
        !_stabilizer.isUserScrolling &&
        _shouldAutoTranslate() &&
        _isExtensionContextValid()) {
      _rescanPending = false;
      final next = _runScan(trigger: 'queued');
      _activeScanFuture = next;
      unawaited(next);
    } else {
      _activeScanFuture = null;
    }
  }
}

void _replyAfterScan(
  Future<_ScanResult> scanFuture,
  JSFunction sendResponse,
) {
  scanFuture.then((result) {
    if (!_isExtensionContextValid()) return;
    sendResponse.callAsFunction(null, _scanResponsePayload(result).jsify());
  }).catchError((Object err) {
    if (ChromeApi.isInvalidatedError(err)) {
      _handleContextInvalidated(err);
      return;
    }
    BilinguaXLogger.error('content', 'Popup-triggered scan failed', err);
    sendResponse.callAsFunction(null, {'ok': false, 'error': err.toString()}.jsify());
  });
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

  _stabilizer = ScrollStabilizer(
    getGeneration: () => _scanGeneration,
    onScrollSettled: () {
      if (!_isExtensionContextValid()) {
        _handleContextInvalidated();
        return;
      }
      if (!_shouldAutoTranslate()) return;
      unawaited(_scanPage(trigger: 'scroll'));
    },
  );

  _watcher = MutationWatcher(
    onNodesAdded: _restoreRemountedXCells,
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

  ChromeApi.addRuntimeMessageListener((message, _sender, sendResponse) {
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
      final prevMinWords = _config.minWords;
      final prevSkipUi = _config.skipUiComponents;
      if (map['config'] is Map) {
        _config = BilinguaXConfig.fromMap(map['config'] as Map);
        BilinguaXLogger.enabled = _config.enableLogging;
      }
      _sitePolicy = _config.resolveDomainPolicy(web.window.location.hostname);
      final engineChanged =
          prevProvider != _config.provider || prevTarget != _config.targetLanguage;
      final filterChanged =
          prevMinWords != _config.minWords || prevSkipUi != _config.skipUiComponents;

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
            (engineChanged || filterChanged) &&
            (_countInjectedNodes() > 0 ||
                _isScanning ||
                _sitePolicy == DomainPolicy.whitelisted)) {
          _clearInjectedNodes();
          _config = _config.copyWith(enabled: true);
          _startWatchers();
          _replyAfterScan(
            _scanPage(
              trigger: engineChanged ? 'target:updated' : 'config:updated',
              waitForInFlight: true,
            ),
            sendResponse,
          );
          return true.toJS;
        }
        if (_sitePolicy == DomainPolicy.whitelisted) {
          _config = _config.copyWith(enabled: true);
          _startWatchers();
          if (prevPolicy != DomainPolicy.whitelisted || _countInjectedNodes() == 0) {
            _replyAfterScan(
              _scanPage(trigger: 'whitelist:updated', waitForInFlight: true),
              sendResponse,
            );
            return true.toJS;
          }
        } else if (prevPolicy == DomainPolicy.whitelisted) {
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

      _replyAfterScan(
        _scanPage(trigger: 'popup:translate', waitForInFlight: true),
        sendResponse,
      );
      return true.toJS;
    }

    return false.toJS;
  });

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

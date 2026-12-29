import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import '../core/dom_filter.dart';
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'youtube_caption_cues.dart';

typedef TranslateYouTubeCueCallback = Future<String?> Function(String text);
typedef TranslateYouTubeBatchCallback = Future<List<String?>?> Function(List<String> texts);

/// Dedicated live caption translator for YouTube.
///
/// Tracks `.caption-window` / `.captions-text` inside
/// `.ytp-caption-window-container` using a non-starving throttled observer
/// independent from full-page scans. Mirrors X's 5-cue lookahead prefetching by
/// reading YouTube's `/api/timedtext` resource (or `<video>.textTracks` fallback)
/// and batching upcoming cues ahead of playback, while matching the translated
/// caption font size to the original English text in yellow.
class YouTubeCaptionHook {
  YouTubeCaptionHook({
    required this.getConfig,
    required this.isContextValid,
    required this.translateCue,
    this.translateBatch,
  });

  final BilinguaXConfig Function() getConfig;
  final bool Function() isContextValid;
  final TranslateYouTubeCueCallback translateCue;
  final TranslateYouTubeBatchCallback? translateBatch;

  static const String subtitleClass = 'bilinguax-yt-subtitle';
  static const String expandedWindowClass = 'bilinguax-yt-expanded';
  static const String _lastTextAttr = 'data-bilinguax-last-yt-sub';
  static const String _pendingAttr = 'data-bilinguax-yt-pending';
  static const String _renderedForAttr = 'data-bilinguax-rendered-for';
  static const String _videoHookedAttr = 'data-bilinguax-yt-video-hooked';
  static const String _containerSelector = '.ytp-caption-window-container';
  static const String _yellowColor = '#fef08a';
  static const int prefetchCount = 5;
  static const int _prefetchRefillThreshold = 3;
  static const int _maxCacheEntries = 300;

  static final RegExp _multiNewlinePattern = RegExp(r'\n{2,}');

  web.MutationObserver? _observer;
  web.Element? _observedContainer;
  Timer? _throttleTimer;
  final List<Timer> _toggleSyncTimers = <Timer>[];
  web.Document? _toggleDoc;
  JSFunction? _keydownListener;
  JSFunction? _ccClickListener;

  final Map<String, String> _cache = <String, String>{};
  final Set<String> _inFlightKeys = <String>{};
  final Map<String, int> _failedAtMs = <String, int>{};
  static const int _retryCooldownMs = 2000;
  List<YtCaptionCue> _cues = const <YtCaptionCue>[];
  String _activeVideoId = '';
  String _loadedTimedTextUrl = '';
  String _loadingTimedTextUrl = '';
  int _generation = 0;

  void _putCache(String key, String value) {
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }

  String _cacheKey(BilinguaXConfig config, String text) {
    final norm = normalizeYouTubeCaptionKey(text);
    return '${config.provider.id}::${config.targetLanguage.id}::$norm';
  }

  bool _isCueEligible(String text, BilinguaXConfig config) {
    final clean = normalizeYouTubeCaptionText(text);
    if (clean.isEmpty) return false;
    final wordCount = DomFilter.countTranslatableUnits(clean);
    if (wordCount == 0 ||
        DomFilter.isAlreadyTargetLanguage(clean, config.targetLanguage)) {
      return false;
    }
    if (!config.allowShortSubtitles && wordCount < config.minWords) return false;
    return true;
  }

  void _resetForVideo(String nextVideoId) {
    _generation += 1;
    _activeVideoId = nextVideoId;
    _cues = const <YtCaptionCue>[];
    _loadedTimedTextUrl = '';
    _loadingTimedTextUrl = '';
    _inFlightKeys.clear();
    _failedAtMs.clear();
  }

  bool _isInRetryCooldown(String key) {
    final failedAt = _failedAtMs[key];
    if (failedAt == null) return false;
    final elapsed = DateTime.now().millisecondsSinceEpoch - failedAt;
    if (elapsed >= _retryCooldownMs) {
      _failedAtMs.remove(key);
      return false;
    }
    return true;
  }

  void _clearPendingForKeys(web.Document document, BilinguaXConfig config, Iterable<String> keys) {
    final keySet = keys.toSet();
    if (keySet.isEmpty) return;
    final container = document.querySelector(_containerSelector);
    if (container == null) return;
    final windows = container.querySelectorAll('.caption-window');
    for (var i = 0; i < windows.length; i++) {
      final win = windows.item(i);
      if (win is! web.Element) continue;
      final pending = win.getAttribute(_pendingAttr);
      if (pending == null || pending.isEmpty) continue;
      if (keySet.contains(_cacheKey(config, pending))) {
        win.removeAttribute(_pendingAttr);
      }
    }
  }

  bool _isWindowHidden(web.Element win) {
    if (win.hasAttribute('hidden') || win.getAttribute('aria-hidden') == 'true') {
      return true;
    }
    if (win is web.HTMLElement) {
      if (win.style.display == 'none' || win.style.visibility == 'hidden') {
        return true;
      }
    }
    return false;
  }

  void _syncVideoId(web.Document document) {
    final vid = extractYouTubeVideoId(document.location?.href ?? '');
    if (vid != _activeVideoId) {
      _resetForVideo(vid);
    }
  }

  String _readCaptionText(web.Element captionsText) {
    final visualLines = captionsText.querySelectorAll('.caption-visual-line');
    if (visualLines.length > 0) {
      final parts = <String>[];
      for (var i = 0; i < visualLines.length; i++) {
        final line = visualLines.item(i);
        if (line is! web.Element) continue;
        final text = normalizeYouTubeCaptionText(line.textContent ?? '');
        if (text.isNotEmpty) {
          parts.add(text);
        }
      }
      if (parts.isNotEmpty) {
        final buf = StringBuffer(parts.first);
        for (var i = 1; i < parts.length; i++) {
          final line = parts[i];
          final isSpeakerBreak =
              line.startsWith('-') || line.startsWith('—') || line.startsWith('>>');
          buf.write(isSpeakerBreak ? '\n' : ' ');
          buf.write(line);
        }
        return buf.toString().replaceAll(_multiNewlinePattern, '\n').trim();
      }
    }

    final segments = captionsText.querySelectorAll('.ytp-caption-segment');
    if (segments.length > 0) {
      final parts = <String>[];
      for (var i = 0; i < segments.length; i++) {
        final seg = segments.item(i);
        if (seg is! web.Element) continue;
        final text = normalizeYouTubeCaptionText(seg.textContent ?? '');
        if (text.isNotEmpty) {
          parts.add(text);
        }
      }
      if (parts.isNotEmpty) {
        return parts.join(' ').trim();
      }
    }

    return normalizeYouTubeCaptionText(captionsText.textContent ?? '');
  }

  web.HTMLElement? _findSubtitleNode(web.Element captionWindow) {
    final existing = captionWindow.querySelector('.$subtitleClass');
    return existing is web.HTMLElement ? existing : null;
  }

  void _applyMatchedCaptionStyle(web.Element captionWindow, web.HTMLElement node) {
    final sample = captionWindow.querySelector('.ytp-caption-segment') ??
        captionWindow.querySelector('.captions-text');
    if (sample != null) {
      final origSize = web.window.getComputedStyle(sample).fontSize.trim();
      if (origSize.isNotEmpty) {
        node.style.fontSize = origSize;
      } else {
        node.style.removeProperty('font-size');
      }
    } else {
      node.style.removeProperty('font-size');
    }
    node.style.color = _yellowColor;
    node.style.opacity = '1';
  }

  void _renderSubtitle(web.Element captionWindow, String origText, String translatedText) {
    final config = getConfig();
    var node = _findSubtitleNode(captionWindow);
    if (node == null) {
      final created = web.document.createElement('div')
        ..className = '${DomFilter.translationClass} bilinguax-subtitle $subtitleClass';
      if (created is! web.HTMLElement) return;
      captionWindow.appendChild(created);
      node = created;
    }

    captionWindow.classList.add(expandedWindowClass);
    node.setAttribute('lang', config.targetLanguage.htmlLang);
    if (config.targetLanguage.isRtl) {
      node.setAttribute('dir', 'rtl');
    } else {
      node.removeAttribute('dir');
    }
    node.setAttribute('data-bilinguax-provider', config.provider.id);
    node.setAttribute('data-bilinguax-target', config.targetLanguage.id);
    node.setAttribute(_renderedForAttr, origText);
    _applyMatchedCaptionStyle(captionWindow, node);
    node.textContent = translatedText;
  }

  void _removeSubtitle(web.Element captionWindow) {
    captionWindow.classList.remove(expandedWindowClass);
    captionWindow.removeAttribute(_lastTextAttr);
    captionWindow.removeAttribute(_pendingAttr);
    _findSubtitleNode(captionWindow)?.remove();
  }

  web.HTMLVideoElement? _findVideo(web.Document document) {
    final mainVideo = document.querySelector('video.html5-main-video');
    if (mainVideo is web.HTMLVideoElement) return mainVideo;
    final anyVideo = document.querySelector('video');
    return anyVideo is web.HTMLVideoElement ? anyVideo : null;
  }

  void _scheduleToggleSyncBurst(web.Document document) {
    for (final timer in _toggleSyncTimers) {
      timer.cancel();
    }
    _toggleSyncTimers.clear();
    _failedAtMs.clear();

    for (final delayMs in const <int>[60, 220, 550, 1000]) {
      _toggleSyncTimers.add(
        Timer(Duration(milliseconds: delayMs), () {
          if (!isContextValid()) {
            stop();
            return;
          }
          if (!getConfig().enabled) return;
          attachAndSync(document);
        }),
      );
    }
  }

  void _hookCaptionToggleListeners(web.Document document) {
    if (_toggleDoc != null && _toggleDoc!.isSameNode(document)) return;
    _unhookCaptionToggleListeners();
    _toggleDoc = document;

    _keydownListener = ((web.Event event) {
      if (!isContextValid() || !getConfig().enabled) return;
      final kb = event as web.KeyboardEvent;
      if (kb.ctrlKey || kb.metaKey || kb.altKey) return;
      final key = kb.key.toLowerCase();
      if (key != 'c') return;
      final target = kb.target;
      if (target != null &&
          target.isA<web.Node>() &&
          (target as web.Node).nodeType == web.Node.ELEMENT_NODE) {
        final el = target as web.Element;
        final tag = el.tagName.toUpperCase();
        if (tag == 'INPUT' ||
            tag == 'TEXTAREA' ||
            tag == 'SELECT' ||
            (el.isA<web.HTMLElement>() && (el as web.HTMLElement).isContentEditable) ||
            el.closest('[contenteditable="true"]') != null) {
          return;
        }
      }
      _scheduleToggleSyncBurst(document);
    }).toJS;

    _ccClickListener = ((web.Event event) {
      if (!isContextValid() || !getConfig().enabled) return;
      final target = event.target;
      if (target != null &&
          target.isA<web.Node>() &&
          (target as web.Node).nodeType == web.Node.ELEMENT_NODE &&
          (target as web.Element).closest('.ytp-subtitles-button') != null) {
        _scheduleToggleSyncBurst(document);
      }
    }).toJS;

    document.addEventListener('keydown', _keydownListener!, true.toJS);
    document.addEventListener('click', _ccClickListener!, true.toJS);
  }

  void _unhookCaptionToggleListeners() {
    for (final timer in _toggleSyncTimers) {
      timer.cancel();
    }
    _toggleSyncTimers.clear();
    if (_toggleDoc != null) {
      if (_keydownListener != null) {
        _toggleDoc!.removeEventListener('keydown', _keydownListener!, true.toJS);
      }
      if (_ccClickListener != null) {
        _toggleDoc!.removeEventListener('click', _ccClickListener!, true.toJS);
      }
    }
    _toggleDoc = null;
    _keydownListener = null;
    _ccClickListener = null;
  }

  void _hookVideoEvents(web.Document document) {
    final video = _findVideo(document);
    if (video == null || video.getAttribute(_videoHookedAttr) == 'true') return;
    video.setAttribute(_videoHookedAttr, 'true');

    video.addEventListener(
      'timeupdate',
      ((web.Event _event) {
        if (!isContextValid() || !getConfig().enabled) return;
        syncCaptions(document);
        _prefetchUpcomingCues(document, getConfig());
      }).toJS,
    );
    video.addEventListener(
      'seeked',
      ((web.Event _event) {
        if (!isContextValid() || !getConfig().enabled) return;
        _failedAtMs.clear();
        syncCaptions(document);
        _prefetchUpcomingCues(document, getConfig());
      }).toJS,
    );
  }

  void _ensureTimedTextLoaded(web.Document document) {
    final urls = <String>[];
    try {
      final entries = web.window.performance.getEntriesByType('resource').toDart;
      for (final entry in entries) {
        final name = entry.name;
        if (name.contains('/api/timedtext')) {
          urls.add(name);
        }
      }
    } catch (_) {
      return;
    }

    final bestUrl = pickLatestTimedTextUrl(urls, videoId: _activeVideoId);
    if (bestUrl == null ||
        bestUrl == _loadedTimedTextUrl ||
        bestUrl == _loadingTimedTextUrl) {
      return;
    }

    _loadingTimedTextUrl = bestUrl;
    final gen = _generation;
    final videoId = _activeVideoId;
    unawaited(_fetchTimedText(document, bestUrl, videoId, gen));
  }

  Future<void> _fetchTimedText(
    web.Document document,
    String url,
    String videoId,
    int gen,
  ) async {
    try {
      final response = await web.window.fetch(url.toJS).toDart;
      if (!response.ok) return;
      final body = (await response.text().toDart).toDart;
      if (!isContextValid() || gen != _generation || videoId != _activeVideoId) return;

      final parsed = parseYouTubeTimedText(body);
      if (parsed.isEmpty) return;

      _cues = parsed;
      _loadedTimedTextUrl = url;
      BilinguaXLogger.info(
        'youtube',
        'Loaded ${parsed.length} timedtext cue(s) for 5-cue prefetching',
      );
      if (getConfig().enabled) {
        _prefetchUpcomingCues(document, getConfig());
      }
    } catch (err) {
      BilinguaXLogger.warn('youtube', 'Timedtext prefetch load skipped: $err');
    } finally {
      if (_loadingTimedTextUrl == url) {
        _loadingTimedTextUrl = '';
      }
    }
  }

  List<YtCaptionCue> _readTrackFallbackCues(web.Document document) {
    final video = _findVideo(document);
    if (video == null) return const <YtCaptionCue>[];
    final out = <YtCaptionCue>[];
    try {
      final tracksAny = (video as JSObject).getProperty<JSAny?>('textTracks'.toJS);
      if (tracksAny == null || !tracksAny.isA<JSObject>()) return out;
      final tracks = tracksAny as JSObject;
      final trackCountAny = tracks.getProperty<JSAny?>('length'.toJS);
      final trackCount = (trackCountAny != null && trackCountAny.isA<JSNumber>())
          ? (trackCountAny as JSNumber).toDartInt
          : 0;
      for (var t = 0; t < trackCount; t++) {
        final trackAny = tracks.getProperty<JSAny?>(t.toJS);
        if (trackAny == null || !trackAny.isA<JSObject>()) continue;
        final cuesAny = (trackAny as JSObject).getProperty<JSAny?>('cues'.toJS);
        if (cuesAny == null || !cuesAny.isA<JSObject>()) continue;
        final cuesObj = cuesAny as JSObject;
        final lenAny = cuesObj.getProperty<JSAny?>('length'.toJS);
        final len = (lenAny != null && lenAny.isA<JSNumber>())
            ? (lenAny as JSNumber).toDartInt
            : 0;
        if (len == 0) continue;
        for (var i = 0; i < len; i++) {
          final cAny = cuesObj.getProperty<JSAny?>(i.toJS);
          if (cAny == null || !cAny.isA<JSObject>()) continue;
          final c = cAny as JSObject;
          final textAny = c.getProperty<JSAny?>('text'.toJS);
          final startAny = c.getProperty<JSAny?>('startTime'.toJS);
          final endAny = c.getProperty<JSAny?>('endTime'.toJS);
          final text = (textAny != null && textAny.isA<JSString>())
              ? normalizeYouTubeCaptionText((textAny as JSString).toDart)
              : '';
          if (text.isEmpty) continue;
          final start = (startAny != null && startAny.isA<JSNumber>())
              ? (startAny as JSNumber).toDartDouble
              : 0.0;
          final end = (endAny != null && endAny.isA<JSNumber>())
              ? (endAny as JSNumber).toDartDouble
              : start + 2.5;
          out.add(YtCaptionCue(startTime: start, endTime: end, text: text));
        }
        if (out.isNotEmpty) break;
      }
    } catch (_) {
      return const <YtCaptionCue>[];
    }
    return out;
  }

  int _findStartCueIndex(
    List<YtCaptionCue> cues,
    web.Document document, {
    String? currentText,
  }) {
    if (cues.isEmpty) return -1;

    final normCurrent =
        currentText != null ? normalizeYouTubeCaptionKey(currentText) : '';
    final video = _findVideo(document);
    final currentTime = video?.currentTime ?? -1.0;

    if (currentTime >= 0) {
      for (var i = 0; i < cues.length; i++) {
        if (cues[i].endTime >= currentTime) {
          return i;
        }
      }
    }

    if (normCurrent.isNotEmpty) {
      for (var i = 0; i < cues.length; i++) {
        final normCue = normalizeYouTubeCaptionKey(cues[i].text);
        if (normCue == normCurrent ||
            (normCue.length >= 6 && normCurrent.contains(normCue)) ||
            (normCurrent.length >= 6 && normCue.contains(normCurrent))) {
          return i;
        }
      }
    }

    return -1;
  }

  /// Prefetches up to [prefetchCount] (5) upcoming cues in one batched request
  /// and refills when remaining uncached cues in the lookahead window reach the
  /// threshold, mirroring X video caption prefetching.
  Set<String> _prefetchUpcomingCues(
    web.Document document,
    BilinguaXConfig config, {
    String? currentText,
  }) {
    final activeCues = _cues.isNotEmpty ? _cues : _readTrackFallbackCues(document);
    if (activeCues.isEmpty) return const <String>{};

    final startIdx = _findStartCueIndex(
      activeCues,
      document,
      currentText: currentText,
    );
    if (startIdx < 0) return const <String>{};

    final windowEnd = (startIdx + prefetchCount).clamp(0, activeCues.length);
    var missingInWindow = 0;
    var firstCueUncached = false;

    for (var i = startIdx; i < windowEnd; i++) {
      final text = activeCues[i].text;
      if (!_isCueEligible(text, config)) continue;
      final key = _cacheKey(config, text);
      final cached = _cache[key];
      if (cached == null && !_inFlightKeys.contains(key)) {
        missingInWindow += 1;
        if (i == startIdx) firstCueUncached = true;
      }
    }

    if (!firstCueUncached && missingInWindow < _prefetchRefillThreshold) {
      return const <String>{};
    }

    final batchTexts = <String>[];
    final batchKeys = <String>[];
    final queuedKeys = <String>{};

    for (var i = startIdx; i < windowEnd; i++) {
      final text = activeCues[i].text;
      if (!_isCueEligible(text, config)) continue;
      final key = _cacheKey(config, text);
      if (_cache.containsKey(key) || _inFlightKeys.contains(key)) continue;
      if (queuedKeys.add(key)) {
        batchKeys.add(key);
        batchTexts.add(text);
      }
    }

    if (batchTexts.isEmpty) return const <String>{};
    final gen = _generation;
    for (final k in batchKeys) {
      _inFlightKeys.add(k);
    }

    BilinguaXLogger.info(
      'youtube',
      'Prefetching ${batchTexts.length} cue(s): "${BilinguaXLogger.snippet(batchTexts.first)}"',
    );
    unawaited(_executePrefetchBatch(document, batchKeys, batchTexts, gen));
    return queuedKeys;
  }

  Future<void> _executePrefetchBatch(
    web.Document document,
    List<String> keys,
    List<String> texts,
    int gen,
  ) async {
    final failedKeys = <String>[];
    try {
      List<String?>? results;
      if (translateBatch != null) {
        results = await translateBatch!(texts);
      } else {
        results = <String?>[];
        for (final text in texts) {
          results.add(await translateCue(text));
        }
      }

      if (!isContextValid() || !getConfig().enabled || gen != _generation) return;
      if (results == null) {
        failedKeys.addAll(keys);
        return;
      }

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < keys.length; i++) {
        final translated = i < results.length ? results[i] : null;
        if (translated == null || translated.trim().isEmpty) {
          failedKeys.add(keys[i]);
          _failedAtMs[keys[i]] = nowMs;
          continue;
        }
        _failedAtMs.remove(keys[i]);
        _putCache(keys[i], translated.trim());
      }
      _applyCachedToActiveWindows(document, getConfig());
    } catch (err) {
      failedKeys.addAll(keys);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final k in keys) {
        _failedAtMs[k] = nowMs;
      }
      BilinguaXLogger.warn('youtube', 'Prefetch batch error: $err');
    } finally {
      for (final k in keys) {
        _inFlightKeys.remove(k);
      }
      if (failedKeys.isNotEmpty) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        for (final k in failedKeys) {
          _failedAtMs.putIfAbsent(k, () => nowMs);
        }
        _clearPendingForKeys(document, getConfig(), failedKeys);
      }
    }
  }

  void _applyCachedToActiveWindows(web.Document document, BilinguaXConfig config) {
    final container = document.querySelector(_containerSelector);
    if (container == null) return;
    final windows = container.querySelectorAll('.caption-window');
    for (var i = 0; i < windows.length; i++) {
      final win = windows.item(i);
      if (win is! web.Element) continue;
      if (_isWindowHidden(win)) continue;
      final captionsText = win.querySelector('.captions-text');
      if (captionsText == null) continue;
      final origText = _readCaptionText(captionsText);
      if (origText.isEmpty) continue;
      final cached = _cache[_cacheKey(config, origText)];
      if (cached != null && cached.isNotEmpty) {
        win.setAttribute(_lastTextAttr, origText);
        win.removeAttribute(_pendingAttr);
        _renderSubtitle(win, origText, cached);
      }
    }
  }

  bool _isOwnMutation(JSArray<web.MutationRecord> records) {
    final list = records.toDart;
    if (list.isEmpty) return true;
    for (final record in list) {
      final target = record.target;
      if (target is web.Element) {
        if (target.classList.contains(subtitleClass) ||
            target.closest('.$subtitleClass') != null) {
          continue;
        }
        return false;
      }
      final parent = target.parentElement;
      if (parent != null &&
          (parent.classList.contains(subtitleClass) ||
              parent.closest('.$subtitleClass') != null)) {
        continue;
      }
      return false;
    }
    return true;
  }

  void _scheduleSync(web.Document document) {
    // Non-starving throttle: keep the scheduled timer alive while captions update rapidly.
    if (_throttleTimer != null) return;
    _throttleTimer = Timer(const Duration(milliseconds: 60), () {
      _throttleTimer = null;
      if (!isContextValid()) {
        stop();
        return;
      }
      syncCaptions(document);
    });
  }

  void _attachContainerObserver(web.Document document, web.Element container) {
    if (_observedContainer != null &&
        _observedContainer!.isConnected &&
        _observedContainer!.isSameNode(container)) {
      return;
    }
    _observer?.disconnect();
    _observedContainer = container;

    final callback = ((JSArray<web.MutationRecord> records, web.MutationObserver _obs) {
      if (_isOwnMutation(records)) return;
      _scheduleSync(document);
    }).toJS;

    _observer = web.MutationObserver(callback)
      ..observe(
        container,
        web.MutationObserverInit(
          childList: true,
          subtree: true,
          characterData: true,
          attributes: true,
          attributeFilter: <JSString>[
            'style'.toJS,
            'hidden'.toJS,
            'aria-hidden'.toJS,
          ].toJS,
        ),
      );
    BilinguaXLogger.info('youtube', 'Attached fast MutationObserver to $_containerSelector');
  }

  void attachAndSync(web.Document document) {
    if (!isContextValid()) {
      stop();
      return;
    }
    _syncVideoId(document);
    _hookCaptionToggleListeners(document);
    _hookVideoEvents(document);
    _ensureTimedTextLoaded(document);
    final container = document.querySelector(_containerSelector);
    if (container != null) {
      _attachContainerObserver(document, container);
    }
    syncCaptions(document);
  }

  void syncCaptions(web.Document document) {
    if (!isContextValid()) {
      stop();
      return;
    }
    final config = getConfig();
    if (!config.enabled) return;

    _syncVideoId(document);
    _hookCaptionToggleListeners(document);
    _hookVideoEvents(document);
    _ensureTimedTextLoaded(document);

    final container = document.querySelector(_containerSelector);
    if (container == null) return;
    _attachContainerObserver(document, container);

    final windows = container.querySelectorAll('.caption-window');
    for (var i = 0; i < windows.length; i++) {
      final win = windows.item(i);
      if (win is! web.Element) continue;
      if (_isWindowHidden(win)) {
        _removeSubtitle(win);
        continue;
      }
      final captionsText = win.querySelector('.captions-text');
      if (captionsText == null) {
        _removeSubtitle(win);
        continue;
      }

      final origText = _readCaptionText(captionsText);
      if (origText.isEmpty) {
        _removeSubtitle(win);
        continue;
      }

      final cacheKey = _cacheKey(config, origText);
      final lastText = win.getAttribute(_lastTextAttr) ?? '';
      final existingNode = _findSubtitleNode(win);
      final existingMatches =
          existingNode != null && existingNode.getAttribute(_renderedForAttr) == origText;
      final isStillPending =
          win.getAttribute(_pendingAttr) == origText && _inFlightKeys.contains(cacheKey);
      if (origText == lastText && (existingMatches || isStillPending)) {
        if (existingMatches) {
          _applyMatchedCaptionStyle(win, existingNode);
        }
        continue;
      }
      if (win.getAttribute(_pendingAttr) == origText && !_inFlightKeys.contains(cacheKey)) {
        win.removeAttribute(_pendingAttr);
      }

      final wordCount = DomFilter.countTranslatableUnits(origText);
      if (wordCount == 0 ||
          DomFilter.isAlreadyTargetLanguage(origText, config.targetLanguage)) {
        _removeSubtitle(win);
        continue;
      }
      if (!config.allowShortSubtitles && wordCount < config.minWords) {
        _removeSubtitle(win);
        continue;
      }

      win.setAttribute(_lastTextAttr, origText);
      final cached = _cache[cacheKey];
      if (cached != null && cached.isNotEmpty) {
        win.removeAttribute(_pendingAttr);
        _renderSubtitle(win, origText, cached);
        _prefetchUpcomingCues(document, config, currentText: origText);
        continue;
      }

      // Drop any stale overlay from a previous cue so a failed or slow request
      // never leaves the wrong translation displayed or blocks retries.
      if (existingNode != null && !existingMatches) {
        existingNode.remove();
        win.classList.remove(expandedWindowClass);
      }

      if (_isInRetryCooldown(cacheKey)) {
        continue;
      }

      final prefetchedKeys = _prefetchUpcomingCues(
        document,
        config,
        currentText: origText,
      );
      if (prefetchedKeys.contains(cacheKey) || _inFlightKeys.contains(cacheKey)) {
        win.setAttribute(_pendingAttr, origText);
        continue;
      }

      win.setAttribute(_pendingAttr, origText);
      BilinguaXLogger.info(
        'youtube',
        'Subtitle (${wordCount}w): "${BilinguaXLogger.snippet(origText)}"',
      );
      unawaited(_translateAndRender(document, win, origText, cacheKey, _generation));
    }
  }

  Future<void> _translateAndRender(
    web.Document document,
    web.Element win,
    String origText,
    String cacheKey,
    int gen,
  ) async {
    _inFlightKeys.add(cacheKey);
    var succeeded = false;
    try {
      final translated = await translateCue(origText);
      if (!isContextValid() || !getConfig().enabled || gen != _generation) return;

      if (translated != null && translated.trim().isNotEmpty) {
        final cleanZh = translated.trim();
        _failedAtMs.remove(cacheKey);
        _putCache(cacheKey, cleanZh);
        succeeded = true;
        // Apply to all active matching windows so a caption window replaced
        // mid-flight (e.g. toggling C off/on rapidly) still receives the result.
        _applyCachedToActiveWindows(document, getConfig());
      } else {
        _failedAtMs[cacheKey] = DateTime.now().millisecondsSinceEpoch;
      }
    } catch (err) {
      _failedAtMs[cacheKey] = DateTime.now().millisecondsSinceEpoch;
      BilinguaXLogger.warn('youtube', 'Cue translation error: $err');
    } finally {
      _inFlightKeys.remove(cacheKey);
      if (!succeeded) {
        _clearPendingForKeys(document, getConfig(), <String>[cacheKey]);
      } else if (win.getAttribute(_pendingAttr) == origText) {
        win.removeAttribute(_pendingAttr);
      }
    }
  }

  int clearOverlays(web.Document document) {
    _generation += 1;
    _inFlightKeys.clear();
    _failedAtMs.clear();
    final nodes = document.querySelectorAll('.$subtitleClass');
    final cleared = nodes.length;
    for (var i = nodes.length - 1; i >= 0; i--) {
      nodes.item(i)?.parentNode?.removeChild(nodes.item(i)!);
    }
    final tracked = document.querySelectorAll(
      '[$_lastTextAttr], [$_pendingAttr], .$expandedWindowClass',
    );
    for (var i = 0; i < tracked.length; i++) {
      final el = tracked.item(i);
      if (el is web.Element) {
        el.classList.remove(expandedWindowClass);
        el.removeAttribute(_lastTextAttr);
        el.removeAttribute(_pendingAttr);
      }
    }
    return cleared;
  }

  void stop() {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _observer?.disconnect();
    _observer = null;
    _observedContainer = null;
    _unhookCaptionToggleListeners();
  }
}

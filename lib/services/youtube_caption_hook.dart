import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../core/chrome_api.dart';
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
  static const String _renderedForAttr = '_bx';
  static const String _videoHookedAttr = 'data-bilinguax-yt-video-hooked';
  static const String _containerSelector = '.ytp-caption-window-container';
  static const String _yellowColor = '#fef08a';
  static const String _bridgePayloadType = '__BILINGUAX_YT_TIMEDTEXT__';
  static const String _bridgeReadyType = '__BILINGUAX_YT_TIMEDTEXT_READY__';
  static const int prefetchCount = 12;
  static const int _prefetchRefillThreshold = 6;
  static const int _maxCacheEntries = 500;

  static final RegExp _multiNewlinePattern = RegExp(r'\n{2,}');

  web.MutationObserver? _observer;
  web.Element? _observedContainer;
  Timer? _throttleTimer;
  bool _syncPendingInCooldown = false;
  final List<Timer> _toggleSyncTimers = <Timer>[];
  web.Document? _toggleDoc;
  JSFunction? _keydownListener;
  JSFunction? _ccClickListener;
  JSFunction? _bridgeMessageListener;

  final LinkedHashMap<String, String> _cache = LinkedHashMap<String, String>();
  final Set<String> _inFlightKeys = <String>{};
  final Map<String, int> _failedAtMs = <String, int>{};
  final Set<String> _attemptedTimedTextUrls = <String>{};
  static const int _retryCooldownMs = 2000;
  List<YtCaptionCue> _cues = const <YtCaptionCue>[];
  String _activeVideoId = '';
  String _loadedTimedTextUrl = '';
  String _loadingTimedTextUrl = '';
  int _generation = 0;

  String? _getCache(String key) {
    final value = _cache.remove(key);
    if (value != null) _cache[key] = value;
    return value;
  }

  void _putCache(String key, String value) {
    _cache.remove(key);
    _cache[key] = value;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  String _cacheKey(BilinguaXConfig config, String text) {
    final norm = normalizeYouTubeCaptionKey(text);
    return '${config.provider.id}::${config.targetLanguage.id}::$norm';
  }

  String _cueSig(String text) {
    var hash = 0;
    for (var i = 0; i < text.length; i++) {
      hash = ((hash << 5) - hash + text.codeUnitAt(i)) & 0xffffffff;
    }
    return '${text.length}:${hash.toRadixString(16)}';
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
    _attemptedTimedTextUrls.clear();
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

  List<String> _readVisualLines(web.Element captionsText) {
    final visualLines = captionsText.querySelectorAll('.caption-visual-line');
    if (visualLines.length == 0) return const <String>[];
    final parts = <String>[];
    for (var i = 0; i < visualLines.length; i++) {
      final line = visualLines.item(i);
      if (line is! web.Element) continue;
      final text = normalizeYouTubeCaptionText(line.textContent ?? '');
      if (text.isNotEmpty) {
        parts.add(text);
      }
    }
    return parts;
  }

  String _readCaptionText(web.Element captionsText) {
    final parts = _readVisualLines(captionsText);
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

    final segments = captionsText.querySelectorAll('.ytp-caption-segment');
    if (segments.length > 0) {
      final segParts = <String>[];
      for (var i = 0; i < segments.length; i++) {
        final seg = segments.item(i);
        if (seg is! web.Element) continue;
        final text = normalizeYouTubeCaptionText(seg.textContent ?? '');
        if (text.isNotEmpty) {
          segParts.add(text);
        }
      }
      if (segParts.isNotEmpty) {
        return segParts.join(' ').trim();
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
    node.setAttribute(_renderedForAttr, _cueSig(origText));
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

  void _hookTimedTextBridge(web.Document document) {
    if (_bridgeMessageListener != null) return;
    _bridgeMessageListener = ((web.Event event) {
      if (!isContextValid()) {
        stop();
        return;
      }
      final msg = event as web.MessageEvent;
      final origin = web.window.location.origin;
      if (origin.isNotEmpty && msg.origin != origin) return;
      final raw = msg.data?.dartify();
      if (raw is! Map || raw['type'] != _bridgePayloadType) return;
      final url = raw['url']?.toString() ?? '';
      final body = raw['body']?.toString() ?? '';
      _handleTimedTextPayload(document, url, body, source: 'bridge');
    }).toJS;
    web.window.addEventListener('message', _bridgeMessageListener!);
    try {
      final origin = web.window.location.origin;
      web.window.postMessage(
        {'type': _bridgeReadyType}.jsify(),
        (origin.isNotEmpty ? origin : '*').toJS,
      );
    } catch (_) {}
  }

  void _unhookTimedTextBridge() {
    if (_bridgeMessageListener != null) {
      web.window.removeEventListener('message', _bridgeMessageListener!);
      _bridgeMessageListener = null;
    }
  }

  void _handleTimedTextPayload(
    web.Document document,
    String url,
    String body, {
    required String source,
  }) {
    if (url.isEmpty || !url.contains('/api/timedtext')) return;
    if (body.trim().isEmpty) return;

    _syncVideoId(document);
    final urlVideoId = Uri.tryParse(url)?.queryParameters['v'] ?? '';
    if (_activeVideoId.isNotEmpty &&
        urlVideoId.isNotEmpty &&
        urlVideoId != _activeVideoId) {
      return;
    }
    if (url == _loadedTimedTextUrl && _cues.isNotEmpty) return;

    final parsed = parseYouTubeTimedText(body);
    if (parsed.isEmpty) return;

    _cues = parsed;
    _loadedTimedTextUrl = url;
    _attemptedTimedTextUrls.add(url);
    BilinguaXLogger.info(
      'youtube',
      'Loaded ${parsed.length} timedtext cue(s) via $source for $prefetchCount-cue prefetching',
    );
    if (getConfig().enabled) {
      _prefetchUpcomingCues(document, getConfig());
      syncCaptions(document);
    }
  }

  void _ensureTimedTextLoaded(web.Document document) {
    _hookTimedTextBridge(document);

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
        bestUrl == _loadingTimedTextUrl ||
        _attemptedTimedTextUrls.contains(bestUrl)) {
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
      _attemptedTimedTextUrls.add(url);
      if (!response.ok) return;
      final body = (await response.text().toDart).toDart;
      if (!isContextValid() || gen != _generation || videoId != _activeVideoId) return;
      _handleTimedTextPayload(document, url, body, source: 'resource');
    } catch (err) {
      _attemptedTimedTextUrls.add(url);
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
      final tracks = JsProps.readObject(video as JSObject, 'textTracks');
      if (tracks == null) return out;
      final trackCount = JsProps.readInt(tracks, 'length');
      for (var t = 0; t < trackCount; t++) {
        final track = JsProps.readObject(tracks, '$t');
        if (track == null) continue;
        final cuesObj = JsProps.readObject(track, 'cues');
        if (cuesObj == null) continue;
        final len = JsProps.readInt(cuesObj, 'length');
        if (len == 0) continue;
        for (var i = 0; i < len; i++) {
          final c = JsProps.readObject(cuesObj, '$i');
          if (c == null) continue;
          final text = normalizeYouTubeCaptionText(JsProps.readString(c, 'text'));
          if (text.isEmpty) continue;
          final start = JsProps.readDouble(c, 'startTime');
          final rawEnd = JsProps.readDouble(c, 'endTime');
          final end = rawEnd > start ? rawEnd : start + 2.5;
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
    int? preferredIndex,
  }) {
    if (cues.isEmpty) return -1;
    if (preferredIndex != null &&
        preferredIndex >= 0 &&
        preferredIndex < cues.length) {
      return preferredIndex;
    }
    final video = _findVideo(document);
    final currentTime = video?.currentTime ?? -1.0;
    return findYouTubeActiveCueIndex(cues, currentTime, currentText: currentText);
  }

  /// Prefetches up to [prefetchCount] (12) upcoming cues in one batched request
  /// and refills when remaining uncached cues in the lookahead window reach the
  /// threshold so fast-changing and rolling captions stay cached ahead of playback.
  Set<String> _prefetchUpcomingCues(
    web.Document document,
    BilinguaXConfig config, {
    String? currentText,
    int? startCueIndex,
  }) {
    final activeCues = _cues.isNotEmpty ? _cues : _readTrackFallbackCues(document);
    if (activeCues.isEmpty) return const <String>{};

    final startIdx = _findStartCueIndex(
      activeCues,
      document,
      currentText: currentText,
      preferredIndex: startCueIndex,
    );
    if (startIdx < 0) return const <String>{};

    final windowEnd = (startIdx + prefetchCount).clamp(0, activeCues.length);
    var missingInWindow = 0;
    var urgentCueUncached = false;

    for (var i = startIdx; i < windowEnd; i++) {
      final text = activeCues[i].text;
      if (!_isCueEligible(text, config)) continue;
      final key = _cacheKey(config, text);
      final cached = _cache[key];
      if (cached == null && !_inFlightKeys.contains(key)) {
        missingInWindow += 1;
        if (i <= startIdx + 1) urgentCueUncached = true;
      }
    }

    if (!urgentCueUncached && missingInWindow < _prefetchRefillThreshold) {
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
    final activeCues = _cues.isNotEmpty ? _cues : _readTrackFallbackCues(document);
    final currentTime = _findVideo(document)?.currentTime ?? -1.0;
    final windows = container.querySelectorAll('.caption-window');
    for (var i = 0; i < windows.length; i++) {
      final win = windows.item(i);
      if (win is! web.Element) continue;
      if (_isWindowHidden(win)) continue;
      final captionsText = win.querySelector('.captions-text');
      if (captionsText == null) continue;
      final visualLines = _readVisualLines(captionsText);
      final origText = _readCaptionText(captionsText);
      if (origText.isEmpty) continue;

      final matched = activeCues.isNotEmpty
          ? matchYouTubeCaptionCues(
              activeCues,
              visualLines: visualLines,
              fullText: origText,
              currentTime: currentTime,
            )
          : null;
      if (matched != null) {
        final eligibleCues = <YtCaptionCue>[
          for (final c in matched.cues)
            if (_isCueEligible(c.text, config)) c,
        ];
        if (eligibleCues.isNotEmpty) {
          final cachedParts = <String>[];
          for (final cue in eligibleCues) {
            final translated = _getCache(_cacheKey(config, cue.text));
            if (translated != null && translated.isNotEmpty) {
              cachedParts.add(translated);
            }
          }
          if (cachedParts.isNotEmpty) {
            final canonicalKey = eligibleCues.map((c) => c.text).join('\n');
            final allCached = cachedParts.length == eligibleCues.length;
            final renderKey = allCached
                ? canonicalKey
                : 'partial::$canonicalKey::${cachedParts.length}';
            win.setAttribute(_lastTextAttr, canonicalKey);
            if (allCached) {
              win.removeAttribute(_pendingAttr);
            }
            _renderSubtitle(win, renderKey, cachedParts.join('\n'));
            continue;
          }
        }
      }

      final cached = _getCache(_cacheKey(config, origText));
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
      final el = target.nodeType == web.Node.ELEMENT_NODE
          ? target as web.Element
          : target.parentElement;
      if (el != null &&
          (el.classList.contains(subtitleClass) ||
              el.closest('.$subtitleClass') != null)) {
        continue;
      }
      return false;
    }
    return true;
  }

  void _scheduleSync(web.Document document) {
    // Leading + trailing throttle: render cached cue changes immediately (0ms)
    // on the leading edge while coalescing rapid word-by-word DOM bursts.
    if (_throttleTimer != null) {
      _syncPendingInCooldown = true;
      return;
    }
    if (!isContextValid()) {
      stop();
      return;
    }
    _syncPendingInCooldown = false;
    _throttleTimer = Timer(const Duration(milliseconds: 30), () {
      _throttleTimer = null;
      if (!isContextValid()) {
        stop();
        return;
      }
      if (_syncPendingInCooldown) {
        _syncPendingInCooldown = false;
        syncCaptions(document);
      }
    });
    syncCaptions(document);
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

    final activeCues = _cues.isNotEmpty ? _cues : _readTrackFallbackCues(document);
    final currentTime = _findVideo(document)?.currentTime ?? -1.0;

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

      final visualLines = _readVisualLines(captionsText);
      final origText = _readCaptionText(captionsText);
      if (origText.isEmpty) {
        _removeSubtitle(win);
        continue;
      }

      final existingNode = _findSubtitleNode(win);
      final matched = activeCues.isNotEmpty
          ? matchYouTubeCaptionCues(
              activeCues,
              visualLines: visualLines,
              fullText: origText,
              currentTime: currentTime,
            )
          : null;

      if (matched != null) {
        final eligibleCues = <YtCaptionCue>[
          for (final c in matched.cues)
            if (_isCueEligible(c.text, config)) c,
        ];
        if (eligibleCues.isEmpty) {
          _removeSubtitle(win);
          continue;
        }

        final canonicalKey = eligibleCues.map((c) => c.text).join('\n');
        final cachedParts = <String>[];
        final missingCues = <YtCaptionCue>[];
        for (final cue in eligibleCues) {
          final translated = _getCache(_cacheKey(config, cue.text));
          if (translated != null && translated.isNotEmpty) {
            cachedParts.add(translated);
          } else {
            missingCues.add(cue);
          }
        }

        if (missingCues.isEmpty) {
          final sig = _cueSig(canonicalKey);
          win.setAttribute(_lastTextAttr, canonicalKey);
          win.removeAttribute(_pendingAttr);
          if (existingNode != null && existingNode.getAttribute(_renderedForAttr) == sig) {
            _applyMatchedCaptionStyle(win, existingNode);
          } else {
            _renderSubtitle(win, canonicalKey, cachedParts.join('\n'));
          }
          _prefetchUpcomingCues(
            document,
            config,
            startCueIndex: matched.indices.first,
          );
          continue;
        }

        // At least one matched cue is not cached yet (e.g. initial load or seek):
        // render any already-cached line(s) instead of blanking out, and batch-prefetch.
        final prevLastText = win.getAttribute(_lastTextAttr) ?? '';
        win.setAttribute(_lastTextAttr, canonicalKey);
        if (cachedParts.isNotEmpty) {
          final partialKey = 'partial::$canonicalKey::${cachedParts.length}';
          if (existingNode == null ||
              existingNode.getAttribute(_renderedForAttr) != _cueSig(partialKey)) {
            _renderSubtitle(win, partialKey, cachedParts.join('\n'));
          }
        } else if (existingNode != null && prevLastText != canonicalKey) {
          existingNode.remove();
          win.classList.remove(expandedWindowClass);
        }

        final prefetchedKeys = _prefetchUpcomingCues(
          document,
          config,
          startCueIndex: matched.indices.first,
        );
        for (final cue in missingCues) {
          final k = _cacheKey(config, cue.text);
          if (prefetchedKeys.contains(k) ||
              _inFlightKeys.contains(k) ||
              _isInRetryCooldown(k)) {
            continue;
          }
          unawaited(_translateAndRender(document, win, cue.text, k, _generation));
        }
        win.setAttribute(_pendingAttr, missingCues.first.text);
        continue;
      }

      // Fallback when timedtext cues are unavailable or do not match the visible window.
      final cacheKey = _cacheKey(config, origText);
      final lastText = win.getAttribute(_lastTextAttr) ?? '';
      final existingMatches = existingNode != null &&
          existingNode.getAttribute(_renderedForAttr) == _cueSig(origText);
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
      final cached = _getCache(cacheKey);
      if (cached != null && cached.isNotEmpty) {
        win.removeAttribute(_pendingAttr);
        _renderSubtitle(win, origText, cached);
        _prefetchUpcomingCues(document, config, currentText: origText);
        continue;
      }

      // Drop stale overlay when switching to an unrelated caption, but keep it
      // visible when the current line is merely extending word-by-word.
      final isIncrementalExtension =
          lastText.isNotEmpty && origText.startsWith(lastText);
      if (existingNode != null && !existingMatches && !isIncrementalExtension) {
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
    _syncPendingInCooldown = false;
    _observer?.disconnect();
    _observer = null;
    _observedContainer = null;
    _unhookCaptionToggleListeners();
    _unhookTimedTextBridge();
  }
}

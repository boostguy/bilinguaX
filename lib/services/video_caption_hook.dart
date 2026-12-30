import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import '../core/chrome_api.dart';
import '../core/dom_filter.dart';
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'caption_normalizer.dart';

typedef TranslateCueCallback = Future<String?> Function(String text);
typedef TranslateBatchCueCallback = Future<List<String?>?> Function(List<String> texts);

class _PrefetchItem {
  const _PrefetchItem({
    required this.cue,
    required this.origRaw,
    required this.cleanText,
    required this.cacheKey,
    required this.injectCue,
  });

  final JSObject cue;
  final String origRaw;
  final String cleanText;
  final String cacheKey;
  final bool injectCue;
}

/// Hooks native HTML5 `<video>` `textTracks` on X.
///
/// For native `mode == "showing"` tracks, appends `\n<c.bilinguax-zh>...</c>`
/// directly into `VTTCue.text` so the browser renders the translated line with
/// the exact original subtitle style (only changing font color to yellow via
/// `video::cue(.bilinguax-zh)`), preserving auto-positioning, fullscreen, and PiP.
/// Falls back to a floating overlay only for `hidden` tracks.
///
/// Uses a chunked 5-cue lookahead prefetch batcher with an LRU in-memory cache
/// and in-flight deduplication so subtitles stay ready ahead of playback.
class VideoCaptionHook {
  VideoCaptionHook({
    required this.getConfig,
    required this.isContextValid,
    required this.translateCue,
    this.translateBatch,
  });

  final BilinguaXConfig Function() getConfig;
  final bool Function() isContextValid;
  final TranslateCueCallback translateCue;
  final TranslateBatchCueCallback? translateBatch;

  static const String overlayClass = 'bilinguax-video-overlay';
  static const String _videoHookedAttr = 'data-bilinguax-video-hooked';
  static const String _lastCueAttr = 'data-bilinguax-last-cue';
  static const String _origCueProp = '__bilinguaxOrigText';
  static const String _pendingCueProp = '__bilinguaxPending';
  static const String _cueOpenTag = '<c.bilinguax-zh>';
  static const String _cueCloseTag = '</c>';
  static const int prefetchCount = 5;
  static const int _prefetchRefillThreshold = 3;
  static const int _maxCacheEntries = 300;
  static final RegExp _vttTagPattern = RegExp(r'<[^>]+>');
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  final LinkedHashMap<String, String> _cache = LinkedHashMap<String, String>();
  final Set<String> _inFlightKeys = <String>{};
  int _generation = 0;

  static bool isAllCapsCaption(String plainText) =>
      CaptionNormalizer.isAllCapsCaption(plainText);

  static String normalizeCaptionCase(String text) =>
      CaptionNormalizer.normalizeCaptionCase(text);

  static String normalizeVttCueCase(String raw) =>
      CaptionNormalizer.normalizeVttCueCase(raw);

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

  String _cacheKey(BilinguaXConfig config, String cleanText) {
    return '${config.provider.id}::${config.targetLanguage.id}::$cleanText';
  }

  String _stripVttMarkup(String raw) {
    return raw
        .replaceAll(_vttTagPattern, '')
        .replaceAll(_whitespacePattern, ' ')
        .trim();
  }

  String _escapeVttText(String raw) {
    return raw
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
  }

  bool _isCueEligible(String cleanText, BilinguaXConfig config) {
    if (cleanText.isEmpty) return false;
    final wordCount = DomFilter.countTranslatableUnits(cleanText);
    if (wordCount == 0 ||
        DomFilter.isAlreadyTargetLanguage(cleanText, config.targetLanguage)) {
      return false;
    }
    if (!config.allowShortSubtitles && wordCount < config.minWords) return false;
    return true;
  }

  void _applyCueTranslation(JSObject cue, String origRaw, String translatedText) {
    final cleanZh = translatedText.trim();
    if (cleanZh.isEmpty) return;
    final currentRaw = JsProps.readString(cue, 'text');
    if (currentRaw.contains(_cueOpenTag)) return;

    if (JsProps.readString(cue, _origCueProp).isEmpty) {
      cue.setProperty(_origCueProp.toJS, origRaw.toJS);
    }
    final displayRaw = normalizeVttCueCase(origRaw);
    final safeZh = _escapeVttText(cleanZh);
    cue.setProperty('text'.toJS, '$displayRaw\n$_cueOpenTag$safeZh$_cueCloseTag'.toJS);
  }

  web.HTMLElement? _getOverlay(web.Element video) {
    final parent = video.parentElement;
    if (parent == null) return null;
    final existing = parent.querySelector('.$overlayClass');
    return existing is web.HTMLElement ? existing : null;
  }

  void _hideOverlay(web.Element video) {
    if (video.hasAttribute(_lastCueAttr)) {
      video.removeAttribute(_lastCueAttr);
    }
    _getOverlay(video)?.remove();
  }

  void _showOverlay(web.Element video, String translatedText) {
    final parent = video.parentElement;
    if (parent == null) return;

    if (parent is web.HTMLElement) {
      final pos = web.window.getComputedStyle(parent).position;
      if (pos == 'static') {
        parent.style.position = 'relative';
      }
    }

    final config = getConfig();
    var overlay = _getOverlay(video);
    if (overlay == null) {
      final created = web.document.createElement('div')
        ..className = '${DomFilter.translationClass} bilinguax-subtitle $overlayClass';
      if (created is! web.HTMLElement) return;
      parent.appendChild(created);
      overlay = created;
    }

    overlay.setAttribute('lang', config.targetLanguage.htmlLang);
    if (config.targetLanguage.isRtl) {
      overlay.setAttribute('dir', 'rtl');
    } else {
      overlay.removeAttribute('dir');
    }
    overlay.setAttribute('data-bilinguax-provider', config.provider.id);
    overlay.setAttribute('data-bilinguax-target', config.targetLanguage.id);
    overlay.style.opacity = '1';
    overlay.style.fontSize = '${config.subtitleFontSize}px';
    overlay.textContent = translatedText;
  }

  void _restoreCueList(JSObject? cueList) {
    if (cueList == null) return;
    final cueCount = JsProps.readInt(cueList, 'length');
    for (var j = 0; j < cueCount; j++) {
      final cue = JsProps.readObject(cueList, '$j');
      if (cue == null) continue;
      final orig = JsProps.readString(cue, _origCueProp);
      if (orig.isNotEmpty) {
        cue.setProperty('text'.toJS, orig.toJS);
        cue.setProperty(_origCueProp.toJS, null);
      }
      cue.setProperty(_pendingCueProp.toJS, false.toJS);
    }
  }

  int _findStartCueIndex(JSObject cues, double currentTime, JSObject? activeCues) {
    final total = JsProps.readInt(cues, 'length');
    if (total == 0) return -1;

    if (activeCues != null && JsProps.readInt(activeCues, 'length') > 0) {
      final firstActive = JsProps.readObject(activeCues, '0');
      if (firstActive != null) {
        final activeStart = JsProps.readDouble(firstActive, 'startTime');
        final activeText = JsProps.readString(firstActive, 'text');
        for (var i = 0; i < total; i++) {
          final c = JsProps.readObject(cues, '$i');
          if (c == null) continue;
          if (JsProps.readDouble(c, 'startTime') == activeStart &&
              JsProps.readString(c, 'text') == activeText) {
            return i;
          }
        }
      }
    }

    for (var i = 0; i < total; i++) {
      final c = JsProps.readObject(cues, '$i');
      if (c == null) continue;
      if (JsProps.readDouble(c, 'endTime') >= currentTime) {
        return i;
      }
    }
    return -1;
  }

  Future<void> _fetchBatch(List<_PrefetchItem> items, {required bool isPrefetch}) async {
    if (items.isEmpty || !isContextValid()) return;
    final config = getConfig();
    if (!config.enabled) return;

    final gen = _generation;
    final uniqueTexts = <String>[];
    final keyToIndex = <String, int>{};
    for (final item in items) {
      if (!keyToIndex.containsKey(item.cacheKey)) {
        keyToIndex[item.cacheKey] = uniqueTexts.length;
        uniqueTexts.add(item.cleanText);
      }
      _inFlightKeys.add(item.cacheKey);
      if (item.injectCue) {
        if (JsProps.readString(item.cue, _origCueProp).isEmpty) {
          item.cue.setProperty(_origCueProp.toJS, item.origRaw.toJS);
        }
        item.cue.setProperty(_pendingCueProp.toJS, true.toJS);
      }
    }

    BilinguaXLogger.info(
      'video',
      '${isPrefetch ? "Prefetching" : "Translating"} ${uniqueTexts.length} cue(s): '
          '"${BilinguaXLogger.snippet(uniqueTexts.first)}"',
    );

    try {
      List<String?>? results;
      if (translateBatch != null) {
        results = await translateBatch!(uniqueTexts);
      } else {
        results = <String?>[];
        for (final text in uniqueTexts) {
          results.add(await translateCue(text));
        }
      }

      if (!isContextValid() || !getConfig().enabled || gen != _generation) return;
      if (results == null) return;

      for (final item in items) {
        final idx = keyToIndex[item.cacheKey];
        if (idx == null || idx >= results.length) continue;
        final translated = results[idx];
        if (translated == null || translated.trim().isEmpty) continue;
        final cleanZh = translated.trim();
        _putCache(item.cacheKey, cleanZh);
        if (item.injectCue) {
          _applyCueTranslation(item.cue, item.origRaw, cleanZh);
        }
      }
    } finally {
      for (final item in items) {
        _inFlightKeys.remove(item.cacheKey);
        if (item.injectCue) {
          item.cue.setProperty(_pendingCueProp.toJS, false.toJS);
        }
      }
    }
  }

  void _prefetchUpcomingCues(
    web.Element video,
    JSObject track,
    JSObject? activeCues, {
    required bool isShowing,
  }) {
    final config = getConfig();
    if (!config.enabled || !isContextValid()) return;

    final cues = JsProps.readObject(track, 'cues');
    if (cues == null) return;
    final total = JsProps.readInt(cues, 'length');
    if (total == 0) return;

    final currentTime = JsProps.readDouble(video as JSObject, 'currentTime');
    final startIdx = _findStartCueIndex(cues, currentTime, activeCues);
    if (startIdx < 0) return;

    var missingInWindow = 0;
    var activeNeedsFetch = false;
    final windowEnd = (startIdx + prefetchCount).clamp(0, total);

    for (var i = startIdx; i < windowEnd; i++) {
      final cue = JsProps.readObject(cues, '$i');
      if (cue == null) continue;
      final currentRaw = JsProps.readString(cue, 'text');
      if (isShowing && currentRaw.contains(_cueOpenTag)) continue;

      final savedOrig = JsProps.readString(cue, _origCueProp);
      final origRaw = savedOrig.isNotEmpty ? savedOrig : currentRaw;
      final cleanText = normalizeCaptionCase(_stripVttMarkup(origRaw));
      if (!_isCueEligible(cleanText, config)) continue;

      final key = _cacheKey(config, cleanText);
      final cached = _getCache(key);
      if (cached != null) {
        if (isShowing) _applyCueTranslation(cue, origRaw, cached);
        continue;
      }

      if (_inFlightKeys.contains(key)) continue;
      if (i == startIdx) activeNeedsFetch = true;
      missingInWindow++;
    }

    if (!activeNeedsFetch && missingInWindow < _prefetchRefillThreshold) {
      return;
    }

    final batch = <_PrefetchItem>[];
    for (var i = startIdx; i < total && batch.length < prefetchCount; i++) {
      final cue = JsProps.readObject(cues, '$i');
      if (cue == null) continue;
      final currentRaw = JsProps.readString(cue, 'text');
      if (isShowing && currentRaw.contains(_cueOpenTag)) continue;
      if (JsProps.readBool(cue, _pendingCueProp)) continue;

      final savedOrig = JsProps.readString(cue, _origCueProp);
      final origRaw = savedOrig.isNotEmpty ? savedOrig : currentRaw;
      final cleanText = normalizeCaptionCase(_stripVttMarkup(origRaw));
      if (!_isCueEligible(cleanText, config)) continue;

      final key = _cacheKey(config, cleanText);
      final cached = _getCache(key);
      if (cached != null) {
        if (isShowing) _applyCueTranslation(cue, origRaw, cached);
        continue;
      }
      if (_inFlightKeys.contains(key)) continue;

      batch.add(
        _PrefetchItem(
          cue: cue,
          origRaw: origRaw,
          cleanText: cleanText,
          cacheKey: key,
          injectCue: isShowing,
        ),
      );
    }

    if (batch.isNotEmpty) {
      unawaited(_fetchBatch(batch, isPrefetch: !activeNeedsFetch));
    }
  }

  Future<void> _injectNativeCueTranslation(JSObject cue) async {
    if (!isContextValid()) return;
    final config = getConfig();
    if (!config.enabled) return;

    final currentRaw = JsProps.readString(cue, 'text');
    if (currentRaw.contains(_cueOpenTag) || JsProps.readBool(cue, _pendingCueProp)) {
      return;
    }

    final savedOrig = JsProps.readString(cue, _origCueProp);
    final origRaw = savedOrig.isNotEmpty ? savedOrig : currentRaw;
    final cleanText = normalizeCaptionCase(_stripVttMarkup(origRaw));
    if (!_isCueEligible(cleanText, config)) return;

    final key = _cacheKey(config, cleanText);
    final cached = _getCache(key);
    if (cached != null) {
      _applyCueTranslation(cue, origRaw, cached);
      return;
    }

    if (_inFlightKeys.contains(key)) return;

    await _fetchBatch(
      [
        _PrefetchItem(
          cue: cue,
          origRaw: origRaw,
          cleanText: cleanText,
          cacheKey: key,
          injectCue: true,
        ),
      ],
      isPrefetch: false,
    );
  }

  Future<void> _syncVideoCue(web.Element video, JSObject tracksObj) async {
    if (!isContextValid()) return;
    final config = getConfig();
    if (!config.enabled) {
      if (video.hasAttribute(_lastCueAttr)) {
        _hideOverlay(video);
      }
      return;
    }

    final count = JsProps.readInt(tracksObj, 'length');
    final hiddenFallbackLines = <String>[];
    var hasShowingCue = false;

    for (var i = 0; i < count; i++) {
      final track = JsProps.readObject(tracksObj, '$i');
      if (track == null) continue;
      final kind = JsProps.readString(track, 'kind');
      if (kind != 'captions' && kind != 'subtitles') continue;

      final mode = JsProps.readString(track, 'mode');
      if (mode == 'disabled') continue;

      final activeCues = JsProps.readObject(track, 'activeCues');
      final cueCount = activeCues != null ? JsProps.readInt(activeCues, 'length') : 0;

      _prefetchUpcomingCues(
        video,
        track,
        activeCues,
        isShowing: mode == 'showing',
      );

      if (activeCues == null) continue;

      if (mode == 'showing') {
        if (cueCount > 0) hasShowingCue = true;
        for (var j = 0; j < cueCount; j++) {
          final cue = JsProps.readObject(activeCues, '$j');
          if (cue == null) continue;
          unawaited(_injectNativeCueTranslation(cue));
        }
        continue;
      }

      for (var j = 0; j < cueCount; j++) {
        final cue = JsProps.readObject(activeCues, '$j');
        if (cue == null) continue;
        final text = normalizeCaptionCase(_stripVttMarkup(JsProps.readString(cue, 'text')));
        if (text.isNotEmpty && !hiddenFallbackLines.contains(text)) {
          hiddenFallbackLines.add(text);
        }
      }
    }

    if (hasShowingCue || hiddenFallbackLines.isEmpty) {
      _hideOverlay(video);
      return;
    }

    final activeText = hiddenFallbackLines.join('\n').trim();
    final lastText = video.getAttribute(_lastCueAttr) ?? '';
    if (activeText == lastText) return;

    if (!_isCueEligible(activeText, config)) {
      _hideOverlay(video);
      return;
    }

    video.setAttribute(_lastCueAttr, activeText);
    final key = _cacheKey(config, activeText);
    final cached = _getCache(key);
    if (cached != null) {
      _showOverlay(video, cached);
      return;
    }

    final gen = _generation;
    final translated = await translateCue(activeText);
    if (!isContextValid() || gen != _generation) return;
    if (video.getAttribute(_lastCueAttr) != activeText) return;

    if (translated != null && translated.trim().isNotEmpty) {
      final cleanZh = translated.trim();
      _putCache(key, cleanZh);
      _showOverlay(video, cleanZh);
    } else {
      _getOverlay(video)?.remove();
    }
  }

  void _attachTrackListeners(web.Element video, JSObject tracksObj) {
    final count = JsProps.readInt(tracksObj, 'length');
    for (var i = 0; i < count; i++) {
      final track = JsProps.readObject(tracksObj, '$i');
      if (track == null) continue;

      if (JsProps.readBool(track, '__bilinguaxHooked')) continue;
      track.setProperty('__bilinguaxHooked'.toJS, true.toJS);

      final kind = JsProps.readString(track, 'kind');
      final label = JsProps.readString(track, 'label');
      final lang = JsProps.readString(track, 'language');
      final mode = JsProps.readString(track, 'mode');
      final cuesObj = JsProps.readObject(track, 'cues');
      final cuesLen = cuesObj != null ? JsProps.readInt(cuesObj, 'length') : 0;

      BilinguaXLogger.info(
        'video',
        'Hooked textTrack[$i]: kind="$kind" label="$label" lang="$lang" mode="$mode" cues=$cuesLen',
      );

      (track as web.EventTarget).addEventListener(
        'cuechange',
        ((web.Event _event) {
          if (!getConfig().enabled) return;
          unawaited(_syncVideoCue(video, tracksObj));
        }).toJS,
      );
    }
  }

  void scanVideos(web.Document document) {
    final videos = document.querySelectorAll('video');
    BilinguaXLogger.info('video', 'Scanning <video> elements: found ${videos.length}');

    for (var i = 0; i < videos.length; i++) {
      final video = videos.item(i);
      if (video is! web.Element) continue;
      final videoJs = video as JSObject;

      final tracksObj = JsProps.readObject(videoJs, 'textTracks');
      if (tracksObj == null) continue;

      if (video.getAttribute(_videoHookedAttr) != 'true') {
        video.setAttribute(_videoHookedAttr, 'true');

        final trackCount = JsProps.readInt(tracksObj, 'length');
        final readyState = JsProps.readInt(videoJs, 'readyState');
        BilinguaXLogger.info(
          'video',
          'Attached to video[$i]: textTracks=$trackCount readyState=$readyState',
        );

        (tracksObj as web.EventTarget).addEventListener(
          'addtrack',
          ((web.Event _event) {
            if (!getConfig().enabled) return;
            BilinguaXLogger.info('video', 'textTrack added dynamically on video[$i]');
            _attachTrackListeners(video, tracksObj);
            unawaited(_syncVideoCue(video, tracksObj));
          }).toJS,
        );

        video.addEventListener(
          'timeupdate',
          ((web.Event _event) {
            if (!getConfig().enabled) return;
            unawaited(_syncVideoCue(video, tracksObj));
          }).toJS,
        );
        video.addEventListener(
          'seeked',
          ((web.Event _event) {
            if (!getConfig().enabled) return;
            unawaited(_syncVideoCue(video, tracksObj));
          }).toJS,
        );
      }

      _attachTrackListeners(video, tracksObj);
      unawaited(_syncVideoCue(video, tracksObj));
    }
  }

  void clearOverlays(web.Document document) {
    _generation++;
    _inFlightKeys.clear();
    final videos = document.querySelectorAll('video[$_videoHookedAttr]');
    for (var i = 0; i < videos.length; i++) {
      final video = videos.item(i);
      if (video is! web.Element) continue;
      video.removeAttribute(_lastCueAttr);

      final tracksObj = JsProps.readObject(video as JSObject, 'textTracks');
      if (tracksObj == null) continue;
      final trackCount = JsProps.readInt(tracksObj, 'length');

      for (var t = 0; t < trackCount; t++) {
        final track = JsProps.readObject(tracksObj, '$t');
        if (track == null) continue;
        _restoreCueList(JsProps.readObject(track, 'cues'));
        _restoreCueList(JsProps.readObject(track, 'activeCues'));
      }
    }
    final overlays = document.querySelectorAll('.$overlayClass');
    for (var i = overlays.length - 1; i >= 0; i--) {
      overlays.item(i)?.parentNode?.removeChild(overlays.item(i)!);
    }
  }
}

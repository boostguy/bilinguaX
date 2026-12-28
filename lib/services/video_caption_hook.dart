import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import '../core/dom_filter.dart';
import '../core/logger.dart';
import '../models/bilinguax_config.dart';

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
/// Uses a chunked 5-cue lookahead prefetch batcher with an in-memory cache and
/// in-flight deduplication so subtitles stay ready ahead of playback on slow
/// network connections.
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
  static final RegExp _upperLetterPattern = RegExp(r'[A-Z]');
  static final RegExp _lowerLetterPattern = RegExp(r'[a-z]');
  static final RegExp _alphaWordPattern = RegExp(r"[A-Za-z]+(?:'[A-Za-z]+)?");
  static final RegExp _vttTagSplitPattern = RegExp(r'(<[^>]+>)');
  static const Set<String> _preservedAcronyms = {
    'CNN',
    'BBC',
    'NBC',
    'CBS',
    'ABC',
    'FOX',
    'MSNBC',
    'CNBC',
    'HBO',
    'ESPN',
    'NPR',
    'PBS',
    'FBI',
    'CIA',
    'NSA',
    'DOJ',
    'DHS',
    'FDA',
    'EPA',
    'FCC',
    'SEC',
    'IRS',
    'GDP',
    'CEO',
    'CFO',
    'CTO',
    'COO',
    'VIP',
    'NYC',
    'USA',
    'UK',
    'EU',
    'UN',
    'NATO',
    'WHO',
    'IMF',
    'NASA',
    'SWAT',
    'NYPD',
    'LAPD',
    'AI',
    'API',
    'SDK',
    'CLI',
    'UI',
    'UX',
    'URL',
    'HTTP',
    'HTTPS',
    'HTML',
    'CSS',
    'JSON',
    'SQL',
    'CPU',
    'GPU',
    'RAM',
    'USB',
    'PDF',
    'GPS',
    'TV',
    'DVD',
    'HD',
    'RIP',
    'FAQ',
    'ETA',
    'DIY',
    'ASAP',
    'FYI',
    'LOL',
    'OMG',
  };

  final Map<String, String> _cache = <String, String>{};
  final Set<String> _inFlightKeys = <String>{};
  int _generation = 0;

  void _putCache(String key, String value) {
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }

  String _cacheKey(BilinguaXConfig config, String cleanText) {
    return '${config.provider.id}::${config.targetLanguage.id}::$cleanText';
  }

  String _readString(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    if (val != null && val.isA<JSString>()) {
      return (val as JSString).toDart;
    }
    return '';
  }

  int _readInt(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    if (val != null && val.isA<JSNumber>()) {
      return (val as JSNumber).toDartInt;
    }
    return 0;
  }

  double _readDouble(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    if (val != null && val.isA<JSNumber>()) {
      return (val as JSNumber).toDartDouble;
    }
    return 0.0;
  }

  bool _readBool(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    return val != null && val.isA<JSBoolean>() && (val as JSBoolean).toDart;
  }

  String _stripVttMarkup(String raw) {
    return raw
        .replaceAll(_vttTagPattern, '')
        .replaceAll(_whitespacePattern, ' ')
        .trim();
  }

  /// Returns true when [plainText] is written entirely in uppercase ASCII
  /// letters (excluding standalone short acronyms like `"OK"` or `"TV"`).
  static bool isAllCapsCaption(String plainText) {
    if (_lowerLetterPattern.hasMatch(plainText)) return false;
    final upperCount = _upperLetterPattern.allMatches(plainText).length;
    if (upperCount < 4) return false;
    final words = _alphaWordPattern.allMatches(plainText).toList();
    if (words.isEmpty) return false;
    if (words.length == 1) {
      final only = words.first.group(0)!.toUpperCase();
      if (_preservedAcronyms.contains(only) || upperCount < 5) {
        return false;
      }
    }
    return true;
  }

  static String _sentenceCaseSegment(
    String segment, {
    required bool startAtSentence,
  }) {
    final chars = segment.toLowerCase().split('');
    var capNext = startAtSentence;
    var i = 0;

    while (i < chars.length) {
      final ch = segment[i];
      if (ch == '.' || ch == '!' || ch == '?' || ch == '\n') {
        capNext = true;
        i++;
        continue;
      }
      if (ch == '—' || ch == '–') {
        capNext = true;
        i++;
        continue;
      }
      if (ch == '>' && i + 1 < segment.length && segment[i + 1] == '>') {
        capNext = true;
        i += 2;
        continue;
      }

      final code = ch.codeUnitAt(0);
      final isLetter = (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
      if (isLetter) {
        var end = i;
        while (end < segment.length) {
          final c = segment.codeUnitAt(end);
          if ((c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
            end++;
          } else {
            break;
          }
        }
        final wordUpper = segment.substring(i, end).toUpperCase();
        final prevChar = i > 0 ? segment[i - 1] : '';
        final nextChar = end < segment.length ? segment[end] : '';
        final isPronounI = wordUpper == 'I' &&
            prevChar != "'" &&
            (nextChar.isEmpty ||
                nextChar == ' ' ||
                nextChar == "'" ||
                nextChar == ',' ||
                nextChar == '.' ||
                nextChar == '!' ||
                nextChar == '?' ||
                nextChar == '\n');

        if (_preservedAcronyms.contains(wordUpper)) {
          for (var k = i; k < end; k++) {
            chars[k] = wordUpper[k - i];
          }
          capNext = false;
        } else if (isPronounI) {
          chars[i] = 'I';
          capNext = false;
        } else if (capNext) {
          chars[i] = segment[i].toUpperCase();
          capNext = false;
        }
        i = end;
        continue;
      }
      i++;
    }
    return chars.join();
  }

  /// Converts ALL-CAPS plain caption text into readable sentence case,
  /// preserving common acronyms (`CNN`, `FBI`, `USA`, ...) and pronoun `I`.
  /// Leaves mixed-case captions untouched.
  static String normalizeCaptionCase(String text) {
    if (!isAllCapsCaption(text)) return text;
    return _sentenceCaseSegment(text, startAtSentence: true);
  }

  /// Converts ALL-CAPS text inside raw WebVTT cues while keeping inline tags
  /// (such as `<X-word-ms ...>` and their `character_ranges=`) intact.
  static String normalizeVttCueCase(String raw) {
    final plain = raw.replaceAll(_vttTagPattern, '');
    if (!isAllCapsCaption(plain)) return raw;

    final out = StringBuffer();
    var sentenceStart = true;
    var cursor = 0;
    for (final match in _vttTagSplitPattern.allMatches(raw)) {
      if (match.start > cursor) {
        final seg = raw.substring(cursor, match.start);
        final normalized =
            _sentenceCaseSegment(seg, startAtSentence: sentenceStart);
        out.write(normalized);
        final trimmed = seg.trimRight();
        if (trimmed.isNotEmpty) {
          final last = trimmed[trimmed.length - 1];
          sentenceStart = last == '.' || last == '!' || last == '?' || last == '\n';
        }
      }
      out.write(match.group(0));
      cursor = match.end;
    }
    if (cursor < raw.length) {
      out.write(
        _sentenceCaseSegment(raw.substring(cursor), startAtSentence: sentenceStart),
      );
    }
    return out.toString();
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
    final currentRaw = _readString(cue, 'text');
    if (currentRaw.contains(_cueOpenTag)) return;

    if (_readString(cue, _origCueProp).isEmpty) {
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
    video.removeAttribute(_lastCueAttr);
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
    final cueCount = _readInt(cueList, 'length');
    for (var j = 0; j < cueCount; j++) {
      final cueAny = cueList.getProperty<JSAny?>(j.toJS);
      if (cueAny == null || !cueAny.isA<JSObject>()) continue;
      final cue = cueAny as JSObject;
      final orig = _readString(cue, _origCueProp);
      if (orig.isNotEmpty) {
        cue.setProperty('text'.toJS, orig.toJS);
        cue.setProperty(_origCueProp.toJS, null);
      }
      cue.setProperty(_pendingCueProp.toJS, false.toJS);
    }
  }

  int _findStartCueIndex(JSObject cues, double currentTime, JSObject? activeCues) {
    final total = _readInt(cues, 'length');
    if (total == 0) return -1;

    // Prefer matching the first active cue directly when available.
    if (activeCues != null && _readInt(activeCues, 'length') > 0) {
      final firstActiveAny = activeCues.getProperty<JSAny?>(0.toJS);
      if (firstActiveAny != null && firstActiveAny.isA<JSObject>()) {
        final firstActive = firstActiveAny as JSObject;
        final activeStart = _readDouble(firstActive, 'startTime');
        final activeText = _readString(firstActive, 'text');
        for (var i = 0; i < total; i++) {
          final cAny = cues.getProperty<JSAny?>(i.toJS);
          if (cAny == null || !cAny.isA<JSObject>()) continue;
          final c = cAny as JSObject;
          if (_readDouble(c, 'startTime') == activeStart && _readString(c, 'text') == activeText) {
            return i;
          }
        }
      }
    }

    // Fallback to playback timestamp (covers pre-loading and seeks).
    for (var i = 0; i < total; i++) {
      final cAny = cues.getProperty<JSAny?>(i.toJS);
      if (cAny == null || !cAny.isA<JSObject>()) continue;
      final endTime = _readDouble(cAny as JSObject, 'endTime');
      if (endTime >= currentTime) {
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
    // Deduplicate identical cue texts inside the same batch request.
    final uniqueTexts = <String>[];
    final keyToIndex = <String, int>{};
    for (final item in items) {
      if (!keyToIndex.containsKey(item.cacheKey)) {
        keyToIndex[item.cacheKey] = uniqueTexts.length;
        uniqueTexts.add(item.cleanText);
      }
      _inFlightKeys.add(item.cacheKey);
      if (item.injectCue) {
        if (_readString(item.cue, _origCueProp).isEmpty) {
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

  /// Ensures the active cue is ready immediately and prefetches up to
  /// [prefetchCount] (5) upcoming cues in a single batched call so slow
  /// network connections stay ahead of video playback.
  void _prefetchUpcomingCues(
    web.Element video,
    JSObject track,
    JSObject? activeCues, {
    required bool isShowing,
  }) {
    final config = getConfig();
    if (!config.enabled || !isContextValid()) return;

    final cuesAny = track.getProperty<JSAny?>('cues'.toJS);
    if (cuesAny == null || !cuesAny.isA<JSObject>()) return;
    final cues = cuesAny as JSObject;
    final total = _readInt(cues, 'length');
    if (total == 0) return;

    final currentTime = _readDouble(video as JSObject, 'currentTime');
    final startIdx = _findStartCueIndex(cues, currentTime, activeCues);
    if (startIdx < 0) return;

    // Inspect the lookahead window to decide whether to trigger a batch refill.
    var missingInWindow = 0;
    var activeNeedsFetch = false;
    final windowEnd = (startIdx + prefetchCount).clamp(0, total);

    for (var i = startIdx; i < windowEnd; i++) {
      final cueAny = cues.getProperty<JSAny?>(i.toJS);
      if (cueAny == null || !cueAny.isA<JSObject>()) continue;
      final cue = cueAny as JSObject;
      final currentRaw = _readString(cue, 'text');
      if (isShowing && currentRaw.contains(_cueOpenTag)) continue;

      final savedOrig = _readString(cue, _origCueProp);
      final origRaw = savedOrig.isNotEmpty ? savedOrig : currentRaw;
      final cleanText = normalizeCaptionCase(_stripVttMarkup(origRaw));
      if (!_isCueEligible(cleanText, config)) continue;

      final key = _cacheKey(config, cleanText);
      final cached = _cache[key];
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

    // Collect up to [prefetchCount] untranslated cues starting from startIdx.
    final batch = <_PrefetchItem>[];
    for (var i = startIdx; i < total && batch.length < prefetchCount; i++) {
      final cueAny = cues.getProperty<JSAny?>(i.toJS);
      if (cueAny == null || !cueAny.isA<JSObject>()) continue;
      final cue = cueAny as JSObject;
      final currentRaw = _readString(cue, 'text');
      if (isShowing && currentRaw.contains(_cueOpenTag)) continue;
      if (_readBool(cue, _pendingCueProp)) continue;

      final savedOrig = _readString(cue, _origCueProp);
      final origRaw = savedOrig.isNotEmpty ? savedOrig : currentRaw;
      final cleanText = normalizeCaptionCase(_stripVttMarkup(origRaw));
      if (!_isCueEligible(cleanText, config)) continue;

      final key = _cacheKey(config, cleanText);
      final cached = _cache[key];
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

    final currentRaw = _readString(cue, 'text');
    if (currentRaw.contains(_cueOpenTag) || _readBool(cue, _pendingCueProp)) {
      return;
    }

    final savedOrig = _readString(cue, _origCueProp);
    final origRaw = savedOrig.isNotEmpty ? savedOrig : currentRaw;
    final cleanText = normalizeCaptionCase(_stripVttMarkup(origRaw));
    if (!_isCueEligible(cleanText, config)) return;

    final key = _cacheKey(config, cleanText);
    final cached = _cache[key];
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
      _hideOverlay(video);
      return;
    }

    final count = _readInt(tracksObj, 'length');
    final hiddenFallbackLines = <String>[];
    var hasShowingCue = false;

    for (var i = 0; i < count; i++) {
      final trackAny = tracksObj.getProperty<JSAny?>(i.toJS);
      if (trackAny == null || !trackAny.isA<JSObject>()) continue;
      final track = trackAny as JSObject;
      final kind = _readString(track, 'kind');
      if (kind != 'captions' && kind != 'subtitles') continue;

      final mode = _readString(track, 'mode');
      if (mode == 'disabled') continue;

      final activeAny = track.getProperty<JSAny?>('activeCues'.toJS);
      final activeCues = activeAny != null && activeAny.isA<JSObject>() ? activeAny as JSObject : null;
      final cueCount = activeCues != null ? _readInt(activeCues, 'length') : 0;

      // Kick off lookahead prefetch (up to 5 upcoming cues in one batched request).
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
          final cueAny = activeCues.getProperty<JSAny?>(j.toJS);
          if (cueAny == null || !cueAny.isA<JSObject>()) continue;
          unawaited(_injectNativeCueTranslation(cueAny as JSObject));
        }
        continue;
      }

      // Fallback only for tracks set to 'hidden' where browser doesn't paint ::cue.
      for (var j = 0; j < cueCount; j++) {
        final cueAny = activeCues.getProperty<JSAny?>(j.toJS);
        if (cueAny == null || !cueAny.isA<JSObject>()) continue;
        final text = normalizeCaptionCase(
          _stripVttMarkup(_readString(cueAny as JSObject, 'text')),
        );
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
    final cached = _cache[key];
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
    final count = _readInt(tracksObj, 'length');
    for (var i = 0; i < count; i++) {
      final trackAny = tracksObj.getProperty<JSAny?>(i.toJS);
      if (trackAny == null || !trackAny.isA<JSObject>()) continue;
      final track = trackAny as JSObject;

      if (_readBool(track, '__bilinguaxHooked')) continue;
      track.setProperty('__bilinguaxHooked'.toJS, true.toJS);

      final kind = _readString(track, 'kind');
      final label = _readString(track, 'label');
      final lang = _readString(track, 'language');
      final mode = _readString(track, 'mode');
      final cuesAny = track.getProperty<JSAny?>('cues'.toJS);
      final cuesLen =
          cuesAny != null && cuesAny.isA<JSObject>() ? _readInt(cuesAny as JSObject, 'length') : 0;

      BilinguaXLogger.info(
        'video',
        'Hooked textTrack[$i]: kind="$kind" label="$label" lang="$lang" mode="$mode" cues=$cuesLen',
      );

      (track as web.EventTarget).addEventListener(
        'cuechange',
        ((web.Event _event) {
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

      final tracksAny = videoJs.getProperty<JSAny?>('textTracks'.toJS);
      if (tracksAny == null || !tracksAny.isA<JSObject>()) continue;
      final tracksObj = tracksAny as JSObject;

      if (video.getAttribute(_videoHookedAttr) != 'true') {
        video.setAttribute(_videoHookedAttr, 'true');

        final trackCount = _readInt(tracksObj, 'length');
        final readyState = _readInt(videoJs, 'readyState');
        BilinguaXLogger.info(
          'video',
          'Attached to video[$i]: textTracks=$trackCount readyState=$readyState',
        );

        (tracksObj as web.EventTarget).addEventListener(
          'addtrack',
          ((web.Event _event) {
            BilinguaXLogger.info('video', 'textTrack added dynamically on video[$i]');
            _attachTrackListeners(video, tracksObj);
            unawaited(_syncVideoCue(video, tracksObj));
          }).toJS,
        );

        video.addEventListener(
          'timeupdate',
          ((web.Event _event) {
            unawaited(_syncVideoCue(video, tracksObj));
          }).toJS,
        );
        video.addEventListener(
          'seeked',
          ((web.Event _event) {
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

      final tracksAny = (video as JSObject).getProperty<JSAny?>('textTracks'.toJS);
      if (tracksAny == null || !tracksAny.isA<JSObject>()) continue;
      final tracksObj = tracksAny as JSObject;
      final trackCount = _readInt(tracksObj, 'length');

      for (var t = 0; t < trackCount; t++) {
        final trackAny = tracksObj.getProperty<JSAny?>(t.toJS);
        if (trackAny == null || !trackAny.isA<JSObject>()) continue;
        final track = trackAny as JSObject;
        final cuesAny = track.getProperty<JSAny?>('cues'.toJS);
        final activeAny = track.getProperty<JSAny?>('activeCues'.toJS);
        _restoreCueList(cuesAny != null && cuesAny.isA<JSObject>() ? cuesAny as JSObject : null);
        _restoreCueList(
          activeAny != null && activeAny.isA<JSObject>() ? activeAny as JSObject : null,
        );
      }
    }
    final overlays = document.querySelectorAll('.$overlayClass');
    for (var i = overlays.length - 1; i >= 0; i--) {
      overlays.item(i)?.parentNode?.removeChild(overlays.item(i)!);
    }
  }
}

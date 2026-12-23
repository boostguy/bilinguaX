import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import '../core/dom_filter.dart';
import '../core/logger.dart';
import '../models/bilinguax_config.dart';

typedef TranslateCueCallback = Future<String?> Function(String text);

/// Hooks native HTML5 `<video>` `textTracks` on X.
///
/// For native `mode == "showing"` tracks, appends `\n<c.bilinguax-zh>...</c>`
/// directly into the active `VTTCue.text` so the browser renders the translated
/// line with the exact original subtitle style (only changing font color to
/// yellow via `video::cue(.bilinguax-zh)`), preserving auto-positioning,
/// fullscreen, and PiP. Falls back to a floating overlay only for `hidden` tracks.
class VideoCaptionHook {
  VideoCaptionHook({
    required this.getConfig,
    required this.isContextValid,
    required this.translateCue,
  });

  final BilinguaXConfig Function() getConfig;
  final bool Function() isContextValid;
  final TranslateCueCallback translateCue;

  static const String overlayClass = 'bilinguax-video-overlay';
  static const String _videoHookedAttr = 'data-bilinguax-video-hooked';
  static const String _lastCueAttr = 'data-bilinguax-last-cue';
  static const String _origCueProp = '__bilinguaxOrigText';
  static const String _pendingCueProp = '__bilinguaxPending';
  static const String _cueOpenTag = '<c.bilinguax-zh>';
  static const String _cueCloseTag = '</c>';
  static final RegExp _vttTagPattern = RegExp(r'<[^>]+>');
  static final RegExp _multiSpacePattern = RegExp(r'[ \t]+');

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

  bool _readBool(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    return val != null && val.isA<JSBoolean>() && (val as JSBoolean).toDart;
  }

  String _stripVttMarkup(String raw) {
    return raw
        .replaceAll(_vttTagPattern, '')
        .replaceAll(_multiSpacePattern, ' ')
        .trim();
  }

  String _escapeVttText(String raw) {
    return raw
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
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
      created.setAttribute('lang', 'zh-Hant');
      parent.appendChild(created);
      overlay = created;
    }

    overlay.setAttribute('data-bilinguax-provider', config.provider.id);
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
    final cleanText = _stripVttMarkup(origRaw);
    if (cleanText.isEmpty) return;

    final wordCount = DomFilter.countTranslatableUnits(cleanText);
    if (wordCount == 0 || DomFilter.isAlreadyChinese(cleanText)) return;
    if (!config.allowShortSubtitles && wordCount < config.minWords) return;

    if (savedOrig.isEmpty) {
      cue.setProperty(_origCueProp.toJS, origRaw.toJS);
    }
    cue.setProperty(_pendingCueProp.toJS, true.toJS);

    BilinguaXLogger.info(
      'video',
      'Active ::cue (${wordCount}w): "${BilinguaXLogger.snippet(cleanText)}"',
    );

    try {
      final translated = await translateCue(cleanText);
      if (!isContextValid() || !getConfig().enabled) return;
      if (translated == null || translated.trim().isEmpty) return;

      final safeZh = _escapeVttText(translated.trim());
      cue.setProperty('text'.toJS, '$origRaw\n$_cueOpenTag$safeZh$_cueCloseTag'.toJS);
      BilinguaXLogger.info('video', 'Injected native ::cue yellow line');
    } finally {
      cue.setProperty(_pendingCueProp.toJS, false.toJS);
    }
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
      if (activeAny == null || !activeAny.isA<JSObject>()) continue;
      final activeCues = activeAny as JSObject;
      final cueCount = _readInt(activeCues, 'length');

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
        final text = _stripVttMarkup(_readString(cueAny as JSObject, 'text'));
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

    final wordCount = DomFilter.countTranslatableUnits(activeText);
    if (wordCount == 0 || DomFilter.isAlreadyChinese(activeText)) {
      _hideOverlay(video);
      return;
    }
    if (!config.allowShortSubtitles && wordCount < config.minWords) {
      _hideOverlay(video);
      return;
    }

    video.setAttribute(_lastCueAttr, activeText);
    final translated = await translateCue(activeText);
    if (!isContextValid()) return;
    if (video.getAttribute(_lastCueAttr) != activeText) return;

    if (translated != null && translated.isNotEmpty) {
      _showOverlay(video, translated);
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

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import '../core/dom_filter.dart';
import '../core/logger.dart';
import '../models/bilinguax_config.dart';

typedef TranslateCueCallback = Future<String?> Function(String text);

/// Hooks native HTML5 `<video>` `textTracks` so X video captions rendered via
/// `::cue` (or hidden HLS cue tracks invisible to `querySelectorAll`) are
/// translated and displayed in a floating bilingual overlay above controls.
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

  String _stripVttMarkup(String raw) {
    return raw
        .replaceAll(_vttTagPattern, '')
        .replaceAll(_multiSpacePattern, ' ')
        .trim();
  }

  String _extractActiveCueText(JSObject tracksObj) {
    final count = _readInt(tracksObj, 'length');
    final lines = <String>[];

    for (var i = 0; i < count; i++) {
      final trackAny = tracksObj.getProperty<JSAny?>(i.toJS);
      if (trackAny == null || !trackAny.isA<JSObject>()) continue;
      final track = trackAny as JSObject;
      final kind = _readString(track, 'kind');
      if (kind != 'captions' && kind != 'subtitles') continue;

      final mode = _readString(track, 'mode');
      // Accept both 'showing' (native ::cue) and 'hidden' (custom JS cue reader),
      // while respecting 'disabled' when the user turns captions off.
      if (mode == 'disabled') continue;

      final activeAny = track.getProperty<JSAny?>('activeCues'.toJS);
      if (activeAny == null || !activeAny.isA<JSObject>()) continue;
      final activeCues = activeAny as JSObject;
      final cueCount = _readInt(activeCues, 'length');

      for (var j = 0; j < cueCount; j++) {
        final cueAny = activeCues.getProperty<JSAny?>(j.toJS);
        if (cueAny == null || !cueAny.isA<JSObject>()) continue;
        final text = _stripVttMarkup(_readString(cueAny as JSObject, 'text'));
        if (text.isNotEmpty && !lines.contains(text)) {
          lines.add(text);
        }
      }
    }

    return lines.join('\n').trim();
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

  Future<void> _syncVideoCue(web.Element video, JSObject tracksObj) async {
    if (!isContextValid()) return;
    final config = getConfig();
    if (!config.enabled) {
      _hideOverlay(video);
      return;
    }

    final activeText = _extractActiveCueText(tracksObj);
    if (activeText.isEmpty) {
      _hideOverlay(video);
      return;
    }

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
    BilinguaXLogger.info(
      'video',
      'Active caption cue (${wordCount}w): "${BilinguaXLogger.snippet(activeText)}"',
    );

    final translated = await translateCue(activeText);
    if (!isContextValid()) return;

    // Guard against stale async replies when seeking or moving to the next cue.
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

      final alreadyHooked = track.getProperty<JSAny?>('__bilinguaxHooked'.toJS);
      if (alreadyHooked != null &&
          alreadyHooked.isA<JSBoolean>() &&
          (alreadyHooked as JSBoolean).toDart) {
        continue;
      }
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

        // Also sync on timeupdate/seeked so toggling Show/Hide captions updates promptly.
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
      if (video is web.Element) {
        video.removeAttribute(_lastCueAttr);
      }
    }
    final overlays = document.querySelectorAll('.$overlayClass');
    for (var i = overlays.length - 1; i >= 0; i--) {
      overlays.item(i)?.parentNode?.removeChild(overlays.item(i)!);
    }
  }
}

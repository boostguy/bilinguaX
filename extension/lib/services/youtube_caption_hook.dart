import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../core/dom_filter.dart';
import '../core/logger.dart';
import '../models/bilinguax_config.dart';

typedef TranslateYouTubeCueCallback = Future<String?> Function(String text);

/// Dedicated live caption translator for YouTube.
///
/// Tracks `.caption-window` / `.captions-text` inside
/// `.ytp-caption-window-container` using a non-starving throttled observer
/// independent from full-page scans, so fast dialogue, rolling auto-captions,
/// and in-place text edits are never dropped while another request is in flight.
class YouTubeCaptionHook {
  YouTubeCaptionHook({
    required this.getConfig,
    required this.isContextValid,
    required this.translateCue,
  });

  final BilinguaXConfig Function() getConfig;
  final bool Function() isContextValid;
  final TranslateYouTubeCueCallback translateCue;

  static const String subtitleClass = 'bilinguax-yt-subtitle';
  static const String expandedWindowClass = 'bilinguax-yt-expanded';
  static const String _lastTextAttr = 'data-bilinguax-last-yt-sub';
  static const String _pendingAttr = 'data-bilinguax-yt-pending';
  static const String _containerSelector = '.ytp-caption-window-container';
  static const int _maxCacheEntries = 200;

  static final RegExp _whitespacePattern = RegExp(r'\s+');
  static final RegExp _multiNewlinePattern = RegExp(r'\n{2,}');

  web.MutationObserver? _observer;
  web.Element? _observedContainer;
  Timer? _throttleTimer;
  final Map<String, String> _cache = <String, String>{};

  void _putCache(String key, String value) {
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }

  String _normalizeLine(String raw) {
    return raw.replaceAll(_whitespacePattern, ' ').trim();
  }

  String _readCaptionText(web.Element captionsText) {
    final visualLines = captionsText.querySelectorAll('.caption-visual-line');
    if (visualLines.length > 0) {
      final parts = <String>[];
      for (var i = 0; i < visualLines.length; i++) {
        final line = visualLines.item(i);
        if (line is! web.Element) continue;
        final text = _normalizeLine(line.textContent ?? '');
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
        final text = _normalizeLine(seg.textContent ?? '');
        if (text.isNotEmpty) {
          parts.add(text);
        }
      }
      if (parts.isNotEmpty) {
        return parts.join(' ').trim();
      }
    }

    return _normalizeLine(captionsText.textContent ?? '');
  }

  web.HTMLElement? _findSubtitleNode(web.Element captionWindow) {
    final existing = captionWindow.querySelector('.$subtitleClass');
    return existing is web.HTMLElement ? existing : null;
  }

  void _renderSubtitle(web.Element captionWindow, String translatedText) {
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
    node.setAttribute('data-bilinguax-provider', config.provider.id);
    node.setAttribute('data-bilinguax-target', config.targetLanguage.id);
    node.style.opacity = '1';
    node.style.fontSize = '${config.subtitleFontSize}px';
    node.textContent = translatedText;
  }

  void _removeSubtitle(web.Element captionWindow) {
    captionWindow.classList.remove(expandedWindowClass);
    captionWindow.removeAttribute(_lastTextAttr);
    captionWindow.removeAttribute(_pendingAttr);
    _findSubtitleNode(captionWindow)?.remove();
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
    if (_observedContainer != null && _observedContainer!.isSameNode(container)) {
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
        ),
      );
    BilinguaXLogger.info('youtube', 'Attached fast MutationObserver to $_containerSelector');
  }

  void attachAndSync(web.Document document) {
    if (!isContextValid()) {
      stop();
      return;
    }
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

    final container = document.querySelector(_containerSelector);
    if (container == null) return;
    _attachContainerObserver(document, container);

    final windows = container.querySelectorAll('.caption-window');
    for (var i = 0; i < windows.length; i++) {
      final win = windows.item(i);
      if (win is! web.Element) continue;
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

      final lastText = win.getAttribute(_lastTextAttr) ?? '';
      final hasNode = _findSubtitleNode(win) != null;
      if (origText == lastText && (hasNode || win.getAttribute(_pendingAttr) == origText)) {
        continue;
      }

      final wordCount = DomFilter.countTranslatableUnits(origText);
      if (wordCount == 0 || DomFilter.isAlreadyChinese(origText)) {
        _removeSubtitle(win);
        continue;
      }
      if (!config.allowShortSubtitles && wordCount < config.minWords) {
        _removeSubtitle(win);
        continue;
      }

      win.setAttribute(_lastTextAttr, origText);
      final cacheKey = '${config.provider.id}::${config.targetLanguage.id}::$origText';
      final cached = _cache[cacheKey];
      if (cached != null && cached.isNotEmpty) {
        win.removeAttribute(_pendingAttr);
        _renderSubtitle(win, cached);
        continue;
      }

      win.setAttribute(_pendingAttr, origText);
      BilinguaXLogger.info(
        'youtube',
        'Subtitle (${wordCount}w): "${BilinguaXLogger.snippet(origText)}"',
      );
      unawaited(_translateAndRender(win, origText, cacheKey));
    }
  }

  Future<void> _translateAndRender(
    web.Element win,
    String origText,
    String cacheKey,
  ) async {
    try {
      final translated = await translateCue(origText);
      if (!isContextValid() || !getConfig().enabled) return;

      if (translated != null && translated.trim().isNotEmpty) {
        final cleanZh = translated.trim();
        _putCache(cacheKey, cleanZh);
        // Only apply if this caption window still displays the same cue text.
        if (win.isConnected && win.getAttribute(_lastTextAttr) == origText) {
          _renderSubtitle(win, cleanZh);
        }
      }
    } finally {
      if (win.getAttribute(_pendingAttr) == origText) {
        win.removeAttribute(_pendingAttr);
      }
    }
  }

  int clearOverlays(web.Document document) {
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
  }
}

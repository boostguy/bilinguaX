import 'package:web/web.dart' as web;
import '../models/bilinguax_config.dart';

enum TargetSite { x, youtube, general }

class FilterVerdict {
  const FilterVerdict({
    required this.shouldTranslate,
    required this.wordCount,
    required this.reason,
  });

  final bool shouldTranslate;
  final int wordCount;
  final String reason;
}

class DomFilter {
  DomFilter._();

  static const String processedAttr = 'data-bilinguax-processed';
  static const String translationClass = 'bilinguax-translation';

  static const Set<String> _excludedTags = {
    'NAV',
    'HEADER',
    'FOOTER',
    'BUTTON',
    'ASIDE',
    'SELECT',
    'INPUT',
    'TEXTAREA',
    'LABEL',
    'CODE',
    'PRE',
    'SCRIPT',
    'STYLE',
    'NOSCRIPT',
    'SVG',
    'PATH',
    'KBD',
  };

  static const String _uiContainerSelector =
      'nav, header, footer, aside, button, [role="button"], '
      '[role="navigation"], [role="tab"], [role="menuitem"], '
      '[role="toolbar"], [contenteditable="true"], [aria-hidden="true"]';

  static const String _mainContainerSelector =
      'main, article, [role="main"], .post-content, .article-body, .entry-content';

  static final RegExp _urlPattern = RegExp(r'https?://\S+', caseSensitive: false);
  static final RegExp _handleOrTagPattern = RegExp(r'(^|\s)[@#][\w_]+');
  static final RegExp _numericTokenPattern = RegExp(r'\b\d+(?:\.\d+)?[A-Za-z]*\b');
  static final RegExp _englishWordPattern = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)*");
  static final RegExp _cjkPattern = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]');

  static TargetSite detectSite(String hostname) {
    final host = hostname.toLowerCase();
    if (host == 'x.com' || host.endsWith('.x.com') || host == 'twitter.com' || host.endsWith('.twitter.com')) {
      return TargetSite.x;
    }
    if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
      return TargetSite.youtube;
    }
    return TargetSite.general;
  }

  static int countEnglishWords(String rawText) {
    final cleaned = rawText
        .replaceAll(_urlPattern, ' ')
        .replaceAll(_handleOrTagPattern, ' ')
        .replaceAll(_numericTokenPattern, ' ')
        .trim();
    if (cleaned.isEmpty) return 0;
    return _englishWordPattern.allMatches(cleaned).length;
  }

  static bool isPredominantlyCjk(String rawText) {
    final compact = rawText.replaceAll(RegExp(r'\s+'), '');
    if (compact.isEmpty) return false;
    final count = _cjkPattern.allMatches(compact).length;
    return count / compact.length >= 0.25;
  }

  static bool isSubtitleNode(web.Element element) {
    return element.matches('.ytp-caption-segment') ||
        element.matches('.captions-text') ||
        element.matches('[data-testid="videoPlayer"] .bilinguax-cue') ||
        element.closest('.ytp-caption-window-container') != null;
  }

  static bool isXPostNode(web.Element element) {
    return element.matches('[data-testid="tweetText"]');
  }

  static List<web.Element> queryCandidates(
    web.Document document,
    TargetSite site,
    BilinguaXConfig config,
  ) {
    final results = <web.Element>[];

    if (site == TargetSite.x) {
      if (config.translateXPosts) {
        _collect(document, '[data-testid="tweetText"]', results);
      }
      if (config.translateXSubtitles) {
        _collect(document, '[data-testid="videoPlayer"] [data-testid="captionText"], .bilinguax-x-subtitle', results);
      }
      return results;
    }

    if (site == TargetSite.youtube) {
      if (config.translateYouTubeSubtitles) {
        _collect(document, '.ytp-caption-segment, .captions-text > span', results);
      }
      if (config.translateMainBody) {
        _collect(document, '#description-inline-expander yt-attributed-string, #content-text', results);
      }
      return results;
    }

    // General web pages: restrict strictly to main body containers.
    if (config.translateMainBody) {
      final containers = document.querySelectorAll(_mainContainerSelector);
      for (var i = 0; i < containers.length; i++) {
        final node = containers.item(i);
        if (node is! web.Element) continue;
        final nodes = node.querySelectorAll('p, blockquote, li, h1, h2, h3, div, span');
        for (var j = 0; j < nodes.length; j++) {
          final el = nodes.item(j);
          if (el is web.Element) {
            // Avoid translating wrapper containers that contain nested block prose.
            if ((el.tagName == 'DIV' || el.tagName == 'SPAN') &&
                el.querySelector('p, div, blockquote, ul, ol') != null) {
              continue;
            }
            results.add(el);
          }
        }
      }
    }

    return results;
  }

  static void _collect(web.Document document, String selector, List<web.Element> out) {
    final list = document.querySelectorAll(selector);
    for (var i = 0; i < list.length; i++) {
      final node = list.item(i);
      if (node is web.Element) out.add(node);
    }
  }

  static FilterVerdict evaluate(web.Element element, BilinguaXConfig config) {
    if (!config.enabled) {
      return const FilterVerdict(shouldTranslate: false, wordCount: 0, reason: 'Extension paused');
    }

    if (element.getAttribute(processedAttr) == 'true' ||
        element.classList.contains(translationClass) ||
        element.closest('.$translationClass') != null) {
      return const FilterVerdict(shouldTranslate: false, wordCount: 0, reason: 'Already translated');
    }

    final text = (element.textContent ?? '').trim();
    final wordCount = countEnglishWords(text);
    if (text.isEmpty || wordCount == 0) {
      return const FilterVerdict(shouldTranslate: false, wordCount: 0, reason: 'No English words');
    }

    if (isPredominantlyCjk(text)) {
      return FilterVerdict(shouldTranslate: false, wordCount: wordCount, reason: 'Already CJK');
    }

    if (config.skipUiComponents) {
      if (_excludedTags.contains(element.tagName.toUpperCase()) ||
          element.closest(_uiContainerSelector) != null) {
        return FilterVerdict(
          shouldTranslate: false,
          wordCount: wordCount,
          reason: 'Excluded UI element',
        );
      }
    }

    final subtitle = isSubtitleNode(element);
    if (!(subtitle && config.allowShortSubtitles) && wordCount < config.minWords) {
      return FilterVerdict(
        shouldTranslate: false,
        wordCount: wordCount,
        reason: 'Below minWords (${config.minWords})',
      );
    }

    return FilterVerdict(
      shouldTranslate: true,
      wordCount: wordCount,
      reason: 'Ready for bilingual append',
    );
  }
}

import 'package:web/web.dart' as web;
import '../models/bilinguax_config.dart';
import 'logger.dart';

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

  static const List<String> _xPostSelectors = [
    '[data-testid="tweetText"]',
    'div.letterforms-chirp[dir="auto"][lang]',
    'div.text-lead[dir="auto"][lang]',
    'article[data-testid="tweet"] div[lang]',
    'div[dir="auto"][lang]',
    '[data-testid="twitterArticleReadView"] p',
    '[data-testid="twitterArticleReadView"] h1',
    '[data-testid="twitterArticleReadView"] h2',
    '[data-testid="card.layoutLarge.detail"] div[dir="auto"]',
    '[data-testid="card.layoutSmall.detail"] div[dir="auto"]',
  ];

  static const List<String> _xSubtitleSelectors = [
    '[data-testid="videoPlayer"] [data-testid="captionText"]',
    '[data-testid="videoPlayer"] [aria-live="polite"]',
    '[data-testid="videoPlayer"] [class*="caption"]',
    '[data-testid="videoComponent"] [aria-live="polite"]',
    '[data-testid="videoComponent"] [class*="caption"]',
    '.bilinguax-x-subtitle',
  ];

  static const List<String> _youtubeSubtitleSelectors = [
    '.ytp-caption-segment',
    '.captions-text > span',
  ];

  static const List<String> _youtubeBodySelectors = [
    '#description-inline-expander yt-attributed-string',
    '#content-text',
  ];

  static final RegExp _urlPattern = RegExp(r'https?://\S+', caseSensitive: false);
  static final RegExp _handleOrTagPattern = RegExp(r'(^|\s)[@#][\w_]+');
  static final RegExp _numericTokenPattern = RegExp(r'\b\d+(?:\.\d+)?[A-Za-z]*\b');
  static final RegExp _englishWordPattern = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)*");
  static final RegExp _cjkPattern = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]');

  static TargetSite detectSite(String hostname) {
    final host = hostname.toLowerCase();
    if (host == 'x.com' ||
        host.endsWith('.x.com') ||
        host == 'twitter.com' ||
        host.endsWith('.twitter.com')) {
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
        element.matches('.captions-text > span') ||
        element.matches('.captions-text') ||
        element.matches('.bilinguax-x-subtitle') ||
        element.matches('[data-testid="captionText"]') ||
        element.closest('.ytp-caption-window-container') != null ||
        element.closest('[data-testid="videoPlayer"] [aria-live="polite"]') != null ||
        element.closest('[data-testid="videoComponent"] [aria-live="polite"]') != null;
  }

  static bool isXPostNode(web.Element element) {
    return element.matches('[data-testid="tweetText"]') ||
        element.matches('div.letterforms-chirp[dir="auto"][lang]') ||
        element.matches('div.text-lead[dir="auto"][lang]') ||
        element.matches('article[data-testid="tweet"] div[lang]') ||
        element.matches('div[dir="auto"][lang]');
  }

  static List<web.Element> queryCandidates(
    web.Document document,
    TargetSite site,
    BilinguaXConfig config,
  ) {
    final results = <web.Element>[];

    if (site == TargetSite.x) {
      if (config.translateXPosts) {
        for (final selector in _xPostSelectors) {
          _collect(document, selector, results);
        }
      }
      if (config.translateXSubtitles) {
        for (final selector in _xSubtitleSelectors) {
          _collect(document, selector, results);
        }
      }

      if (results.isEmpty) {
        // Log quick DOM structure snapshot to diagnose X markup changes.
        final articles = document.querySelectorAll('article').length;
        final tweetArticles = document.querySelectorAll('article[data-testid="tweet"]').length;
        final tweetTexts = document.querySelectorAll('[data-testid="tweetText"]').length;
        final dirAuto = document.querySelectorAll('[role="main"] div[dir="auto"]').length;
        final langDivs = document.querySelectorAll('div[lang]').length;
        BilinguaXLogger.warn(
          'collect',
          'X returned 0 candidates. DOM snapshot: readyState=${document.readyState} '
              'article=$articles tweetArticle=$tweetArticles tweetText=$tweetTexts '
              'mainDirAuto=$dirAuto div[lang]=$langDivs',
        );
      } else {
        BilinguaXLogger.info('collect', 'X total unique candidates collected: ${results.length}');
      }
      return results;
    }

    if (site == TargetSite.youtube) {
      if (config.translateYouTubeSubtitles) {
        for (final selector in _youtubeSubtitleSelectors) {
          _collect(document, selector, results);
        }
      }
      if (config.translateMainBody) {
        for (final selector in _youtubeBodySelectors) {
          _collect(document, selector, results);
        }
      }
      BilinguaXLogger.info('collect', 'YouTube total unique candidates collected: ${results.length}');
      return results;
    }

    // General web pages: restrict strictly to main body containers.
    if (config.translateMainBody) {
      final containers = document.querySelectorAll(_mainContainerSelector);
      BilinguaXLogger.info(
        'collect',
        'General page matched ${containers.length} main container(s) via "$_mainContainerSelector"',
      );
      for (var i = 0; i < containers.length; i++) {
        final node = containers.item(i);
        if (node is! web.Element) continue;
        final nodes = node.querySelectorAll('p, blockquote, li, h1, h2, h3, div, span');
        for (var j = 0; j < nodes.length; j++) {
          final el = nodes.item(j);
          if (el is web.Element) {
            if ((el.tagName == 'DIV' || el.tagName == 'SPAN') &&
                el.querySelector('p, div, blockquote, ul, ol') != null) {
              continue;
            }
            if (!_containsNode(results, el)) {
              results.add(el);
            }
          }
        }
      }
      BilinguaXLogger.info('collect', 'General page total unique candidates collected: ${results.length}');
    }

    return results;
  }

  static bool _containsNode(List<web.Element> list, web.Element candidate) {
    for (final existing in list) {
      if (existing.isSameNode(candidate)) return true;
    }
    return false;
  }

  static void _collect(
    web.Document document,
    String selector,
    List<web.Element> out,
  ) {
    final list = document.querySelectorAll(selector);
    var added = 0;
    for (var i = 0; i < list.length; i++) {
      final node = list.item(i);
      if (node is web.Element && !_containsNode(out, node)) {
        out.add(node);
        added += 1;
      }
    }
    BilinguaXLogger.info(
      'collect',
      'selector="$selector" matched=${list.length} added=$added',
    );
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

    final subtitle = isSubtitleNode(element);
    final xPost = isXPostNode(element);

    if (config.skipUiComponents) {
      if (_excludedTags.contains(element.tagName.toUpperCase())) {
        return FilterVerdict(
          shouldTranslate: false,
          wordCount: wordCount,
          reason: 'Excluded UI tag <${element.tagName.toLowerCase()}>',
        );
      }
      // X posts (quoted tweets) and live captions can live inside clickable wrappers.
      if (!xPost && !subtitle && element.closest(_uiContainerSelector) != null) {
        return FilterVerdict(
          shouldTranslate: false,
          wordCount: wordCount,
          reason: 'Excluded UI element',
        );
      }
    }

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

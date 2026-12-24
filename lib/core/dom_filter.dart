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
    'div.letterforms-chirp[dir="auto"]',
    'div.text-lead[dir="auto"]',
    'div.text-body.letterforms-chirp[dir="auto"]',
    'div.text-body[dir="auto"][lang]',
    'div.text-body.wrap-anywhere[dir="auto"]',
    '[data-testid="birdwatchPivot"] div[dir="auto"]',
    'article[data-testid="tweet"] div[lang]',
    'div[dir="auto"][lang]',
    '[data-testid="twitterArticleReadView"] p',
    '[data-testid="twitterArticleReadView"] h1',
    '[data-testid="twitterArticleReadView"] h2',
    '[data-testid="card.layoutLarge.detail"] div[dir="auto"]',
    '[data-testid="card.layoutSmall.detail"] div[dir="auto"]',
  ];

  static const List<String> _xTrendingSelectors = [
    'h1.text-title4',
    'p.text-body.text-primary',
  ];

  static const List<String> _xSubtitleSelectors = [
    '[data-testid="videoPlayer"] [data-testid="captionText"]',
    '[data-testid="videoPlayer"] [aria-live="polite"]',
    '[data-testid="videoPlayer"] [class*="caption"]',
    '[data-testid="videoComponent"] [aria-live="polite"]',
    '[data-testid="videoComponent"] [class*="caption"]',
    '.bilinguax-x-subtitle',
  ];

  static const List<String> _youtubeBodySelectors = [
    '#description-inline-expander yt-attributed-string',
    '#content-text',
  ];

  static final RegExp _urlPattern = RegExp(r'https?://\S+', caseSensitive: false);
  static final RegExp _handleOrTagPattern = RegExp(r'(^|\s)[@#][\w_]+');
  static final RegExp _numericTokenPattern = RegExp(r'\b\d+(?:[.,]\d+)?[A-Za-z]*\b');
  static final RegExp _hanPattern = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]');
  static final RegExp _kanaPattern = RegExp(r'[\u3040-\u309f\u30a0-\u30ff]');
  static final RegExp _hangulPattern = RegExp(r'[\uac00-\ud7af\u1100-\u11ff\u3130-\u318f]');
  static final RegExp _arabicPattern = RegExp(r'[\u0600-\u06ff]');
  static final RegExp _devanagariPattern = RegExp(r'[\u0900-\u097f]');
  static final RegExp _thaiPattern = RegExp(r'[\u0e00-\u0e7f]');
  static final RegExp _spacedWordPattern = RegExp(
    r"[\p{L}]+(?:['’][\p{L}]+)*",
    unicode: true,
  );
  static final RegExp _unspacedStripPattern = RegExp(
    r'[\u3040-\u309f\u30a0-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u0e00-\u0e7f]',
  );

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

  static bool isXTrendingPath(String pathname) {
    final path = pathname.toLowerCase();
    return path == '/i/trending' || path.startsWith('/i/trending/');
  }

  static bool isXNotificationsPath(String pathname) {
    final path = pathname.toLowerCase();
    return path == '/notifications' || path == '/notifications/';
  }

  static bool isExcludedPage(String hostname, String pathname) {
    return detectSite(hostname) == TargetSite.x && isXNotificationsPath(pathname);
  }

  static String _cleanForCounting(String rawText) {
    return rawText
        .replaceAll(_urlPattern, ' ')
        .replaceAll(_handleOrTagPattern, ' ')
        .replaceAll(_numericTokenPattern, ' ')
        .trim();
  }

  static final RegExp _blankLineSplitPattern = RegExp(r'\n[ \t\u00a0]*\n+');
  static final RegExp _urlOrDomainTokenPattern = RegExp(
    r'^(?:https?://\S+|(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/\S*)?…?|[\u2026.,;:!?]+)$',
    caseSensitive: false,
  );

  /// Splits multi-paragraph posts separated by blank lines into clean paragraphs.
  static List<String> splitParagraphs(String rawText) {
    return rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split(_blankLineSplitPattern)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  /// Returns true when a paragraph contains only URLs or bare domain links
  /// (such as Community Note source citations).
  static bool isLinkOnlyParagraph(String rawText) {
    final tokens = rawText
        .split(RegExp(r'\s+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return true;
    return tokens.every(_urlOrDomainTokenPattern.hasMatch);
  }

  /// Reads element text while omitting inline `<button>` labels (e.g. X "Show more")
  /// so UI action buttons are never sent to translation APIs.
  static String readCleanText(web.Element element) {
    if (!isXPostNode(element) || element.querySelector('button') == null) {
      return (element.textContent ?? '').trim();
    }
    final buf = StringBuffer();
    void walk(web.Node node) {
      final children = node.childNodes;
      for (var i = 0; i < children.length; i++) {
        final child = children.item(i);
        if (child == null) continue;
        if (child.nodeType == web.Node.TEXT_NODE) {
          buf.write(child.textContent ?? '');
        } else if (child.nodeType == web.Node.ELEMENT_NODE && child is web.Element) {
          if (child.tagName.toUpperCase() == 'BUTTON') continue;
          walk(child);
        }
      }
    }
    walk(element);
    return buf.toString().trim();
  }

  /// Counts meaningful translatable word units across English, Spanish, French,
  /// Hebrew, Arabic, Cyrillic, Korean, Japanese, and Thai scripts.
  /// Unspaced scripts (Japanese Kana/Kanji, Thai) use ~2 chars per word unit.
  static int countTranslatableUnits(String rawText, {String langHint = ''}) {
    final cleaned = _cleanForCounting(rawText);
    if (cleaned.isEmpty) return 0;

    final lang = langHint.toLowerCase();
    final kanaCount = _kanaPattern.allMatches(cleaned).length;
    final hanCount = _hanPattern.allMatches(cleaned).length;
    final thaiCount = _thaiPattern.allMatches(cleaned).length;
    final isJapanese = kanaCount > 0 || lang.startsWith('ja');

    final unspacedChars = (isJapanese ? kanaCount + hanCount : 0) + thaiCount;
    final remainder = unspacedChars > 0
        ? cleaned.replaceAll(_unspacedStripPattern, ' ')
        : cleaned;

    final spacedWords = _spacedWordPattern.allMatches(remainder).length;
    final unspacedUnits = unspacedChars > 0 ? (unspacedChars / 2.0).ceil() : 0;

    return spacedWords + unspacedUnits;
  }

  /// Returns true when the text is already Chinese (skipping re-translation).
  /// Japanese text (contains Kana or lang="ja") and Korean (contains Hangul)
  /// are explicitly NOT treated as Chinese.
  static bool isAlreadyChinese(String rawText, {String langHint = ''}) {
    final lang = langHint.toLowerCase();
    if (lang.startsWith('ja') || lang.startsWith('ko')) {
      return false;
    }
    if (_kanaPattern.hasMatch(rawText) || _hangulPattern.hasMatch(rawText)) {
      return false;
    }

    final compact = _cleanForCounting(rawText).replaceAll(RegExp(r'\s+'), '');
    if (compact.isEmpty) return false;
    final hanCount = _hanPattern.allMatches(compact).length;
    return hanCount / compact.length >= 0.25;
  }

  /// Returns true when [rawText] already matches the selected [target] language.
  static bool isAlreadyTargetLanguage(
    String rawText,
    TargetLanguage target, {
    String langHint = '',
  }) {
    final lang = langHint.toLowerCase();
    switch (target) {
      case TargetLanguage.zhCN:
      case TargetLanguage.zhTW:
        return isAlreadyChinese(rawText, langHint: langHint);
      case TargetLanguage.ja:
        if (lang.startsWith('ja')) return true;
        if (_hangulPattern.hasMatch(rawText)) return false;
        final compact = _cleanForCounting(rawText).replaceAll(RegExp(r'\s+'), '');
        if (compact.isEmpty) return false;
        final kanaCount = _kanaPattern.allMatches(compact).length;
        final hanCount = _hanPattern.allMatches(compact).length;
        return kanaCount >= 2 && (kanaCount + hanCount) / compact.length >= 0.20;
      case TargetLanguage.ko:
        if (lang.startsWith('ko')) return true;
        final compact = _cleanForCounting(rawText).replaceAll(RegExp(r'\s+'), '');
        if (compact.isEmpty) return false;
        final hangulCount = _hangulPattern.allMatches(compact).length;
        return hangulCount / compact.length >= 0.25;
      case TargetLanguage.es:
        return lang.startsWith('es');
      case TargetLanguage.fr:
        return lang.startsWith('fr');
      case TargetLanguage.de:
        return lang.startsWith('de');
      case TargetLanguage.pt:
        return lang.startsWith('pt');
      case TargetLanguage.ar:
        if (lang.startsWith('ar')) return true;
        final compact = _cleanForCounting(rawText).replaceAll(RegExp(r'\s+'), '');
        if (compact.isEmpty) return false;
        final arabicCount = _arabicPattern.allMatches(compact).length;
        return arabicCount / compact.length >= 0.25;
      case TargetLanguage.hi:
        if (lang.startsWith('hi')) return true;
        final compact = _cleanForCounting(rawText).replaceAll(RegExp(r'\s+'), '');
        if (compact.isEmpty) return false;
        final devanagariCount = _devanagariPattern.allMatches(compact).length;
        return devanagariCount / compact.length >= 0.25;
    }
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
        element.matches('div.letterforms-chirp[dir="auto"]') ||
        element.matches('div.text-lead[dir="auto"]') ||
        element.matches('div.text-body.letterforms-chirp[dir="auto"]') ||
        element.matches('div.text-body[dir="auto"][lang]') ||
        element.matches('div.text-body.wrap-anywhere[dir="auto"]') ||
        element.matches('[data-testid="birdwatchPivot"] div[dir="auto"]') ||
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
      if (isXNotificationsPath(document.location?.pathname ?? '')) {
        BilinguaXLogger.info('collect', 'X notifications page excluded; returning 0 candidates.');
        return results;
      }
      for (final selector in _xPostSelectors) {
        _collect(document, selector, results);
      }
      if (isXTrendingPath(document.location?.pathname ?? '')) {
        for (final selector in _xTrendingSelectors) {
          _collect(document, selector, results);
        }
      }
      for (final selector in _xSubtitleSelectors) {
        _collect(document, selector, results);
      }

      if (results.isEmpty) {
        // Log quick DOM structure snapshot to diagnose X markup changes.
        final articles = document.querySelectorAll('article').length;
        final tweetArticles = document.querySelectorAll('article[data-testid="tweet"]').length;
        final tweetTexts = document.querySelectorAll('[data-testid="tweetText"]').length;
        final chirpDivs = document.querySelectorAll('div.letterforms-chirp[dir="auto"]').length;
        final dirAuto = document.querySelectorAll('[role="main"] div[dir="auto"]').length;
        final langDivs = document.querySelectorAll('div[lang]').length;
        BilinguaXLogger.warn(
          'collect',
          'X returned 0 candidates. DOM snapshot: readyState=${document.readyState} '
              'article=$articles tweetArticle=$tweetArticles tweetText=$tweetTexts '
              'chirp=$chirpDivs mainDirAuto=$dirAuto div[lang]=$langDivs',
        );
      } else {
        BilinguaXLogger.info('collect', 'X total unique candidates collected: ${results.length}');
      }
      return results;
    }

    if (site == TargetSite.youtube) {
      // Live captions are handled directly by YouTubeCaptionHook.
      for (final selector in _youtubeBodySelectors) {
        _collect(document, selector, results);
      }
      BilinguaXLogger.info('collect', 'YouTube body candidates collected: ${results.length}');
      return results;
    }

    // General web pages: restrict strictly to main body containers.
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

    final text = readCleanText(element);
    final langHint = (element.getAttribute('lang') ??
            element.closest('[lang]')?.getAttribute('lang') ??
            '')
        .trim()
        .toLowerCase();
    final wordCount = countTranslatableUnits(text, langHint: langHint);
    if (text.isEmpty || wordCount == 0) {
      return const FilterVerdict(shouldTranslate: false, wordCount: 0, reason: 'No translatable text');
    }

    if (isAlreadyTargetLanguage(text, config.targetLanguage, langHint: langHint)) {
      return FilterVerdict(
        shouldTranslate: false,
        wordCount: wordCount,
        reason: 'Already ${config.targetLanguage.label}',
      );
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
      // X posts/comments (quoted tweets) and live captions can live inside clickable wrappers.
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

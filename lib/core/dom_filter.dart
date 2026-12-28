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
    'OPTION',
    'INPUT',
    'TEXTAREA',
    'LABEL',
    'FORM',
    'LEGEND',
    'SUMMARY',
    'DIALOG',
    'CITE',
    'CODE',
    'PRE',
    'SCRIPT',
    'STYLE',
    'NOSCRIPT',
    'TEMPLATE',
    'SVG',
    'PATH',
    'MATH',
    'KBD',
    'G-MENU',
    'G-POPUP',
    'G-SNACKBAR',
    'G-DIALOG',
  };

  static const String _nonContentSelector =
      'script, style, noscript, template, svg, math, [hidden], [aria-hidden="true"]';

  static const String _nonContentAncestorSelector =
      'script, style, noscript, template, svg, math, pre, code, [hidden]';

  static const String _uiContainerSelector =
      'nav, header, footer, aside, button, form, cite, [role="button"], '
      '[role="navigation"], [role="tab"], [role="menuitem"], [role="menu"], '
      '[role="dialog"], [role="listbox"], [role="combobox"], [role="option"], '
      '[role="search"], [role="alert"], [role="status"], [role="tooltip"], '
      '[role="toolbar"], [contenteditable="true"], [aria-hidden="true"], '
      'g-menu, g-popup, g-snackbar, g-dialog';

  static const String _mainContainerSelector =
      'main, article, [role="main"], .post-content, .article-body, .entry-content';

  static const List<String> _googleSearchSelectors = [
    '#search h3',
    '#search .VwiC3b',
    '#search .hgKElc',
    '#search .LGOjhe',
    '#search .ILfuVd',
    '#search [data-attrid="wa:/description"]',
    '#search .wDYxhc p',
    '#search .wDYxhc li',
    '#rso .IsZvec',
    '#search [data-sncf]',
    '[data-container-id="main-col"] .n6owBd',
    '[data-container-id="main-col"][data-sfc-root="c"] li',
    '[data-container-id="main-col"][data-sfc-root="c"] p',
    '[data-container-id="main-col"][data-sfc-root="c"] [role="heading"]',
  ];

  static const String _googleSearchExcludedAncestor =
      '#botstuff, #footcnt, #top_nav, #hdtb, #appbar, g-menu, g-popup, '
      'g-snackbar, g-dialog, [role="dialog"], [role="menu"], '
      '[data-xid="aim-bottom-corroboration-container"], [data-sn-container], '
      '.SZ6t8c, .NyIrK, [data-crb-el]';

  static const String _googleAiNoiseSelector =
      'button, .WBgIic, .DHPVt, [data-suuid], [data-ignore-copy="true"], '
      'span.iMqumd, [data-rfsp][data-skip-highlighting], '
      '[data-skip-highlighting="true"], [style*="display:none"], '
      '[style*="display: none"]';

  static final RegExp _googleHostPattern = RegExp(
    r'(?:^|\.)google\.(?:com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$',
    caseSensitive: false,
  );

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
    '[data-testid="card.layoutLarge.detail"] div[dir="auto"]',
    '[data-testid="card.layoutSmall.detail"] div[dir="auto"]',
  ];

  static const List<String> _xArticleSelectors = [
    '[data-testid="twitterArticleReadView"] [data-testid="twitter-article-title"]',
    '[data-testid="twitterArticleRichTextView"] .public-DraftStyleDefault-block',
    '[data-testid="twitterArticleRichTextView"] [data-block="true"]',
    '[data-testid="twitterArticleReadView"] p',
    '[data-testid="twitterArticleReadView"] h1',
    '[data-testid="twitterArticleReadView"] h2',
    '[data-testid="twitterArticleReadView"] h3',
    '[data-testid="twitterArticleReadView"] blockquote',
    '[data-testid="twitterArticleReadView"] li',
  ];

  static const String _xArticleExcludedAncestor =
      'pre, [data-testid="markdown-code-block"], .longform-code-block, '
      '[class*="code-block"], [data-streamdown="code-block"], '
      'section.longform-atomic, figure, [data-testid="User-Name"], '
      '[data-testid="UserAvatar-Container"], [data-testid="videoPlayer"], '
      '[data-testid="videoComponent"], [role="group"], [role="button"], '
      '[role="tablist"], [role="menu"], [role="dialog"], '
      'nav, header, footer, aside, form, button, time';

  static const List<String> _xTrendingSelectors = [
    'h1.text-title4',
    'p.text-body.text-primary',
    '[data-testid="primaryColumn"] div.r-1blvdjr.r-1vr29t4[dir]',
    'main div.r-1blvdjr.r-1vr29t4[dir]',
    '[role="main"] div.r-1blvdjr.r-1vr29t4[dir]',
    '[data-testid="primaryColumn"] div.r-a023e6.r-rjixqe[dir]',
    'main div.r-a023e6.r-rjixqe[dir]',
    '[role="main"] div.r-a023e6.r-rjixqe[dir]',
    '[data-testid="primaryColumn"] h1',
    '[data-testid="primaryColumn"] h2',
    '[data-testid="primaryColumn"] p',
    'main h1',
    'main h2',
    'main p',
    '[role="main"] h1',
    '[role="main"] h2',
    '[role="main"] p',
    'h1[class*="text-title"]',
    'h2[class*="text-title"]',
    'div[class*="text-title"]',
    'p[class*="text-body"]',
    'div[class*="text-body"]',
  ];

  static const String _xTrendingExcludedAncestor =
      'nav, header, footer, aside, button, form, time, a, '
      '[role="tablist"], [role="tab"], [role="button"], [role="link"], '
      '[role="menu"], [role="dialog"], [role="navigation"], [role="search"], '
      '[role="alert"], [role="status"], '
      '[data-testid="sidebarColumn"], [data-testid="TopNavBar"], '
      '[data-testid="trend"], [data-testid="User-Name"], '
      '[data-testid="UserAvatar-Container"], [data-testid="UserCell"], '
      '[data-testid="UserDescription"], [data-testid="card.wrapper"], '
      'article[data-testid="tweet"], [data-testid="tweet"], '
      '[data-testid="tweetText"], [data-testid="twitterArticleReadView"]';

  static const List<String> _xGrokSelectors = [
    'div.wrap-break-word p',
    'div.wrap-break-word li[data-streamdown="list-item"]',
    'div.wrap-break-word [data-streamdown^="heading-"]',
    'div.wrap-break-word blockquote',
    'li[data-streamdown="list-item"]',
    '[data-streamdown^="heading-"]',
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
  static final RegExp _letterPattern = RegExp(r'\p{L}', unicode: true);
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

  static bool isXGrokPath(String pathname) {
    final path = pathname.toLowerCase();
    return path == '/i/grok' || path.startsWith('/i/grok/');
  }

  static bool isGoogleSearchPage(String hostname, String pathname) {
    final host = hostname.toLowerCase();
    final path = pathname.toLowerCase();
    return _googleHostPattern.hasMatch(host) &&
        (path == '/search' || path.startsWith('/search/'));
  }

  static final RegExp _gitHubRepoRootPattern = RegExp(r'^/[^/]+/[^/]+/?$');
  static final RegExp _gitHubTreePattern = RegExp(r'^/[^/]+/[^/]+/tree(?:/|$)');

  static const String _gitHubReadmeContainerSelector =
      'article.markdown-body, #readme .markdown-body, [data-testid="readme"] .markdown-body';

  static const String _gitHubFileTreeAncestorSelector =
      'tr.react-directory-row, .react-directory-row, '
      'table[aria-labelledby="folders-and-files"], '
      '#repos-file-tree, [data-testid="repos-file-tree"], [role="tree"]';

  static bool isGitHubRepoTreePage(
    String hostname,
    String pathname,
    web.Document document,
  ) {
    final host = hostname.toLowerCase();
    if (host != 'github.com' && host != 'www.github.com') return false;
    final path = pathname.toLowerCase();
    if (_gitHubTreePattern.hasMatch(path)) return true;
    if (_gitHubRepoRootPattern.hasMatch(path) &&
        document.querySelector('tr.react-directory-row, #readme, article.markdown-body') !=
            null) {
      return true;
    }
    return document.querySelector('tr.react-directory-row') != null;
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

  /// Reads element text while omitting `<script>`, `<style>`, `<noscript>`,
  /// `<template>`, `<svg>`, hidden nodes, inline `<button>` labels (e.g. X "Show more"),
  /// Grok citation pill links (`a[role="button"]`, `a[data-base-ui-click-trigger]`),
  /// and Google AI Overview / AI Mode highlight markers and citation pills
  /// so code and UI badges are never sent to translation APIs.
  static String readCleanText(web.Element element) {
    final stripNonContent = element.querySelector(_nonContentSelector) != null;
    final stripButtons = isXPostNode(element) && element.querySelector('button') != null;
    final stripGrokNoise = isXGrokContentNode(element) &&
        element.querySelector('button, a[role="button"], a[data-base-ui-click-trigger], [hidden]') !=
            null;
    final stripGoogleAiNoise =
        isGoogleAiContentNode(element) && element.querySelector(_googleAiNoiseSelector) != null;
    if (!stripNonContent && !stripButtons && !stripGrokNoise && !stripGoogleAiNoise) {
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
          final tag = child.tagName.toUpperCase();
          if (stripNonContent &&
              (tag == 'SCRIPT' ||
                  tag == 'STYLE' ||
                  tag == 'NOSCRIPT' ||
                  tag == 'TEMPLATE' ||
                  tag == 'SVG' ||
                  tag == 'MATH' ||
                  child.hasAttribute('hidden') ||
                  child.getAttribute('aria-hidden') == 'true')) {
            continue;
          }
          if ((stripButtons || stripGrokNoise) && tag == 'BUTTON') continue;
          if (stripGrokNoise &&
              (child.hasAttribute('hidden') ||
                  child.matches('a[role="button"], a[data-base-ui-click-trigger]'))) {
            continue;
          }
          if (stripGoogleAiNoise &&
              (tag == 'BUTTON' ||
                  child.matches(_googleAiNoiseSelector) ||
                  (child is web.HTMLElement && child.style.display == 'none'))) {
            continue;
          }
          walk(child);
        }
      }
    }
    walk(element);
    final result = buf.toString().trim();
    return stripGoogleAiNoise ? result.replaceAll(RegExp(r'\s+'), ' ') : result;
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
  /// Japanese text (significant Kana or `lang="ja"` with Kana) and Korean
  /// text (significant Hangul or `lang="ko"` with Hangul) are NOT treated as Chinese.
  /// Handles Chinese X posts containing emojis, punctuation, English terms,
  /// stray Korean/Japanese mentions (e.g. `#조희대`, `の`), or mis-tagged `lang`.
  static bool isAlreadyChinese(String rawText, {String langHint = ''}) {
    final lang = langHint.toLowerCase();
    final cleaned = _cleanForCounting(rawText).replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return false;

    final hanCount = _hanPattern.allMatches(cleaned).length;
    if (hanCount == 0) return false;

    final kanaCount = _kanaPattern.allMatches(cleaned).length;
    final hangulCount = _hangulPattern.allMatches(cleaned).length;

    // Only honor ja/ko lang hints when the text actually contains Kana/Hangul,
    // because X occasionally mis-tags pure Chinese posts as ja or ko.
    if (lang.startsWith('ja') && kanaCount > 0) return false;
    if (lang.startsWith('ko') && hangulCount > 0) return false;

    // Reject texts that are genuinely Japanese or Korean (not merely Chinese
    // quoting a stray name, particle, or hashtag).
    if (kanaCount >= 2 && kanaCount / (kanaCount + hanCount) >= 0.12) {
      return false;
    }
    if (hangulCount >= 2 && hangulCount / (hangulCount + hanCount) >= 0.15) {
      return false;
    }

    // Honor explicit zh lang hint when Han text is present and the text is not
    // Kana/Hangul-dominant (while still allowing all-English paragraphs in
    // mixed multi-paragraph posts to be translated).
    if (lang.startsWith('zh') && hanCount >= 2) {
      return true;
    }

    // Measure Han share against actual Unicode letters so emojis, ZWJ
    // sequences, and punctuation cannot artificially lower the ratio.
    final letterCount = _letterPattern.allMatches(cleaned).length;
    if (letterCount == 0) return false;
    return hanCount / letterCount >= 0.25;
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

  static bool isXGrokContentNode(web.Element element) {
    return element.matches('li[data-streamdown="list-item"]') ||
        element.matches('[data-streamdown^="heading-"]') ||
        element.closest('div.wrap-break-word') != null;
  }

  static bool isGoogleAiContentNode(web.Element element) {
    return element.closest('[data-container-id="main-col"][data-sfc-root="c"]') != null;
  }

  static bool _isInsideEmbeddedXArticleWidget(web.Element element) {
    final articleView = element.closest('[data-testid="twitterArticleReadView"]');
    if (articleView == null) return false;
    final embedded = element.closest(
      '[data-testid="tweet"], [data-testid="simpleTweet"], '
      '[data-testid="quoteTweet"], [data-testid="tweetText"], '
      '[data-testid="card.wrapper"]',
    );
    if (embedded == null) return false;
    return !embedded.isSameNode(articleView) && articleView.contains(embedded);
  }

  static bool _shouldSkipXPostCandidate(web.Element element) {
    return element.closest('[data-testid="twitterArticleReadView"]') != null;
  }

  static bool _shouldSkipXArticleCandidate(
    web.Element element,
    List<web.Element> existing,
  ) {
    if (element.closest(_xArticleExcludedAncestor) != null) return true;
    if (element.closest(_nonContentAncestorSelector) != null) return true;
    if (_isInsideEmbeddedXArticleWidget(element)) return true;
    if (_isVisiblyHidden(element)) return true;
    final tag = element.tagName.toUpperCase();
    if (tag == 'SECTION' ||
        tag == 'FIGURE' ||
        element.classList.contains('longform-atomic')) {
      return true;
    }
    if (element.querySelector(
          'pre, [data-testid="markdown-code-block"], .longform-code-block, '
          '[data-testid="simpleTweet"], [data-testid="quoteTweet"], '
          'article[data-testid="tweet"]',
        ) !=
        null) {
      return true;
    }
    if (_hasAncestorIn(existing, element) || _hasDescendantIn(existing, element)) {
      return true;
    }
    return false;
  }

  static bool _shouldSkipXTrendingCandidate(
    web.Element element,
    List<web.Element> existing,
  ) {
    if (element.closest(_xTrendingExcludedAncestor) != null) return true;
    if (element.closest(_nonContentAncestorSelector) != null) return true;
    if (_isVisiblyHidden(element)) return true;
    // Skip timestamp ("Last updated ... ago") and small caption/disclaimer rows (e.g. Grok summary notice).
    if (element.querySelector('time') != null) return true;
    if (element.classList.contains('r-n6v787')) return true;
    if (element.tagName.toUpperCase() == 'DIV') {
      if (element.querySelector('p, h1, h2, h3, div, ul, ol, article, section') != null) {
        return true;
      }
    } else if (element.querySelector('p, h1, h2, h3, ul, ol, article, section') != null) {
      return true;
    }
    if (_hasAncestorIn(existing, element) || _hasDescendantIn(existing, element)) {
      return true;
    }
    return false;
  }

  static bool _isXTrendingTitleNode(web.Element element) {
    final doc = element.ownerDocument;
    if (doc == null) return false;
    final path = doc.location?.pathname ?? '';
    if (!isXTrendingPath(path)) return false;
    if (element.closest(_xTrendingExcludedAncestor) != null) return false;
    final tag = element.tagName.toUpperCase();
    if (tag == 'H1') return true;
    if (element.matches('div.r-1blvdjr.r-1vr29t4[dir]')) return true;
    return element.matches('[class*="text-title"]') &&
        element.querySelector('p, h1, h2, h3, div, ul, ol, article, section') == null;
  }

  static bool _shouldSkipXGrokCandidate(web.Element element) {
    if (element.closest('[data-streamdown="code-block"]') != null) {
      return true;
    }
    if (element.tagName.toUpperCase() == 'P' &&
        element.closest('li[data-streamdown="list-item"]') != null) {
      return true;
    }
    return false;
  }

  static List<web.Element> queryCandidates(
    web.Document document,
    TargetSite site,
    BilinguaXConfig config,
  ) {
    final results = <web.Element>[];

    if (site == TargetSite.x) {
      final pathname = document.location?.pathname ?? '';
      if (isXNotificationsPath(pathname)) {
        BilinguaXLogger.info('collect', 'X notifications page excluded; returning 0 candidates.');
        return results;
      }
      for (final selector in _xPostSelectors) {
        _collect(document, selector, results, skip: _shouldSkipXPostCandidate);
      }
      for (final selector in _xArticleSelectors) {
        _collect(
          document,
          selector,
          results,
          skip: (el) => _shouldSkipXArticleCandidate(el, results),
        );
      }
      if (isXTrendingPath(pathname)) {
        for (final selector in _xTrendingSelectors) {
          _collect(
            document,
            selector,
            results,
            skip: (el) => _shouldSkipXTrendingCandidate(el, results),
          );
        }
      }
      if (isXGrokPath(pathname)) {
        for (final selector in _xGrokSelectors) {
          _collect(document, selector, results, skip: _shouldSkipXGrokCandidate);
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

    // Google Search: target only result titles, snippets, and rich answers.
    final hostname = document.location?.hostname ?? '';
    final pathname = document.location?.pathname ?? '';
    if (isGoogleSearchPage(hostname, pathname)) {
      for (final selector in _googleSearchSelectors) {
        _collect(
          document,
          selector,
          results,
          skip: (el) =>
              el.closest(_googleSearchExcludedAncestor) != null ||
              el.closest(_nonContentAncestorSelector) != null ||
              el.closest(_uiContainerSelector) != null ||
              _isVisiblyHidden(el) ||
              (el.matches('[data-sncf]') &&
                  el.querySelector('.VwiC3b, h3, .hgKElc, .ILfuVd') != null) ||
              (el.matches('.IsZvec') && el.querySelector('.VwiC3b') != null) ||
              _hasAncestorIn(results, el) ||
              _hasDescendantIn(results, el),
        );
      }
      BilinguaXLogger.info(
        'collect',
        'Google Search total unique candidates collected: ${results.length}',
      );
      return results;
    }

    // GitHub repo root / tree pages: translate only README prose, never file tree or commits.
    if (isGitHubRepoTreePage(hostname, pathname, document)) {
      final readmes = document.querySelectorAll(_gitHubReadmeContainerSelector);
      for (var i = 0; i < readmes.length; i++) {
        final readme = readmes.item(i);
        if (readme is! web.Element) continue;
        final nodes = readme.querySelectorAll('p, blockquote, li, h1, h2, h3, h4');
        for (var j = 0; j < nodes.length; j++) {
          final el = nodes.item(j);
          if (el is! web.Element) continue;
          if (el.closest(_nonContentAncestorSelector) != null ||
              el.closest(_uiContainerSelector) != null ||
              el.closest('.highlight, .snippet-clipboard-content') != null ||
              _isVisiblyHidden(el)) {
            continue;
          }
          if (el.tagName.toUpperCase() == 'LI' &&
              el.querySelector('p, ul, ol, pre, blockquote') != null) {
            continue;
          }
          if (!_containsNode(results, el) &&
              !_hasAncestorIn(results, el) &&
              !_hasDescendantIn(results, el)) {
            results.add(el);
          }
        }
      }
      BilinguaXLogger.info(
        'collect',
        'GitHub README candidates collected: ${results.length} (file tree excluded)',
      );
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
        if (el is! web.Element) continue;
        if (el.closest(_nonContentAncestorSelector) != null ||
            el.closest(_uiContainerSelector) != null ||
            el.closest(_gitHubFileTreeAncestorSelector) != null ||
            _isVisiblyHidden(el)) {
          continue;
        }
        if ((el.tagName == 'DIV' || el.tagName == 'SPAN') &&
            el.querySelector(
                  'p, div, blockquote, ul, ol, h1, h2, h3, h4, h5, h6, '
                  'table, pre, code, script, style, noscript, template, form',
                ) !=
                null) {
          continue;
        }
        if (!_containsNode(results, el) && !_hasAncestorIn(results, el)) {
          results.add(el);
        }
      }
    }
    BilinguaXLogger.info('collect', 'General page total unique candidates collected: ${results.length}');

    return results;
  }

  static bool _isVisiblyHidden(web.Element element) {
    if (element.hasAttribute('hidden') || element.getAttribute('aria-hidden') == 'true') {
      return true;
    }
    web.Element? current = element;
    while (current != null) {
      if (current.hasAttribute('hidden') || current.getAttribute('aria-hidden') == 'true') {
        return true;
      }
      if (current is web.HTMLElement) {
        final style = web.window.getComputedStyle(current);
        if (style.display == 'none') return true;
        if (current.isSameNode(element) && style.visibility == 'hidden') return true;
      }
      current = current.parentElement;
    }
    return false;
  }

  static bool _hasAncestorIn(List<web.Element> list, web.Element candidate) {
    for (final existing in list) {
      if (!existing.isSameNode(candidate) && existing.contains(candidate)) {
        return true;
      }
    }
    return false;
  }

  static bool _hasDescendantIn(List<web.Element> list, web.Element candidate) {
    for (final existing in list) {
      if (!existing.isSameNode(candidate) && candidate.contains(existing)) {
        return true;
      }
    }
    return false;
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
    List<web.Element> out, {
    bool Function(web.Element element)? skip,
  }) {
    final list = document.querySelectorAll(selector);
    var added = 0;
    for (var i = 0; i < list.length; i++) {
      final node = list.item(i);
      if (node is web.Element &&
          (skip == null || !skip(node)) &&
          !_containsNode(out, node)) {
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

    if (element.closest(_nonContentAncestorSelector) != null) {
      return const FilterVerdict(
        shouldTranslate: false,
        wordCount: 0,
        reason: 'Excluded non-content element',
      );
    }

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

    final minRequiredWords =
        _isXTrendingTitleNode(element) && config.minWords > 2 ? 2 : config.minWords;
    if (!(subtitle && config.allowShortSubtitles) && wordCount < minRequiredWords) {
      return FilterVerdict(
        shouldTranslate: false,
        wordCount: wordCount,
        reason: 'Below minWords ($minRequiredWords)',
      );
    }

    return FilterVerdict(
      shouldTranslate: true,
      wordCount: wordCount,
      reason: 'Ready for bilingual append',
    );
  }
}

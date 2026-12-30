import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../models/bilinguax_config.dart';
import 'chrome_api.dart';
import 'logger.dart';
import 'text_analyzer.dart';

export 'text_analyzer.dart' show TargetSite;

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

  static final RegExp _gitHubRepoRootPattern = RegExp(r'^/[^/]+/[^/]+/?$');
  static final RegExp _gitHubTreePattern = RegExp(r'^/[^/]+/[^/]+/tree(?:/|$)');

  static const String _gitHubReadmeContainerSelector =
      'article.markdown-body, #readme .markdown-body, [data-testid="readme"] .markdown-body';

  static const String _gitHubFileTreeAncestorSelector =
      'tr.react-directory-row, .react-directory-row, '
      'table[aria-labelledby="folders-and-files"], '
      '#repos-file-tree, [data-testid="repos-file-tree"], [role="tree"]';

  // Delegated pure-Dart helpers from TextAnalyzer for backwards compatibility.
  static TargetSite detectSite(String hostname) => TextAnalyzer.detectSite(hostname);
  static bool isXTrendingPath(String pathname) => TextAnalyzer.isXTrendingPath(pathname);
  static bool isXNotificationsPath(String pathname) => TextAnalyzer.isXNotificationsPath(pathname);
  static bool isXGrokPath(String pathname) => TextAnalyzer.isXGrokPath(pathname);
  static bool isGoogleSearchPage(String hostname, String pathname) =>
      TextAnalyzer.isGoogleSearchPage(hostname, pathname);
  static bool isExcludedPage(String hostname, String pathname) =>
      TextAnalyzer.isExcludedPage(hostname, pathname);
  static List<String> splitParagraphs(String rawText) => TextAnalyzer.splitParagraphs(rawText);
  static bool isLinkOnlyParagraph(String rawText) => TextAnalyzer.isLinkOnlyParagraph(rawText);
  static int countTranslatableUnits(String rawText, {String langHint = ''}) =>
      TextAnalyzer.countTranslatableUnits(rawText, langHint: langHint);
  static bool isAlreadyChinese(String rawText, {String langHint = ''}) =>
      TextAnalyzer.isAlreadyChinese(rawText, langHint: langHint);
  static bool isAlreadyTargetLanguage(
    String rawText,
    TargetLanguage target, {
    String langHint = '',
  }) =>
      TextAnalyzer.isAlreadyTargetLanguage(rawText, target, langHint: langHint);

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

  /// Reads element text while omitting `<script>`, `<style>`, `<noscript>`,
  /// `<template>`, `<svg>`, hidden nodes, inline `<button>` labels (e.g. X "Show more"),
  /// Grok citation pill links, and Google AI Overview highlight markers/citation pills.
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
                  (child.isA<web.HTMLElement>() && (child as web.HTMLElement).style.display == 'none'))) {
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

  static bool _shouldSkipXPostCandidate(web.Element element, JsSet seen) {
    if (element.classList.contains(translationClass) ||
        element.closest('.$translationClass') != null) {
      return true;
    }
    if (element.closest('[data-testid="twitterArticleReadView"]') != null) {
      return true;
    }
    if (element.getAttribute(processedAttr) != 'true' && _isVisiblyHidden(element)) {
      return true;
    }
    if (_hasAncestorInSet(seen, element)) {
      return true;
    }
    return false;
  }

  static bool _shouldSkipXArticleCandidate(
    web.Element element,
    List<web.Element> existing,
    JsSet seen,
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
    if (_hasAncestorInSet(seen, element) || _hasDescendantIn(existing, element)) {
      return true;
    }
    return false;
  }

  static bool _shouldSkipXTrendingCandidate(
    web.Element element,
    List<web.Element> existing,
    JsSet seen,
  ) {
    if (element.closest(_xTrendingExcludedAncestor) != null) return true;
    if (element.closest(_nonContentAncestorSelector) != null) return true;
    if (_isVisiblyHidden(element)) return true;
    if (element.querySelector('time') != null) return true;
    if (element.classList.contains('r-n6v787')) return true;
    if (element.tagName.toUpperCase() == 'DIV') {
      if (element.querySelector('p, h1, h2, h3, div, ul, ol, article, section') != null) {
        return true;
      }
    } else if (element.querySelector('p, h1, h2, h3, ul, ol, article, section') != null) {
      return true;
    }
    if (_hasAncestorInSet(seen, element) || _hasDescendantIn(existing, element)) {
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
    final seen = JsSet();

    if (site == TargetSite.x) {
      final pathname = document.location?.pathname ?? '';
      if (isXNotificationsPath(pathname)) {
        BilinguaXLogger.info('collect', 'X notifications page excluded; returning 0 candidates.');
        return results;
      }
      for (final selector in _xPostSelectors) {
        _collect(
          document,
          selector,
          results,
          seen,
          skip: (el) => _shouldSkipXPostCandidate(el, seen),
        );
      }
      for (final selector in _xArticleSelectors) {
        _collect(
          document,
          selector,
          results,
          seen,
          skip: (el) => _shouldSkipXArticleCandidate(el, results, seen),
        );
      }
      if (isXTrendingPath(pathname)) {
        for (final selector in _xTrendingSelectors) {
          _collect(
            document,
            selector,
            results,
            seen,
            skip: (el) => _shouldSkipXTrendingCandidate(el, results, seen),
          );
        }
      }
      if (isXGrokPath(pathname)) {
        for (final selector in _xGrokSelectors) {
          _collect(
            document,
            selector,
            results,
            seen,
            skip: _shouldSkipXGrokCandidate,
          );
        }
      }
      for (final selector in _xSubtitleSelectors) {
        _collect(document, selector, results, seen);
      }

      if (results.isEmpty) {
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
      for (final selector in _youtubeBodySelectors) {
        _collect(document, selector, results, seen);
      }
      BilinguaXLogger.info('collect', 'YouTube body candidates collected: ${results.length}');
      return results;
    }

    final hostname = document.location?.hostname ?? '';
    final pathname = document.location?.pathname ?? '';
    if (isGoogleSearchPage(hostname, pathname)) {
      for (final selector in _googleSearchSelectors) {
        _collect(
          document,
          selector,
          results,
          seen,
          skip: (el) =>
              el.closest(_googleSearchExcludedAncestor) != null ||
              el.closest(_nonContentAncestorSelector) != null ||
              el.closest(_uiContainerSelector) != null ||
              _isVisiblyHidden(el) ||
              (el.matches('[data-sncf]') &&
                  el.querySelector('.VwiC3b, h3, .hgKElc, .ILfuVd') != null) ||
              (el.matches('.IsZvec') && el.querySelector('.VwiC3b') != null) ||
              _hasAncestorInSet(seen, el) ||
              _hasDescendantIn(results, el),
        );
      }
      BilinguaXLogger.info(
        'collect',
        'Google Search total unique candidates collected: ${results.length}',
      );
      return results;
    }

    if (isGitHubRepoTreePage(hostname, pathname, document)) {
      final readmes = document.querySelectorAll(_gitHubReadmeContainerSelector);
      for (var i = 0; i < readmes.length; i++) {
        final readme = readmes.item(i);
        if (readme is! web.Element) continue;
        final nodes = readme.querySelectorAll('p, blockquote, li, h1, h2, h3, h4');
        for (var j = 0; j < nodes.length; j++) {
          final el = nodes.item(j);
          if (el is! web.Element) continue;
          if (seen.has(el)) continue;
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
          if (!_hasAncestorInSet(seen, el) && !_hasDescendantIn(results, el)) {
            seen.add(el);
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
        if (seen.has(el)) continue;
        if (el.classList.contains(translationClass) ||
            el.closest('.$translationClass') != null) {
          continue;
        }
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
        if (!_hasAncestorInSet(seen, el)) {
          seen.add(el);
          results.add(el);
        }
      }
    }
    BilinguaXLogger.info(
      'collect',
      'General page total unique candidates collected: ${results.length}',
    );

    return results;
  }

  /// Fast visibility check that avoids O(depth) `getComputedStyle` ancestor walks:
  /// checks hidden attributes, layout boxes (`getClientRects`), screen-reader-only
  /// (`sr-only` / 1x1 clipped) boxes, and computed visibility/clipping on the target.
  static bool _isVisiblyHidden(web.Element element) {
    if (element.hasAttribute('hidden') || element.getAttribute('aria-hidden') == 'true') {
      return true;
    }
    if (element.closest('[hidden], [aria-hidden="true"]') != null) {
      return true;
    }
    if (element is web.HTMLElement) {
      if (element.style.display == 'none' || element.style.visibility == 'hidden') {
        return true;
      }
      // Elements inside any `display: none` ancestor produce 0 client rects.
      if (element.getClientRects().length == 0) {
        return true;
      }
      // Skip 1x1 / 0x0 screen-reader-only elements (e.g. X's sr-only <h1> inside
      // <section role="region"> on /i/trending pages).
      final rect = element.getBoundingClientRect();
      if (rect.width <= 2.0 && rect.height <= 2.0) {
        return true;
      }
      final style = web.window.getComputedStyle(element);
      if (style.display == 'none' ||
          style.visibility == 'hidden' ||
          style.opacity == '0') {
        return true;
      }
      final clip = style.clip.replaceAll(' ', '');
      if (clip == 'rect(0px,0px,0px,0px)' || clip == 'rect(1px,1px,1px,1px)') {
        return true;
      }
      final clipPath = style.clipPath.replaceAll(' ', '');
      if (clipPath.contains('inset(50%)') || clipPath.contains('inset(100%)')) {
        return true;
      }
    }
    return false;
  }

  /// O(depth) ancestor membership check using native JS `Set`.
  static bool _hasAncestorInSet(JsSet seen, web.Element candidate) {
    var parent = candidate.parentElement;
    while (parent != null) {
      if (seen.has(parent)) return true;
      parent = parent.parentElement;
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

  static void _collect(
    web.Document document,
    String selector,
    List<web.Element> out,
    JsSet seen, {
    bool Function(web.Element element)? skip,
  }) {
    final list = document.querySelectorAll(selector);
    var added = 0;
    for (var i = 0; i < list.length; i++) {
      final node = list.item(i);
      if (node is web.Element &&
          !seen.has(node) &&
          (skip == null || !skip(node))) {
        seen.add(node);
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

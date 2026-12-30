import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import '../models/bilinguax_config.dart';
import 'dom_filter.dart';

/// Captures the exact visual anchor of a visible paragraph inside a tall
/// multi-paragraph post before interleaved rendering replaces it.
class InterleavedParagraphAnchor {
  const InterleavedParagraphAnchor({
    required this.source,
    required this.paragraphIndex,
    required this.topBefore,
  });

  final web.Element source;
  final int paragraphIndex;
  final double topBefore;
}

/// Renders, resets, and clears bilingual translation nodes in the DOM.
class TranslationRenderer {
  TranslationRenderer._();

  static const String hiddenOrigAttr = 'data-bilinguax-hidden-orig';
  static const String hiddenOrigClass = 'bilinguax-hidden-orig';
  static const String prevDisplayAttr = 'data-bilinguax-prev-display';
  static const String prevAriaHiddenAttr = 'data-bilinguax-prev-aria-hidden';
  static const String origSigAttr = 'data-bilinguax-orig-sig';

  static final RegExp _interleavedBreakPattern = RegExp(r'\n[ \t\u00a0]*\n+');
  static final RegExp _leadingWsPattern = RegExp(r'^\s+');
  static final RegExp _trailingWsPattern = RegExp(r'\s+$');

  /// Measures which paragraph inside a tall multi-paragraph [source] element is
  /// currently at the top of the user's visible reading zone (`>= visibleTop`).
  /// Returns `null` if [source] has fewer than 2 paragraphs or cannot be measured.
  static InterleavedParagraphAnchor? captureVisibleParagraphAnchor(
    web.Element source,
    List<String> origParagraphs, {
    required double visibleTop,
    required double viewportHeight,
  }) {
    if (origParagraphs.length < 2 || !source.isConnected) return null;
    try {
      final textNodes = <web.Node>[];
      void collectText(web.Node node) {
        final children = node.childNodes;
        for (var i = 0; i < children.length; i++) {
          final child = children.item(i);
          if (child == null) continue;
          if (child.nodeType == web.Node.TEXT_NODE) {
            if ((child.textContent ?? '').isNotEmpty) {
              textNodes.add(child);
            }
          } else if (child.nodeType == web.Node.ELEMENT_NODE && child is web.Element) {
            final tag = child.tagName.toUpperCase();
            if (tag == 'BUTTON' || tag == 'SCRIPT' || tag == 'STYLE') continue;
            collectText(child);
          }
        }
      }

      collectText(source);
      if (textNodes.isEmpty) return null;

      var nodeCursor = 0;
      var offsetCursor = 0;
      InterleavedParagraphAnchor? firstVisible;
      InterleavedParagraphAnchor? lastAbove;

      for (var p = 0; p < origParagraphs.length; p++) {
        final trimmed = origParagraphs[p].trim();
        if (trimmed.isEmpty) continue;
        final needle = trimmed.length > 14 ? trimmed.substring(0, 14) : trimmed;
        final shortNeedle = needle.length > 6 ? needle.substring(0, 6) : needle;

        web.Node? matchedNode;
        var matchedOffset = -1;

        for (var ni = nodeCursor; ni < textNodes.length; ni++) {
          final txt = textNodes[ni].textContent ?? '';
          final startAt = ni == nodeCursor ? offsetCursor : 0;
          if (startAt >= txt.length) continue;
          var idx = txt.indexOf(needle, startAt);
          if (idx < 0 && shortNeedle != needle) {
            idx = txt.indexOf(shortNeedle, startAt);
          }
          if (idx >= 0) {
            matchedNode = textNodes[ni];
            matchedOffset = idx;
            nodeCursor = ni;
            offsetCursor = idx + 1;
            break;
          }
        }

        if (matchedNode == null) continue;
        final range = web.document.createRange();
        final txtLen = (matchedNode.textContent ?? '').length;
        final endOffset = (matchedOffset + 1).clamp(0, txtLen);
        range.setStart(matchedNode, matchedOffset);
        range.setEnd(matchedNode, endOffset);
        final rect = range.getBoundingClientRect();
        if (rect.height <= 0 && rect.width <= 0) continue;

        final top = rect.top.toDouble();
        if (top >= visibleTop - 4.0 && top < viewportHeight) {
          firstVisible = InterleavedParagraphAnchor(
            source: source,
            paragraphIndex: p,
            topBefore: top,
          );
          break;
        }
        if (top < visibleTop - 4.0) {
          lastAbove = InterleavedParagraphAnchor(
            source: source,
            paragraphIndex: p,
            topBefore: top,
          );
        }
      }

      return firstVisible ?? lastAbove;
    } catch (_) {
      return null;
    }
  }

  /// Resolves the newly inserted `.bilinguax-orig-para` element matching a
  /// previously captured [InterleavedParagraphAnchor].
  static web.Element? resolveInterleavedParagraphAnchor(
    InterleavedParagraphAnchor anchor,
  ) {
    final container = anchor.source.nextElementSibling;
    if (container == null || !container.classList.contains(DomFilter.translationClass)) {
      return null;
    }
    return container.querySelector(
      '.bilinguax-orig-para[data-bilinguax-para-idx="${anchor.paragraphIndex}"]',
    );
  }

  /// Appends a single bilingual translation block directly beneath [source].
  static bool appendTranslation(
    web.Element source,
    String translatedText,
    BilinguaXConfig config,
  ) {
    if (!source.isConnected) return false;
    if (source.querySelector('.${DomFilter.translationClass}') != null) return false;
    if (source.nextElementSibling?.classList.contains(DomFilter.translationClass) == true) {
      return false;
    }

    final isSubtitle = DomFilter.isSubtitleNode(source);
    final node = web.document.createElement('div')
      ..className = DomFilter.translationClass
      ..textContent = translatedText;

    if (node is web.HTMLElement) {
      node.setAttribute('lang', config.targetLanguage.htmlLang);
      if (config.targetLanguage.isRtl) {
        node.setAttribute('dir', 'rtl');
      } else {
        node.removeAttribute('dir');
      }
      node.setAttribute('data-bilinguax-provider', config.provider.id);
      node.setAttribute('data-bilinguax-target', config.targetLanguage.id);
      node.style.opacity =
          isSubtitle ? '1' : config.translationOpacity.toStringAsFixed(2);
      node.style.fontSize = isSubtitle
          ? '${config.subtitleFontSize}px'
          : '${(config.translationFontScale * 100).round()}%';
      // Match [source]'s exact computed font-family for all target languages so
      // sibling translations never fall back to a different ancestor/body font
      // (e.g. X applies TwitterChirp directly on tweetText while body uses Times).
      if (!isSubtitle) {
        final sourceFont = web.window.getComputedStyle(source).fontFamily;
        if (sourceFont.isNotEmpty) {
          node.style.fontFamily = sourceFont;
        }
      }
    }

    if (isSubtitle) {
      node.classList.add('bilinguax-subtitle');
      source.parentElement?.appendChild(node);
    } else if (source.tagName.toUpperCase() == 'LI') {
      node.classList.add('bilinguax-list-item');
      source.appendChild(node);
    } else {
      source.insertAdjacentElement('afterend', node);
    }
    return true;
  }

  /// Renders a multi-paragraph X post with paragraph-by-paragraph interleaving,
  /// keeping the original DOM node intact (hidden) so React never throws and
  /// Show Origin restores it losslessly.
  static bool appendInterleavedTranslation(
    web.Element source,
    List<String> origParagraphs,
    List<String?> translatedParagraphs,
    BilinguaXConfig config, {
    void Function()? onShowMore,
  }) {
    if (!source.isConnected) return false;
    if (source.nextElementSibling?.classList.contains(DomFilter.translationClass) == true) {
      return false;
    }

    final sourceClasses = (source.getAttribute('class') ?? '').trim();
    final container = web.document.createElement('div')
      ..className = sourceClasses.isNotEmpty
          ? '$sourceClasses ${DomFilter.translationClass} bilinguax-interleaved'
          : '${DomFilter.translationClass} bilinguax-interleaved';
    if (container is! web.HTMLElement) return false;
    container.setAttribute(DomFilter.processedAttr, 'true');
    container.setAttribute('data-bilinguax-mode', 'interleaved');
    container.setAttribute('data-bilinguax-provider', config.provider.id);
    container.setAttribute('data-bilinguax-target', config.targetLanguage.id);

    final dirAttr = source.getAttribute('dir');
    if (dirAttr != null && dirAttr.isNotEmpty) {
      container.setAttribute('dir', dirAttr);
    }
    final sourceFont = web.window.getComputedStyle(source).fontFamily;
    if (sourceFont.isNotEmpty) {
      container.style.fontFamily = sourceFont;
    }
    final sourceLang = source.getAttribute('lang');

    final fragments = _splitSourceIntoParagraphFragments(source);
    final useFragments = fragments.length == origParagraphs.length;

    final opacityStr = config.translationOpacity.toStringAsFixed(2);
    final fontSizeStr = '${(config.translationFontScale * 100).round()}%';

    for (var i = 0; i < origParagraphs.length; i++) {
      final origDiv = web.document.createElement('div')
        ..className = 'bilinguax-orig-para';
      if (origDiv is web.HTMLElement) {
        origDiv.setAttribute('data-bilinguax-para-idx', '$i');
        if (sourceLang != null && sourceLang.isNotEmpty) {
          origDiv.setAttribute('lang', sourceLang);
        }
      }
      if (useFragments) {
        origDiv.appendChild(fragments[i]);
      } else {
        origDiv.textContent = origParagraphs[i];
      }
      container.appendChild(origDiv);

      final translated = i < translatedParagraphs.length ? translatedParagraphs[i] : null;
      if (translated != null && translated.isNotEmpty) {
        final translatedDiv = web.document.createElement('div')
          ..className = 'bilinguax-para-zh'
          ..textContent = translated;
        if (translatedDiv is web.HTMLElement) {
          translatedDiv.setAttribute('lang', config.targetLanguage.htmlLang);
          if (config.targetLanguage.isRtl) {
            translatedDiv.setAttribute('dir', 'rtl');
          } else {
            translatedDiv.removeAttribute('dir');
          }
          translatedDiv.style.opacity = opacityStr;
          translatedDiv.style.fontSize = fontSizeStr;
        }
        container.appendChild(translatedDiv);
      }
    }

    if (useFragments) {
      _proxyClonedButtons(source, container, onShowMore: onShowMore);
    }

    // Insert replacement container BEFORE hiding the source node so the parent
    // never briefly collapses to zero height during the layout pass.
    // When the parent is positioned (always true on X's React Native Web Views),
    // hide [source] out-of-flow with `.bilinguax-hidden-orig` instead of
    // `display: none` so X's ResizeObserver text-overflow check (`scrollHeight >
    // offsetHeight`) keeps reporting real overflow and does not unmount "Show more".
    source.insertAdjacentElement('afterend', container);
    if (source is web.HTMLElement) {
      source.setAttribute(hiddenOrigAttr, 'true');
      final parent = source.parentElement;
      final parentPos =
          parent != null ? web.window.getComputedStyle(parent).position : 'static';
      if (parentPos.isNotEmpty && parentPos != 'static') {
        final prevAria = source.getAttribute('aria-hidden');
        if (prevAria != null) {
          source.setAttribute(prevAriaHiddenAttr, prevAria);
        }
        source.setAttribute('aria-hidden', 'true');
        source.classList.add(hiddenOrigClass);
      } else {
        source.setAttribute(prevDisplayAttr, source.style.display);
        source.style.display = 'none';
      }
    }
    return true;
  }

  static void _restoreHiddenSource(web.HTMLElement el) {
    if (el.classList.contains(hiddenOrigClass)) {
      el.classList.remove(hiddenOrigClass);
      if (el.hasAttribute(prevAriaHiddenAttr)) {
        el.setAttribute('aria-hidden', el.getAttribute(prevAriaHiddenAttr)!);
        el.removeAttribute(prevAriaHiddenAttr);
      } else {
        el.removeAttribute('aria-hidden');
      }
    }
    if (el.hasAttribute(prevDisplayAttr)) {
      el.style.display = el.getAttribute(prevDisplayAttr) ?? '';
      el.removeAttribute(prevDisplayAttr);
    }
    el.removeAttribute(hiddenOrigAttr);
  }

  /// Restores a single translated element back to its original untouched DOM state.
  static void resetElementTranslation(web.Element source) {
    final next = source.nextElementSibling;
    if (next != null && next.classList.contains(DomFilter.translationClass)) {
      next.remove();
    }
    final nested = source.querySelector('.${DomFilter.translationClass}');
    if (nested != null) {
      nested.remove();
    }
    if (source is web.HTMLElement && source.getAttribute(hiddenOrigAttr) == 'true') {
      _restoreHiddenSource(source);
    }
    source.removeAttribute(DomFilter.processedAttr);
    source.removeAttribute(origSigAttr);
  }

  static void unlockElement(web.Element source) {
    source.removeAttribute(DomFilter.processedAttr);
    source.removeAttribute(origSigAttr);
  }

  static int countInjectedNodes(web.Document document) {
    return document.querySelectorAll('.${DomFilter.translationClass}').length;
  }

  /// Removes all injected translation nodes and restores hidden original nodes.
  static int clearInjectedNodes(web.Document document) {
    final hidden = document.querySelectorAll('[$hiddenOrigAttr]');
    for (var i = 0; i < hidden.length; i++) {
      final el = hidden.item(i);
      if (el is web.HTMLElement) {
        _restoreHiddenSource(el);
      }
    }

    final injected = document.querySelectorAll('.${DomFilter.translationClass}');
    final clearedCount = injected.length;
    for (var i = injected.length - 1; i >= 0; i--) {
      injected.item(i)?.parentNode?.removeChild(injected.item(i)!);
    }
    final processed = document.querySelectorAll('[${DomFilter.processedAttr}]');
    for (var i = 0; i < processed.length; i++) {
      final el = processed.item(i);
      if (el is web.Element) {
        el.removeAttribute(DomFilter.processedAttr);
        el.removeAttribute(origSigAttr);
      }
    }
    return clearedCount;
  }

  static bool _fragmentHasContent(web.DocumentFragment frag) {
    final children = frag.childNodes;
    for (var i = 0; i < children.length; i++) {
      final child = children.item(i);
      if (child == null) continue;
      if (child.nodeType == web.Node.ELEMENT_NODE) return true;
      if (child.nodeType == web.Node.TEXT_NODE &&
          (child.textContent ?? '').trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  static void _trimFragmentEdgeWhitespace(web.DocumentFragment frag) {
    while (frag.firstChild != null) {
      final first = frag.firstChild!;
      if (first.nodeType != web.Node.TEXT_NODE) break;
      final trimmedLeft = (first.textContent ?? '').replaceFirst(_leadingWsPattern, '');
      if (trimmedLeft.isEmpty) {
        frag.removeChild(first);
      } else {
        first.textContent = trimmedLeft;
        break;
      }
    }
    while (frag.lastChild != null) {
      final last = frag.lastChild!;
      if (last.nodeType != web.Node.TEXT_NODE) break;
      final trimmedRight = (last.textContent ?? '').replaceFirst(_trailingWsPattern, '');
      if (trimmedRight.isEmpty) {
        frag.removeChild(last);
      } else {
        last.textContent = trimmedRight;
        break;
      }
    }
  }

  static List<web.DocumentFragment> _splitSourceIntoParagraphFragments(web.Element source) {
    final buckets = <web.DocumentFragment>[];
    var current = web.document.createDocumentFragment();
    var prevWasBr = false;

    void flush() {
      if (_fragmentHasContent(current)) {
        _trimFragmentEdgeWhitespace(current);
        buckets.add(current);
        current = web.document.createDocumentFragment();
      }
      prevWasBr = false;
    }

    void walk(web.Node node) {
      final children = node.childNodes;
      for (var i = 0; i < children.length; i++) {
        final child = children.item(i);
        if (child == null) continue;

        if (child.nodeType == web.Node.TEXT_NODE) {
          final raw = (child.textContent ?? '')
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n');
          final parts = raw.split(_interleavedBreakPattern);
          for (var p = 0; p < parts.length; p++) {
            if (p > 0) flush();
            if (parts[p].isNotEmpty) {
              current.appendChild(web.document.createTextNode(parts[p]));
              if (parts[p].trim().isNotEmpty) prevWasBr = false;
            }
          }
          continue;
        }

        if (child.nodeType == web.Node.ELEMENT_NODE && child is web.Element) {
          final tag = child.tagName.toUpperCase();
          if (tag == 'BR') {
            if (prevWasBr) {
              flush();
            } else {
              prevWasBr = true;
              current.appendChild(child.cloneNode(false));
            }
            continue;
          }
          final innerRaw = (child.textContent ?? '')
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n');
          if (tag == 'SPAN' && _interleavedBreakPattern.hasMatch(innerRaw)) {
            walk(child);
            continue;
          }
          prevWasBr = false;
          current.appendChild(child.cloneNode(true));
        }
      }
    }

    walk(source);
    flush();
    return buckets;
  }

  static void _proxyClonedButtons(
    web.Element source,
    web.Element container, {
    void Function()? onShowMore,
  }) {
    final origButtons = source.querySelectorAll('button');
    final clonedButtons = container.querySelectorAll('button');
    final count =
        origButtons.length < clonedButtons.length ? origButtons.length : clonedButtons.length;
    for (var i = 0; i < count; i++) {
      final orig = origButtons.item(i);
      final clone = clonedButtons.item(i);
      if (orig is! web.HTMLElement || clone is! web.HTMLElement) continue;
      clone.addEventListener(
        'click',
        ((web.Event event) {
          event.preventDefault();
          event.stopPropagation();
          resetElementTranslation(source);
          orig.click();
          if (onShowMore != null) {
            Timer(const Duration(milliseconds: 120), onShowMore);
          }
        }).toJS,
      );
    }
  }
}

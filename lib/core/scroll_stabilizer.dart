import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'dom_filter.dart';
import 'logger.dart';
import 'translation_renderer.dart';
import 'viewport_geometry.dart';

/// A single DOM mutation ready to be applied when safe for the viewport.
class PendingDomInjection {
  const PendingDomInjection({
    required this.element,
    required this.generation,
    required this.isSubtitle,
    required this.apply,
    this.paragraphs = const <String>[],
  });

  final web.Element element;
  final int generation;
  final bool isSubtitle;

  /// Original split paragraphs when this item renders in interleaved mode.
  final List<String> paragraphs;

  /// Performs the DOM write and returns true if a translation node was inserted.
  final bool Function() apply;
}

/// Prevents sudden scroll jumps on virtualized infinite feeds (especially X)
/// when bilingual translations are injected into the DOM.
///
/// Combines five defenses:
/// 1. **Sticky-header-aware viewport scanning**: skips posts behind X's sticky
///    top bar or scrolled above the viewport, while pre-translating 2.5 screens
///    (min 1600px) *below* the viewport so even enlarged-font / compact viewports
///    have upcoming posts ready with zero visual movement.
/// 2. **Pre-injection re-check**: if an element scrolled above the visible zone
///    while its network translation was in flight, its DOM write is skipped and
///    its processed lock is cleared (the translation stays cached).
/// 3. **Scroll-idle DOM batching**: while the user is actively scrolling,
///    strictly below-viewport translations inject immediately, while in-viewport
///    writes wait ~170ms for scroll momentum to settle before flushing in one batch.
/// 4. **Paragraph-aware anchor locking + temporary CSS anchor suppression**:
///    locks the user's current visible post — or, when reading halfway through a
///    tall multi-paragraph post on an enlarged font, locks the exact visible
///    paragraph inside it — and temporarily suppresses Chrome's `overflow-anchor`
///    during the write/stabilization window so Chrome doesn't fight compensation.
/// 5. **Input-aware X virtualizer stabilization**: watches X's async
///    `ResizeObserver` `translateY` reflows and programmatic virtualizer scroll
///    adjustments across the following 360ms without mistakenly cancelling on
///    X's own programmatic `scroll` events, while cancelling *immediately* on
///    any real user input (`wheel`, `touch`, `keydown`, `pointerdown`).
class ScrollStabilizer {
  ScrollStabilizer({
    required this.onScrollSettled,
    required this.getGeneration,
    this.scrollSettleDelay = const Duration(milliseconds: 170),
    this.virtualizerStabilizeMs = 360,
  });

  final void Function() onScrollSettled;
  final int Function() getGeneration;
  final Duration scrollSettleDelay;
  final int virtualizerStabilizeMs;

  bool _started = false;
  bool _isUserScrolling = false;
  bool _isScrollingDown = true;
  bool _isPointerDown = false;
  double _lastScrollY = 0.0;
  double _expectedProgrammaticScrollY = -1.0;
  int _ignoreScrollUntilMs = 0;
  int _lastUserInputMs = 0;

  Timer? _settleTimer;
  Timer? _stabilizeDeadlineTimer;
  web.MutationObserver? _stabilizeStyleObserver;
  int? _stabilizeRafId;
  int _stabilizeRunId = 0;
  bool _stabilizeActive = false;
  void Function()? _activeAnchorRecheck;

  bool _overflowAnchorSuppressed = false;
  String _prevDocOverflowAnchor = '';

  final List<PendingDomInjection> _pending = <PendingDomInjection>[];

  JSFunction? _scrollListener;
  JSFunction? _wheelListener;
  JSFunction? _touchStartListener;
  JSFunction? _touchMoveListener;
  JSFunction? _pointerDownListener;
  JSFunction? _pointerUpListener;
  JSFunction? _keyDownListener;

  bool get isUserScrolling => _isUserScrolling;
  bool get isScrollingDown => _isScrollingDown;
  int get pendingCount => _pending.length;

  void start() {
    if (_started) return;
    _started = true;
    _lastScrollY = web.window.scrollY.toDouble();

    final passive = web.AddEventListenerOptions(passive: true);

    _scrollListener = ((web.Event _event) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final currentY = web.window.scrollY.toDouble();

      // Ignore scroll events triggered directly by our own anchor compensation.
      if (nowMs <= _ignoreScrollUntilMs &&
          _expectedProgrammaticScrollY >= 0 &&
          (currentY - _expectedProgrammaticScrollY).abs() <= 4.0) {
        _lastScrollY = currentY;
        return;
      }

      // If we are inside an active post-injection stabilization window and no
      // real user input occurred recently, this scroll event came from X's
      // VirtualScroller or browser layout reflow — do NOT cancel stabilization;
      // snap the reading anchor straight back instead.
      final recentUserInput = _isPointerDown || (nowMs - _lastUserInputMs) <= 280;
      if (_stabilizeActive && !recentUserInput) {
        _lastScrollY = currentY;
        _activeAnchorRecheck?.call();
        return;
      }

      final dy = currentY - _lastScrollY;
      if (dy.abs() >= 1.0) {
        _isScrollingDown = dy > 0;
      }
      _lastScrollY = currentY;
      _cancelAnchorStabilization();
      _markUserScrolling();
    }).toJS;

    _wheelListener = ((web.Event _event) {
      _lastUserInputMs = DateTime.now().millisecondsSinceEpoch;
      _cancelAnchorStabilization();
      _markUserScrolling();
    }).toJS;

    _touchStartListener = ((web.Event _event) {
      _lastUserInputMs = DateTime.now().millisecondsSinceEpoch;
      _cancelAnchorStabilization();
    }).toJS;

    _touchMoveListener = ((web.Event _event) {
      _lastUserInputMs = DateTime.now().millisecondsSinceEpoch;
      _cancelAnchorStabilization();
      _markUserScrolling();
    }).toJS;

    _pointerDownListener = ((web.Event _event) {
      _isPointerDown = true;
      _lastUserInputMs = DateTime.now().millisecondsSinceEpoch;
      _cancelAnchorStabilization();
    }).toJS;

    _pointerUpListener = ((web.Event _event) {
      _isPointerDown = false;
    }).toJS;

    _keyDownListener = ((web.Event event) {
      final kb = event as web.KeyboardEvent;
      final key = kb.key;
      if (key == 'ArrowDown' ||
          key == 'ArrowUp' ||
          key == 'PageDown' ||
          key == 'PageUp' ||
          key == ' ' ||
          key == 'Home' ||
          key == 'End') {
        _lastUserInputMs = DateTime.now().millisecondsSinceEpoch;
        _cancelAnchorStabilization();
      }
    }).toJS;

    web.window.addEventListener('scroll', _scrollListener!, passive);
    web.window.addEventListener('wheel', _wheelListener!, passive);
    web.window.addEventListener('touchstart', _touchStartListener!, passive);
    web.window.addEventListener('touchmove', _touchMoveListener!, passive);
    web.window.addEventListener('pointerdown', _pointerDownListener!, passive);
    web.window.addEventListener('pointerup', _pointerUpListener!, passive);
    web.window.addEventListener('pointercancel', _pointerUpListener!, passive);
    web.window.addEventListener('keydown', _keyDownListener!, passive);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    _settleTimer?.cancel();
    _settleTimer = null;
    _cancelAnchorStabilization();
    clearPending();
    _isUserScrolling = false;
    _isPointerDown = false;

    if (_scrollListener != null) {
      web.window.removeEventListener('scroll', _scrollListener!);
    }
    if (_wheelListener != null) {
      web.window.removeEventListener('wheel', _wheelListener!);
    }
    if (_touchStartListener != null) {
      web.window.removeEventListener('touchstart', _touchStartListener!);
    }
    if (_touchMoveListener != null) {
      web.window.removeEventListener('touchmove', _touchMoveListener!);
    }
    if (_pointerDownListener != null) {
      web.window.removeEventListener('pointerdown', _pointerDownListener!);
    }
    if (_pointerUpListener != null) {
      web.window.removeEventListener('pointerup', _pointerUpListener!);
      web.window.removeEventListener('pointercancel', _pointerUpListener!);
    }
    if (_keyDownListener != null) {
      web.window.removeEventListener('keydown', _keyDownListener!);
    }
    _scrollListener = null;
    _wheelListener = null;
    _touchStartListener = null;
    _touchMoveListener = null;
    _pointerDownListener = null;
    _pointerUpListener = null;
    _keyDownListener = null;
  }

  void clearPending() {
    for (final item in _pending) {
      if (item.element.isConnected) {
        TranslationRenderer.unlockElement(item.element);
      }
    }
    _pending.clear();
  }

  void _markUserScrolling() {
    _isUserScrolling = true;
    _settleTimer?.cancel();
    _settleTimer = Timer(scrollSettleDelay, _handleScrollSettled);
  }

  void _handleScrollSettled() {
    _settleTimer = null;
    _isUserScrolling = false;
    final flushed = flushPending(site: DomFilter.detectSite(web.window.location.hostname));
    if (flushed > 0) {
      BilinguaXLogger.info('scroll', 'Flushed $flushed deferred translation(s) after scroll settle');
    }
    onScrollSettled();
  }

  double _measureStickyHeaderPx(TargetSite site) {
    if (site != TargetSite.x) return 0.0;
    final candidates = <String>[
      '[data-testid="primaryColumn"] > div > div:first-child',
      '[data-testid="TopNavBar"]',
    ];
    for (final selector in candidates) {
      final el = web.document.querySelector(selector);
      if (el == null) continue;
      final rect = el.getBoundingClientRect();
      if (rect.top <= 4.0 && rect.height >= 24.0 && rect.height <= 140.0) {
        final pos = web.window.getComputedStyle(el).position;
        if (pos == 'sticky' || pos == 'fixed') {
          return rect.bottom.toDouble();
        }
      }
    }
    return 54.0;
  }

  ViewportZone _classifyElementForSite(
    web.Element element, {
    required TargetSite site,
    required double viewportHeight,
    required double stickyHeaderPx,
    required web.DOMRect rect,
  }) {
    var zone = ViewportGeometry.classifyRect(
      top: rect.top.toDouble(),
      bottom: rect.bottom.toDouble(),
      width: rect.width.toDouble(),
      height: rect.height.toDouble(),
      viewportHeight: viewportHeight,
      stickyHeaderPx: stickyHeaderPx,
    );

    // On X's virtualized timeline, check the enclosing cellInnerDiv as well:
    // - If the entire cell sits behind the sticky header, never mutate it.
    // - If the cell already starts inside the viewport (e.g. a quote tweet
    //   sitting right below the bottom fold of a tall visible card), treat it
    //   as visible so it gets anchor-locked instead of mutating unanchored.
    if (site == TargetSite.x && zone != ViewportZone.detachedOrHidden) {
      final cell = element.closest('[data-testid="cellInnerDiv"]');
      if (cell != null) {
        final cellRect = cell.getBoundingClientRect();
        if (cellRect.bottom <= stickyHeaderPx + ViewportGeometry.topEdgeTolerancePx) {
          return ViewportZone.above;
        }
        if (zone == ViewportZone.belowPreload &&
            cellRect.top < viewportHeight + ViewportGeometry.belowSafeBufferPx) {
          zone = ViewportZone.visible;
        }
      }
    }
    return zone;
  }

  /// Measures [element]'s visible bounding box, falling back to its visible
  /// `.bilinguax-translation` sibling when [element] itself is a hidden original
  /// node in interleaved mode (`data-bilinguax-hidden-orig="true"`).
  ///
  /// Without this, X's "Show more" expansion (which mutates the hidden original
  /// `[data-testid="tweetText"]` in place) would report a 0x0 rect and be
  /// dropped as `detachedOrHidden` before `_runScan` can detect the text change.
  web.DOMRect _effectiveRect(web.Element element) {
    if (element.getAttribute(TranslationRenderer.hiddenOrigAttr) == 'true') {
      final next = element.nextElementSibling;
      if (next != null && next.classList.contains(DomFilter.translationClass)) {
        return next.getBoundingClientRect();
      }
    }
    return element.getBoundingClientRect();
  }

  /// Classifies [element]'s current viewport position.
  ViewportZone classifyElement(web.Element element, {TargetSite site = TargetSite.general}) {
    if (!element.isConnected) return ViewportZone.detachedOrHidden;
    final rect = _effectiveRect(element);
    final vh = web.window.innerHeight.toDouble();
    final effectiveVh = vh > 0 ? vh : 900.0;
    final stickyPx = _measureStickyHeaderPx(site);
    return _classifyElementForSite(
      element,
      site: site,
      viewportHeight: effectiveVh,
      stickyHeaderPx: stickyPx,
      rect: rect,
    );
  }

  /// Filters and prioritizes DOM candidates for scanning:
  /// - Skips posts strictly above the visible area (`above`, including hidden
  ///   behind X's sticky header) and far below (`farBelow`).
  /// - Orders `visible` first, `topEdge` second, `belowPreload` third.
  /// - Subtitles always pass through immediately.
  List<web.Element> filterAndPrioritizeCandidates(
    List<web.Element> candidates, {
    required TargetSite site,
    required bool isManualTrigger,
  }) {
    final vh = web.window.innerHeight.toDouble();
    final effectiveVh = vh > 0 ? vh : 900.0;
    final stickyPx = _measureStickyHeaderPx(site);
    final minTopEdgePx = ViewportGeometry.computeMinVisibleTopEdgePx(
      viewportHeight: effectiveVh,
      stickyHeaderPx: stickyPx,
    );
    final scored = <(web.Element, int, double)>[];

    for (final el in candidates) {
      if (DomFilter.isSubtitleNode(el)) {
        scored.add((el, -1, 0.0));
        continue;
      }
      if (!el.isConnected) continue;
      final rect = _effectiveRect(el);
      final zone = _classifyElementForSite(
        el,
        site: site,
        viewportHeight: effectiveVh,
        stickyHeaderPx: stickyPx,
        rect: rect,
      );
      final allow = ViewportGeometry.shouldQueueForScan(
        zone,
        bottom: rect.bottom.toDouble(),
        isScrollingDown: !isManualTrigger && _isScrollingDown,
        allowTopEdge: isManualTrigger ||
            !_isScrollingDown ||
            (rect.bottom.toDouble() - stickyPx) >= minTopEdgePx,
        stickyHeaderPx: stickyPx,
        minVisibleTopEdgePx: minTopEdgePx,
      );
      if (!allow) continue;
      scored.add((el, ViewportGeometry.scanPriority(zone), rect.top.toDouble()));
    }

    scored.sort((a, b) {
      final byZone = a.$2.compareTo(b.$2);
      if (byZone != 0) return byZone;
      return a.$3.compareTo(b.$3);
    });

    return [for (final item in scored) item.$1];
  }

  void _enqueuePendingUnique(PendingDomInjection item) {
    for (var i = 0; i < _pending.length; i++) {
      if (_pending[i].element.isSameNode(item.element)) {
        _pending[i] = item;
        return;
      }
    }
    _pending.add(item);
  }

  /// Applies ready translations safely:
  /// - Subtitles & strictly below-viewport items inject immediately (zero shift).
  /// - Items that scrolled above the visible zone while in flight are dropped and
  ///   unlocked so scrolling back up translates them instantaneously from cache.
  /// - Visible / top-edge items inject immediately with anchor locking when
  ///   scroll is idle, or defer until scroll settles when actively scrolling.
  ///
  /// Returns the number of translations immediately injected into the DOM.
  int applyOrQueueBatch(
    List<PendingDomInjection> items, {
    required TargetSite site,
    bool forceImmediate = false,
  }) {
    if (items.isEmpty) return 0;

    final immediateNoAnchor = <PendingDomInjection>[];
    final immediateAnchored = <PendingDomInjection>[];
    var dropped = 0;

    final vh = web.window.innerHeight.toDouble();
    final effectiveVh = vh > 0 ? vh : 900.0;
    final stickyPx = _measureStickyHeaderPx(site);
    final minTopEdgePx = ViewportGeometry.computeMinVisibleTopEdgePx(
      viewportHeight: effectiveVh,
      stickyHeaderPx: stickyPx,
    );
    final currentGen = getGeneration();

    for (final item in items) {
      if (item.generation != currentGen) continue;
      if (!item.element.isConnected) {
        dropped += 1;
        continue;
      }
      if (item.isSubtitle) {
        immediateNoAnchor.add(item);
        continue;
      }

      final rect = item.element.getBoundingClientRect();
      final zone = _classifyElementForSite(
        item.element,
        site: site,
        viewportHeight: effectiveVh,
        stickyHeaderPx: stickyPx,
        rect: rect,
      );
      final action = ViewportGeometry.decideInjectionAction(
        zone,
        isUserScrolling: !forceImmediate && _isUserScrolling,
        isScrollingDown: !forceImmediate && _isScrollingDown,
        bottom: rect.bottom.toDouble(),
        isSubtitle: item.isSubtitle,
        stickyHeaderPx: stickyPx,
        minVisibleTopEdgePx: minTopEdgePx,
      );

      switch (action) {
        case InjectionAction.injectNow:
        case InjectionAction.injectWithoutAnchor:
          immediateNoAnchor.add(item);
        case InjectionAction.injectWithAnchor:
          immediateAnchored.add(item);
        case InjectionAction.deferUntilIdle:
          _enqueuePendingUnique(item);
        case InjectionAction.dropAndUnlock:
          TranslationRenderer.unlockElement(item.element);
          dropped += 1;
      }
    }

    var injected = 0;
    for (final item in immediateNoAnchor) {
      if (item.apply()) injected += 1;
    }

    if (immediateAnchored.isNotEmpty) {
      injected += _applyWithAnchorLock(
        immediateAnchored,
        site: site,
        stickyHeaderPx: stickyPx,
      );
    }

    if (dropped > 0 || _pending.isNotEmpty) {
      BilinguaXLogger.info(
        'scroll',
        'Batch applied: injected=$injected deferred=${_pending.length} droppedAboveViewport=$dropped',
      );
    }
    return injected;
  }

  /// Flushes any translations deferred while scrolling.
  int flushPending({required TargetSite site}) {
    if (_pending.isEmpty) return 0;
    final batch = List<PendingDomInjection>.from(_pending);
    _pending.clear();
    return applyOrQueueBatch(batch, site: site, forceImmediate: true);
  }

  void _suppressBrowserScrollAnchoring() {
    if (_overflowAnchorSuppressed) return;
    final docEl = web.document.documentElement;
    if (docEl is web.HTMLElement) {
      _prevDocOverflowAnchor = docEl.style.overflowAnchor;
      docEl.style.overflowAnchor = 'none';
      _overflowAnchorSuppressed = true;
    }
  }

  void _restoreBrowserScrollAnchoring() {
    if (!_overflowAnchorSuppressed) return;
    final docEl = web.document.documentElement;
    if (docEl is web.HTMLElement) {
      docEl.style.overflowAnchor = _prevDocOverflowAnchor;
    }
    _overflowAnchorSuppressed = false;
    _prevDocOverflowAnchor = '';
  }

  int _applyWithAnchorLock(
    List<PendingDomInjection> batch, {
    required TargetSite site,
    required double stickyHeaderPx,
  }) {
    final vh = web.window.innerHeight.toDouble();
    final effectiveVh = vh > 0 ? vh : 900.0;

    // If the user is reading halfway down a tall multi-paragraph post that is
    // itself about to be interleaved, capture the exact visible paragraph inside
    // it so translating paragraphs above the fold doesn't shove the current
    // paragraph off-screen.
    InterleavedParagraphAnchor? paraAnchor;
    if (site == TargetSite.x) {
      for (final item in batch) {
        if (item.paragraphs.length < 2 || !item.element.isConnected) continue;
        final rect = item.element.getBoundingClientRect();
        if (rect.top < stickyHeaderPx && rect.bottom > stickyHeaderPx + 24.0) {
          paraAnchor = TranslationRenderer.captureVisibleParagraphAnchor(
            item.element,
            item.paragraphs,
            visibleTop: stickyHeaderPx,
            viewportHeight: effectiveVh,
          );
          if (paraAnchor != null) break;
        }
      }
    }

    web.Element? anchor = paraAnchor == null
        ? _findReadingAnchor(site, stickyHeaderPx: stickyHeaderPx)
        : null;
    double? anchorTopBefore = paraAnchor?.topBefore ??
        (anchor != null ? anchor.getBoundingClientRect().top.toDouble() : null);

    _suppressBrowserScrollAnchoring();

    var injected = 0;
    for (final item in batch) {
      if (item.generation != getGeneration() || !item.element.isConnected) continue;
      if (item.apply()) injected += 1;
    }

    if (paraAnchor != null) {
      final resolved = TranslationRenderer.resolveInterleavedParagraphAnchor(paraAnchor);
      if (resolved != null && resolved.isConnected) {
        anchor = resolved;
        anchorTopBefore = paraAnchor.topBefore;
      } else {
        anchor = _findReadingAnchor(site, stickyHeaderPx: stickyHeaderPx);
        anchorTopBefore = null;
      }
    }

    if (injected > 0 && anchor != null && anchorTopBefore != null && anchor.isConnected) {
      final anchorTopAfter = anchor.getBoundingClientRect().top.toDouble();
      final delta = ViewportGeometry.computeAnchorCompensation(
        anchorTopBefore: anchorTopBefore,
        anchorTopAfter: anchorTopAfter,
      );
      if (delta != 0.0) {
        _compensateScroll(delta);
      }

      // On X's virtualized timeline, cellInnerDiv translateY updates run
      // asynchronously via ResizeObserver 1-4 frames after our DOM insertion.
      if (site == TargetSite.x) {
        _startVirtualizerStabilization(anchor, anchorTopBefore);
      } else {
        _restoreBrowserScrollAnchoring();
      }
    } else {
      _restoreBrowserScrollAnchoring();
    }

    return injected;
  }

  void _compensateScroll(double delta) {
    final beforeY = web.window.scrollY.toDouble();
    final targetY = (beforeY + delta).clamp(0.0, double.infinity);
    _expectedProgrammaticScrollY = targetY;
    _ignoreScrollUntilMs = DateTime.now().millisecondsSinceEpoch + 100;
    web.window.scrollBy(0.0.toJS, delta);
    _lastScrollY = web.window.scrollY.toDouble();
    _expectedProgrammaticScrollY = _lastScrollY;
    BilinguaXLogger.info(
      'scroll',
      'Anchor compensated scroll by ${delta.toStringAsFixed(1)}px (scrollY=${_lastScrollY.toStringAsFixed(0)})',
    );
  }

  void _startVirtualizerStabilization(web.Element anchor, double targetTop) {
    _cancelAnchorStabilization();
    _suppressBrowserScrollAnchoring();
    final runId = ++_stabilizeRunId;
    _stabilizeActive = true;
    final deadlineMs = DateTime.now().millisecondsSinceEpoch + virtualizerStabilizeMs;

    void checkAndCompensate() {
      if (runId != _stabilizeRunId || _isUserScrolling || !anchor.isConnected) {
        return;
      }
      final currentTop = anchor.getBoundingClientRect().top.toDouble();
      final delta = ViewportGeometry.computeAnchorCompensation(
        anchorTopBefore: targetTop,
        anchorTopAfter: currentTop,
      );
      if (delta != 0.0) {
        _compensateScroll(delta);
      }
    }

    _activeAnchorRecheck = checkAndCompensate;

    // Watch the enclosing virtualized cell's `style` attribute (`transform: translateY(...)`)
    // so X's ResizeObserver relayout is compensated in a microtask BEFORE paint (zero flicker).
    final cell = anchor.closest('[data-testid="cellInnerDiv"]') ?? anchor;
    _stabilizeStyleObserver = web.MutationObserver(
      ((JSArray<web.MutationRecord> _records, web.MutationObserver _obs) {
        checkAndCompensate();
      }).toJS,
    )..observe(
        cell,
        web.MutationObserverInit(
          attributes: true,
          attributeFilter: <JSString>['style'.toJS].toJS,
        ),
      );

    _stabilizeDeadlineTimer = Timer(
      Duration(milliseconds: virtualizerStabilizeMs),
      () {
        if (runId == _stabilizeRunId) {
          _cancelAnchorStabilization();
        }
      },
    );

    void tick(num _timestamp) {
      if (runId != _stabilizeRunId || _isUserScrolling || !anchor.isConnected) {
        _stabilizeRafId = null;
        return;
      }
      checkAndCompensate();

      if (DateTime.now().millisecondsSinceEpoch < deadlineMs &&
          runId == _stabilizeRunId) {
        _stabilizeRafId = web.window.requestAnimationFrame(tick.toJS);
      } else {
        _stabilizeRafId = null;
        if (runId == _stabilizeRunId) {
          _cancelAnchorStabilization();
        }
      }
    }

    _stabilizeRafId = web.window.requestAnimationFrame(tick.toJS);
  }

  void _cancelAnchorStabilization() {
    _stabilizeRunId += 1;
    _stabilizeActive = false;
    _activeAnchorRecheck = null;
    _stabilizeDeadlineTimer?.cancel();
    _stabilizeDeadlineTimer = null;
    _stabilizeStyleObserver?.disconnect();
    _stabilizeStyleObserver = null;
    if (_stabilizeRafId != null) {
      web.window.cancelAnimationFrame(_stabilizeRafId!);
      _stabilizeRafId = null;
    }
    _restoreBrowserScrollAnchoring();
  }

  /// Selects a stable visible element to lock in place while translations are
  /// injected.
  ///
  /// - First prefers an outer post container (`article[data-testid="tweet"]`)
  ///   whose top edge sits visibly *below* the sticky header.
  /// - When reading halfway through a tall post on a compact / enlarged-font
  ///   viewport (where the enclosing article's top is off-screen above the
  ///   header), prefers an inner visible paragraph/block whose top is actually
  ///   inside `[stickyHeaderPx, vh]` so off-screen expansion above does not shove
  ///   the user's current reading line out of view.
  web.Element? _findReadingAnchor(
    TargetSite site, {
    required double stickyHeaderPx,
  }) {
    final vh = web.window.innerHeight.toDouble();
    if (vh <= 0) return null;

    if (site == TargetSite.x) {
      var tweets = web.document.querySelectorAll('article[data-testid="tweet"]');
      if (tweets.length == 0) {
        tweets = web.document.querySelectorAll('[data-testid="cellInnerDiv"]');
      }
      web.Element? bestStartsInside;
      var bestTop = double.infinity;
      web.Element? bestLargestVisible;
      var bestOverlap = 0.0;

      for (var i = 0; i < tweets.length; i++) {
        final node = tweets.item(i);
        if (node is! web.Element) continue;
        final rect = node.getBoundingClientRect();
        final top = rect.top.toDouble();
        final bottom = rect.bottom.toDouble();
        if (rect.height <= 0 || bottom <= stickyHeaderPx || top >= vh) continue;

        if (top >= stickyHeaderPx - 4.0 && top < vh * 0.85 && top < bestTop) {
          bestTop = top;
          bestStartsInside = node;
        }
        final overlap = (bottom.clamp(stickyHeaderPx, vh)) -
            (top.clamp(stickyHeaderPx, vh));
        if (overlap > bestOverlap) {
          bestOverlap = overlap;
          bestLargestVisible = node;
        }
      }

      if (bestStartsInside != null) return bestStartsInside;

      // User is reading inside a tall post whose top is above the sticky header.
      // Lock the first visible inner paragraph or content block inside it rather
      // than its off-screen top edge.
      if (bestLargestVisible != null) {
        final inner = bestLargestVisible.querySelectorAll(
          '.bilinguax-orig-para, .bilinguax-para-zh, [data-testid="tweetPhoto"], '
          '[data-testid="card.wrapper"], [data-testid="videoComponent"]',
        );
        web.Element? bestInner;
        var bestInnerTop = double.infinity;
        for (var i = 0; i < inner.length; i++) {
          final el = inner.item(i);
          if (el is! web.Element) continue;
          final r = el.getBoundingClientRect();
          final t = r.top.toDouble();
          if (r.height > 0 && t >= stickyHeaderPx - 4.0 && t < vh * 0.88 && t < bestInnerTop) {
            bestInnerTop = t;
            bestInner = el;
          }
        }
        if (bestInner != null) return bestInner;
      }

      return bestLargestVisible;
    }

    final blocks = web.document.querySelectorAll(
      'main article, article, main p, main h1, main h2, main h3, [role="main"] p',
    );
    for (var i = 0; i < blocks.length; i++) {
      final node = blocks.item(i);
      if (node is! web.Element) continue;
      if (node.classList.contains(DomFilter.translationClass)) continue;
      final rect = node.getBoundingClientRect();
      if (rect.height > 0 && rect.top >= 0 && rect.top < vh * 0.85) {
        return node;
      }
    }
    return null;
  }
}

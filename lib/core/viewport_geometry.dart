import 'dart:math' as math;

/// Viewport-relative placement of a DOM candidate used to prevent layout shifts
/// above the user's current reading position on virtualized feeds (like X).
enum ViewportZone {
  /// Detached from DOM or zero-sized (`display: none` / unmeasured).
  detachedOrHidden,

  /// Completely scrolled past above the visible top edge (or hidden behind a
  /// sticky top navigation bar).
  above,

  /// Partially scrolled past the visible top edge (`top < visibleTop && bottom > visibleTop + tolerance`).
  /// Mutating this element expands downward into the viewport unless anchor-locked.
  topEdge,

  /// Starts inside the visible viewport (`top >= visibleTop && top < viewportHeight + belowSafeBufferPx`).
  visible,

  /// Strictly below the viewport (plus safety buffer) within the lookahead
  /// preload window. Expanding here causes zero visual shift for the user.
  belowPreload,

  /// Far below the viewport; deferred until the user scrolls closer.
  farBelow,
}

/// Pure-Dart viewport classification and scroll-compensation heuristics.
class ViewportGeometry {
  ViewportGeometry._();

  /// Small tolerance (px) above the visible top edge so subpixel rounding never
  /// misclassifies a post sitting flush with the top edge / sticky header.
  static const double topEdgeTolerancePx = 2.0;

  /// Extra safety buffer (px) below the bottom edge of the viewport before
  /// treating a node as strictly off-screen (`belowPreload`). Prevents a post
  /// entering the viewport on the very next scroll frame from mutating unanchored.
  static const double belowSafeBufferPx = 32.0;

  /// How many viewports *below* the bottom edge to prefetch/pre-translate.
  /// Injecting translations below the viewport produces zero visual jump.
  static const double defaultBelowPreloadScreens = 2.5;

  /// Minimum lookahead distance (px) below the bottom edge so compact / zoomed
  /// viewports (e.g. enlarged browser font where `innerHeight` is 400-500px)
  /// still pre-translate 3-4 upcoming posts ahead of the user.
  static const double minBelowPreloadPx = 1600.0;

  /// Computes the effective lookahead bottom limit in viewport coordinates.
  static double computePreloadLimit({
    required double viewportHeight,
    double belowPreloadScreens = defaultBelowPreloadScreens,
    double minLookaheadPx = minBelowPreloadPx,
  }) {
    final lookahead = math.max(
      viewportHeight * belowPreloadScreens,
      minLookaheadPx,
    );
    return viewportHeight + lookahead;
  }

  /// Computes how many pixels of a `topEdge` post must remain visible below
  /// [stickyHeaderPx] before it is worth translating while scrolling down.
  static double computeMinVisibleTopEdgePx({
    required double viewportHeight,
    double stickyHeaderPx = 0.0,
  }) {
    final visibleHeight = math.max(120.0, viewportHeight - stickyHeaderPx);
    return math.max(64.0, math.min(110.0, visibleHeight * 0.22));
  }

  /// Classifies a bounding box `[top, bottom, width, height]` relative to
  /// [viewportHeight] and an optional fixed/sticky top header of height
  /// [stickyHeaderPx].
  static ViewportZone classifyRect({
    required double top,
    required double bottom,
    required double width,
    required double height,
    required double viewportHeight,
    double stickyHeaderPx = 0.0,
    bool isConnected = true,
    double belowPreloadScreens = defaultBelowPreloadScreens,
    double minLookaheadPx = minBelowPreloadPx,
    double belowBufferPx = belowSafeBufferPx,
  }) {
    if (!isConnected || (width <= 2.0 && height <= 2.0)) {
      return ViewportZone.detachedOrHidden;
    }
    final visibleTop = math.max(0.0, stickyHeaderPx);
    if (bottom <= visibleTop + topEdgeTolerancePx) {
      return ViewportZone.above;
    }
    if (top < visibleTop) {
      return ViewportZone.topEdge;
    }
    if (top < viewportHeight + belowBufferPx) {
      return ViewportZone.visible;
    }
    final preloadLimit = computePreloadLimit(
      viewportHeight: viewportHeight,
      belowPreloadScreens: belowPreloadScreens,
      minLookaheadPx: minLookaheadPx,
    );
    if (top < preloadLimit) {
      return ViewportZone.belowPreload;
    }
    return ViewportZone.farBelow;
  }

  /// Whether a candidate in [zone] should be queued for translation during a scan.
  ///
  /// - Never queues `above` (would expand above the user and push current posts off-screen).
  /// - Skips `farBelow` so long pages/feeds translate lazily as you scroll.
  /// - When scrolling down on a feed, skips `topEdge` posts that have very little
  ///   content left visible below [stickyHeaderPx].
  static bool shouldQueueForScan(
    ViewportZone zone, {
    required double bottom,
    required bool isScrollingDown,
    bool allowTopEdge = true,
    double stickyHeaderPx = 0.0,
    double minVisibleTopEdgePx = 64.0,
  }) {
    switch (zone) {
      case ViewportZone.detachedOrHidden:
      case ViewportZone.above:
      case ViewportZone.farBelow:
        return false;
      case ViewportZone.topEdge:
        if (!allowTopEdge) return false;
        final visibleBelowHeader = bottom - math.max(0.0, stickyHeaderPx);
        if (isScrollingDown && visibleBelowHeader < minVisibleTopEdgePx) {
          return false;
        }
        return true;
      case ViewportZone.visible:
      case ViewportZone.belowPreload:
        return true;
    }
  }

  /// Whether a ready translation for an element currently in [zone] is safe to
  /// inject into the DOM right now.
  ///
  /// - `above` / `detachedOrHidden`: NEVER inject a brand-new translation (drop
  ///   DOM write, keep cached). Note: restoring a *previously-injected* X cell
  ///   on virtualizer remount is handled synchronously before paint separately.
  /// - `belowPreload` / `farBelow`: SAFE even while actively scrolling (zero shift).
  /// - `visible` / `topEdge`: safe when scroll is idle; defer while actively scrolling.
  static InjectionAction decideInjectionAction(
    ViewportZone zone, {
    required bool isUserScrolling,
    required bool isScrollingDown,
    required double bottom,
    bool isSubtitle = false,
    double stickyHeaderPx = 0.0,
    double minVisibleTopEdgePx = 64.0,
  }) {
    if (isSubtitle) return InjectionAction.injectNow;

    switch (zone) {
      case ViewportZone.detachedOrHidden:
      case ViewportZone.above:
        return InjectionAction.dropAndUnlock;
      case ViewportZone.belowPreload:
      case ViewportZone.farBelow:
        return InjectionAction.injectWithoutAnchor;
      case ViewportZone.topEdge:
        final visibleBelowHeader = bottom - math.max(0.0, stickyHeaderPx);
        if (isScrollingDown && visibleBelowHeader < minVisibleTopEdgePx) {
          return InjectionAction.dropAndUnlock;
        }
        return isUserScrolling
            ? InjectionAction.deferUntilIdle
            : InjectionAction.injectWithAnchor;
      case ViewportZone.visible:
        return isUserScrolling
            ? InjectionAction.deferUntilIdle
            : InjectionAction.injectWithAnchor;
    }
  }

  /// Priority rank for sorting candidates so visible posts translate before
  /// below-viewport preload posts (lower rank = higher priority).
  static int scanPriority(ViewportZone zone) {
    switch (zone) {
      case ViewportZone.visible:
        return 0;
      case ViewportZone.topEdge:
        return 1;
      case ViewportZone.belowPreload:
        return 2;
      case ViewportZone.farBelow:
        return 3;
      case ViewportZone.above:
      case ViewportZone.detachedOrHidden:
        return 4;
    }
  }

  /// Computes the scroll compensation delta (`window.scrollBy(0, delta)`) needed
  /// to keep an anchor element at [anchorTopBefore] after its position moved to
  /// [anchorTopAfter]. Returns `0.0` for sub-pixel jitter (`< 1px`).
  static double computeAnchorCompensation({
    required double anchorTopBefore,
    required double anchorTopAfter,
    double deadbandPx = 1.0,
    double maxSingleJumpPx = 2400.0,
  }) {
    final delta = anchorTopAfter - anchorTopBefore;
    if (delta.abs() < deadbandPx) return 0.0;
    if (delta.abs() > maxSingleJumpPx) return 0.0;
    return delta;
  }
}

enum InjectionAction {
  /// Inject immediately (e.g. subtitle overlay, zero document flow impact).
  injectNow,

  /// Inject immediately without anchor locking (strictly below the viewport).
  injectWithoutAnchor,

  /// Inject with viewport anchor lock (+ X virtualizer async stabilization).
  injectWithAnchor,

  /// User is actively scrolling; queue and re-check once scrolling settles.
  deferUntilIdle,

  /// Element scrolled above viewport or detached while in flight; skip DOM write
  /// and clear `processed` marker so scrolling back up translates from cache.
  dropAndUnlock,
}

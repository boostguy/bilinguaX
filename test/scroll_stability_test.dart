import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:bilinguax/core/dom_filter.dart';
import 'package:bilinguax/core/scroll_stabilizer.dart';
import 'package:bilinguax/core/translation_renderer.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:web/web.dart' as web;

void _assert(bool condition, String message) {
  if (!condition) {
    throw StateError('ASSERTION FAILED: $message');
  }
}

void _publish(Map<String, Object?> payload) {
  globalContext.setProperty('__bxScrollTestResult'.toJS, payload.jsify());
}

Future<void> _nextFrames(int count) async {
  for (var i = 0; i < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> main() async {
  try {
    // Build a realistic X virtualized timeline using position:absolute + transform:translateY
    // driven by a real ResizeObserver (reproducing X's exact scroll-jump trigger).
    final style = web.document.createElement('style')
      ..textContent = '''
        body { margin: 0; font-family: system-ui, sans-serif; }
        #timeline { position: relative; width: 600px; margin: 0 auto; }
        [data-testid="cellInnerDiv"] {
          position: absolute;
          left: 0;
          right: 0;
          padding: 16px;
          border-bottom: 1px solid #e2e8f0;
          box-sizing: border-box;
        }
        [data-testid="tweetText"] { font-size: 16px; line-height: 1.5; }
        .bilinguax-translation {
          display: block;
          margin-top: 8px;
          padding-top: 6px;
          line-height: 1.6;
          overflow-anchor: none;
        }
      ''';
    web.document.head!.appendChild(style);

    final timeline = web.document.createElement('div') as web.HTMLElement
      ..id = 'timeline';
    web.document.body!.appendChild(timeline);

    final cells = <web.HTMLElement>[];
    final tweetTexts = <web.HTMLElement>[];
    const postCount = 30;

    for (var i = 0; i < postCount; i++) {
      final cell = web.document.createElement('div') as web.HTMLElement
        ..setAttribute('data-testid', 'cellInnerDiv');
      final article = web.document.createElement('article') as web.HTMLElement
        ..setAttribute('data-testid', 'tweet');
      final header = web.document.createElement('div')
        ..textContent = 'Author #$i @author$i';
      final textDiv = web.document.createElement('div') as web.HTMLElement
        ..setAttribute('data-testid', 'tweetText')
        ..setAttribute('lang', 'en')
        ..textContent =
            'Post #$i: Breaking update about virtualized scrolling on X timelines with multi-line content that expands when translated into bilingual mode.';
      article.appendChild(header);
      article.appendChild(textDiv);
      cell.appendChild(article);
      timeline.appendChild(cell);
      cells.add(cell);
      tweetTexts.add(textDiv);
    }

    void relayoutCells() {
      var y = 0.0;
      for (final cell in cells) {
        cell.style.transform = 'translateY(${y.toStringAsFixed(1)}px)';
        y += cell.getBoundingClientRect().height.toDouble();
      }
      timeline.style.height = '${(y + 400).toStringAsFixed(1)}px';
    }

    relayoutCells();

    // Hook ResizeObserver so any height change triggers an async virtualizer translateY shift.
    var relayoutCount = 0;
    final ro = web.ResizeObserver(
      ((JSArray<web.ResizeObserverEntry> _entries, web.ResizeObserver _obs) {
        relayoutCount += 1;
        relayoutCells();
      }).toJS,
    );
    for (final cell in cells) {
      ro.observe(cell);
    }

    const config = BilinguaXConfig(
      enabled: true,
      provider: TranslateProvider.google,
      targetLanguage: TargetLanguage.zhCN,
    );

    var settledCalls = 0;
    var gen = 0;
    final stabilizer = ScrollStabilizer(
      getGeneration: () => gen,
      onScrollSettled: () => settledCalls += 1,
      scrollSettleDelay: const Duration(milliseconds: 120),
      virtualizerStabilizeMs: 180,
    )..start();

    await _nextFrames(2);

    // --- Scenario 1: Post scrolls ABOVE viewport while translation is in flight ---
    // Scroll to Post #12 so Posts #0..#9 are strictly above the viewport.
    final post12Y = cells[12].getBoundingClientRect().top.toDouble() + web.window.scrollY.toDouble();
    web.window.scrollTo(0.0.toJS, post12Y - 120.0);
    await Future<void>.delayed(const Duration(milliseconds: 200)); // let scroll settle
    await _nextFrames(2);

    final anchor12Before = cells[12].getBoundingClientRect().top.toDouble();

    // Simulate responses arriving for Post #5 (now above viewport!), Post #12 (visible),
    // and Post #20 (below viewport preload).
    tweetTexts[5].setAttribute(DomFilter.processedAttr, 'true');
    tweetTexts[12].setAttribute(DomFilter.processedAttr, 'true');
    tweetTexts[20].setAttribute(DomFilter.processedAttr, 'true');

    final injected1 = stabilizer.applyOrQueueBatch(
      [
        PendingDomInjection(
          element: tweetTexts[5],
          generation: gen,
          isSubtitle: false,
          apply: () => TranslationRenderer.appendTranslation(
            tweetTexts[5],
            '帖子 #5 的中文翻译：这条已经滚出顶部视口，不应该被注入导致页面跳动。' * 3,
            config,
          ),
        ),
        PendingDomInjection(
          element: tweetTexts[12],
          generation: gen,
          isSubtitle: false,
          apply: () => TranslationRenderer.appendTranslation(
            tweetTexts[12],
            '帖子 #12 的中文翻译：这是当前正在阅读的帖子，翻译后顶部位置应当保持稳定。' * 2,
            config,
          ),
        ),
        PendingDomInjection(
          element: tweetTexts[20],
          generation: gen,
          isSubtitle: false,
          apply: () => TranslationRenderer.appendTranslation(
            tweetTexts[20],
            '帖子 #20 的中文翻译：这是视口下方的预加载帖子，注入不会造成任何可见跳动。' * 2,
            config,
          ),
        ),
      ],
      site: TargetSite.x,
    );

    await Future<void>.delayed(const Duration(milliseconds: 220));
    await _nextFrames(2);

    final post5HasTranslation =
        tweetTexts[5].nextElementSibling?.classList.contains(DomFilter.translationClass) == true;
    final post5Unlocked = tweetTexts[5].getAttribute(DomFilter.processedAttr) == null;
    final post12HasTranslation =
        tweetTexts[12].nextElementSibling?.classList.contains(DomFilter.translationClass) == true;
    final post20HasTranslation =
        tweetTexts[20].nextElementSibling?.classList.contains(DomFilter.translationClass) == true;
    final anchor12After = cells[12].getBoundingClientRect().top.toDouble();
    final drift1 = (anchor12After - anchor12Before).abs();

    _assert(injected1 == 2, 'Expected 2 injected (post 12 & 20), got $injected1');
    _assert(!post5HasTranslation, 'Above-viewport post #5 must NOT be mutated');
    _assert(post5Unlocked, 'Dropped above-viewport post #5 must be unlocked for scroll-up');
    _assert(post12HasTranslation, 'Visible post #12 must be translated');
    _assert(post20HasTranslation, 'Below-viewport post #20 must be pre-translated');
    _assert(drift1 <= 2.0, 'Visible post #12 drifted by ${drift1.toStringAsFixed(2)}px');

    // --- Scenario 2: Top-edge post expands & X ResizeObserver shifts cells asynchronously ---
    // Scroll slightly UP so Post #11 is partially visible at topEdge (top < 0, bottom > 60)
    // and Post #12 sits inside the viewport as the reading anchor.
    final post11TopDoc =
        cells[11].getBoundingClientRect().top.toDouble() + web.window.scrollY.toDouble();
    web.window.scrollTo(0.0.toJS, post11TopDoc + 30.0);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    await _nextFrames(2);

    final post11Rect = cells[11].getBoundingClientRect();
    _assert(
      post11Rect.top < 0 && post11Rect.bottom > 56,
      'Setup check: post #11 should straddle top edge (top=${post11Rect.top}, bottom=${post11Rect.bottom})',
    );
    final anchor12BeforeTopExpand = cells[12].getBoundingClientRect().top.toDouble();

    tweetTexts[11].setAttribute(DomFilter.processedAttr, 'true');
    final injected2 = stabilizer.applyOrQueueBatch(
      [
        PendingDomInjection(
          element: tweetTexts[11],
          generation: gen,
          isSubtitle: false,
          apply: () => TranslationRenderer.appendTranslation(
            tweetTexts[11],
            '帖子 #11 的超长中文翻译，会显著撑高顶部边缘的虚拟化单元格，触发 X 的 ResizeObserver 异步重排所有下方单元格的 translateY！' * 4,
            config,
          ),
        ),
      ],
      site: TargetSite.x,
    );

    // Wait for ResizeObserver relayout + ScrollStabilizer rAF compensation loop.
    await Future<void>.delayed(const Duration(milliseconds: 240));
    await _nextFrames(2);

    final anchor12AfterTopExpand = cells[12].getBoundingClientRect().top.toDouble();
    final drift2 = (anchor12AfterTopExpand - anchor12BeforeTopExpand).abs();

    _assert(injected2 == 1, 'Expected top-edge post #11 to inject');
    _assert(
      drift2 <= 2.5,
      'Anchor post #12 jumped by ${drift2.toStringAsFixed(2)}px after X virtualizer translateY shift (before=$anchor12BeforeTopExpand, after=$anchor12AfterTopExpand)',
    );

    // --- Scenario 3: Active scrolling defers visible injection, allows below-viewport immediately ---
    web.window.dispatchEvent(web.Event('wheel'));
    _assert(stabilizer.isUserScrolling, 'Wheel event should mark user scrolling active');

    final post13Before = cells[13].getBoundingClientRect().top.toDouble();
    tweetTexts[13].setAttribute(DomFilter.processedAttr, 'true');
    tweetTexts[21].setAttribute(DomFilter.processedAttr, 'true');
    final injectedMidScroll = stabilizer.applyOrQueueBatch(
      [
        PendingDomInjection(
          element: tweetTexts[13],
          generation: gen,
          isSubtitle: false,
          apply: () => TranslationRenderer.appendTranslation(
            tweetTexts[13],
            '滚动中到达的可见帖子翻译应当暂缓到滚动停止后再注入。',
            config,
          ),
        ),
        PendingDomInjection(
          element: tweetTexts[21],
          generation: gen,
          isSubtitle: false,
          apply: () => TranslationRenderer.appendTranslation(
            tweetTexts[21],
            '滚动中到达的视口下方帖子可以立即注入，无任何跳动。',
            config,
          ),
        ),
      ],
      site: TargetSite.x,
    );

    _assert(injectedMidScroll == 1, 'Only below-viewport post #21 should inject mid-scroll, got $injectedMidScroll');
    _assert(stabilizer.pendingCount == 1, 'Visible post #13 should be deferred while scrolling');
    _assert(
      (cells[13].getBoundingClientRect().top.toDouble() - post13Before).abs() <= 1.0,
      'Mid-scroll below-viewport injection must cause zero shift on post #13',
    );

    // Wait for scroll settle (120ms) -> deferred post #13 flushes cleanly.
    await Future<void>.delayed(const Duration(milliseconds: 220));
    await _nextFrames(2);

    final post13HasTranslation =
        tweetTexts[13].nextElementSibling?.classList.contains(DomFilter.translationClass) == true;
    _assert(post13HasTranslation, 'Deferred post #13 should flush once scrolling settles');
    _assert(stabilizer.pendingCount == 0, 'Pending queue should be empty after settle');

    stabilizer.stop();
    ro.disconnect();

    _publish({
      'ok': true,
      'driftScenario1Px': drift1,
      'driftScenario2Px': drift2,
      'relayoutCount': relayoutCount,
      'settledCalls': settledCalls,
    });
    print('SCROLL_STABILITY_TEST_OK');
  } catch (err, st) {
    _publish({'ok': false, 'error': err.toString(), 'stack': st.toString()});
    print('SCROLL_STABILITY_TEST_FAIL: $err');
  }
}

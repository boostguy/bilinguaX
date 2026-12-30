import 'dart:async';
import 'package:bilinguax/core/text_analyzer.dart';
import 'package:bilinguax/core/viewport_geometry.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/services/caption_normalizer.dart';
import 'package:bilinguax/services/daily_stats.dart';
import 'package:bilinguax/services/mymemory_translator.dart';
import 'package:bilinguax/services/translation_cache.dart';
import 'package:bilinguax/services/translator.dart';
import 'package:bilinguax/services/youtube_caption_cues.dart';

int _passed = 0;
int _failed = 0;

Future<void> _test(String name, FutureOr<void> Function() body) async {
  try {
    await body();
    _passed += 1;
  } catch (err, st) {
    _failed += 1;
    print('FAIL: $name\n  $err\n$st');
  }
}

void _expect(Object? actual, Object? expected, [String? reason]) {
  if (actual != expected) {
    throw StateError(
      '${reason != null ? "$reason: " : ""}expected <$expected>, got <$actual>',
    );
  }
}

void _expectTrue(bool condition, String reason) {
  if (!condition) throw StateError('Expected true: $reason');
}

void _expectFalse(bool condition, String reason) {
  if (condition) throw StateError('Expected false: $reason');
}

void _expectThrows<E extends Object>(void Function() fn, String reason) {
  try {
    fn();
  } catch (err) {
    if (err is E) return;
    throw StateError('$reason: expected $E, got ${err.runtimeType}: $err');
  }
  throw StateError('$reason: expected $E to be thrown, but nothing threw');
}

Future<void> main() async {
  // --- ViewportGeometry (scroll-jump prevention) ---
  await _test('ViewportGeometry.classifyRect classifies all zones accurately', () {
    const vh = 900.0;
    _expect(
      ViewportGeometry.classifyRect(
        top: 100,
        bottom: 200,
        width: 500,
        height: 100,
        viewportHeight: vh,
        isConnected: false,
      ),
      ViewportZone.detachedOrHidden,
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: 100,
        bottom: 100,
        width: 0,
        height: 0,
        viewportHeight: vh,
      ),
      ViewportZone.detachedOrHidden,
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: 328,
        bottom: 329,
        width: 1,
        height: 1,
        viewportHeight: vh,
      ),
      ViewportZone.detachedOrHidden,
      '1x1 screen-reader-only element must classify as detachedOrHidden',
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: -300,
        bottom: -20,
        width: 500,
        height: 280,
        viewportHeight: vh,
      ),
      ViewportZone.above,
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: -120,
        bottom: 180,
        width: 500,
        height: 300,
        viewportHeight: vh,
      ),
      ViewportZone.topEdge,
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: 180,
        bottom: 420,
        width: 500,
        height: 240,
        viewportHeight: vh,
      ),
      ViewportZone.visible,
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: 1200,
        bottom: 1450,
        width: 500,
        height: 250,
        viewportHeight: vh,
      ),
      ViewportZone.belowPreload,
    );
    _expect(
      ViewportGeometry.classifyRect(
        top: 3200,
        bottom: 3500,
        width: 500,
        height: 300,
        viewportHeight: vh,
      ),
      ViewportZone.farBelow,
    );
  });

  await _test('ViewportGeometry handles X sticky header and compact enlarged-font viewports', () {
    // Post completely tucked behind X's 54px sticky top bar is strictly `above`.
    _expect(
      ViewportGeometry.classifyRect(
        top: -200,
        bottom: 52,
        width: 500,
        height: 252,
        viewportHeight: 420,
        stickyHeaderPx: 54,
      ),
      ViewportZone.above,
      'post hidden behind sticky header must classify as above',
    );
    // Post peeking only 30px below the 54px sticky bar while scrolling down is skipped.
    _expectFalse(
      ViewportGeometry.shouldQueueForScan(
        ViewportZone.topEdge,
        bottom: 84,
        isScrollingDown: true,
        stickyHeaderPx: 54,
      ),
      'thin sliver beneath sticky header should skip when scrolling down',
    );
    // Compact / enlarged-font viewport (418px tall) still preloads at least 1600px ahead.
    _expect(
      ViewportGeometry.classifyRect(
        top: 1500,
        bottom: 1850,
        width: 500,
        height: 350,
        viewportHeight: 418,
        stickyHeaderPx: 54,
      ),
      ViewportZone.belowPreload,
      'compact viewport keeps 1600px minimum lookahead',
    );
    // Element right on the bottom edge (+10px below vh) stays in `visible` (anchored),
    // not unanchored `belowPreload`.
    _expect(
      ViewportGeometry.classifyRect(
        top: 428,
        bottom: 600,
        width: 500,
        height: 172,
        viewportHeight: 418,
        stickyHeaderPx: 54,
      ),
      ViewportZone.visible,
      'element within belowSafeBufferPx stays anchor-protected',
    );
  });

  await _test('ViewportGeometry never queues above-viewport or farBelow posts', () {
    _expectFalse(
      ViewportGeometry.shouldQueueForScan(
        ViewportZone.above,
        bottom: -10,
        isScrollingDown: true,
      ),
      'above should never be queued',
    );
    _expectFalse(
      ViewportGeometry.shouldQueueForScan(
        ViewportZone.farBelow,
        bottom: 4000,
        isScrollingDown: true,
      ),
      'farBelow should wait until user scrolls closer',
    );
    _expectFalse(
      ViewportGeometry.shouldQueueForScan(
        ViewportZone.topEdge,
        bottom: 24,
        isScrollingDown: true,
      ),
      'tiny topEdge sliver while scrolling down should be skipped',
    );
    _expectTrue(
      ViewportGeometry.shouldQueueForScan(
        ViewportZone.topEdge,
        bottom: 24,
        isScrollingDown: false,
      ),
      'topEdge while scrolling up should be queued',
    );
    _expectTrue(
      ViewportGeometry.shouldQueueForScan(
        ViewportZone.belowPreload,
        bottom: 1400,
        isScrollingDown: true,
      ),
      'belowPreload should be prefetched safely below the fold',
    );
  });

  await _test('ViewportGeometry.decideInjectionAction guards against mid-scroll jumps', () {
    _expect(
      ViewportGeometry.decideInjectionAction(
        ViewportZone.above,
        isUserScrolling: false,
        isScrollingDown: true,
        bottom: -5,
      ),
      InjectionAction.dropAndUnlock,
      'post that scrolled above while in flight must drop DOM write',
    );
    _expect(
      ViewportGeometry.decideInjectionAction(
        ViewportZone.belowPreload,
        isUserScrolling: true,
        isScrollingDown: true,
        bottom: 1500,
      ),
      InjectionAction.injectWithoutAnchor,
      'below-viewport post is safe to inject even mid-scroll',
    );
    _expect(
      ViewportGeometry.decideInjectionAction(
        ViewportZone.visible,
        isUserScrolling: true,
        isScrollingDown: true,
        bottom: 400,
      ),
      InjectionAction.deferUntilIdle,
      'visible post defers DOM write while user is actively scrolling',
    );
    _expect(
      ViewportGeometry.decideInjectionAction(
        ViewportZone.visible,
        isUserScrolling: false,
        isScrollingDown: true,
        bottom: 400,
      ),
      InjectionAction.injectWithAnchor,
      'visible post injects with anchor lock when scroll is idle',
    );
    _expect(
      ViewportGeometry.decideInjectionAction(
        ViewportZone.above,
        isUserScrolling: true,
        isScrollingDown: true,
        bottom: -5,
        isSubtitle: true,
      ),
      InjectionAction.injectNow,
      'subtitles always inject immediately',
    );
  });

  await _test('ViewportGeometry.computeAnchorCompensation applies deadband & jump guard', () {
    _expect(
      ViewportGeometry.computeAnchorCompensation(anchorTopBefore: 120, anchorTopAfter: 120.5),
      0.0,
    );
    _expect(
      ViewportGeometry.computeAnchorCompensation(anchorTopBefore: 120, anchorTopAfter: 265),
      145.0,
    );
    _expect(
      ViewportGeometry.computeAnchorCompensation(anchorTopBefore: 120, anchorTopAfter: 5000),
      0.0,
      'unrealistic jump should be ignored',
    );
  });

  // --- TextAnalyzer ---
  await _test('TextAnalyzer site & route detection', () {
    _expect(TextAnalyzer.detectSite('x.com'), TargetSite.x);
    _expect(TextAnalyzer.detectSite('mobile.twitter.com'), TargetSite.x);
    _expect(TextAnalyzer.detectSite('www.youtube.com'), TargetSite.youtube);
    _expect(TextAnalyzer.detectSite('news.ycombinator.com'), TargetSite.general);

    _expectTrue(TextAnalyzer.isExcludedPage('x.com', '/notifications'), 'exclude /notifications');
    _expectFalse(
      TextAnalyzer.isExcludedPage('x.com', '/notifications/device_follow'),
      'keep /notifications subpaths',
    );
    _expectTrue(TextAnalyzer.isXTrendingPath('/i/trending/123'), 'detect trending');
    _expectTrue(TextAnalyzer.isXGrokPath('/i/grok'), 'detect grok');
    _expectTrue(
      TextAnalyzer.isGoogleSearchPage('www.google.co.jp', '/search'),
      'detect regional Google Search',
    );
  });

  await _test('TextAnalyzer counts translatable units across Latin, CJK, and Thai', () {
    _expect(TextAnalyzer.countTranslatableUnits('Hello world from @user https://x.com 2026'), 3);
    _expect(TextAnalyzer.countTranslatableUnits('日本語のテスト文章です', langHint: 'ja'), 6);
    _expect(
      TextAnalyzer.countTranslatableUnits('今天天气真不错，我们去公园散步吧'),
      8,
      'Chinese Han text counts ~2 chars per unit for non-Chinese targets',
    );
  });

  await _test('TextAnalyzer.isAlreadyChinese distinguishes Chinese from Japanese/Korean', () {
    _expectTrue(
      TextAnalyzer.isAlreadyChinese('这是一个测试帖子，带有一些 emoji 🚀 和 AI 词汇'),
      'Chinese with English & emoji',
    );
    _expectTrue(
      TextAnalyzer.isAlreadyChinese('纯中文内容被错误标记成韩语', langHint: 'ko'),
      'Chinese mis-tagged as ko',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyChinese('これは日本語のテスト投稿です。', langHint: 'ja'),
      'Japanese is not Chinese',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyChinese('한국어 게시물 테스트입니다 漢字', langHint: 'ko'),
      'Korean is not Chinese',
    );
  });

  await _test('TextAnalyzer.isAlreadyEnglish skips English and translates all non-English', () {
    _expectTrue(
      TextAnalyzer.isAlreadyEnglish('The quick brown fox jumps over the lazy dog.'),
      'untagged English prose',
    );
    _expectTrue(
      TextAnalyzer.isAlreadyEnglish('Breaking update today', langHint: 'en'),
      'short English with lang="en"',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyEnglish('OpenAI 发布了全新的多模态模型', langHint: 'en'),
      'Chinese mixed with English brand even if mis-tagged lang="en"',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyEnglish('これは日本語のテスト投稿です。'),
      'Japanese translates to English',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyEnglish('Привет! Как дела сегодня в Москве?'),
      'Cyrillic translates to English',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyEnglish('El presidente habló con los líderes hoy.'),
      'untagged Spanish translates to English',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyEnglish('Der Bundeskanzler hat heute eine neue Entscheidung getroffen.'),
      'untagged German translates to English',
    );
    _expectFalse(
      TextAnalyzer.isAlreadyEnglish('Simple test post', langHint: 'fr'),
      'explicit lang="fr" translates to English',
    );
    _expectTrue(
      TextAnalyzer.isAlreadyTargetLanguage('This is already English text.', TargetLanguage.en),
      'isAlreadyTargetLanguage delegates to isAlreadyEnglish',
    );
    _expect(TargetLanguage.fromId('en-US'), TargetLanguage.en);
    _expect(TargetLanguage.detectFromLocales(['en-US', 'en']), TargetLanguage.en);
    _expectTrue(
      isUntranslatedEcho('Hello world today', 'hello world today', TargetLanguage.en),
      'English echo is discarded',
    );
    _expectTrue(
      isUntranslatedEcho('Привет мир сегодня', 'Привет мир сегодня', TargetLanguage.en),
      'Cyrillic echo is discarded',
    );
  });

  await _test('TextAnalyzer splits paragraphs and skips link-only citation paragraphs', () {
    final paras = TextAnalyzer.splitParagraphs('First paragraph.\n\nSecond paragraph.\r\n\r\nhttps://example.com');
    _expect(paras.length, 3);
    _expectTrue(TextAnalyzer.isLinkOnlyParagraph('https://example.com ssa.gov/news/…'), 'link only');
    _expectFalse(TextAnalyzer.isLinkOnlyParagraph('Read more at https://example.com'), 'has prose');
  });

  // --- CaptionNormalizer ---
  await _test('CaptionNormalizer normalizes ALL-CAPS while preserving acronyms and VTT tags', () {
    _expect(
      CaptionNormalizer.normalizeCaptionCase('THIS IS CNN BREAKING NEWS.'),
      'This is CNN breaking news.',
    );
    _expect(
      CaptionNormalizer.normalizeCaptionCase("I'M WITH THE FBI IN THE USA. NOW, I NEED BACKUP!"),
      "I'm with the FBI in the USA. Now, I need backup!",
    );
    _expect(CaptionNormalizer.normalizeCaptionCase('Mixed case stays.'), 'Mixed case stays.');
    _expect(CaptionNormalizer.normalizeCaptionCase('NASA'), 'NASA');

    const rawVtt =
        '<X-word-ms ms=160,140 character_ranges=0-4,5-7>THIS IS CNN BREAKING NEWS.</X-word-ms>';
    final normalized = CaptionNormalizer.normalizeVttCueCase(rawVtt);
    _expect(
      normalized,
      '<X-word-ms ms=160,140 character_ranges=0-4,5-7>This is CNN breaking news.</X-word-ms>',
    );
    _expect(normalized.length, rawVtt.length, 'must preserve exact 1:1 character offsets');
  });

  // --- BilinguaXConfig ---
  await _test('BilinguaXConfig domain normalization and Blacklist > Whitelist > Manual precedence', () {
    _expect(BilinguaXConfig.normalizeDomain('HTTPS://*.Example.COM:8080/path?x=1'), 'example.com');
    _expectTrue(BilinguaXConfig.matchesDomain('sub.x.com', 'x.com'), 'subdomain match');
    _expectFalse(BilinguaXConfig.matchesDomain('notx.com', 'x.com'), 'suffix must not match');

    const cfg = BilinguaXConfig(
      whitelistDomains: ['x.com', 'mail.google.com'],
      blacklistDomains: ['mail.google.com'],
    );
    _expect(cfg.resolveDomainPolicy('mail.google.com'), DomainPolicy.blacklisted);
    _expect(cfg.resolveDomainPolicy('mobile.x.com'), DomainPolicy.whitelisted);
    _expect(cfg.resolveDomainPolicy('example.org'), DomainPolicy.manual);
  });

  // --- TranslationCache ---
  await _test('TranslationCache LRU eviction, normalization, and hydration', () async {
    final cache = TranslationCache(
      shortMaxEntries: 2,
      longMaxEntries: 2,
      saveDebounce: const Duration(milliseconds: 5),
      loadShort: () async => {'google::zh-CN::hello': '你好'},
    );
    await cache.ensureLoaded();
    _expect(cache.get(TranslateProvider.google, 'Hello!', target: TargetLanguage.zhCN), '你好');
    _expect(cache.get(TranslateProvider.google, 'Hello?', target: TargetLanguage.zhCN), null, '? preserved');

    cache.put(TranslateProvider.google, 'Yes', '是', target: TargetLanguage.zhCN);
    // Touch 'hello' so 'yes' becomes LRU, then insert 'thanks' to evict 'yes'.
    cache.get(TranslateProvider.google, 'hello', target: TargetLanguage.zhCN);
    cache.put(TranslateProvider.google, 'Thanks', '谢谢', target: TargetLanguage.zhCN);
    _expect(cache.shortSize, 2);
    _expect(cache.get(TranslateProvider.google, 'hello', target: TargetLanguage.zhCN), '你好');
    _expect(cache.get(TranslateProvider.google, 'yes', target: TargetLanguage.zhCN), null);
    _expect(cache.get(TranslateProvider.google, 'thanks', target: TargetLanguage.zhCN), '谢谢');
  });

  // --- DailyStats ---
  await _test('DailyStats tracks hits, providers, and rolls over at 4:00 AM', () async {
    var now = DateTime(2026, 12, 30, 10, 0);
    final stats = DailyStats(clock: () => now);
    stats.recordBatch(
      provider: TranslateProvider.google,
      apiCalls: 2,
      translatedItems: 4,
      charsSent: 320,
      shortCacheHits: 3,
      longCacheHits: 1,
    );
    _expect(stats.date, '2026-12-30');
    _expect(stats.apiRequests, 2);
    _expect(stats.googleRequests, 2);
    _expect(stats.cacheHits, 4);
    _expect(stats.hitRatePercent, 50);

    // After midnight but before 4:00 AM: still belongs to 2026-12-30.
    now = DateTime(2026, 12, 31, 3, 59);
    _expect(stats.date, '2026-12-30');
    _expect(stats.apiRequests, 2, 'counters stay intact before 4:00 AM');

    // At 4:00 AM: rolls over to 2026-12-31 and resets counters.
    now = DateTime(2026, 12, 31, 4, 0);
    _expect(stats.date, '2026-12-31');
    _expect(stats.apiRequests, 0, 'counters reset at 4:00 AM');

    // Year/month boundary before 4:00 AM maps to previous day.
    _expect(DailyStats.formatStatsDate(DateTime(2027, 1, 1, 2, 30)), '2026-12-31');
  });

  // --- Translator & MyMemory ---
  await _test('Translator chunking, script bucketing, and echo detection', () {
    final chunks = chunkTextsForBatch(['aaaa', 'bbbb', 'cccc'], maxItems: 2, maxChars: 100);
    _expect(chunks.length, 2);
    _expect(chunks.first.length, 2);

    _expect(classifyScriptBucket('안녕하세요 테스트입니다'), 'ko');
    _expect(classifyScriptBucket('これはテストです'), 'ja');
    _expect(classifyScriptBucket('hello world 测试'), 'mixed-zh');
    _expectTrue(
      isUntranslatedEcho('This is an English sentence', 'This is an English sentence', TargetLanguage.zhCN),
      'echoed English to zhCN',
    );
  });

  await _test('MyMemoryTranslator splits long text and prefers neural MT matches', () {
    final parts = MyMemoryTranslator.splitForQueryLimit(
      'Sentence one is fairly long. Sentence two is also quite long. Sentence three ends it.',
      maxChars: 45,
    );
    _expectTrue(parts.length >= 2 && parts.every((p) => p.length <= 45), 'chunks respect maxChars');

    final parsed = MyMemoryTranslator.parseResponseBody('''
    {
      "responseStatus": 200,
      "responseData": {"translatedText": "crowd guess"},
      "matches": [
        {"id": 123, "created-by": "user", "translation": "noisy"},
        {"id": 0, "created-by": "MT!", "translation": "神经机器翻译"}
      ]
    }
    ''');
    _expect(parsed, '神经机器翻译');

    _expectThrows<StateError>(
      () => MyMemoryTranslator.parseResponseBody('{"quotaFinished": true}'),
      'quotaFinished must throw StateError',
    );
  });

  // --- YouTubeCaptionCues ---
  await _test('YouTubeCaptionCues extracts IDs, picks JSON3 URLs, and parses JSON3/XML/VTT', () {
    _expect(extractYouTubeVideoId('https://www.youtube.com/watch?v=abc123XYZ'), 'abc123XYZ');
    _expect(extractYouTubeVideoId('https://www.youtube.com/shorts/shortId99'), 'shortId99');

    final best = pickLatestTimedTextUrl([
      'https://www.youtube.com/api/timedtext?v=vid1&fmt=srv3',
      'https://www.youtube.com/api/timedtext?v=vid1&fmt=json3',
      'https://www.youtube.com/api/timedtext?v=other&fmt=json3',
    ], videoId: 'vid1');
    _expect(best, 'https://www.youtube.com/api/timedtext?v=vid1&fmt=json3');

    final json3Cues = parseYouTubeTimedText(
      '{"events":[{"tStartMs":1000,"dDurationMs":2000,"segs":[{"utf8":"Hello "},{"utf8":"world"}]}]}',
    );
    _expect(json3Cues.length, 1);
    _expect(json3Cues.first.text, 'Hello world');

    final xmlCues = parseYouTubeTimedText(
      '<transcript><text start="1.5" dur="2.0">Tom &amp; Jerry&#39;s</text></transcript>',
    );
    _expect(xmlCues.length, 1);
    _expect(xmlCues.first.text, "Tom & Jerry's");

    final vttCues = parseYouTubeTimedText(
      'WEBVTT\n\n00:00:01.000 --> 00:00:03.500\nLine one\nLine two\n',
    );
    _expect(vttCues.length, 1);
    _expect(vttCues.first.text, 'Line one Line two');
  });

  await _test('YouTubeCaptionCues matches rolling ASR, 3-line transitions, and overlapping durations', () {
    final asrCues = parseYouTubeTimedText('''
    {
      "events": [
        {"tStartMs": 0, "dDurationMs": 412054, "id": 1, "wpWinPosId": 1, "wsWinStyleId": 1},
        {"tStartMs": 219, "dDurationMs": 5081, "wWinId": 1, "segs": [
          {"utf8": "Is"}, {"utf8": " this", "tOffsetMs": 200},
          {"utf8": " the", "tOffsetMs": 560}, {"utf8": " end", "tOffsetMs": 800},
          {"utf8": " of", "tOffsetMs": 1121}, {"utf8": " Android", "tOffsetMs": 1401},
          {"utf8": " emulators?", "tOffsetMs": 1800}
        ]},
        {"tStartMs": 3210, "dDurationMs": 2090, "wWinId": 1, "aAppend": 1, "segs": [{"utf8": "\\n"}]},
        {"tStartMs": 3220, "dDurationMs": 5040, "wWinId": 1, "segs": [
          {"utf8": "They"}, {"utf8": " have", "tOffsetMs": 160},
          {"utf8": " been", "tOffsetMs": 319}, {"utf8": " so", "tOffsetMs": 879},
          {"utf8": " much", "tOffsetMs": 1120}, {"utf8": " pain", "tOffsetMs": 1439},
          {"utf8": " over", "tOffsetMs": 1760}, {"utf8": " the", "tOffsetMs": 1919}
        ]},
        {"tStartMs": 5290, "dDurationMs": 2970, "wWinId": 1, "aAppend": 1, "segs": [{"utf8": "\\n"}]},
        {"tStartMs": 5300, "dDurationMs": 6160, "wWinId": 1, "segs": [
          {"utf8": "past"}, {"utf8": " years", "tOffsetMs": 359},
          {"utf8": " and", "tOffsetMs": 680}, {"utf8": " over", "tOffsetMs": 879},
          {"utf8": " the", "tOffsetMs": 1000}, {"utf8": " past", "tOffsetMs": 1160},
          {"utf8": " decade", "tOffsetMs": 1520}, {"utf8": " with", "tOffsetMs": 2439}
        ]}
      ]
    }
    ''');
    _expect(asrCues.length, 3, 'newline-only append events should be ignored');

    // Overlapping dDurationMs: at 5.5s, cue 1 and cue 2 are active (not cue 0).
    _expect(findYouTubeActiveCueIndex(asrCues, 5.5), 1);

    // Single streaming first line matches cue 0 by word prefix.
    final m0 = matchYouTubeCaptionCues(
      asrCues,
      visualLines: ['Is this the'],
      fullText: 'Is this the',
      currentTime: 0.9,
    );
    _expectTrue(m0 != null && m0.indices.length == 1 && m0.indices.first == 0, 'prefix cue 0');

    // Two-line rollup (complete top line + partial bottom line) matches [cue 0, cue 1].
    final m01 = matchYouTubeCaptionCues(
      asrCues,
      visualLines: ['Is this the end of Android emulators?', 'They have been'],
      fullText: 'Is this the end of Android emulators? They have been',
      currentTime: 3.6,
    );
    _expectTrue(
      m01 != null && m01.indices.length == 2 && m01.indices[0] == 0 && m01.indices[1] == 1,
      '2-line rollup matches [0, 1]',
    );

    // Brief 3-line scroll-out transition caps to latest 2 cues [cue 1, cue 2].
    final m12 = matchYouTubeCaptionCues(
      asrCues,
      visualLines: [
        'Is this the end of Android emulators?',
        'They have been so much pain over the',
        'past',
      ],
      fullText: 'Is this the end of Android emulators? They have been so much pain over the past',
      currentTime: 5.32,
    );
    _expectTrue(
      m12 != null && m12.indices.length == 2 && m12.indices[0] == 1 && m12.indices[1] == 2,
      '3-line transition caps to [1, 2]',
    );

    // Narrow-player line wrap merges adjacent visual lines back into a single cue.
    final wrapped = matchYouTubeCaptionCues(
      asrCues,
      visualLines: ['They have been so much', 'pain over the'],
      fullText: 'They have been so much pain over the',
      currentTime: 5.2,
    );
    _expectTrue(
      wrapped != null && wrapped.indices.length == 1 && wrapped.indices.first == 1,
      'wrapped lines resolve to cue 1',
    );

    // Unrecognized track text returns null so caller falls back safely.
    final mismatch = matchYouTubeCaptionCues(
      asrCues,
      visualLines: ['Completely different caption track'],
      fullText: 'Completely different caption track',
      currentTime: 3.6,
    );
    _expect(mismatch, null, 'unmatched caption text must return null');
  });

  print('Unit tests finished: $_passed passed, $_failed failed.');
  if (_failed > 0) {
    throw StateError('$_failed unit test(s) failed.');
  }
}

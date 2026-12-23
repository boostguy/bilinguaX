import test from 'node:test';
import assert from 'node:assert/strict';
import {
  BATCH_DELIMITER,
  DEFAULT_CONFIG,
  chunkTextsForBatch,
  countEnglishWords,
  evaluateNode,
  isPredominantlyCjk,
  normalizeDomain,
  parseDomainList,
  resolveDomainPolicy,
  splitBatchTranslation,
  splitParagraphs,
  summarizeDecisions,
} from './bilinguaxEngine';

test('countEnglishWords ignores URLs, handles, hashtags, and numbers', () => {
  assert.equal(countEnglishWords('Hello world from BilinguaX!'), 4);
  assert.equal(countEnglishWords('Check https://x.com/home @clairelin_dev #dart 2026'), 1);
  assert.equal(countEnglishWords("Don't overwrite original English sentences."), 5);
  assert.equal(countEnglishWords('123 · 4.2K · 9,800'), 0);
});

test('isPredominantlyCjk skips Chinese but allows Japanese and Korean', () => {
  assert.equal(isPredominantlyCjk('這是繁體中文句子'), true);
  assert.equal(isPredominantlyCjk('Keep original English text visible'), false);
  assert.equal(isPredominantlyCjk('這是繁體中文 Bilingual'), true);
  assert.equal(isPredominantlyCjk('Read about 台灣 inside an English essay'), false);
  assert.equal(isPredominantlyCjk('観光ビザの申請は不要ですが、入国カードの提出は必要です。', 'ja'), false);
  assert.equal(isPredominantlyCjk('東京駅到着', 'ja'), false);
  assert.equal(isPredominantlyCjk('안녕하세요 오늘 날씨가 정말 좋네요'), false);
});

test('evaluateNode translates real X posts (no lang) and Japanese/Korean/Spanish/Hebrew comments', () => {
  const englishXPost = evaluateNode(
    {
      text: 'Japanese nationals visiting Taiwan for tourism, business, or other purposes are exempt from visa requirements for stays of 90 days or less.\ntwac.immigration.gov.tw\n\nPlease be careful not to accidentally use a fake site!!🫡',
      tagName: 'div',
      kind: 'x_post',
      insideMainContent: true,
    },
    DEFAULT_CONFIG,
  );
  assert.equal(englishXPost.shouldTranslate, true);

  const jpComment = evaluateNode(
    {
      text: '観光ビザの申請は不要ですが、入国カードの提出は必要です。\n\n空港で紙の入国カードに記入してもいいですし、オンラインで事前に登録することもできます👌',
      tagName: 'div',
      kind: 'x_post',
      lang: 'ja',
      insideMainContent: true,
    },
    DEFAULT_CONFIG,
  );
  assert.equal(jpComment.shouldTranslate, true);
  assert.ok(jpComment.wordCount >= 10);

  const koComment = evaluateNode(
    {
      text: '안녕하세요 오늘 대만 여행 정보 공유해주셔서 감사합니다',
      tagName: 'div',
      kind: 'x_post',
      lang: 'ko',
      insideMainContent: true,
    },
    DEFAULT_CONFIG,
  );
  assert.equal(koComment.shouldTranslate, true);

  const esComment = evaluateNode(
    {
      text: '¡Gracias por compartir esta información tan útil sobre Taiwán!',
      tagName: 'div',
      kind: 'x_post',
      lang: 'es',
      insideMainContent: true,
    },
    DEFAULT_CONFIG,
  );
  assert.equal(esComment.shouldTranslate, true);

  const heComment = evaluateNode(
    {
      text: 'תודה רבה על המידע החשוב הזה לטיול בטייוואן',
      tagName: 'div',
      kind: 'x_post',
      lang: 'he',
      insideMainContent: true,
    },
    DEFAULT_CONFIG,
  );
  assert.equal(heComment.shouldTranslate, true);

  const shortJpUi = evaluateNode(
    {
      text: '返信',
      tagName: 'div',
      kind: 'x_post',
      lang: 'ja',
      insideMainContent: true,
    },
    DEFAULT_CONFIG,
  );
  assert.equal(shortJpUi.shouldTranslate, false);
  assert.equal(shortJpUi.category, 'skipped_short');
});

test('evaluateNode excludes UI components and navigation links', () => {
  const navDecision = evaluateNode(
    { text: 'Explore notifications and bookmarks now', tagName: 'nav', kind: 'nav_link', insideUiContainer: true },
    DEFAULT_CONFIG,
  );
  assert.equal(navDecision.shouldTranslate, false);
  assert.equal(navDecision.category, 'skipped_ui');

  const btnDecision = evaluateNode(
    { text: 'Subscribe to receive weekly engineering updates', tagName: 'button', kind: 'ui_control', insideUiContainer: true },
    DEFAULT_CONFIG,
  );
  assert.equal(btnDecision.shouldTranslate, false);
  assert.equal(btnDecision.category, 'skipped_ui');
});

test('evaluateNode enforces configurable minWords for short spans and divs', () => {
  const shortSpan = evaluateNode(
    { text: 'Read more here', tagName: 'span', kind: 'short_label', insideMainContent: true },
    DEFAULT_CONFIG,
  );
  assert.equal(shortSpan.shouldTranslate, false);
  assert.equal(shortSpan.category, 'skipped_short');
  assert.equal(shortSpan.wordCount, 3);

  const allowedWithLowerMin = evaluateNode(
    { text: 'Read more here', tagName: 'span', kind: 'short_label', insideMainContent: true },
    { ...DEFAULT_CONFIG, minWords: 2 },
  );
  assert.equal(allowedWithLowerMin.shouldTranslate, true);
  assert.equal(allowedWithLowerMin.category, 'translated');
  assert.equal(allowedWithLowerMin.reason, 'Append <div> (3 words)');
});

test('evaluateNode allows short video subtitles when allowShortSubtitles is enabled', () => {
  const subAllowed = evaluateNode(
    { text: 'Wait a second.', tagName: 'span', kind: 'youtube_subtitle', insideMainContent: true },
    { ...DEFAULT_CONFIG, minWords: 6, allowShortSubtitles: true },
  );
  assert.equal(subAllowed.shouldTranslate, true);

  const subSkipped = evaluateNode(
    { text: 'Wait a second.', tagName: 'span', kind: 'youtube_subtitle', insideMainContent: true },
    { ...DEFAULT_CONFIG, minWords: 6, allowShortSubtitles: false },
  );
  assert.equal(subSkipped.shouldTranslate, false);
  assert.equal(subSkipped.category, 'skipped_short');
});

test('evaluateNode respects disabled state and always translates core X posts', () => {
  const xPost = evaluateNode(
    { text: 'This is a long enough English post for translation.', tagName: 'div', kind: 'x_post', insideMainContent: true },
    DEFAULT_CONFIG,
  );
  assert.equal(xPost.shouldTranslate, true);

  const paused = evaluateNode(
    { text: 'This is a long enough English post for translation.', tagName: 'div', kind: 'x_post', insideMainContent: true },
    { ...DEFAULT_CONFIG, enabled: false },
  );
  assert.equal(paused.shouldTranslate, false);
  assert.equal(paused.category, 'disabled');
});

test('chunkTextsForBatch bounds batches by maxItems and maxChars', () => {
  const byItems = chunkTextsForBatch(['one', 'two', 'three', 'four', 'five'], 2, 100);
  assert.deepEqual(byItems, [['one', 'two'], ['three', 'four'], ['five']]);

  const byChars = chunkTextsForBatch(['abcdefghij', 'klmnopqrst', 'uvwx'], 10, 22);
  assert.deepEqual(byChars, [['abcdefghij'], ['klmnopqrst'], ['uvwx']]);
});

test('splitBatchTranslation aligns matched segments and rejects mismatched counts', () => {
  const joined = ['第一段翻譯', '第二段翻譯', '第三段翻譯'].join(BATCH_DELIMITER);
  assert.deepEqual(splitBatchTranslation(joined, 3), ['第一段翻譯', '第二段翻譯', '第三段翻譯']);
  assert.equal(splitBatchTranslation('只有一段', 2), null);
  assert.equal(splitBatchTranslation(['甲', ''].join(BATCH_DELIMITER), 2), null);
});

test('splitParagraphs splits multi-paragraph posts cleanly and fits in 1 batch', () => {
  const longPost = [
    "Paragraph one introduces the main idea.",
    "Paragraph two adds context and evidence.",
    "Paragraph three has trailing spaces before break. ",
    "Paragraph four concludes the thought.",
  ].join('\n\n');
  const paragraphs = splitParagraphs(longPost);
  assert.equal(paragraphs.length, 4);
  assert.equal(paragraphs[2], 'Paragraph three has trailing spaces before break.');

  const crlfAndNbsp = "First para.\r\n\u00a0\r\nSecond para.\r\rThird para.";
  assert.deepEqual(splitParagraphs(crlfAndNbsp), ['First para.', 'Second para.', 'Third para.']);

  const chunks = chunkTextsForBatch(paragraphs, 30, 4500);
  assert.equal(chunks.length, 1);
});

test('summarizeDecisions counts categories accurately', () => {
  const summary = summarizeDecisions([
    { shouldTranslate: true, wordCount: 8, reason: 'ok', category: 'translated' },
    { shouldTranslate: true, wordCount: 12, reason: 'ok', category: 'translated' },
    { shouldTranslate: false, wordCount: 2, reason: 'ui', category: 'skipped_ui' },
    { shouldTranslate: false, wordCount: 3, reason: 'short', category: 'skipped_short' },
  ]);
  assert.deepEqual(summary, { translated: 2, skippedUi: 1, skippedShort: 1 });
});

test('normalizeDomain, parseDomainList, and resolveDomainPolicy enforce Blacklist > Whitelist > Manual', () => {
  assert.equal(normalizeDomain('https://*.X.com:443/home?foo=1'), 'x.com');
  assert.equal(normalizeDomain('  Mail.Google.COM.  '), 'mail.google.com');
  assert.deepEqual(
    parseDomainList('https://x.com/home, youtube.com\nX.COM; *.reddit.com'),
    ['x.com', 'youtube.com', 'reddit.com'],
  );

  const policyConfig = {
    whitelistDomains: ['x.com', 'youtube.com', 'docs.example.com'],
    blacklistDomains: ['mail.google.com', 'docs.example.com'],
  };
  assert.equal(resolveDomainPolicy('mobile.x.com', policyConfig), 'whitelisted');
  assert.equal(resolveDomainPolicy('www.youtube.com', policyConfig), 'whitelisted');
  assert.equal(resolveDomainPolicy('mail.google.com', policyConfig), 'blacklisted');
  assert.equal(resolveDomainPolicy('docs.example.com', policyConfig), 'blacklisted');
  assert.equal(resolveDomainPolicy('en.wikipedia.org', policyConfig), 'manual');
});

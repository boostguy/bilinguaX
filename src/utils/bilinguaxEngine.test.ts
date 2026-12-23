import test from 'node:test';
import assert from 'node:assert/strict';
import {
  BATCH_DELIMITER,
  DEFAULT_CONFIG,
  chunkTextsForBatch,
  countEnglishWords,
  evaluateNode,
  isPredominantlyCjk,
  splitBatchTranslation,
  summarizeDecisions,
} from './bilinguaxEngine';

test('countEnglishWords ignores URLs, handles, hashtags, and numbers', () => {
  assert.equal(countEnglishWords('Hello world from BilinguaX!'), 4);
  assert.equal(countEnglishWords('Check https://x.com/home @clairelin_dev #dart 2026'), 1);
  assert.equal(countEnglishWords("Don't overwrite original English sentences."), 5);
  assert.equal(countEnglishWords('123 · 4.2K'), 0);
});

test('isPredominantlyCjk detects Traditional Chinese strings accurately', () => {
  assert.equal(isPredominantlyCjk('這是繁體中文句子'), true);
  assert.equal(isPredominantlyCjk('Keep original English text visible'), false);
  assert.equal(isPredominantlyCjk('這是繁體中文 Bilingual'), true);
  assert.equal(isPredominantlyCjk('Read about 台灣 inside an English essay'), false);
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

test('summarizeDecisions counts categories accurately', () => {
  const summary = summarizeDecisions([
    { shouldTranslate: true, wordCount: 8, reason: 'ok', category: 'translated' },
    { shouldTranslate: true, wordCount: 12, reason: 'ok', category: 'translated' },
    { shouldTranslate: false, wordCount: 2, reason: 'ui', category: 'skipped_ui' },
    { shouldTranslate: false, wordCount: 3, reason: 'short', category: 'skipped_short' },
  ]);
  assert.deepEqual(summary, { translated: 2, skippedUi: 1, skippedShort: 1 });
});

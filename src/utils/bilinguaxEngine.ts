export type TranslateProvider = 'google' | 'bing';
export type SceneMode = 'x' | 'youtube' | 'article' | 'tester';

export type NodeKind =
  | 'x_post'
  | 'x_subtitle'
  | 'youtube_subtitle'
  | 'youtube_description'
  | 'youtube_comment'
  | 'article_body'
  | 'article_heading'
  | 'ui_control'
  | 'nav_link'
  | 'short_label'
  | 'custom_span';

export interface BilinguaXConfig {
  enabled: boolean;
  provider: TranslateProvider;
  minWords: number;
  allowShortSubtitles: boolean;
  skipUiComponents: boolean;
  enableLogging: boolean;
  subtitleFontSize: number;
  highlightSkipped: boolean;
  translationOpacity: number;
  translationFontScale: number;
  showLanguageHint: boolean;
}

export const DEFAULT_CONFIG: BilinguaXConfig = {
  enabled: true,
  provider: 'google',
  minWords: 5,
  allowShortSubtitles: true,
  skipUiComponents: true,
  enableLogging: false,
  subtitleFontSize: 24,
  highlightSkipped: false,
  translationOpacity: 88,
  translationFontScale: 94,
  showLanguageHint: false,
};

export interface FilterCandidate {
  text: string;
  tagName: string;
  kind: NodeKind;
  insideMainContent?: boolean;
  insideUiContainer?: boolean;
  alreadyTranslated?: boolean;
}

export interface FilterDecision {
  shouldTranslate: boolean;
  wordCount: number;
  reason: string;
  category: 'translated' | 'skipped_ui' | 'skipped_short' | 'skipped_scope' | 'skipped_lang' | 'disabled';
}

const UI_TAGS = new Set([
  'nav',
  'header',
  'footer',
  'button',
  'aside',
  'select',
  'input',
  'textarea',
  'label',
  'code',
  'pre',
  'script',
  'style',
  'kbd',
]);

const URL_PATTERN = /https?:\/\/\S+/gi;
const HANDLE_OR_TAG_PATTERN = /(^|\s)[@#][\w_]+/g;
const NUMERIC_TOKEN_PATTERN = /\b\d+(?:\.\d+)?[A-Za-z]*\b/g;
const CJK_PATTERN = /[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/g;
const ENGLISH_WORD_PATTERN = /[A-Za-z]+(?:['’][A-Za-z]+)*/g;

export const BATCH_DELIMITER = '\n\n⸻\n\n';
const BATCH_SPLIT_PATTERN = /\s*⸻\s*/;

/**
 * Counts meaningful English words while ignoring URLs, @handles, #hashtags,
 * standalone punctuation, and numeric counters.
 */
export function countEnglishWords(text: string): number {
  const cleaned = text
    .replace(URL_PATTERN, ' ')
    .replace(HANDLE_OR_TAG_PATTERN, ' ')
    .replace(NUMERIC_TOKEN_PATTERN, ' ')
    .trim();
  if (!cleaned) return 0;
  const matches = cleaned.match(ENGLISH_WORD_PATTERN);
  return matches ? matches.length : 0;
}

/**
 * Returns true if the text is already predominantly CJK (Traditional/Simplified
 * Chinese, Japanese Kanji) or lacks English prose worth translating.
 */
export function isPredominantlyCjk(text: string): boolean {
  const compact = text.replace(/\s+/g, '');
  if (!compact) return false;
  const cjkMatches = compact.match(CJK_PATTERN);
  if (!cjkMatches) return false;
  return cjkMatches.length / compact.length >= 0.25;
}

/**
 * Mirrors BilinguaX's Dart `DomFilter.evaluate()` decision rules deterministically.
 */
export function evaluateNode(candidate: FilterCandidate, config: BilinguaXConfig): FilterDecision {
  const trimmed = candidate.text.trim();
  const wordCount = countEnglishWords(trimmed);
  const tag = candidate.tagName.toLowerCase();

  if (!config.enabled) {
    return {
      shouldTranslate: false,
      wordCount,
      reason: 'Extension paused',
      category: 'disabled',
    };
  }

  if (candidate.alreadyTranslated) {
    return {
      shouldTranslate: false,
      wordCount,
      reason: 'Already contains appended translation',
      category: 'skipped_scope',
    };
  }

  if (!trimmed || wordCount === 0) {
    return {
      shouldTranslate: false,
      wordCount: 0,
      reason: 'No English words detected',
      category: 'skipped_lang',
    };
  }

  if (isPredominantlyCjk(trimmed)) {
    return {
      shouldTranslate: false,
      wordCount,
      reason: 'Already contains Chinese characters',
      category: 'skipped_lang',
    };
  }

  if (config.skipUiComponents) {
    if (
      UI_TAGS.has(tag) ||
      candidate.insideUiContainer ||
      candidate.kind === 'ui_control' ||
      candidate.kind === 'nav_link'
    ) {
      return {
        shouldTranslate: false,
        wordCount,
        reason: 'UI component excluded',
        category: 'skipped_ui',
      };
    }
  }

  // General pages must live inside main/article containers (not loose sidebar labels).
  if (
    (candidate.kind === 'short_label' || candidate.kind === 'custom_span') &&
    candidate.insideMainContent === false
  ) {
    return {
      shouldTranslate: false,
      wordCount,
      reason: 'Outside main content container',
      category: 'skipped_ui',
    };
  }

  const isSubtitle = candidate.kind === 'x_subtitle' || candidate.kind === 'youtube_subtitle';
  if (!(isSubtitle && config.allowShortSubtitles) && wordCount < config.minWords) {
    return {
      shouldTranslate: false,
      wordCount,
      reason: `Too short (${wordCount} ${wordCount === 1 ? 'word' : 'words'}, min ${config.minWords})`,
      category: 'skipped_short',
    };
  }

  return {
    shouldTranslate: true,
    wordCount,
    reason: `Append <div> (${wordCount} words)`,
    category: 'translated',
  };
}

/**
 * Splits a list of texts into bounded chunks for batched translate API calls.
 * Mirrors Dart `chunkTextsForBatch()` in `lib/services/translator.dart`.
 */
export function chunkTextsForBatch(
  texts: string[],
  maxItems: number,
  maxChars: number,
): string[][] {
  const chunks: string[][] = [];
  let current: string[] = [];
  let currentChars = 0;

  for (const text of texts) {
    const nextChars = currentChars + text.length + 6;
    if (current.length > 0 && (current.length >= maxItems || nextChars > maxChars)) {
      chunks.push(current);
      current = [];
      currentChars = 0;
    }
    current.push(text);
    currentChars += text.length + 6;
  }

  if (current.length > 0) {
    chunks.push(current);
  }
  return chunks;
}

/**
 * Splits a delimiter-joined batch response back into individual translations.
 * Returns null if the segment count mismatches so callers can fall back safely.
 */
export function splitBatchTranslation(joined: string, expectedCount: number): string[] | null {
  const parts = joined.split(BATCH_SPLIT_PATTERN).map((part) => part.trim());
  if (parts.length !== expectedCount || parts.some((part) => part.length === 0)) {
    return null;
  }
  return parts;
}

export function summarizeDecisions(decisions: FilterDecision[]): {
  translated: number;
  skippedUi: number;
  skippedShort: number;
} {
  let translated = 0;
  let skippedUi = 0;
  let skippedShort = 0;
  for (const d of decisions) {
    if (d.category === 'translated') translated += 1;
    else if (d.category === 'skipped_ui') skippedUi += 1;
    else if (d.category === 'skipped_short') skippedShort += 1;
  }
  return { translated, skippedUi, skippedShort };
}

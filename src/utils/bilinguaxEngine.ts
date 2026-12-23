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

export type DomainPolicy = 'blacklisted' | 'whitelisted' | 'manual';

export const DEFAULT_WHITELIST_DOMAINS = ['x.com', 'twitter.com', 'youtube.com'];
export const DEFAULT_BLACKLIST_DOMAINS = ['mail.proton.me', 'mail.google.com'];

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
  whitelistDomains: string[];
  blacklistDomains: string[];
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
  whitelistDomains: DEFAULT_WHITELIST_DOMAINS,
  blacklistDomains: DEFAULT_BLACKLIST_DOMAINS,
};

/**
 * Normalizes a domain rule or hostname into a bare lowercase domain.
 * Mirrors Dart `BilinguaXConfig.normalizeDomain()`.
 */
export function normalizeDomain(raw: string): string {
  let value = raw.trim().toLowerCase();
  if (!value) return '';

  value = value.replace(/^https?:\/\//, '');
  value = value.split(/[/?#]/)[0] ?? '';
  value = value.replace(/:\d+$/, '');
  value = value.replace(/^\*\./, '');
  value = value.replace(/^\.+|\.+$/g, '');

  if (!value || /\s/.test(value)) return '';
  return value;
}

/**
 * Parses newline, comma, semicolon, or whitespace-separated domain entries.
 */
export function parseDomainList(rawText: string): string[] {
  const result: string[] = [];
  const seen = new Set<string>();
  for (const token of rawText.split(/[\s,;]+/)) {
    const normalized = normalizeDomain(token);
    if (normalized && !seen.has(normalized)) {
      seen.add(normalized);
      result.push(normalized);
    }
  }
  return result;
}

export function matchesDomain(hostname: string, rule: string): boolean {
  const host = normalizeDomain(hostname);
  const pattern = normalizeDomain(rule);
  if (!host || !pattern) return false;
  return host === pattern || host.endsWith(`.${pattern}`);
}

/**
 * Resolves effective domain policy: Blacklist > Whitelist > Manual.
 */
export function resolveDomainPolicy(
  hostname: string,
  config: Pick<BilinguaXConfig, 'whitelistDomains' | 'blacklistDomains'>,
): DomainPolicy {
  if (config.blacklistDomains.some((rule) => matchesDomain(hostname, rule))) {
    return 'blacklisted';
  }
  if (config.whitelistDomains.some((rule) => matchesDomain(hostname, rule))) {
    return 'whitelisted';
  }
  return 'manual';
}

export interface FilterCandidate {
  text: string;
  tagName: string;
  kind: NodeKind;
  lang?: string;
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
const NUMERIC_TOKEN_PATTERN = /\b\d+(?:[.,]\d+)?[A-Za-z]*\b/g;
const HAN_PATTERN = /[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]/g;
const KANA_PATTERN = /[\u3040-\u309f\u30a0-\u30ff]/g;
const HANGUL_PATTERN = /[\uac00-\ud7af\u1100-\u11ff\u3130-\u318f]/g;
const THAI_PATTERN = /[\u0e00-\u0e7f]/g;
const SPACED_WORD_PATTERN = /[\p{L}]+(?:['’][\p{L}]+)*/gu;
const UNSPACED_STRIP_PATTERN =
  /[\u3040-\u309f\u30a0-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u0e00-\u0e7f]/g;

export const BATCH_DELIMITER = '\n\n⸻\n\n';
const BATCH_SPLIT_PATTERN = /\s*⸻\s*/;

function cleanForCounting(text: string): string {
  return text
    .replace(URL_PATTERN, ' ')
    .replace(HANDLE_OR_TAG_PATTERN, ' ')
    .replace(NUMERIC_TOKEN_PATTERN, ' ')
    .trim();
}

/**
 * Counts meaningful translatable word units across English, Spanish, Hebrew,
 * Arabic, Cyrillic, Korean, Japanese, and Thai scripts while ignoring URLs,
 * @handles, #hashtags, emojis, and numeric counters.
 */
export function countEnglishWords(text: string, langHint = ''): number {
  const cleaned = cleanForCounting(text);
  if (!cleaned) return 0;

  const lang = langHint.toLowerCase();
  const kanaCount = cleaned.match(KANA_PATTERN)?.length ?? 0;
  const hanCount = cleaned.match(HAN_PATTERN)?.length ?? 0;
  const thaiCount = cleaned.match(THAI_PATTERN)?.length ?? 0;
  const isJapanese = kanaCount > 0 || lang.startsWith('ja');

  const unspacedChars = (isJapanese ? kanaCount + hanCount : 0) + thaiCount;
  const remainder =
    unspacedChars > 0 ? cleaned.replace(UNSPACED_STRIP_PATTERN, ' ') : cleaned;

  const spacedWords = remainder.match(SPACED_WORD_PATTERN)?.length ?? 0;
  const unspacedUnits = unspacedChars > 0 ? Math.ceil(unspacedChars / 2) : 0;

  return spacedWords + unspacedUnits;
}

/**
 * Returns true if the text is already Chinese (skipping re-translation).
 * Japanese (Kana or lang="ja") and Korean (Hangul) are NOT treated as Chinese.
 */
export function isPredominantlyCjk(text: string, langHint = ''): boolean {
  const lang = langHint.toLowerCase();
  if (lang.startsWith('ja') || lang.startsWith('ko')) {
    return false;
  }
  if (KANA_PATTERN.test(text) || HANGUL_PATTERN.test(text)) {
    return false;
  }

  const compact = cleanForCounting(text).replace(/\s+/g, '');
  if (!compact) return false;
  const hanMatches = compact.match(HAN_PATTERN);
  if (!hanMatches) return false;
  return hanMatches.length / compact.length >= 0.25;
}

/**
 * Mirrors BilinguaX's Dart `DomFilter.evaluate()` decision rules deterministically.
 */
export function evaluateNode(candidate: FilterCandidate, config: BilinguaXConfig): FilterDecision {
  const trimmed = candidate.text.trim();
  const langHint = candidate.lang ?? '';
  const wordCount = countEnglishWords(trimmed, langHint);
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
      reason: 'No translatable text detected',
      category: 'skipped_lang',
    };
  }

  if (isPredominantlyCjk(trimmed, langHint)) {
    return {
      shouldTranslate: false,
      wordCount,
      reason: 'Already Chinese',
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

/**
 * Splits a multi-paragraph post separated by blank lines into clean paragraphs.
 * Mirrors Dart `DomFilter.splitParagraphs()`.
 */
export function splitParagraphs(rawText: string): string[] {
  return rawText
    .replace(/\r\n/g, '\n')
    .replace(/\r/g, '\n')
    .split(/\n[ \t\u00a0]*\n+/)
    .map((part) => part.trim())
    .filter((part) => part.length > 0);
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

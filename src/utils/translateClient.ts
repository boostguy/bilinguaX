import type { TranslateProvider } from './bilinguaxEngine';
import { getReferenceTranslation } from '../data/demoScenes';

export interface TranslationResult {
  translatedText: string | null;
  provider: TranslateProvider;
  source: 'live' | 'reference' | 'unavailable';
  message?: string;
}

const memoryCache = new Map<string, TranslationResult>();

export async function translateText(
  text: string,
  provider: TranslateProvider,
): Promise<TranslationResult> {
  const trimmed = text.trim();
  if (!trimmed) {
    return { translatedText: null, provider, source: 'unavailable', message: 'Empty text' };
  }

  const cacheKey = `${provider}::${trimmed}`;
  const cached = memoryCache.get(cacheKey);
  if (cached) return cached;

  try {
    const response = await fetch('/api/translate', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text: trimmed, provider }),
    });

    if (response.ok) {
      const data = (await response.json()) as {
        translatedText?: string | null;
        mode?: string;
        message?: string;
      };
      if (data.mode === 'live' && data.translatedText) {
        const result: TranslationResult = {
          translatedText: data.translatedText,
          provider,
          source: 'live',
        };
        memoryCache.set(cacheKey, result);
        return result;
      }
    }
  } catch {
    // Network or upstream proxy unavailable; fall back to bundled reference translation below.
  }

  const reference = getReferenceTranslation(trimmed, provider);
  if (reference) {
    const result: TranslationResult = {
      translatedText: reference,
      provider,
      source: 'reference',
    };
    memoryCache.set(cacheKey, result);
    return result;
  }

  return {
    translatedText: null,
    provider,
    source: 'unavailable',
    message: `${provider === 'google' ? 'Google' : 'Bing'} translation API is unreachable from this sandbox environment. The exported Dart extension calls it directly in Chrome.`,
  };
}

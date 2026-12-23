import express from 'express';
import path from 'path';
import { fileURLToPath } from 'url';
import { createServer as createViteServer } from 'vite';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

type Provider = 'google' | 'bing';

const BATCH_DELIMITER = '\n\n⸻\n\n';
const BATCH_SPLIT_PATTERN = /\s*⸻\s*/;

interface BingTokenCache {
  token: string;
  expiresAt: number;
}

let bingTokenCache: BingTokenCache | null = null;

async function fetchWithTimeout(url: string, init: RequestInit = {}, timeoutMs = 4500): Promise<Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...init, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

async function translateWithGoogle(text: string): Promise<string> {
  const url = new URL('https://translate.googleapis.com/translate_a/single');
  url.searchParams.set('client', 'gtx');
  url.searchParams.set('sl', 'en');
  url.searchParams.set('tl', 'zh-TW');
  url.searchParams.set('dt', 't');
  url.searchParams.set('q', text);

  const res = await fetchWithTimeout(url.toString(), {
    headers: { 'User-Agent': 'Mozilla/5.0' },
  });
  if (!res.ok) {
    throw new Error(`Google Translate HTTP ${res.status}`);
  }
  const data = (await res.json()) as unknown;
  if (!Array.isArray(data) || !Array.isArray(data[0])) {
    throw new Error('Unexpected Google Translate payload');
  }
  const segments = data[0] as unknown[];
  const joined = segments
    .map((seg) => (Array.isArray(seg) && typeof seg[0] === 'string' ? seg[0] : ''))
    .join('')
    .trim();
  if (!joined) {
    throw new Error('Empty Google Translate response');
  }
  return joined;
}

async function translateBatchWithGoogle(texts: string[]): Promise<string[]> {
  if (texts.length === 0) return [];
  if (texts.length === 1) return [await translateWithGoogle(texts[0])];

  const joined = await translateWithGoogle(texts.join(BATCH_DELIMITER));
  const parts = joined.split(BATCH_SPLIT_PATTERN).map((part) => part.trim());
  if (parts.length === texts.length && parts.every((part) => part.length > 0)) {
    return parts;
  }

  const results: string[] = [];
  for (const item of texts) {
    results.push(await translateWithGoogle(item));
  }
  return results;
}

async function getBingAuthToken(): Promise<string> {
  const now = Date.now();
  if (bingTokenCache && bingTokenCache.expiresAt > now) {
    return bingTokenCache.token;
  }
  const res = await fetchWithTimeout('https://edge.microsoft.com/translate/auth', {
    headers: { 'User-Agent': 'Mozilla/5.0' },
  });
  if (!res.ok) {
    throw new Error(`Bing auth HTTP ${res.status}`);
  }
  const token = (await res.text()).trim();
  if (!token) {
    throw new Error('Empty Bing auth token');
  }
  bingTokenCache = {
    token,
    expiresAt: now + 8 * 60 * 1000,
  };
  return token;
}

async function translateBatchWithBing(texts: string[]): Promise<string[]> {
  if (texts.length === 0) return [];
  const token = await getBingAuthToken();
  const url = 'https://api-edge.cognitive.microsofttranslator.com/translate?from=en&to=zh-Hant&api-version=3.0';
  const res = await fetchWithTimeout(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(texts.map((text) => ({ Text: text }))),
  });
  if (!res.ok) {
    if (res.status === 401) {
      bingTokenCache = null;
    }
    throw new Error(`Bing Translator HTTP ${res.status}`);
  }
  const data = (await res.json()) as Array<{ translations?: Array<{ text?: string }> }>;
  if (!Array.isArray(data) || data.length !== texts.length) {
    throw new Error('Unexpected Bing batch response');
  }
  return data.map((entry) => {
    const translated = entry?.translations?.[0]?.text?.trim();
    if (!translated) {
      throw new Error('Empty Bing translation item');
    }
    return translated;
  });
}

async function startServer() {
  const app = express();
  app.use(express.json({ limit: '64kb' }));

  app.get('/api/health', (_req, res) => {
    res.json({ ok: true });
  });

  app.post('/api/translate', async (req, res) => {
    const provider: Provider | null =
      req.body?.provider === 'google' || req.body?.provider === 'bing' ? req.body.provider : null;
    if (!provider) {
      res.status(400).json({ error: 'Provider must be "google" or "bing".' });
      return;
    }

    if (Array.isArray(req.body?.texts)) {
      const batchTexts = req.body.texts
        .filter((item: unknown): item is string => typeof item === 'string')
        .map((item: string) => item.trim())
        .filter((item: string) => item.length > 0);
      if (batchTexts.length === 0 || batchTexts.length > 25) {
        res.status(400).json({ error: 'Batch texts must contain between 1 and 25 items.' });
        return;
      }
      try {
        const translations =
          provider === 'google'
            ? await translateBatchWithGoogle(batchTexts)
            : await translateBatchWithBing(batchTexts);
        res.json({ translations, provider, mode: 'live' });
      } catch {
        res.json({
          translations: null,
          provider,
          mode: 'unavailable',
          message: `${provider === 'google' ? 'Google' : 'Bing'} endpoint is unreachable in this preview environment.`,
        });
      }
      return;
    }

    const rawText = typeof req.body?.text === 'string' ? req.body.text.trim() : '';

    if (!rawText) {
      res.status(400).json({ error: 'Text is required.' });
      return;
    }
    if (rawText.length > 5000) {
      res.status(400).json({ error: 'Text must be 5000 characters or fewer.' });
      return;
    }

    try {
      const translatedText =
        provider === 'google'
          ? await translateWithGoogle(rawText)
          : (await translateBatchWithBing([rawText]))[0];
      res.json({
        translatedText,
        provider,
        mode: 'live',
      });
    } catch {
      res.json({
        translatedText: null,
        provider,
        mode: 'unavailable',
        message: `${provider === 'google' ? 'Google' : 'Bing'} endpoint is unreachable in this preview environment.`,
      });
    }
  });

  if (process.env.NODE_ENV !== 'production') {
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distPath = path.resolve(__dirname, 'dist');
    app.use(express.static(distPath));
    app.get('*', (_req, res) => {
      res.sendFile(path.join(distPath, 'index.html'));
    });
  }

  const port = Number(process.env.PORT) || 3000;
  app.listen(port, '0.0.0.0', () => {
    console.log(`BilinguaX server running on http://localhost:${port}`);
  });
}

startServer().catch((err) => {
  console.error('Failed to start server:', err);
  process.exit(1);
});

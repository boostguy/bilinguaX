import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';

const PORT = Number(process.env.PORT || 3000);
const ROOT = process.cwd();

const STATIC_ASSETS = {
  '/icon128.png': ['web/icons/icon128.png', 'image/png'],
  '/docs/demo-x-feed.png': ['docs/demo-x-feed.png', 'image/png'],
  '/docs/demo-youtube.png': ['docs/demo-youtube.png', 'image/png'],
  '/docs/demo-article.png': ['docs/demo-article.png', 'image/png'],
  '/docs/demo-x-trending.png': ['docs/demo-x-trending.png', 'image/png'],
  '/docs/demo-popup.png': ['docs/demo-popup.png', 'image/png'],
};

function escapeHtml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function readManifest() {
  try {
    const raw = fs.readFileSync(path.join(ROOT, 'web/manifest.json'), 'utf8');
    return JSON.parse(raw);
  } catch {
    return { name: 'BilinguaX', version: 'unknown', description: '' };
  }
}

function renderIndex() {
  const manifest = readManifest();
  const name = escapeHtml(manifest.name || 'BilinguaX');
  const version = escapeHtml(manifest.version || '0.0.0');
  const description = escapeHtml(
    manifest.description ||
      'Bilingual Chrome extension written in Dart 3 (Simplified/Traditional Chinese, Japanese, Korean, Spanish).',
  );

  return `<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>${name} — Dart 3 Chrome Extension</title>
    <style>
      :root { color-scheme: light; font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #0f172a; background: #f8fafc; }
      * { box-sizing: border-box; }
      body { margin: 0; padding: 32px 20px 64px; }
      main { max-width: 960px; margin: 0 auto; }
      header { display: flex; align-items: center; gap: 16px; margin-bottom: 24px; padding-bottom: 20px; border-bottom: 1px solid #e2e8f0; }
      header img { width: 56px; height: 56px; border-radius: 12px; }
      h1 { margin: 0; font-size: 26px; letter-spacing: -0.02em; }
      .meta { margin: 4px 0 0; color: #475569; font-size: 14px; }
      .ver { display: inline-block; margin-left: 8px; padding: 2px 8px; border: 1px solid #cbd5e1; border-radius: 6px; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 12px; color: #1e293b; background: #fff; vertical-align: middle; }
      .panel { background: #fff; border: 1px solid #e2e8f0; border-radius: 10px; padding: 18px 20px; margin-bottom: 24px; }
      .panel h2 { margin: 0 0 10px; font-size: 15px; }
      pre { margin: 0; padding: 12px 14px; background: #0f172a; color: #e2e8f0; border-radius: 8px; overflow-x: auto; font-size: 13px; line-height: 1.5; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
      .grid { display: grid; grid-template-columns: 1fr; gap: 20px; }
      .pair { display: grid; grid-template-columns: 1.35fr 0.65fr; gap: 20px; align-items: start; }
      figure { margin: 0; background: #fff; border: 1px solid #e2e8f0; border-radius: 10px; overflow: hidden; }
      figure img { display: block; width: 100%; height: auto; }
      figcaption { padding: 10px 14px; border-top: 1px solid #f1f5f9; font-size: 13px; color: #334155; }
      @media (max-width: 720px) { .pair { grid-template-columns: 1fr; } }
    </style>
  </head>
  <body>
    <main>
      <header>
        <img src="/icon128.png" alt="${name} icon" />
        <div>
          <h1>${name} <span class="ver">v${version}</span></h1>
          <p class="meta">${description}</p>
        </div>
      </header>

      <section class="panel">
        <h2>Build the pure Dart 3 Chrome extension</h2>
        <pre>make        # Compile Dart 3 bundles into dist/ (strips .deps/.map/.info.json)
make zip    # Package build/bilinguaX.zip
make crx    # Pack signed build/bilinguaX.crx</pre>
      </section>

      <div class="grid">
        <figure>
          <img src="/docs/demo-x-feed.png" alt="X Feed bilingual demo" />
          <figcaption>X feed &amp; video subtitle bilingual append mode (Simplified/Traditional Chinese, Japanese, Korean, Spanish — auto-detected from OS language on first run).</figcaption>
        </figure>
        <figure>
          <img src="/docs/demo-youtube.png" alt="YouTube live subtitle demo" />
          <figcaption>YouTube live captions with 5-cue prefetching, origin font-size matching in yellow, and unclipped overlay height.</figcaption>
        </figure>
        <figure>
          <img src="/docs/demo-article.png" alt="Web article bilingual demo" />
          <figcaption>Main-body web article translation with smart UI exclusion.</figcaption>
        </figure>
        <div class="pair">
          <figure>
            <img src="/docs/demo-x-trending.png" alt="X Trending bilingual demo" />
            <figcaption>X Trending (<code>/i/trending/</code>) headline &amp; description translation.</figcaption>
          </figure>
          <figure>
            <img src="/docs/demo-popup.png" alt="Extension popup with daily stats" />
            <figcaption>Extension popup with domain rules, target language selector, and Today&apos;s stats.</figcaption>
          </figure>
        </div>
      </div>
    </main>
  </body>
</html>`;
}

const server = http.createServer((req, res) => {
  const pathname = (req.url || '/').split('?')[0];

  if (pathname === '/health') {
    res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('ok');
    return;
  }

  if (pathname === '/' || pathname === '/index.html') {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end(renderIndex());
    return;
  }

  if (Object.hasOwn(STATIC_ASSETS, pathname)) {
    const [relPath, contentType] = STATIC_ASSETS[pathname];
    const fullPath = path.join(ROOT, relPath);
    if (!fs.existsSync(fullPath)) {
      res.writeHead(404);
      res.end('Not found');
      return;
    }
    res.writeHead(200, { 'Content-Type': contentType });
    fs.createReadStream(fullPath).pipe(res);
    return;
  }

  res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
  res.end('Not found');
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`BilinguaX preview running at http://localhost:${PORT}`);
});

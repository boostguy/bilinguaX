<p align="center">
  <img src="extension/web/icons/icon128.png" width="72" height="72" alt="BilinguaX icon" />
</p>

<h1 align="center">BilinguaX</h1>

<p align="center">
  A calm, bilingual English-to-Chinese (<code>zh-TW</code> / <code>zh-CN</code>) Chrome Extension (MV3) written entirely in <strong>Dart 3</strong>.<br/>
  Built for X posts, X Trending, X video captions, YouTube live subtitles, and long-form web articles.
</p>

---

## Demo

### X Feed & Video Subtitles
Appends Traditional Chinese directly beneath posts without replacing the original English text, skips navigation and action buttons, and overlays bilingual captions on X videos.

![BilinguaX translating an X feed and video subtitle](docs/demo-x-feed.png)

### YouTube Live Subtitles
Renders clean bilingual captions beneath live YouTube subtitles with adjustable font size (`14px`–`36px`) and unclipped caption window height.

![BilinguaX displaying bilingual YouTube live subtitles](docs/demo-youtube.png)

### Web Articles
Targets main article containers (`<main>`, `<article>`, `[role="main"]`) while ignoring headers, navigation bars, sidebars, and short UI labels.

![BilinguaX translating a web article](docs/demo-article.png)

### X Trending & Extension Popup

| X Trending (`/i/trending/`) | Popup & Daily Usage Stats |
| :---: | :---: |
| ![BilinguaX translating an X Trending headline and description](docs/demo-x-trending.png) | ![BilinguaX extension popup with Today's stats expanded](docs/demo-popup.png) |

---

## Features

- **Bilingual append mode** — Never overwrites or removes original English text. Appends Traditional (`zh-TW` / `zh-Hant`) or Simplified (`zh-CN` / `zh-Hans`) Chinese right below each source block so you can skim naturally and toggle **Show Origin** anytime.
- **Target language & dual engines** — Defaults to **Simplified Chinese (简体中文)** with instant switching to **Traditional Chinese (繁體中文)**, plus **Google Translate** or **Bing Translator** in the extension popup. Switching updates the active tab immediately.
- **X (Twitter) support**
  - Posts, replies, and multi-paragraph threads (preserving paragraph interleaving)
  - Inline **Show more** button proxy — clicking **Show more** expands the original post and automatically re-translates the full text
  - Community Notes (`birdwatchPivot`), skipping citation-only link paragraphs
  - **X Trending** pages (`/i/trending/*`): translates both the headline (`h1.text-title4`) and summary description (`p.text-body.text-primary`) without touching sidebar chrome
  - Video caption overlay with **5-cue lookahead prefetching** for smoother playback on slower connections
- **YouTube support** — Live subtitle bilingual overlay with adjustable font size (`14px`–`36px`), automatic unclipping of `#caption-window-1`, and video description/comment translation.
- **General web articles** — Scans only `<main>`, `<article>`, and `[role="main"]` containers, excludes UI chrome (`nav`, `header`, `footer`, `aside`, `button`, `code`, `pre`, etc.), and skips short labels below a configurable minimum word count (`1`–`15` words, default `5`).
- **Domain rules (`Blacklist > Whitelist > Manual`)**
  - **Blacklist**: never translate (plus `mail.proton.me` and `mail.google.com` excluded in `manifest.json`)
  - **Whitelist**: auto-translate on load (e.g., `x.com`, `youtube.com`)
  - **Other sites**: manual mode until you click **Translate** in the popup
- **Two-bucket LRU translation cache**
  - Normalized cache keys (lowercased, collapsed whitespace, trimmed light punctuation while preserving `?`)
  - Persistent short-phrase bucket (`≤ 6` words and `≤ 48` chars, up to `1,000` entries) stored in `chrome.storage.local`
  - In-memory long-text bucket (up to `500` entries) for articles and longer posts
- **Daily stats counter** — Collapsible **Today's stats** panel in the popup showing API calls, cache hits, hit rate, short vs. long hit breakdown, characters sent, Google vs. Bing split, stored cache size, error count, automatic midnight rollover, and one-click **Reset today**.
- **Privacy-minded builds** — Compiled with `--no-source-maps` and stripped of `*.deps`, `*.map`, and `*.info.json` files so no local machine paths end up in unpacked builds, `.zip`, or `.crx` packages.

---

## Project Structure

```text
.
├── .github/workflows/release.yml        # CI build & GitHub Release zip publisher
├── docs/                                # Demo screenshots used in this README
└── extension/                           # Pure Dart 3 Chrome Extension (MV3)
    ├── Makefile                         # Build, zip, crx, and clean targets
    ├── pubspec.yaml
    ├── lib/
    │   ├── core/
    │   │   ├── dom_filter.dart          # Site detection, selectors, UI exclusion, word counting
    │   │   └── logger.dart              # Toggleable diagnostic logging
    │   ├── models/
    │   │   └── bilinguax_config.dart    # Settings, provider enum, domain policy rules
    │   ├── observers/
    │   │   └── mutation_watcher.dart    # Debounced SPA DOM observer
    │   └── services/
    │       ├── translator.dart          # Batch chunking & translator factory
    │       ├── google_translator.dart   # Google Translate (zh-CN / zh-TW) client
    │       ├── bing_translator.dart     # Bing Translator (zh-Hans / zh-Hant) client
    │       ├── translation_cache.dart   # Two-bucket LRU cache (short persistent + long memory)
    │       ├── daily_stats.dart         # Midnight-rolling daily API & cache stats tracker
    │       ├── video_caption_hook.dart  # X video subtitles + 5-cue prefetching
    │       └── youtube_caption_hook.dart# YouTube live caption overlay
    └── web/
        ├── manifest.json                # Chrome Manifest V3 configuration
        ├── background.dart              # Service worker (caching, batching, stats)
        ├── content_script.dart          # Page scanner, Show more proxy, bilingual injector
        ├── content_styles.css           # Bilingual block & subtitle styling
        ├── popup.html / popup.css / popup.dart
        └── icons/                       # Extension icons (SVG + 16/48/128 PNG)
```

---

## Build & Load in Chrome

### Prerequisites

- [Dart SDK](https://dart.dev/get-dart) `3.4+`
- `make` (and `zip` for `.zip` packaging, or Google Chrome for `.crx` packing)

### Build Commands

```bash
cd extension

make        # Compile Dart 3 -> dist/ and bump manifest patch version
make zip    # Build + create build/bilinguaX.zip (for Chrome Web Store)
make crx    # Build + pack signed build/bilinguaX.crx (key saved in keys/extension.pem)
make clean  # Remove dist/ and build/ (keeps your signing key)
make help   # List available targets
```

### Load Unpacked in Chrome

1. Open `chrome://extensions`
2. Enable **Developer mode** (top right)
3. Click **Load unpacked** and select `extension/dist/`

After rebuilding later, click the reload icon on the BilinguaX card in `chrome://extensions`.

### Automated GitHub Releases

Push a version tag (e.g. `git tag v1.1.21 && git push origin v1.1.21`) or trigger the **Release** workflow manually in the GitHub **Actions** tab. The workflow runs `dart analyze`, compiles the MV3 bundles without source maps or `.deps` files, asserts no debug metadata leaked into the archive, and publishes `bilinguaX-vX.Y.Z.zip` to the matching GitHub Release.

> **Why does Dart compile to JS?**  
> Chrome Manifest V3 runs JavaScript in service workers and content scripts. BilinguaX is authored entirely in sound null-safe **Dart 3** with zero hand-authored `.js` or `.ts` files, and compiled to optimized bundles (`dist/*.dart.js`) with `dart compile js -O2 --no-source-maps`.

---

## Permissions & Privacy

| Permission | Why it is needed |
| --- | --- |
| `storage` | Saves preferences, domain lists, short-phrase LRU cache, and daily stats locally |
| `activeTab` | Reads the active tab's hostname and sends Translate / Show Origin actions from the popup |
| `https://translate.googleapis.com/*` | Calls Google Translate when selected |
| `https://edge.microsoft.com/*`, `https://api-edge.cognitive.microsofttranslator.com/*` | Calls Bing Translator when selected |

No telemetry or analytics servers are used. All cache entries and daily stats remain inside Chrome storage on your device.

---

## Development Checks

```bash
cd extension
dart analyze
```

To keep your extension ID consistent when packing `.crx` files, keep `extension/keys/extension.pem` backed up securely and never commit it to Git (it is ignored by `.gitignore`).

---

<p align="center">
  <sub>Powered by <a href="https://aistudio.google.com/">Google AI Studio</a></sub>
</p>

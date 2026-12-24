<p align="center">
  <img src="web/icons/icon128.png" width="72" height="72" alt="BilinguaX icon" />
</p>

<h1 align="center">BilinguaX</h1>

<p align="center">
  A calm, bilingual Chrome Extension (MV3) written entirely in <strong>Dart 3</strong>.<br/>
  Supports <strong>Simplified Chinese</strong>, <strong>Traditional Chinese</strong>, <strong>Japanese</strong>, <strong>Korean</strong>, and <strong>Spanish</strong> — auto-detecting your OS/browser language on first run.<br/>
  Built for X posts, X Trending, X video captions, YouTube live subtitles, and long-form web articles.
</p>

---

## Demo

### X Feed & Video Subtitles
Appends your target language directly beneath posts without replacing the original text, skips navigation and action buttons, and overlays bilingual captions on X videos.

![BilinguaX translating an X feed and video subtitle](docs/demo-x-feed.png)

### YouTube Live Subtitles
Renders clean bilingual captions beneath live YouTube subtitles in yellow (<code>#fef08a</code>), automatically matching the original English caption font size with 5-cue lookahead prefetching and unclipped caption window height.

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

- **Bilingual append mode** — Never overwrites or removes original text. Appends your target language right below each source block with language-aware font stacks so you can skim naturally and toggle **Show Origin** anytime.
- **5 target languages + OS auto-detection** — Supports **Simplified Chinese** (`zh-CN` / `zh-Hans`), **Traditional Chinese** (`zh-TW` / `zh-Hant`), **Japanese** (`ja`), **Korean** (`ko`), and **Spanish** (`es`). On first run, BilinguaX automatically selects the target language matching your OS/browser locale (falling back to Simplified Chinese), and you can switch anytime between **Google Translate** or **Bing Translator** (token-free Edge `translatetext` endpoint) in the popup. Switching updates the active tab immediately.
- **X (Twitter) support**
  - Posts, replies, and multi-paragraph threads (preserving paragraph interleaving)
  - Inline **Show more** button proxy — clicking **Show more** expands the original post and automatically re-translates the full text
  - Community Notes (`birdwatchPivot`), skipping citation-only link paragraphs
  - **X Trending** pages (`/i/trending/*`): translates both the headline (`h1.text-title4`) and summary description (`p.text-body.text-primary`) without touching sidebar chrome
  - Skips the **Notifications** overview page (`/notifications` only; keeps translating subpaths like `/notifications/device_follow`)
  - Video caption overlay with **5-cue lookahead prefetching** for smoother playback on slower connections
- **YouTube support** — Live subtitle bilingual overlay with **5-cue lookahead prefetching** (`/api/timedtext` with `<video>.textTracks` fallback), dynamic font-size matching to the original English caption text in yellow (`#fef08a`), automatic unclipping of caption windows, and video description/comment translation.
- **General web articles** — Scans only `<main>`, `<article>`, and `[role="main"]` containers, excludes UI chrome (`nav`, `header`, `footer`, `aside`, `button`, `code`, `pre`, etc.), and skips short labels below a configurable minimum word count (`1`–`15` words, default `5`).
- **Domain rules (`Blacklist > Whitelist > Manual`)**
  - **Blacklist**: never translate (plus `mail.proton.me` and `mail.google.com` excluded in `manifest.json`, and `x.com/notifications` excluded in the content script)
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
├── Makefile                             # Build, zip, crx, and clean targets
├── pubspec.yaml
├── lib/
│   ├── core/
│   │   ├── dom_filter.dart              # Site detection, selectors, UI & target-language checks
│   │   ├── logger.dart                  # Toggleable diagnostic logging
│   │   └── system_locale.dart           # First-run OS/browser locale detection
│   ├── models/
│   │   └── bilinguax_config.dart        # Settings, languages, provider enum, domain rules
│   ├── observers/
│   │   └── mutation_watcher.dart        # Debounced SPA DOM observer
│   └── services/
│       ├── translator.dart              # Batch chunking & translator factory
│       ├── google_translator.dart       # Google Translate client (zh-CN/zh-TW/ja/ko/es)
│       ├── bing_translator.dart         # Bing Translator token-free client
│       ├── translation_cache.dart       # Two-bucket LRU cache (short persistent + long memory)
│       ├── daily_stats.dart             # Midnight-rolling daily API & cache stats tracker
│       ├── video_caption_hook.dart      # X video subtitles + 5-cue prefetching
│       ├── youtube_caption_cues.dart    # YouTube timedtext cue parser & URL helpers
│       └── youtube_caption_hook.dart    # YouTube live captions + 5-cue prefetching & font match
└── web/
    ├── manifest.json                    # Chrome Manifest V3 configuration
    ├── background.dart                  # Service worker (caching, batching, stats)
    ├── content_script.dart              # Page scanner, Show more proxy, bilingual injector
    ├── content_styles.css               # Bilingual block, language font stacks & subtitle styling
    ├── popup.html / popup.css / popup.dart
    └── icons/                           # Extension icons (SVG + 16/48/128 PNG)
```

---

## Build & Load in Chrome

### Prerequisites

- [Dart SDK](https://dart.dev/get-dart) `3.4+`
- `make` (and `zip` for `.zip` packaging, or Google Chrome for `.crx` packing)

### Build Commands

```bash
make        # Compile Dart 3 -> dist/ and bump manifest patch version
make zip    # Build + create build/bilinguaX.zip (for Chrome Web Store)
make crx    # Build + pack signed build/bilinguaX.crx (key saved in keys/extension.pem)
make clean  # Remove dist/ and build/ (keeps your signing key)
make help   # List available targets
```

### Load Unpacked in Chrome

1. Open `chrome://extensions`
2. Enable **Developer mode** (top right)
3. Click **Load unpacked** and select `dist/`

After rebuilding later, click the reload icon on the BilinguaX card in `chrome://extensions`.

### Automated GitHub Releases

Push a version tag (e.g. `git tag v1.1.24 && git push origin v1.1.24`) or trigger the **Release** workflow manually in the GitHub **Actions** tab. The workflow runs `dart analyze`, compiles the MV3 bundles without source maps or `.deps` files, asserts no debug metadata leaked into the archive, and publishes `bilinguaX-vX.Y.Z.zip` to the matching GitHub Release.

> **Why does Dart compile to JS?**  
> Chrome Manifest V3 runs JavaScript in service workers and content scripts. BilinguaX is authored entirely in sound null-safe **Dart 3** with zero hand-authored `.js` or `.ts` files, and compiled to optimized bundles (`dist/*.dart.js`) with `dart compile js -O2 --no-source-maps`.

---

## Permissions & Privacy

| Permission | Why it is needed |
| --- | --- |
| `storage` | Saves preferences, domain lists, short-phrase LRU cache, and daily stats locally |
| `activeTab` | Reads the active tab's hostname and sends Translate / Show Origin actions from the popup |
| `https://translate.googleapis.com/*` | Calls Google Translate when selected |
| `https://edge.microsoft.com/*` | Calls Bing Translator's token-free `translatetext` endpoint when selected (`api-edge.cognitive.microsofttranslator.com/*` remains in `manifest.json` for legacy compatibility) |

No telemetry or analytics servers are used. All cache entries and daily stats remain inside Chrome storage on your device.

---

## Development Checks

```bash
dart analyze
```

To keep your extension ID consistent when packing `.crx` files, keep `keys/extension.pem` backed up securely and never commit it to Git (it is ignored by `.gitignore`).

---

<p align="center">
  <sub>Powered by <a href="https://aistudio.google.com/">Google AI Studio</a></sub>
</p>

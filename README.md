<p align="center">
  <img src="web/icons/icon128.png" width="96" height="96" alt="BilinguaX icon" />
</p>

<h1 align="center">BilinguaX</h1>

<p align="center">
  <strong>Read the entire internet. In two languages at once.</strong><br/>
  No more choosing between understanding the story and losing the author’s voice.
</p>

<p align="center">
  <sub>
    <strong>简体中文</strong> · <strong>繁體中文</strong> · <strong>日本語</strong> · <strong>한국어</strong> · <strong>Español</strong> · <strong>Français</strong> · <strong>Deutsch</strong> · <strong>Português</strong> · <strong>العربية</strong> · <strong>हिन्दी</strong><br/>
    Pure Dart 3 · Chrome MV3 · 3 Free Engines (Google, Bing &amp; MyMemory) · Zero Telemetry · v1.2
  </sub>
</p>

---

## The Language Barrier Is Broken — Stop Letting It Shrink Your World

Every day, the sharpest threads on **X**, the best deep-dives on **YouTube**, and the most important journalism on the web are published in a language you almost—but not quite—read at full speed.

Traditional translators force a bad trade-off: **replace the whole page**, break the layout, scramble buttons into gibberish, and erase the original nuance forever.

**BilinguaX flips the model.** It adds a calm, razor-sharp translation **directly beneath** the original text—so your eyes read at native speed while keeping every quote, idiom, punchline, and technical term intact. It adapts automatically to your OS language on first run, stays invisible on UI chrome, and keeps every byte of your history on your own device.

> **One extension. Every feed. Zero noise. Built to make the global web feel local.**

---

## See It in Action

### X Feed & Video Captions
Follow breaking threads from Tokyo, Seoul, Madrid, Taipei, or San Francisco in real time. BilinguaX appends your language cleanly below every post and overlays bilingual captions right inside X videos—without touching a single button or nav link.

![BilinguaX translating an X feed and video subtitle](docs/demo-x-feed.png)

### YouTube Live Subtitles That Keep Up
No jarring font jumps. No clipped boxes. No lagging two sentences behind the speaker. BilinguaX **prefetches the next 5 cues**, dynamically **matches the original English caption font size** in crisp high-contrast yellow (`#FEF08A`), and unclips YouTube’s caption window automatically.

![BilinguaX displaying bilingual YouTube live subtitles](docs/demo-youtube.png)

### Long-Form Articles, Zero Clutter
Reads only the story (`<main>`, `<article>`, `[role="main"]`)—leaving headers, sidebars, menus, code blocks, and short UI labels untouched.

![BilinguaX translating a web article](docs/demo-article.png)

### X Trending & Total Control

| X Trending (`/i/trending/`) | Popup & Today’s Stats |
| :---: | :---: |
| ![BilinguaX translating an X Trending headline and description](docs/demo-x-trending.png) | ![BilinguaX extension popup with Today's stats expanded](docs/demo-popup.png) |

---

## Why Global Readers Switch to BilinguaX

| | Full-Page Translators | **BilinguaX** |
| :--- | :--- | :--- |
| **Original text** | Overwritten & lost | Always preserved right above the translation |
| **Buttons, nav & UI chrome** | Frequently broken | Intelligently skipped |
| **Live video captions** | Missing or lagging | **5-cue lookahead prefetch** + font-size match |
| **Language setup** | Manual every time | **Auto-detects your OS/browser language on first run** |
| **Translation engines** | Locked to one | Instant switch: **Google**, **Bing**, or **MyMemory (Free)** |
| **Repeat API calls** | Redundant & slow | **Two-bucket LRU cache** (persistent + in-memory) |
| **Privacy & tracking** | Accounts & analytics | **Zero servers, zero accounts, zero telemetry** |

---

## Built for How You Actually Browse

- **10 global languages — zero setup (with Arabic RTL)**  
  **Simplified Chinese** (`zh-CN`), **Traditional Chinese** (`zh-TW`), **Japanese** (`ja`), **Korean** (`ko`), **Spanish** (`es`), **French** (`fr`), **German** (`de`), **Portuguese** (`pt`), **Arabic** (`ar`, full `dir="rtl"` right-aligned reading blocks), and **Hindi** (`hi`)—with language-aware font stacks for crisp native typography. On first launch, BilinguaX detects your OS/browser locale automatically and locks in your choice without overwriting manual changes later.

- **3 free engines, instant hot-swap**  
  Flip between **Google Translate**, **Bing Translator** (token-free Edge `translatetext` endpoint), and **MyMemory (Free)** (no API key required; prioritizes neural MT matches over crowd-sourced memory) directly in the popup. Your active tab updates immediately—no reload required.

- **Surgical X (Twitter) intelligence**  
  - Posts, replies, quote tweets, and multi-paragraph threads (paragraph-by-paragraph interleaving)  
  - **Show more** proxy: expands the original post and automatically re-translates the full text  
  - Community Notes (`birdwatchPivot`) with citation-only link paragraphs skipped  
  - **X Trending** (`/i/trending/*`): translates headlines (`h1.text-title4`) and summaries (`p.text-body.text-primary`) without touching sidebar chrome  
  - **X Grok** (`/i/grok/*`): translates response paragraphs, headings, and list items while skipping inline citation pill links and code blocks  
  - Skips the **Notifications** overview (`/notifications`) while keeping post-rich subpaths like `/notifications/device_follow` translated  
  - Video caption overlay with **5-cue lookahead prefetching**

- **Next-level YouTube live captions**  
  5-cue lookahead prefetching via `/api/timedtext` (with `<video>.textTracks` fallback), automatic font-size matching to the original captions in `#FEF08A`, unclipped caption windows, and video description/comment translation.

- **Domain rules you control (`Blacklist > Whitelist > Manual`)**  
  Auto-translate your daily hubs (e.g., `x.com`, `youtube.com`), keep sensitive domains permanently off-limits (`mail.google.com`, `mail.proton.me` excluded by default), and trigger translation on demand everywhere else.

- **Fast caching & honest daily stats**  
  A normalized two-bucket LRU cache keeps up to **1,000 short phrases** in `chrome.storage.local` and **500 long blocks** in memory. Open **Today’s stats** to inspect live API calls, hit rate, short vs. long hits, characters sent, engine split, stored cache size, and error count—rolling over automatically at midnight.

- **Clean, private builds**  
  Written in sound null-safe **Dart 3** with zero hand-authored `.js` or `.ts` files, compiled with `-O2 --no-source-maps`, and stripped of `.deps`, `.map`, and `.info.json` metadata before shipping.

---

## Where We’re Going Next

1. **Today — Global Core (`v1.2`)**  
   10 flagship languages (including Arabic RTL), OS auto-detection, 3 free engines (Google, Bing & MyMemory), X + YouTube prefetching, web articles, Dark-Mode-ready icon, and clean CI releases.
2. **Next — More Languages, Everywhere**  
   Expanding into Vietnamese, Italian, Russian, Indonesian, Thai, and Turkish—plus broader live-caption support across podcasts and global video platforms.
3. **Horizon — The Universal Reading Layer**  
   Making bilingual reading feel as native and effortless as dark mode—turning curiosity into understanding for millions of readers worldwide.

---

## Quickstart (Build & Load in 60 Seconds)

### Prerequisites
- [Dart SDK](https://dart.dev/get-dart) `3.4+`
- `make` (`zip` for `.zip` packaging, or Google Chrome for signed `.crx` packing)

### Build Commands
```bash
make        # Compile Dart 3 -> dist/ and bump manifest build number
make zip    # Build + create build/bilinguaX.zip (Chrome Web Store ready)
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
Push a version tag (e.g. `git tag v1.2.25 && git push origin v1.2.25`) or run the **Release** workflow manually in GitHub **Actions**. CI runs `dart analyze`, builds without source maps or `.deps` files, verifies zero debug metadata leaked into the archive, and publishes `bilinguaX-vX.Y.Z.zip` straight to GitHub Releases.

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
│       ├── google_translator.dart       # Google Translate client (10 languages)
│       ├── bing_translator.dart         # Bing Translator token-free client
│       ├── mymemory_translator.dart     # MyMemory free client (no API key, neural MT preference)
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
    └── icons/                           # Global dual-card vector mark (SVG + 16/48/128 PNG)
```

---

## Permissions & Zero-Telemetry Promise

| Permission | Why it is needed |
| --- | --- |
| `storage` | Saves preferences, domain lists, short-phrase LRU cache, and daily stats locally |
| `activeTab` | Reads the active tab's hostname and sends Translate / Show Origin actions from the popup |
| `https://translate.googleapis.com/*` | Calls Google Translate when selected |
| `https://edge.microsoft.com/*` | Calls Bing Translator's token-free `translatetext` endpoint when selected (`api-edge.cognitive.microsofttranslator.com/*` remains in `manifest.json` for legacy compatibility) |
| `https://api.mymemory.translated.net/*` | Calls MyMemory's free public translation API when selected |

No analytics servers. No tracking pixels. No accounts. Everything stays in your browser.

---

## Development Checks

```bash
dart analyze
```

Keep `keys/extension.pem` backed up securely (it is ignored by `.gitignore`) to preserve your extension ID across `.crx` releases.

---

<p align="center">
  <sub>Powered by <a href="https://aistudio.google.com/">Google AI Studio</a></sub>
</p>

<p align="center">
  <img src="web/icons/icon128.png" width="72" height="72" alt="BilinguaX icon" />
</p>

<h1 align="center">BilinguaX</h1>

<p align="center">
  <strong>Bilingual side-by-side web, X, and YouTube translation — without overwriting the original.</strong><br/>
  <sub>
    English · 简体中文 · 繁體中文 · 日本語 · 한국어 · Español · Français · Deutsch · Português · العربية · हिन्दी<br/>
    Dart 3 · Chrome MV3 · Google / Bing / MyMemory (Free) · Zero Telemetry
  </sub>
</p>

---

## Features

- **11 target languages & 3 free engines**: Translate any non-target content into **English** (`en`), **Simplified / Traditional Chinese**, **Japanese**, **Korean**, **Spanish**, **French**, **German**, **Portuguese**, **Arabic** (`dir="rtl"`), or **Hindi** (auto-detected on first run), and hot-swap between **Google Translate**, **Bing Translator** (token-free Edge endpoint), and **MyMemory (Free)** without reloading tabs, merge and cache API requests.
- **Optimized for X, YouTube, Google Search & Medium**: preserving the site's original font and skipping UI components. Prevent sudden page jumps.
- **Domain rules & local caching**: `Blacklist > Whitelist > Manual` per-site control (`x.com`, `youtube.com` auto-translated; email excluded by default), and daily stats.
- **Private by design**: No accounts, no backend servers, no analytics.

## Screenshots

| Video Captions | X Post | Popup |
| :---: | :---: | :---: |
| ![Video captions](docs/demo-youtube.png) | ![X post](docs/demo-x-post.png) | ![Popup](docs/demo-popup.png) |

## Quickstart

**Prerequisites**: [Dart SDK](https://dart.dev/get-dart) `3.4+` and `make`.

```bash
make          # Compile Dart 3 -> dist/ and bump manifest patch version
make zip      # Build + package build/bilinguaX.zip (Chrome Web Store ready)
make crx      # Build + pack signed build/bilinguaX.crx (key in keys/extension.pem)
make analyze  # Run dart analyze
make test     # Run pure-Dart unit tests
make clean    # Remove dist/ and build/
```

**Load unpacked in Chrome**:
1. Open `chrome://extensions` and enable **Developer mode**.
2. Click **Load unpacked** and select `dist/`.

## Permissions

| Permission | Purpose |
| :--- | :--- |
| `storage` | Local preferences, domain rules, short-phrase LRU cache, and daily stats |
| `activeTab` | Active tab hostname check and Translate / Show Origin popup actions |
| `translate.googleapis.com` / `edge.microsoft.com` / `api.mymemory.translated.net` | Direct requests to whichever translation engine you select |

## Releases

Push a version tag (`git tag v1.2.x && git push origin v1.2.x`) to trigger `.github/workflows/release.yml`, which runs `dart analyze`, builds without source maps/debug metadata, and publishes `bilinguaX-vX.Y.Z.zip` to GitHub Releases.

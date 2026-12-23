# BilinguaX (Dart 3 Chrome Extension MV3)

Bilingual English-to-Traditional-Chinese (`zh-TW` / `zh-Hant`) Chrome extension written in **Dart 3** with zero hand-authored JavaScript or TypeScript.

## Key Features

- **Optional translation engines**: Switch between **Google Translate** and **Bing Translator** from the extension popup.
- **Bilingual append mode**: Never replaces original English text. Appends a sibling `<div class="bilinguax-translation">` or `<p class="bilinguax-translation">` directly beneath each source node.
- **Smart UI exclusion**: Ignores `nav`, `header`, `footer`, `button`, `aside`, `code`, `pre`, and `[role="button"]` elements.
- **X & YouTube focus**: Prioritizes X posts (`[data-testid="tweetText"]`), X video captions, and YouTube live subtitles (`.ytp-caption-segment`).
- **Main body only on general sites**: Only scans prose elements inside `<main>`, `<article>`, or `[role="main"]`.
- **Configurable minimum word count**: Skips short 2–5 word `span`/`div` labels (default `5` words, adjustable from `1` to `15`).

## Why Dart compiles to JS

Chrome Manifest V3 executes JavaScript (or WebAssembly) inside content scripts and service workers. BilinguaX is authored entirely in sound null-safe **Dart 3** and compiled to optimized bundles (`dist/*.dart.js`) via `dart compile js`.

## Build & Load in Chrome

1. Install the [Dart SDK](https://dart.dev/get-dart) (3.4+).
2. Inside this folder, run:

   ```bash
   make        # build into dist/ (and bump version)
   make zip    # build + package build/bilinguaX.zip
   make crx    # build + pack signed build/bilinguaX.crx
   ```

3. Open `chrome://extensions`, enable **Developer mode**, click **Load unpacked**, and select the generated `dist/` folder.

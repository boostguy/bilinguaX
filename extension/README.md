# BilinguaX (Dart 3 Chrome Extension MV3)

Pure **Dart 3** Chrome extension for bilingual English-to-Traditional-Chinese (`zh-TW` / `zh-Hant`) reading on X, YouTube, and web articles.

See the [root README](../README.md) for demo screenshots, full feature breakdown, and privacy details.

## Build Commands

Requires [Dart SDK](https://dart.dev/get-dart) `3.4+`.

```bash
make        # Compile Dart 3 bundles into dist/ (strips .deps/.map/.info.json) and bump version
make zip    # Build + package build/bilinguaX.zip
make crx    # Build + pack signed build/bilinguaX.crx (key saved in keys/extension.pem)
make clean  # Remove dist/ and build/ (keeps signing key)
make help   # List available targets
```

## Load in Chrome

1. Open `chrome://extensions` and enable **Developer mode**.
2. Click **Load unpacked** and select `extension/dist/`.

## Static Analysis

```bash
dart analyze
```

#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="dist"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/icons"

dart pub get

# Compile Dart 3 entry points into MV3-compatible JavaScript bundles.
dart compile js -O2 -o "$OUT_DIR/background.dart.js" web/background.dart
dart compile js -O2 -o "$OUT_DIR/content_script.dart.js" web/content_script.dart
dart compile js -O2 -o "$OUT_DIR/popup.dart.js" web/popup.dart

cp web/manifest.json "$OUT_DIR/manifest.json"
cp web/popup.html "$OUT_DIR/popup.html"
cp web/popup.css "$OUT_DIR/popup.css"
cp web/content_styles.css "$OUT_DIR/content_styles.css"

if [ -d "web/icons" ]; then
  cp web/icons/*.png "$OUT_DIR/icons/" 2>/dev/null || true
fi

echo "BilinguaX built cleanly into ./$OUT_DIR"
echo "Load ./$OUT_DIR in Chrome via chrome://extensions (Developer mode -> Load unpacked)."

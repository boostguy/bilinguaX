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

for size in 16 48 128; do
  if [ ! -f "web/icons/icon${size}.png" ]; then
    echo "Error: Missing required icon web/icons/icon${size}.png" >&2
    exit 1
  fi
  cp "web/icons/icon${size}.png" "$OUT_DIR/icons/icon${size}.png"
done

echo "BilinguaX built cleanly into ./$OUT_DIR"
echo "Load ./$OUT_DIR in Chrome via chrome://extensions (Developer mode -> Load unpacked)."

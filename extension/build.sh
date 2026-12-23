#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="dist"
MANIFEST="web/manifest.json"
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/icons"

dart pub get

# Compile Dart 3 entry points into MV3-compatible JavaScript bundles.
dart compile js -O2 -o "$OUT_DIR/background.dart.js" web/background.dart
dart compile js -O2 -o "$OUT_DIR/content_script.dart.js" web/content_script.dart
dart compile js -O2 -o "$OUT_DIR/popup.dart.js" web/popup.dart

# Auto-increment the patch segment of "version" in web/manifest.json (+1 per build).
CURRENT_VERSION=$(sed -n 's/.*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$MANIFEST" | head -n 1)
if [ -z "$CURRENT_VERSION" ]; then
  echo "Error: Could not read \"version\" from $MANIFEST" >&2
  exit 1
fi

NEXT_VERSION=$(echo "$CURRENT_VERSION" | awk -F. -v OFS=. '{
  if (NF == 0 || $NF !~ /^[0-9]+$/) exit 1
  $NF = $NF + 1
  print $0
}')
if [ -z "$NEXT_VERSION" ]; then
  echo "Error: Invalid manifest version \"$CURRENT_VERSION\"" >&2
  exit 1
fi

tmp_manifest=$(mktemp)
sed "s/\"version\":[[:space:]]*\"${CURRENT_VERSION}\"/\"version\": \"${NEXT_VERSION}\"/" "$MANIFEST" > "$tmp_manifest"
mv "$tmp_manifest" "$MANIFEST"

cp "$MANIFEST" "$OUT_DIR/manifest.json"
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

echo "Version bumped: $CURRENT_VERSION -> $NEXT_VERSION"
echo "BilinguaX v$NEXT_VERSION built cleanly into ./$OUT_DIR"
echo "Load ./$OUT_DIR in Chrome via chrome://extensions (Developer mode -> Load unpacked)."

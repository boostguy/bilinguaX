SHELL := /bin/bash
.DEFAULT_GOAL := build

DIST     := dist
OUT      := build
KEY      := keys/extension.pem
MANIFEST := web/manifest.json
NAME     := bilinguaX
CHROME   ?= $(if $(filter Darwin,$(shell uname -s)),/Applications/Google Chrome.app/Contents/MacOS/Google Chrome,google-chrome)

.PHONY: help analyze test build crx zip clean

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-8s %s\n", $$1, $$2}'

analyze: ## Run Dart static analysis
	dart analyze

test: ## Run pure-Dart unit tests
	dart run test/unit_test.dart

build: ## Compile Dart 3 bundles into dist/ and bump manifest patch version
	@set -euo pipefail; \
	rm -rf "$(DIST)" && mkdir -p "$(DIST)/icons"; \
	dart pub get; \
	dart compile js -O2 --no-source-maps -o "$(DIST)/background.dart.js" web/background.dart; \
	dart compile js -O2 --no-source-maps -o "$(DIST)/content_script.dart.js" web/content_script.dart; \
	dart compile js -O2 --no-source-maps -o "$(DIST)/popup.dart.js" web/popup.dart; \
	rm -f "$(DIST)"/*.deps "$(DIST)"/*.map "$(DIST)"/*.info.json; \
	cur=$$(sed -n 's/.*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$(MANIFEST)" | head -n 1); \
	test -n "$$cur" || { echo "Error: Could not read version from $(MANIFEST)" >&2; exit 1; }; \
	next=$$(echo "$$cur" | awk -F. -v OFS=. '{ if (NF == 0 || $$NF !~ /^[0-9]+$$/) exit 1; $$NF = $$NF + 1; print }'); \
	test -n "$$next" || { echo "Error: Invalid manifest version \"$$cur\"" >&2; exit 1; }; \
	tmp=$$(mktemp); \
	sed "s/\"version\":[[:space:]]*\"$$cur\"/\"version\": \"$$next\"/" "$(MANIFEST)" > "$$tmp" && chmod 644 "$$tmp" && mv "$$tmp" "$(MANIFEST)"; \
	cp "$(MANIFEST)" "$(DIST)/manifest.json"; \
	cp web/popup.html web/popup.css web/content_styles.css web/yt_timedtext_bridge.js "$(DIST)/"; \
	for s in 16 48 128; do \
		test -f "web/icons/icon$$s.png" || { echo "Error: Missing web/icons/icon$$s.png" >&2; exit 1; }; \
		cp "web/icons/icon$$s.png" "$(DIST)/icons/icon$$s.png"; \
	done; \
	echo "Version bumped: $$cur -> $$next"; \
	echo "BilinguaX v$$next built into ./$(DIST)"

crx: build ## Build and pack a signed .crx
	@command -v "$(CHROME)" >/dev/null 2>&1 || test -x "$(CHROME)" || { echo "Chrome not found: $(CHROME)" >&2; exit 1; }
	@mkdir -p "$(OUT)" "$$(dirname "$(KEY)")"
	@if [ -f "$(KEY)" ]; then \
		"$(CHROME)" --pack-extension="$(abspath $(DIST))" --pack-extension-key="$(abspath $(KEY))" --no-message-box; \
	else \
		"$(CHROME)" --pack-extension="$(abspath $(DIST))" --no-message-box; \
		mv -f "$(abspath $(DIST)).pem" "$(KEY)"; \
		echo "Generated new key: $(KEY)"; \
	fi
	@mv -f "$(abspath $(DIST)).crx" "$(OUT)/$(NAME).crx"
	@echo "Packed: $(OUT)/$(NAME).crx"

zip: build ## Build and package a Chrome Web Store .zip
	@mkdir -p "$(OUT)" && rm -f "$(OUT)/$(NAME).zip"
	@(cd "$(DIST)" && zip -qr "$(abspath $(OUT)/$(NAME).zip)" . -x "*.DS_Store" -x "__MACOSX/*" -x "*.deps" -x "*.map")
	@echo "Zipped: $(OUT)/$(NAME).zip"

clean: ## Remove dist/ and build/ (keeps signing key)
	@rm -rf "$(DIST)" "$(OUT)"

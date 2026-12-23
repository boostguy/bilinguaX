SHELL := /bin/bash
.DEFAULT_GOAL := help

EXT_DIR  ?= ./dist
KEY_FILE ?= ./keys/extension.pem
BUILD_DIR ?= ./build
NAME     ?= bilinguaX

CRX_OUT := $(BUILD_DIR)/$(NAME).crx
ZIP_OUT := $(BUILD_DIR)/$(NAME).zip

# Auto-detect Chrome binary on macOS or Linux
ifeq ($(UNAME_S),)
  UNAME_S := $(shell uname -s)
endif
ifeq ($(UNAME_S),Darwin)
  CHROME ?= /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
else
  CHROME ?= google-chrome
endif

ABS_EXT_DIR := $(abspath $(EXT_DIR))
ABS_KEY_DIR := $(abspath $(dir $(KEY_FILE)))
ABS_KEY     := $(ABS_KEY_DIR)/$(notdir $(KEY_FILE))

GENERATED_CRX := $(abspath $(EXT_DIR)/..)/$(notdir $(EXT_DIR)).crx
GENERATED_PEM := $(abspath $(EXT_DIR)/..)/$(notdir $(EXT_DIR)).pem

.PHONY: help check crx zip clean

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-10s %s\n", $$1, $$2}'

check: ## Verify manifest.json and extension folder exist
	@test -f "$(EXT_DIR)/manifest.json" || (echo "Missing $(EXT_DIR)/manifest.json" && exit 1)
	@command -v "$(CHROME)" >/dev/null 2>&1 || test -x "$(CHROME)" || (echo "Chrome not found: $(CHROME)" && exit 1)

crx: check ## Pack extension folder into a signed .crx
	@mkdir -p "$(BUILD_DIR)" "$(ABS_KEY_DIR)"
	@if [ -f "$(KEY_FILE)" ]; then \
		"$(CHROME)" --pack-extension="$(ABS_EXT_DIR)" --pack-extension-key="$(ABS_KEY)" --no-message-box; \
	else \
		"$(CHROME)" --pack-extension="$(ABS_EXT_DIR)" --no-message-box; \
		mv -f "$(GENERATED_PEM)" "$(KEY_FILE)"; \
		echo "Generated new key: $(KEY_FILE)"; \
	fi
	@mv -f "$(GENERATED_CRX)" "$(CRX_OUT)"
	@echo "Packed: $(CRX_OUT)"

zip: check ## Build a Chrome Web Store upload .zip (manifest at root)
	@mkdir -p "$(BUILD_DIR)"
	@rm -f "$(ZIP_OUT)"
	@(cd "$(EXT_DIR)" && zip -qr "$(abspath $(ZIP_OUT))" . -x "*.DS_Store" -x "__MACOSX/*")
	@echo "Zipped: $(ZIP_OUT)"

clean: ## Remove build artifacts (keeps signing key)
	@rm -rf "$(BUILD_DIR)"

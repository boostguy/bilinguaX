import JSZip from 'jszip';
import type { BilinguaXConfig } from '../utils/bilinguaxEngine';

import pubspecYaml from '../../extension/pubspec.yaml?raw';
import makefileRaw from '../../extension/Makefile?raw';
import readmeMd from '../../extension/README.md?raw';
import manifestJson from '../../extension/web/manifest.json?raw';
import contentStylesCss from '../../extension/web/content_styles.css?raw';
import popupHtml from '../../extension/web/popup.html?raw';
import popupCss from '../../extension/web/popup.css?raw';
import popupDart from '../../extension/web/popup.dart?raw';
import backgroundDart from '../../extension/web/background.dart?raw';
import contentScriptDart from '../../extension/web/content_script.dart?raw';
import configDart from '../../extension/lib/models/bilinguax_config.dart?raw';
import domFilterDart from '../../extension/lib/core/dom_filter.dart?raw';
import loggerDart from '../../extension/lib/core/logger.dart?raw';
import translatorDart from '../../extension/lib/services/translator.dart?raw';
import googleTranslatorDart from '../../extension/lib/services/google_translator.dart?raw';
import bingTranslatorDart from '../../extension/lib/services/bing_translator.dart?raw';
import videoCaptionHookDart from '../../extension/lib/services/video_caption_hook.dart?raw';
import youtubeCaptionHookDart from '../../extension/lib/services/youtube_caption_hook.dart?raw';
import translationCacheDart from '../../extension/lib/services/translation_cache.dart?raw';
import dailyStatsDart from '../../extension/lib/services/daily_stats.dart?raw';
import mutationWatcherDart from '../../extension/lib/observers/mutation_watcher.dart?raw';
import iconSvg from '../../extension/web/icons/icon.svg?raw';
import icon16Url from '../../extension/web/icons/icon16.png?url';
import icon48Url from '../../extension/web/icons/icon48.png?url';
import icon128Url from '../../extension/web/icons/icon128.png?url';

export interface ExtensionFileEntry {
  path: string;
  language: 'dart' | 'json' | 'yaml' | 'html' | 'css' | 'sh' | 'md' | 'makefile';
  content: string;
  description: string;
}

export function buildCustomizedConfigDart(base: string, config: BilinguaXConfig): string {
  const providerEnum =
    config.provider === 'bing' ? 'TranslateProvider.bing' : 'TranslateProvider.google';
  const opacity = (config.translationOpacity / 100).toFixed(2);
  const scale = (config.translationFontScale / 100).toFixed(2);

  const formatDartList = (items: string[]) =>
    items.map((item) => `'${item.replace(/\\/g, '\\\\').replace(/'/g, "\\'")}'`).join(',\n    ');

  return base
    .replace('this.enabled = true,', `this.enabled = ${config.enabled},`)
    .replace('this.provider = TranslateProvider.google,', `this.provider = ${providerEnum},`)
    .replace('this.minWords = 5,', `this.minWords = ${config.minWords},`)
    .replace(
      'this.allowShortSubtitles = true,',
      `this.allowShortSubtitles = ${config.allowShortSubtitles},`,
    )
    .replace(
      'this.skipUiComponents = true,',
      `this.skipUiComponents = ${config.skipUiComponents},`,
    )
    .replace(
      'this.enableLogging = false,',
      `this.enableLogging = ${config.enableLogging},`,
    )
    .replace(
      'this.subtitleFontSize = 24,',
      `this.subtitleFontSize = ${config.subtitleFontSize},`,
    )
    .replace('this.translationOpacity = 0.88,', `this.translationOpacity = ${opacity},`)
    .replace('this.translationFontScale = 0.94,', `this.translationFontScale = ${scale},`)
    .replace(
      /static const List<String> defaultWhitelistDomains = \[[\s\S]*?\];/,
      `static const List<String> defaultWhitelistDomains = [\n    ${formatDartList(config.whitelistDomains)},\n  ];`,
    )
    .replace(
      /static const List<String> defaultBlacklistDomains = \[[\s\S]*?\];/,
      `static const List<String> defaultBlacklistDomains = [\n    ${formatDartList(config.blacklistDomains)},\n  ];`,
    );
}

export function getExtensionFiles(config?: BilinguaXConfig): ExtensionFileEntry[] {
  const customizedConfig = config ? buildCustomizedConfigDart(configDart, config) : configDart;
  return [
    {
      path: 'lib/core/dom_filter.dart',
      language: 'dart',
      content: domFilterDart,
      description: 'Site detection, UI exclusion, main-body selector scoping, and min-word rules',
    },
    {
      path: 'web/content_script.dart',
      language: 'dart',
      content: contentScriptDart,
      description: 'Injects sibling <div> or <p> translations while preserving original English text',
    },
    {
      path: 'web/background.dart',
      language: 'dart',
      content: backgroundDart,
      description: 'MV3 service worker bridging translation requests with two-bucket LRU caching',
    },
    {
      path: 'lib/services/translation_cache.dart',
      language: 'dart',
      content: translationCacheDart,
      description: 'Normalized two-bucket LRU cache (persistent short phrases + in-memory long text)',
    },
    {
      path: 'lib/services/daily_stats.dart',
      language: 'dart',
      content: dailyStatsDart,
      description: 'Daily API request, cache hit rate, provider, and error counters in chrome.storage.local',
    },
    {
      path: 'lib/services/google_translator.dart',
      language: 'dart',
      content: googleTranslatorDart,
      description: 'Google Translate client targeting Traditional Chinese (zh-TW)',
    },
    {
      path: 'lib/services/bing_translator.dart',
      language: 'dart',
      content: bingTranslatorDart,
      description: 'Bing / Microsoft Translator client with Edge auth token caching (zh-Hant)',
    },
    {
      path: 'lib/services/video_caption_hook.dart',
      language: 'dart',
      content: videoCaptionHookDart,
      description: 'Hooks native HTML5 <video> textTracks for X captions rendered via ::cue',
    },
    {
      path: 'lib/services/youtube_caption_hook.dart',
      language: 'dart',
      content: youtubeCaptionHookDart,
      description: 'Dedicated throttled YouTube live and rolling caption translator',
    },
    {
      path: 'lib/services/translator.dart',
      language: 'dart',
      content: translatorDart,
      description: 'TranslatorService interface and provider factory',
    },
    {
      path: 'lib/observers/mutation_watcher.dart',
      language: 'dart',
      content: mutationWatcherDart,
      description: 'Debounced MutationObserver for infinite X feeds and YouTube subtitles',
    },
    {
      path: 'lib/models/bilinguax_config.dart',
      language: 'dart',
      content: customizedConfig,
      description: 'Sound null-safe configuration model synced with Studio defaults',
    },
    {
      path: 'lib/core/logger.dart',
      language: 'dart',
      content: loggerDart,
      description: 'Optional diagnostic logger gated by enableLogging flag',
    },
    {
      path: 'web/popup.dart',
      language: 'dart',
      content: popupDart,
      description: 'Popup UI controller reading and saving chrome.storage.sync',
    },
    {
      path: 'web/popup.html',
      language: 'html',
      content: popupHtml,
      description: 'Extension toolbar popup markup',
    },
    {
      path: 'web/popup.css',
      language: 'css',
      content: popupCss,
      description: 'Extension toolbar popup styles',
    },
    {
      path: 'web/content_styles.css',
      language: 'css',
      content: contentStylesCss,
      description: 'Injected bilingual paragraph and subtitle typography rules',
    },
    {
      path: 'web/manifest.json',
      language: 'json',
      content: manifestJson,
      description: 'Chrome Manifest V3 configuration referencing compiled Dart bundles',
    },
    {
      path: 'pubspec.yaml',
      language: 'yaml',
      content: pubspecYaml,
      description: 'Dart 3 package manifest (http, web, lints)',
    },
    {
      path: 'Makefile',
      language: 'makefile',
      content: makefileRaw,
      description: 'Compiles web/*.dart into dist/, bumps manifest version, and packs .zip/.crx',
    },
    {
      path: 'README.md',
      language: 'md',
      content: readmeMd,
      description: 'Compilation and Chrome Load Unpacked instructions',
    },
  ];
}

async function renderIconPng(size: number): Promise<Blob | null> {
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (!ctx) return null;

  const radius = Math.round(size * 0.22);
  ctx.fillStyle = '#1d4ed8';
  ctx.beginPath();
  ctx.roundRect(0, 0, size, size, radius);
  ctx.fill();

  ctx.fillStyle = '#ffffff';
  ctx.font = `700 ${Math.round(size * 0.44)}px "Plus Jakarta Sans", system-ui, sans-serif`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText('BX', size / 2, size / 2 + size * 0.03);

  return new Promise((resolve) => canvas.toBlob(resolve, 'image/png'));
}

export async function downloadExtensionZip(config: BilinguaXConfig): Promise<void> {
  const zip = new JSZip();
  const root = zip.folder('bilinguax-dart-extension');
  if (!root) {
    throw new Error('Failed to initialize ZIP archive.');
  }

  for (const file of getExtensionFiles(config)) {
    root.file(file.path, file.content);
  }

  root.file('web/icons/icon.svg', iconSvg);

  // Include the generated PNG icons matching manifest.json declarations.
  const iconAssets: Array<{ size: number; url: string }> = [
    { size: 16, url: icon16Url },
    { size: 48, url: icon48Url },
    { size: 128, url: icon128Url },
  ];
  for (const { size, url } of iconAssets) {
    let blob: Blob | null = null;
    try {
      const response = await fetch(url);
      if (response.ok) {
        blob = await response.blob();
      }
    } catch {
      blob = null;
    }
    if (!blob) {
      blob = await renderIconPng(size);
    }
    if (blob) {
      root.file(`web/icons/icon${size}.png`, blob);
    }
  }

  const archiveBlob = await zip.generateAsync({ type: 'blob' });
  const url = URL.createObjectURL(archiveBlob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = 'bilinguax-dart-extension.zip';
  document.body.appendChild(anchor);
  anchor.click();
  anchor.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

import { useState } from 'react';
import { Download } from 'lucide-react';
import type { BilinguaXConfig } from '../utils/bilinguaxEngine';

interface InstallGuideViewProps {
  config: BilinguaXConfig;
  onDownloadZip: () => void;
  isDownloading: boolean;
}

export function InstallGuideView({
  config,
  onDownloadZip,
  isDownloading,
}: InstallGuideViewProps) {
  const [popupTranslated, setPopupTranslated] = useState(false);

  return (
    <div className="grid grid-cols-1 gap-6 xl:grid-cols-[minmax(0,1fr)_340px]">
      <div className="flex flex-col gap-6">
        <section className="rounded-xl border border-slate-200 bg-white p-6">
          <h2 className="text-xl font-bold tracking-tight text-slate-900">
            Build and Load BilinguaX in Chrome
          </h2>
          <p className="mt-2 max-w-[68ch] text-sm leading-relaxed text-slate-600">
            Chrome Manifest V3 only runs JavaScript (or WebAssembly) inside content scripts and background workers.
            BilinguaX is written entirely in sound null-safe Dart 3 and compiled to optimized bundles with{' '}
            <code className="rounded bg-slate-100 px-1.5 py-0.5 font-mono text-xs text-slate-800">
              dart compile js
            </code>
            , so you maintain zero hand-written JavaScript or TypeScript.
          </p>

          <ol className="mt-6 flex flex-col gap-5 border-t border-slate-100 pt-6">
            <li className="flex gap-4">
              <span className="font-mono text-sm font-semibold text-blue-700 tabular-nums">01</span>
              <div className="min-w-0 flex-1">
                <h3 className="text-sm font-semibold text-slate-900">Download the configured Dart source</h3>
                <p className="mt-1 text-sm text-slate-600">
                  The ZIP archive bakes your current Simulator defaults into{' '}
                  <code className="font-mono text-xs text-slate-800">lib/models/bilinguax_config.dart</code>, including{' '}
                  {config.provider === 'google' ? 'Google Translate' : 'Bing Translator'}, a{' '}
                  {config.minWords}-word minimum filter, {config.subtitleFontSize}px subtitles, and diagnostic logging ({config.enableLogging ? 'on' : 'off'}).
                </p>
                <button
                  type="button"
                  onClick={onDownloadZip}
                  disabled={isDownloading}
                  className="mt-3 inline-flex items-center gap-2 rounded-md bg-blue-700 px-4 py-2 text-xs font-semibold text-white hover:bg-blue-800 disabled:opacity-60 whitespace-nowrap"
                >
                  <Download className="h-3.5 w-3.5 shrink-0" />
                  <span>{isDownloading ? 'Packaging...' : 'Download Extension ZIP'}</span>
                </button>
              </div>
            </li>

            <li className="flex gap-4 border-t border-slate-100 pt-5">
              <span className="font-mono text-sm font-semibold text-blue-700 tabular-nums">02</span>
              <div className="min-w-0 flex-1">
                <h3 className="text-sm font-semibold text-slate-900">Compile Dart 3 to MV3 bundles</h3>
                <p className="mt-1 text-sm text-slate-600">
                  With Dart SDK 3.4 or newer installed, unzip the package and run <code className="font-mono text-xs text-slate-800">make</code>. Each successful build automatically bumps the patch version in{' '}
                  <code className="font-mono text-xs text-slate-800">web/manifest.json</code> by +1.
                </p>
                <pre className="mt-2.5 overflow-x-auto rounded-lg bg-slate-950 p-3.5 font-mono text-xs leading-relaxed text-slate-100">
{`cd bilinguax-dart-extension
make        # build dist/
make zip    # build + package .zip`}
                </pre>
              </div>
            </li>

            <li className="flex gap-4 border-t border-slate-100 pt-5">
              <span className="font-mono text-sm font-semibold text-blue-700 tabular-nums">03</span>
              <div className="min-w-0 flex-1">
                <h3 className="text-sm font-semibold text-slate-900">Load the unpacked extension in Chrome</h3>
                <p className="mt-1 text-sm leading-relaxed text-slate-600">
                  Open <code className="rounded bg-slate-100 px-1.5 py-0.5 font-mono text-xs">chrome://extensions</code>,
                  turn on Developer mode in the top-right corner, click Load unpacked, and select the generated{' '}
                  <code className="font-mono text-xs text-slate-800">dist/</code> directory.
                </p>
              </div>
            </li>
          </ol>
        </section>

        <section className="rounded-xl border border-slate-200 bg-white p-6">
          <h3 className="text-sm font-semibold text-slate-900">Diagnosing Translation Issues</h3>
          <p className="mt-1.5 text-sm leading-relaxed text-slate-600">
            Turn on <span className="font-medium text-slate-900">Enable diagnostic logging</span> in the popup or Inspector to emit structured{' '}
            <code className="rounded bg-slate-100 px-1.5 py-0.5 font-mono text-xs text-slate-800">[BilinguaX]</code>{' '}
            traces in DevTools across the popup, page content script, and background service worker (candidate counts, skip reasons, batch API calls saved, cache hits/misses, and HTTP latency).
          </p>
        </section>

        <section className="rounded-xl border border-slate-200 bg-white p-6">
          <h3 className="text-sm font-semibold text-slate-900">API Endpoints &amp; Batching</h3>
          <div className="mt-3 divide-y divide-slate-100 text-sm">
            <div className="flex flex-col gap-1 py-3 sm:flex-row sm:items-baseline sm:justify-between">
              <span className="font-medium text-slate-900">Google Translate (zh-TW)</span>
              <code className="font-mono text-xs text-slate-500">translate.googleapis.com/translate_a/single</code>
            </div>
            <div className="flex flex-col gap-1 py-3 sm:flex-row sm:items-baseline sm:justify-between">
              <span className="font-medium text-slate-900">Bing Translator (zh-Hant)</span>
              <code className="font-mono text-xs text-slate-500">api-edge.cognitive.microsofttranslator.com</code>
            </div>
          </div>
          <p className="mt-3 text-xs leading-relaxed text-slate-500">
            Translation requests run inside the Dart MV3 background service worker with an in-memory 400-entry cache and request deduplication. Bing batches up to 40 blocks natively per POST; Google combines up to 30 blocks (switching to POST for long multi-paragraph posts) and falls back per item only on mismatch.
          </p>
        </section>
      </div>

      {/* Live Chrome Toolbar Popup Preview */}
      <aside className="flex flex-col gap-3">
        <div className="text-xs font-semibold text-slate-600">Chrome Toolbar Popup Preview</div>
        <div className="overflow-hidden rounded-xl border border-slate-300 bg-slate-50 shadow-sm">
          <div className="flex flex-col gap-3 p-4">
            <div className="flex items-center justify-between border-b border-slate-200 pb-2.5">
              <span className="text-base font-bold tracking-tight text-slate-900">BilinguaX</span>
              <span className="rounded-full border border-emerald-200 bg-emerald-50 px-2 py-0.5 text-[11px] font-semibold text-emerald-700">
                Whitelisted
              </span>
            </div>

            <div className="rounded-lg border border-slate-200 bg-white p-2.5 text-xs">
              <div className="flex items-center justify-between">
                <span className="font-semibold text-slate-500">Current site</span>
                <span className="font-mono font-semibold text-slate-900">x.com</span>
              </div>
              <div className="mt-2 grid grid-cols-2 gap-1.5">
                <span className="rounded-md border border-emerald-500 bg-emerald-50 py-1 text-center font-semibold text-emerald-700">
                  Whitelist
                </span>
                <span className="rounded-md border border-slate-200 bg-slate-50 py-1 text-center font-semibold text-slate-600">
                  Blacklist
                </span>
              </div>
            </div>

            <div className="text-xs">
              <div className="mb-1 font-medium text-slate-600">Translate API</div>
              <div className="rounded-md border border-slate-300 bg-white px-2.5 py-2 text-[13px] text-slate-900">
                {config.provider === 'google'
                  ? 'Google Translate (zh-TW)'
                  : 'Bing Translator (zh-Hant)'}
              </div>
            </div>

            <div className="text-xs">
              <div className="flex items-center justify-between">
                <span className="font-medium text-slate-600">Skip short text under</span>
                <span className="font-mono font-medium text-blue-700 tabular-nums">
                  {config.minWords} {config.minWords === 1 ? 'word' : 'words'}
                </span>
              </div>
              <div className="mt-2 h-1.5 w-full rounded-full bg-slate-200">
                <div
                  className="h-1.5 rounded-full bg-blue-700"
                  style={{ width: `${((config.minWords - 1) / 14) * 100}%` }}
                />
              </div>
            </div>

            <div className="text-xs">
              <div className="flex items-center justify-between">
                <span className="font-medium text-slate-600">YouTube subtitle size</span>
                <span className="font-mono font-medium text-blue-700 tabular-nums">
                  {config.subtitleFontSize}px
                </span>
              </div>
              <div className="mt-2 h-1.5 w-full rounded-full bg-slate-200">
                <div
                  className="h-1.5 rounded-full bg-blue-700"
                  style={{ width: `${((config.subtitleFontSize - 14) / 22) * 100}%` }}
                />
              </div>
            </div>

            <div className="flex flex-col gap-1.5 text-xs text-slate-700">
              <div>{config.skipUiComponents ? '✓' : '○'} Exclude UI components</div>
              <div className="mt-1 border-t border-slate-200 pt-2 text-slate-600">
                {config.enableLogging ? '✓' : '○'} Enable diagnostic logging
              </div>
            </div>

            <div className="rounded-lg border border-slate-200 bg-white px-2.5 py-2 text-xs font-semibold text-slate-700">
              ▸ Domain lists ({config.whitelistDomains.length} allow · {config.blacklistDomains.length} block)
            </div>

            <button
              type="button"
              onClick={() => setPopupTranslated((prev) => !prev)}
              className={`rounded-md px-3 py-2 text-center text-xs font-semibold transition-colors ${
                popupTranslated
                  ? 'border border-slate-300 bg-white text-slate-900 hover:bg-slate-100'
                  : 'border border-blue-700 bg-blue-700 text-white hover:bg-blue-800'
              }`}
            >
              {popupTranslated ? 'Show Origin' : 'Translate'}
            </button>
            <div className="text-center text-[11px] text-slate-500">
              {popupTranslated ? 'Translated 4 blocks.' : 'Click to preview button toggle'}
            </div>
          </div>
        </div>
      </aside>
    </div>
  );
}

import { RotateCcw, X } from 'lucide-react';
import {
  DEFAULT_CONFIG,
  type AppendTag,
  type BilinguaXConfig,
  type TranslateProvider,
} from '../utils/bilinguaxEngine';

interface InspectorSidebarProps {
  config: BilinguaXConfig;
  onChange: (next: BilinguaXConfig) => void;
  stats: { translated: number; skippedUi: number; skippedShort: number };
  onCloseMobile?: () => void;
}

export function InspectorSidebar({
  config,
  onChange,
  stats,
  onCloseMobile,
}: InspectorSidebarProps) {
  const update = <K extends keyof BilinguaXConfig>(key: K, value: BilinguaXConfig[K]) => {
    onChange({ ...config, [key]: value });
  };

  return (
    <aside
      aria-label="Extension settings"
      className="flex h-full w-full flex-col gap-3.5 overflow-y-auto border-r border-slate-200 bg-white px-4 py-3.5 lg:w-[288px] lg:shrink-0"
    >
      <div className="flex items-center justify-between border-b border-slate-100 pb-2.5">
        <div>
          <h2 className="text-sm font-semibold text-slate-900">Extension Settings</h2>
          <p className="text-xs text-slate-500">Synced with Dart popup defaults</p>
        </div>
        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={() => onChange(DEFAULT_CONFIG)}
            title="Reset defaults"
            aria-label="Reset settings to defaults"
            className="flex h-8 w-8 items-center justify-center rounded-md text-slate-500 hover:bg-slate-100 hover:text-slate-900"
          >
            <RotateCcw className="h-3.5 w-3.5" />
          </button>
          {onCloseMobile && (
            <button
              type="button"
              onClick={onCloseMobile}
              aria-label="Close settings drawer"
              className="flex h-8 w-8 items-center justify-center rounded-md text-slate-500 hover:bg-slate-100 hover:text-slate-900 lg:hidden"
            >
              <X className="h-4 w-4" />
            </button>
          )}
        </div>
      </div>

      {/* Active Toggle */}
      <label className="flex items-center justify-between gap-3 py-1 text-sm font-medium text-slate-900">
        <span>Translation active</span>
        <input
          type="checkbox"
          checked={config.enabled}
          onChange={(e) => update('enabled', e.target.checked)}
          className="h-4 w-4 rounded border-slate-300 text-blue-700 accent-blue-700"
        />
      </label>

      {/* Summary Counts */}
      <div className="grid grid-cols-3 border-y border-slate-100 py-2 text-center">
        <div>
          <div className="font-mono text-lg font-semibold text-blue-700 tabular-nums" data-testid="stat-translated">
            {stats.translated}
          </div>
          <div className="text-[11px] text-slate-500">Translated</div>
        </div>
        <div className="border-x border-slate-100">
          <div className="font-mono text-lg font-semibold text-slate-800 tabular-nums" data-testid="stat-skipped-ui">
            {stats.skippedUi}
          </div>
          <div className="text-[11px] text-slate-500">UI skipped</div>
        </div>
        <div>
          <div className="font-mono text-lg font-semibold text-slate-800 tabular-nums" data-testid="stat-skipped-short">
            {stats.skippedShort}
          </div>
          <div className="text-[11px] text-slate-500">Too short</div>
        </div>
      </div>

      {/* Provider */}
      <div className="flex flex-col gap-2">
        <span className="text-xs font-semibold text-slate-700">Translate API</span>
        <div className="grid grid-cols-2 gap-1 rounded-lg bg-slate-100 p-1" role="group" aria-label="Translate API">
          {(['google', 'bing'] as TranslateProvider[]).map((provider) => {
            const active = config.provider === provider;
            return (
              <button
                key={provider}
                type="button"
                aria-pressed={active}
                onClick={() => update('provider', provider)}
                className={`rounded-md px-3 py-1.5 text-xs font-medium transition-colors whitespace-nowrap ${
                  active
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                {provider === 'google' ? 'Google' : 'Bing'}
              </button>
            );
          })}
        </div>
        <span className="text-[11px] text-slate-500">
          Target locale: {config.provider === 'google' ? 'zh-TW (Traditional)' : 'zh-Hant (Traditional)'}
        </span>
      </div>

      {/* Append Tag */}
      <div className="flex flex-col gap-2">
        <span className="text-xs font-semibold text-slate-700">Bilingual Append Element</span>
        <div className="grid grid-cols-2 gap-1 rounded-lg bg-slate-100 p-1" role="group" aria-label="Append HTML Element">
          {(['div', 'p'] as AppendTag[]).map((tag) => {
            const active = config.appendTag === tag;
            return (
              <button
                key={tag}
                type="button"
                aria-pressed={active}
                onClick={() => update('appendTag', tag)}
                className={`rounded-md px-3 py-1.5 font-mono text-xs font-medium transition-colors whitespace-nowrap ${
                  active
                    ? 'bg-white text-slate-900 shadow-xs'
                    : 'text-slate-600 hover:text-slate-900'
                }`}
              >
                {`<${tag}>`}
              </button>
            );
          })}
        </div>
        <span className="text-[11px] text-slate-500">
          Appends below original English without replacing words.
        </span>
      </div>

      {/* Min Words */}
      <div className="flex flex-col gap-2">
        <div className="flex items-center justify-between text-xs">
          <label htmlFor="min-words-range" className="font-semibold text-slate-700">
            Minimum word count
          </label>
          <span className="font-mono font-medium text-blue-700 tabular-nums" data-testid="min-words-readout">
            {config.minWords} {config.minWords === 1 ? 'word' : 'words'}
          </span>
        </div>
        <input
          id="min-words-range"
          type="range"
          min={1}
          max={15}
          value={config.minWords}
          onChange={(e) => update('minWords', Number(e.target.value))}
          className="h-1.5 w-full cursor-pointer appearance-none rounded-lg bg-slate-200 accent-blue-700"
        />
        <span className="text-[11px] text-slate-500">
          Skips short 2–5 word spans/divs below this threshold.
        </span>
      </div>

      {/* Target Scopes */}
      <fieldset className="flex flex-col gap-1.5 border-t border-slate-100 pt-3">
        <legend className="mb-1 text-xs font-semibold text-slate-700">Target Focus</legend>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.translateXPosts}
            onChange={(e) => update('translateXPosts', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>X posts &amp; threads</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.translateXSubtitles}
            onChange={(e) => update('translateXSubtitles', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>X video subtitles</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.translateYouTubeSubtitles}
            onChange={(e) => update('translateYouTubeSubtitles', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>YouTube subtitles</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.translateMainBody}
            onChange={(e) => update('translateMainBody', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Main body text &amp; paragraphs</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.allowShortSubtitles}
            onChange={(e) => update('allowShortSubtitles', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Translate short subtitle lines</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.skipUiComponents}
            onChange={(e) => update('skipUiComponents', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Exclude UI components</span>
        </label>
      </fieldset>

      {/* Inspection & Display */}
      <fieldset className="flex flex-col gap-2 border-t border-slate-100 pt-3">
        <legend className="mb-0.5 text-xs font-semibold text-slate-700">Inspection &amp; Display</legend>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.highlightSkipped}
            onChange={(e) => update('highlightSkipped', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Outline skipped nodes</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.showLanguageHint}
            onChange={(e) => update('showLanguageHint', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Show injected tag hint</span>
        </label>
        <label className="flex items-center gap-2.5 text-[13px] text-slate-700">
          <input
            type="checkbox"
            checked={config.enableLogging}
            onChange={(e) => update('enableLogging', e.target.checked)}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Enable diagnostic logging</span>
        </label>
        <div className="flex flex-col gap-1">
          <div className="flex items-center justify-between text-xs text-slate-600">
            <label htmlFor="subtitle-size-range">Subtitle font size</label>
            <span className="font-mono tabular-nums text-blue-700" data-testid="subtitle-size-readout">
              {config.subtitleFontSize}px
            </span>
          </div>
          <input
            id="subtitle-size-range"
            type="range"
            min={14}
            max={36}
            value={config.subtitleFontSize}
            onChange={(e) => update('subtitleFontSize', Number(e.target.value))}
            className="h-1.5 w-full cursor-pointer appearance-none rounded-lg bg-slate-200 accent-blue-700"
          />
        </div>
        <div className="flex flex-col gap-1">
          <div className="flex items-center justify-between text-xs text-slate-600">
            <label htmlFor="opacity-range">Translation opacity</label>
            <span className="font-mono tabular-nums">{config.translationOpacity}%</span>
          </div>
          <input
            id="opacity-range"
            type="range"
            min={50}
            max={100}
            value={config.translationOpacity}
            onChange={(e) => update('translationOpacity', Number(e.target.value))}
            className="h-1.5 w-full cursor-pointer appearance-none rounded-lg bg-slate-200 accent-blue-700"
          />
        </div>
        <div className="flex flex-col gap-1">
          <div className="flex items-center justify-between text-xs text-slate-600">
            <label htmlFor="scale-range">Translation size</label>
            <span className="font-mono tabular-nums">{config.translationFontScale}%</span>
          </div>
          <input
            id="scale-range"
            type="range"
            min={82}
            max={110}
            value={config.translationFontScale}
            onChange={(e) => update('translationFontScale', Number(e.target.value))}
            className="h-1.5 w-full cursor-pointer appearance-none rounded-lg bg-slate-200 accent-blue-700"
          />
        </div>
      </fieldset>
    </aside>
  );
}

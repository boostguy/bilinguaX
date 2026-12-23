import { useState } from 'react';
import { CUSTOM_TEST_PRESETS } from '../data/demoScenes';
import {
  evaluateNode,
  type BilinguaXConfig,
  type NodeKind,
} from '../utils/bilinguaxEngine';
import { translateText, type TranslationResult } from '../utils/translateClient';

interface RuleTesterSceneProps {
  config: BilinguaXConfig;
}

export function RuleTesterScene({ config }: RuleTesterSceneProps) {
  const [text, setText] = useState(
    'Bilingual reading helps you pick up natural phrasing faster without pausing to open a dictionary.',
  );
  const [tagName, setTagName] = useState('p');
  const [kind, setKind] = useState<NodeKind>('article_body');
  const [insideMainContent, setInsideMainContent] = useState(true);
  const [isLoading, setIsLoading] = useState(false);
  const [result, setResult] = useState<TranslationResult | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const decision = evaluateNode(
    {
      text,
      tagName,
      kind,
      insideMainContent,
      insideUiContainer: kind === 'ui_control' || kind === 'nav_link',
    },
    config,
  );

  const handleTranslate = async () => {
    setErrorMsg(null);
    if (!text.trim()) {
      setErrorMsg('Enter an English phrase or sentence to test.');
      return;
    }
    if (!decision.shouldTranslate) {
      setResult(null);
      return;
    }
    setIsLoading(true);
    try {
      const res = await translateText(text, config.provider);
      setResult(res);
    } finally {
      setIsLoading(false);
    }
  };

  return (
    <div className="rounded-xl border border-slate-200 bg-white p-5 sm:p-6">
      <div className="mb-5">
        <h2 className="text-lg font-bold tracking-tight text-slate-900">Custom Rule Tester</h2>
        <p className="mt-1 text-sm text-slate-600">
          Paste any English text and choose its HTML tag or page region to inspect whether BilinguaX translates or skips it.
        </p>
      </div>

      {/* Presets */}
      <div className="mb-4 flex flex-wrap gap-2">
        {CUSTOM_TEST_PRESETS.map((preset) => (
          <button
            key={preset.label}
            type="button"
            onClick={() => {
              setText(preset.text);
              setTagName(preset.tagName);
              setKind(preset.kind);
              setInsideMainContent(preset.kind !== 'ui_control');
              setResult(null);
              setErrorMsg(null);
            }}
            className="rounded-md border border-slate-200 bg-slate-50 px-3 py-1.5 text-xs font-medium text-slate-700 transition-colors hover:border-slate-300 hover:bg-slate-100"
          >
            {preset.label}
          </button>
        ))}
      </div>

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
        <label className="flex flex-col gap-1.5 text-xs font-medium text-slate-700">
          <span>HTML Element Tag</span>
          <select
            value={tagName}
            onChange={(e) => {
              setTagName(e.target.value);
              setResult(null);
            }}
            className="rounded-md border border-slate-300 bg-white px-3 py-2 font-mono text-xs text-slate-900"
          >
            <option value="p">&lt;p&gt;</option>
            <option value="div">&lt;div&gt;</option>
            <option value="span">&lt;span&gt;</option>
            <option value="button">&lt;button&gt;</option>
            <option value="nav">&lt;nav&gt;</option>
          </select>
        </label>

        <label className="flex flex-col gap-1.5 text-xs font-medium text-slate-700">
          <span>Content Context</span>
          <select
            value={kind}
            onChange={(e) => {
              setKind(e.target.value as NodeKind);
              setResult(null);
            }}
            className="rounded-md border border-slate-300 bg-white px-3 py-2 text-xs text-slate-900"
          >
            <option value="article_body">Main article body</option>
            <option value="x_post">X post</option>
            <option value="x_subtitle">X video subtitle</option>
            <option value="youtube_subtitle">YouTube subtitle</option>
            <option value="custom_span">Generic span/div</option>
            <option value="ui_control">UI button / control</option>
          </select>
        </label>

        <label className="flex items-center gap-2.5 self-end pb-2 text-xs font-medium text-slate-700">
          <input
            type="checkbox"
            checked={insideMainContent}
            onChange={(e) => {
              setInsideMainContent(e.target.checked);
              setResult(null);
            }}
            className="h-4 w-4 rounded border-slate-300 accent-blue-700"
          />
          <span>Inside &lt;main&gt; / &lt;article&gt;</span>
        </label>
      </div>

      <label className="mt-4 flex flex-col gap-1.5 text-xs font-medium text-slate-700">
        <span>English Sample Text</span>
        <textarea
          rows={3}
          value={text}
          onChange={(e) => {
            setText(e.target.value);
            setResult(null);
            setErrorMsg(null);
          }}
          placeholder="Type or paste an English sentence..."
          className="w-full rounded-md border border-slate-300 bg-white px-3 py-2.5 text-sm text-slate-900 focus:border-blue-600 focus:outline-none focus:ring-2 focus:ring-blue-600/20"
        />
      </label>

      {errorMsg && <p className="mt-2 text-xs font-medium text-red-600">{errorMsg}</p>}

      <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-slate-100 pt-4">
        <div className="text-sm" data-testid="tester-verdict">
          <span className="font-semibold text-slate-900">
            Verdict: {decision.shouldTranslate ? 'Translate' : 'Skip'}
          </span>
          <span aria-hidden="true" className="mx-2 text-slate-300">·</span>
          <span className="text-slate-600">{decision.reason}</span>
          <span aria-hidden="true" className="mx-2 text-slate-300">·</span>
          <span className="font-mono text-xs text-slate-500 tabular-nums">
            {decision.wordCount} {decision.wordCount === 1 ? 'word' : 'words'}
          </span>
        </div>
        <button
          type="button"
          onClick={handleTranslate}
          disabled={isLoading || !decision.shouldTranslate}
          className="rounded-md bg-blue-700 px-4 py-2 text-xs font-semibold text-white transition-colors hover:bg-blue-800 disabled:cursor-not-allowed disabled:bg-slate-300 disabled:text-slate-600"
        >
          {isLoading
            ? 'Translating...'
            : `Test via ${config.provider === 'google' ? 'Google' : 'Bing'}`}
        </button>
      </div>

      {/* Output Preview */}
      {decision.shouldTranslate && result && (
        <div className="mt-5 rounded-lg border border-slate-200 bg-slate-50 p-4">
          <div className="text-[15px] leading-relaxed text-slate-900">{text}</div>
          {result.translatedText ? (
            <div className="mt-1.5 border-t border-blue-100 pt-1.5 text-[14px] leading-relaxed text-blue-900" lang="zh-Hant">
              {result.translatedText}
            </div>
          ) : (
            <p className="mt-2 text-xs text-amber-800">{result.message}</p>
          )}
          <div className="mt-2 font-mono text-[11px] text-slate-500">
            {`Appended <${config.appendTag}> · Provider: ${result.provider} · Source: ${result.source}`}
          </div>
        </div>
      )}
    </div>
  );
}

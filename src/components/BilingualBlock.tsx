import type { BilinguaXConfig, FilterDecision } from '../utils/bilinguaxEngine';

interface BilingualBlockProps {
  original: string;
  translated: string | null;
  decision: FilterDecision;
  config: BilinguaXConfig;
  variant?: 'default' | 'subtitle' | 'heading' | 'blockquote' | 'inline-label';
  sourceTag?: 'div' | 'p' | 'span' | 'h1' | 'h2' | 'blockquote';
}

export function BilingualBlock({
  original,
  translated,
  decision,
  config,
  variant = 'default',
  sourceTag = 'div',
}: BilingualBlockProps) {
  const showSkippedOutline = config.highlightSkipped && !decision.shouldTranslate;

  const sourceClasses =
    variant === 'subtitle'
      ? 'text-base sm:text-[17px] font-medium leading-snug text-white drop-shadow-[0_1px_2px_rgba(0,0,0,0.9)] [text-wrap:balance] block'
      : variant === 'heading'
        ? 'text-2xl sm:text-3xl font-bold tracking-tight leading-tight text-slate-900 [text-wrap:balance]'
        : variant === 'blockquote'
          ? 'text-base italic leading-relaxed text-slate-700'
          : variant === 'inline-label'
            ? 'text-xs font-medium text-slate-500'
            : 'text-[15px] leading-relaxed text-slate-900';

  const baseTranslationPx =
    variant === 'heading'
      ? 19
      : variant === 'blockquote'
        ? 14.5
        : variant === 'inline-label'
          ? 12
          : 14.5;

  const translationStyle =
    variant === 'subtitle'
      ? {
          opacity: 1,
          fontSize: `${config.subtitleFontSize}px`,
        }
      : {
          opacity: config.translationOpacity / 100,
          fontSize: `${(baseTranslationPx * (config.translationFontScale / 100)).toFixed(1)}px`,
        };

  const renderSource = () => {
    switch (sourceTag) {
      case 'h1':
        return <h1 className={sourceClasses}>{original}</h1>;
      case 'h2':
        return <h2 className={sourceClasses}>{original}</h2>;
      case 'p':
        return <p className={sourceClasses}>{original}</p>;
      case 'blockquote':
        return <blockquote className={sourceClasses}>{original}</blockquote>;
      case 'span':
        return <span className={sourceClasses}>{original}</span>;
      default:
        return <div className={sourceClasses}>{original}</div>;
    }
  };

  return (
    <div
      className={
        showSkippedOutline
          ? 'rounded-md border border-dashed border-amber-400/80 bg-amber-50/40 px-2.5 py-1.5 transition-colors'
          : 'transition-colors'
      }
      data-bilinguax-status={decision.shouldTranslate ? 'translated' : decision.category}
    >
      {renderSource()}

      {decision.shouldTranslate && translated && (
        <div
          lang="zh-Hant"
          data-bilinguax-appended="div"
          className={
            variant === 'subtitle'
              ? 'mt-1.5 block font-medium leading-[1.35] text-amber-200 [text-shadow:0_1px_4px_rgba(0,0,0,0.92)]'
              : variant === 'blockquote'
                ? 'mt-1.5 border-t border-slate-200/80 pt-1.5 font-normal leading-relaxed text-slate-700'
                : variant === 'inline-label'
                  ? 'mt-1.5 border-t border-slate-200/80 pt-1.5 font-normal leading-relaxed text-slate-500'
                  : 'mt-1.5 border-t border-slate-200/80 pt-1.5 font-normal leading-relaxed text-slate-900'
          }
          style={translationStyle}
        >
          {translated}
          {config.showLanguageHint && (
            <span className="ml-2 font-mono text-[11px] text-slate-400">
              {`· <div> · ${config.provider === 'google' ? 'Google' : 'Bing'}`}
            </span>
          )}
        </div>
      )}

      {showSkippedOutline && (
        <div className="mt-1 font-mono text-[11px] text-amber-800">
          Skipped: {decision.reason}
        </div>
      )}
    </div>
  );
}

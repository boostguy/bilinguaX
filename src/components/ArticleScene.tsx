import { ARTICLE_BLOCKS, ARTICLE_COVER, ARTICLE_NAV_LINKS, getReferenceTranslation } from '../data/demoScenes';
import { evaluateNode, type BilinguaXConfig, type FilterDecision } from '../utils/bilinguaxEngine';
import { BilingualBlock } from './BilingualBlock';

interface ArticleSceneProps {
  config: BilinguaXConfig;
}

export function getArticleSceneDecisions(config: BilinguaXConfig): FilterDecision[] {
  const decisions: FilterDecision[] = [];
  for (const link of ARTICLE_NAV_LINKS) {
    decisions.push(evaluateNode({ text: link, tagName: 'nav', kind: 'nav_link', insideUiContainer: true }, config));
  }
  for (const block of ARTICLE_BLOCKS) {
    decisions.push(
      evaluateNode(
        {
          text: block.en,
          tagName: block.tagName,
          kind: block.kind,
          insideMainContent: block.insideMainContent,
        },
        config,
      ),
    );
  }
  decisions.push(evaluateNode({ text: 'Subscribe for weekly notes', tagName: 'footer', kind: 'ui_control', insideUiContainer: true }, config));
  return decisions;
}

export function ArticleScene({ config }: ArticleSceneProps) {
  return (
    <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
      <div className="flex items-center justify-between border-b border-slate-200 bg-slate-50 px-4 py-2 text-xs text-slate-500">
        <span className="font-mono text-slate-700">journal.example.org/bilingual-reading</span>
        <span>Only &lt;article&gt; body text translated · short spans &amp; chrome skipped</span>
      </div>

      {/* Simulated Site Header (UI — excluded) */}
      <header className="flex items-center justify-between border-b border-slate-100 px-6 py-3.5 text-sm">
        <span className="font-semibold text-slate-900">Reading Journal</span>
        <nav className="flex items-center gap-5 text-xs font-medium text-slate-500">
          {ARTICLE_NAV_LINKS.map((link) => (
            <span
              key={link}
              className={
                config.highlightSkipped
                  ? 'rounded border border-dashed border-amber-400/80 bg-amber-50/40 px-1.5 py-0.5 text-amber-800'
                  : ''
              }
            >
              {link}
            </span>
          ))}
        </nav>
      </header>

      <article className="mx-auto max-w-[70ch] px-6 py-8">
        <div className="mb-3 text-xs text-slate-500">
          <span>Interface Design</span>
          <span aria-hidden="true" className="mx-2">·</span>
          <span>March 2026</span>
          <span aria-hidden="true" className="mx-2">·</span>
          <span>4 min read</span>
        </div>

        <div className="mb-5">
          <img
            src={ARTICLE_COVER}
            alt="Quiet sunlit reading room with notebook on oak desk"
            referrerPolicy="no-referrer"
            className="aspect-[16/9] max-h-[300px] w-full rounded-lg bg-slate-100 object-cover"
          />
        </div>

        <div className="flex flex-col gap-5">
          {ARTICLE_BLOCKS.map((block) => {
            const decision = evaluateNode(
              {
                text: block.en,
                tagName: block.tagName,
                kind: block.kind,
                insideMainContent: block.insideMainContent,
              },
              config,
            );
            const zh = getReferenceTranslation(block.en, config.provider);
            const variant =
              block.tagName === 'h1'
                ? 'heading'
                : block.tagName === 'blockquote'
                  ? 'blockquote'
                  : block.kind === 'short_label'
                    ? 'inline-label'
                    : 'default';

            return (
              <div
                key={block.id}
                className={block.tagName === 'blockquote' ? 'rounded-md bg-slate-50 px-5 py-3.5' : ''}
              >
                <BilingualBlock
                  original={block.en}
                  translated={zh}
                  decision={decision}
                  config={config}
                  variant={variant}
                  sourceTag={block.tagName}
                />
              </div>
            );
          })}
        </div>
      </article>

      <footer className="border-t border-slate-100 bg-slate-50 px-6 py-4 text-xs text-slate-500">
        <span
          className={
            config.highlightSkipped
              ? 'rounded border border-dashed border-amber-400/80 bg-amber-50/40 px-2 py-1 text-amber-800'
              : ''
          }
        >
          Footer · Subscribe for weekly notes · Privacy · Terms
        </span>
      </footer>
    </div>
  );
}

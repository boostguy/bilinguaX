import { Heart, MessageCircle, Repeat2, Share } from 'lucide-react';
import { X_NAV_LABELS, X_POSTS, X_TRENDING, getReferenceTranslation } from '../data/demoScenes';
import { evaluateNode, type BilinguaXConfig, type FilterDecision } from '../utils/bilinguaxEngine';
import { BilingualBlock } from './BilingualBlock';

interface XFeedSceneProps {
  config: BilinguaXConfig;
}

export function getXSceneDecisions(config: BilinguaXConfig): FilterDecision[] {
  const decisions: FilterDecision[] = [];
  for (const label of X_NAV_LABELS) {
    decisions.push(evaluateNode({ text: label, tagName: 'nav', kind: 'nav_link', insideUiContainer: true }, config));
  }
  for (const item of X_TRENDING) {
    decisions.push(evaluateNode({ text: item.title, tagName: 'aside', kind: 'ui_control', insideUiContainer: true }, config));
  }
  for (const post of X_POSTS) {
    decisions.push(evaluateNode({ text: post.en, tagName: 'div', kind: 'x_post', insideMainContent: true }, config));
    if (post.subtitle) {
      decisions.push(evaluateNode({ text: post.subtitle.en, tagName: 'span', kind: 'x_subtitle', insideMainContent: true }, config));
    }
    decisions.push(evaluateNode({ text: 'Reply Repost Like Share', tagName: 'button', kind: 'ui_control', insideUiContainer: true }, config));
  }
  return decisions;
}

export function XFeedScene({ config }: XFeedSceneProps) {
  return (
    <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
      {/* Simulated Browser Context Bar */}
      <div className="flex items-center justify-between border-b border-slate-200 bg-slate-50 px-4 py-2 text-xs text-slate-500">
        <span className="font-mono text-slate-700">x.com/home</span>
        <span>Posts &amp; video subtitles targeted · navigation and actions ignored</span>
      </div>

      <div className="grid grid-cols-1 xl:grid-cols-[176px_minmax(0,1fr)_228px]">
        {/* X Left Navigation (UI — excluded from translation) */}
        <nav aria-label="Simulated X navigation" className="hidden border-r border-slate-100 p-4 xl:flex xl:flex-col xl:gap-1">
          {X_NAV_LABELS.map((label) => {
            const d = evaluateNode({ text: label, tagName: 'nav', kind: 'nav_link', insideUiContainer: true }, config);
            return (
              <div
                key={label}
                className={`rounded-md px-3 py-2 text-sm font-medium text-slate-700 ${
                  config.highlightSkipped && !d.shouldTranslate
                    ? 'border border-dashed border-amber-400/80 bg-amber-50/40'
                    : ''
                }`}
              >
                <span>{label}</span>
                {config.highlightSkipped && !d.shouldTranslate && (
                  <div className="mt-0.5 font-mono text-[10px] text-amber-800">UI excluded</div>
                )}
              </div>
            );
          })}
          <button
            type="button"
            className="mt-3 rounded-full bg-slate-900 px-4 py-2 text-xs font-semibold text-white"
          >
            Post
          </button>
        </nav>

        {/* X Main Timeline */}
        <div className="divide-y divide-slate-100">
          {X_POSTS.map((post) => {
            const postDecision = evaluateNode(
              { text: post.en, tagName: 'div', kind: 'x_post', insideMainContent: true },
              config,
            );
            const postZh = getReferenceTranslation(post.en, config.provider);
            const subDecision = post.subtitle
              ? evaluateNode({ text: post.subtitle.en, tagName: 'span', kind: 'x_subtitle', insideMainContent: true }, config)
              : null;
            const subZh = post.subtitle ? getReferenceTranslation(post.subtitle.en, config.provider) : null;

            return (
              <article key={post.id} className="flex gap-3 p-4 sm:p-5">
                <img
                  src={post.avatar}
                  alt={post.author}
                  referrerPolicy="no-referrer"
                  className="h-10 w-10 shrink-0 rounded-full bg-slate-200 object-cover"
                />
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-baseline gap-1.5 text-sm">
                    <span className="font-semibold text-slate-900">{post.author}</span>
                    <span className="text-xs text-slate-500">{post.handle}</span>
                    <span aria-hidden="true" className="text-xs text-slate-400">·</span>
                    <span className="font-mono text-xs text-slate-500">{post.timestamp}</span>
                  </div>

                  <div className="mt-1.5" data-testid={`tweet-text-${post.id}`}>
                    <BilingualBlock
                      original={post.en}
                      translated={postZh}
                      decision={postDecision}
                      config={config}
                      sourceTag="div"
                    />
                  </div>

                  {post.hasVideo && post.subtitle && subDecision && (
                    <div className="relative mt-3 overflow-hidden rounded-lg bg-slate-900">
                      <img
                        src="/src/assets/images/youtube_tech_thumb_1797997098463.jpg"
                        alt="Video post preview"
                        referrerPolicy="no-referrer"
                        className="aspect-video w-full object-cover opacity-85"
                      />
                      <div className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-black/85 via-black/55 to-transparent px-4 pb-3 pt-10 text-center">
                        <div className="mx-auto max-w-xl rounded-md bg-black/65 px-3.5 py-2 backdrop-blur-xs">
                          <BilingualBlock
                            original={post.subtitle.en}
                            translated={subZh}
                            decision={subDecision}
                            config={config}
                            variant="subtitle"
                            sourceTag="span"
                          />
                        </div>
                      </div>
                    </div>
                  )}

                  {/* Action Bar (UI — excluded from translation) */}
                  <div className="mt-3 flex items-center gap-6 text-xs text-slate-500 tabular-nums">
                    <span className="inline-flex items-center gap-1.5">
                      <MessageCircle className="h-3.5 w-3.5" />
                      {post.replies}
                    </span>
                    <span className="inline-flex items-center gap-1.5">
                      <Repeat2 className="h-3.5 w-3.5" />
                      {post.reposts}
                    </span>
                    <span className="inline-flex items-center gap-1.5">
                      <Heart className="h-3.5 w-3.5" />
                      {post.likes}
                    </span>
                    <span className="inline-flex items-center gap-1.5">
                      <Share className="h-3.5 w-3.5" />
                      Share
                    </span>
                  </div>
                </div>
              </article>
            );
          })}
        </div>

        {/* X Right Sidebar (UI — excluded) */}
        <aside aria-label="Simulated X trends" className="hidden border-l border-slate-100 p-4 xl:block">
          <h3 className="text-sm font-semibold text-slate-900">Trending</h3>
          <div className="mt-3 flex flex-col gap-3">
            {X_TRENDING.map((item) => {
              const d = evaluateNode({ text: item.title, tagName: 'aside', kind: 'ui_control', insideUiContainer: true }, config);
              return (
                <div
                  key={item.title}
                  className={
                    config.highlightSkipped && !d.shouldTranslate
                      ? 'rounded-md border border-dashed border-amber-400/80 bg-amber-50/40 p-2'
                      : ''
                  }
                >
                  <div className="text-[11px] text-slate-500">{item.topic}</div>
                  <div className="text-sm font-medium text-slate-900">{item.title}</div>
                  <div className="text-[11px] text-slate-500 tabular-nums">{item.posts}</div>
                </div>
              );
            })}
          </div>
        </aside>
      </div>
    </div>
  );
}

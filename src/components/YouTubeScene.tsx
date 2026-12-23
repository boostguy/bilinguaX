import { useEffect, useState } from 'react';
import { ChevronLeft, ChevronRight, Pause, Play, Share2, ThumbsUp } from 'lucide-react';
import { YOUTUBE_CUES, YOUTUBE_META, getReferenceTranslation } from '../data/demoScenes';
import { evaluateNode, type BilinguaXConfig, type FilterDecision } from '../utils/bilinguaxEngine';
import { BilingualBlock } from './BilingualBlock';

interface YouTubeSceneProps {
  config: BilinguaXConfig;
}

export function getYouTubeSceneDecisions(config: BilinguaXConfig): FilterDecision[] {
  const decisions: FilterDecision[] = [];
  decisions.push(evaluateNode({ text: 'Subscribe', tagName: 'button', kind: 'ui_control', insideUiContainer: true }, config));
  decisions.push(evaluateNode({ text: 'Share Download Save', tagName: 'button', kind: 'ui_control', insideUiContainer: true }, config));
  for (const cue of YOUTUBE_CUES) {
    decisions.push(evaluateNode({ text: cue.en, tagName: 'span', kind: 'youtube_subtitle', insideMainContent: true }, config));
  }
  decisions.push(
    evaluateNode({ text: YOUTUBE_META.description.en, tagName: 'p', kind: 'youtube_description', insideMainContent: true }, config),
  );
  for (const comment of YOUTUBE_META.comments) {
    decisions.push(evaluateNode({ text: comment.en, tagName: 'p', kind: 'youtube_comment', insideMainContent: true }, config));
  }
  return decisions;
}

export function YouTubeScene({ config }: YouTubeSceneProps) {
  const [cueIndex, setCueIndex] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);

  useEffect(() => {
    if (!isPlaying) return;
    const timer = setInterval(() => {
      setCueIndex((prev) => (prev + 1) % YOUTUBE_CUES.length);
    }, 3200);
    return () => clearInterval(timer);
  }, [isPlaying]);

  const activeCue = YOUTUBE_CUES[cueIndex];
  const cueDecision = evaluateNode(
    { text: activeCue.en, tagName: 'span', kind: 'youtube_subtitle', insideMainContent: true },
    config,
  );
  const cueZh = getReferenceTranslation(activeCue.en, config.provider);

  const descDecision = evaluateNode(
    { text: YOUTUBE_META.description.en, tagName: 'p', kind: 'youtube_description', insideMainContent: true },
    config,
  );
  const descZh = getReferenceTranslation(YOUTUBE_META.description.en, config.provider);

  return (
    <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
      <div className="flex items-center justify-between border-b border-slate-200 bg-slate-50 px-4 py-2 text-xs text-slate-500">
        <span className="font-mono text-slate-700">youtube.com/watch?v=bilinguax-demo</span>
        <span>Live caption segments observed · player buttons ignored</span>
      </div>

      <div className="p-4 sm:p-6">
        {/* Video Player Viewport */}
        <div className="relative overflow-hidden rounded-lg bg-slate-950">
          <img
            src={YOUTUBE_META.thumbnail}
            alt={YOUTUBE_META.title}
            referrerPolicy="no-referrer"
            className="aspect-video w-full object-cover"
          />

          {/* Live Bilingual Subtitle Overlay */}
          <div
            data-testid="yt-subtitle-overlay"
            className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-black/90 via-black/60 to-transparent px-5 pb-14 pt-12 text-center"
          >
            <div className="mx-auto max-w-2xl rounded-md bg-black/65 px-4 py-2.5 backdrop-blur-xs">
              <BilingualBlock
                original={activeCue.en}
                translated={cueZh}
                decision={cueDecision}
                config={config}
                variant="subtitle"
                sourceTag="span"
              />
            </div>
          </div>

          {/* Compact Player Controls */}
          <div className="absolute inset-x-0 bottom-0 flex items-center justify-between bg-slate-950/90 px-4 py-2.5 text-white">
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={() => setIsPlaying((p) => !p)}
                aria-label={isPlaying ? 'Pause subtitles' : 'Play subtitles'}
                className="inline-flex items-center gap-1.5 rounded px-2.5 py-1 text-xs font-medium hover:bg-white/15"
              >
                {isPlaying ? <Pause className="h-3.5 w-3.5" /> : <Play className="h-3.5 w-3.5" />}
                <span>{isPlaying ? 'Pause' : 'Play'}</span>
              </button>
              <button
                type="button"
                onClick={() => setCueIndex((i) => (i - 1 + YOUTUBE_CUES.length) % YOUTUBE_CUES.length)}
                aria-label="Previous subtitle cue"
                className="rounded p-1 hover:bg-white/15"
              >
                <ChevronLeft className="h-4 w-4" />
              </button>
              <button
                type="button"
                onClick={() => setCueIndex((i) => (i + 1) % YOUTUBE_CUES.length)}
                aria-label="Next subtitle cue"
                className="rounded p-1 hover:bg-white/15"
              >
                <ChevronRight className="h-4 w-4" />
              </button>
              <span className="ml-1 font-mono text-xs text-slate-300 tabular-nums">
                {activeCue.timeLabel} · Cue {cueIndex + 1}/{YOUTUBE_CUES.length}
              </span>
            </div>
            <span className="hidden font-mono text-[11px] text-slate-400 sm:inline">
              CC · EN → 繁體中文
            </span>
          </div>
        </div>

        {/* Subtitle Timeline Picker */}
        <div className="mt-3 flex flex-wrap gap-1.5">
          {YOUTUBE_CUES.map((cue, idx) => (
            <button
              key={cue.id}
              type="button"
              onClick={() => {
                setIsPlaying(false);
                setCueIndex(idx);
              }}
              className={`rounded-md px-2.5 py-1 font-mono text-xs tabular-nums transition-colors ${
                idx === cueIndex
                  ? 'bg-blue-700 text-white'
                  : 'bg-slate-100 text-slate-600 hover:bg-slate-200 hover:text-slate-900'
              }`}
            >
              {cue.timeLabel}
            </button>
          ))}
        </div>

        {/* Video Heading & UI Controls */}
        <div className="mt-5 border-b border-slate-100 pb-4">
          <h2 className="text-lg font-bold tracking-tight text-slate-900">{YOUTUBE_META.title}</h2>
          <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3 text-sm">
              <div>
                <div className="font-semibold text-slate-900">{YOUTUBE_META.channel}</div>
                <div className="text-xs text-slate-500 tabular-nums">
                  {YOUTUBE_META.subscribers} · {YOUTUBE_META.views} · {YOUTUBE_META.date}
                </div>
              </div>
              <button
                type="button"
                className={`rounded-full bg-slate-900 px-4 py-1.5 text-xs font-semibold text-white ${
                  config.highlightSkipped ? 'ring-2 ring-dashed ring-amber-400 ring-offset-1' : ''
                }`}
              >
                Subscribe
              </button>
            </div>
            <div className="flex items-center gap-2 text-xs font-medium text-slate-700">
              <span className="inline-flex items-center gap-1.5 rounded-full bg-slate-100 px-3 py-1.5">
                <ThumbsUp className="h-3.5 w-3.5" />
                Like
              </span>
              <span className="inline-flex items-center gap-1.5 rounded-full bg-slate-100 px-3 py-1.5">
                <Share2 className="h-3.5 w-3.5" />
                Share
              </span>
            </div>
          </div>
        </div>

        {/* Description */}
        <div className="mt-4 rounded-lg bg-slate-50 p-4">
          <BilingualBlock
            original={YOUTUBE_META.description.en}
            translated={descZh}
            decision={descDecision}
            config={config}
            sourceTag="p"
          />
        </div>

        {/* Comments */}
        <div className="mt-5">
          <h3 className="text-sm font-semibold text-slate-900">Comments</h3>
          <div className="mt-3 divide-y divide-slate-100">
            {YOUTUBE_META.comments.map((comment) => {
              const d = evaluateNode(
                { text: comment.en, tagName: 'p', kind: 'youtube_comment', insideMainContent: true },
                config,
              );
              const zh = getReferenceTranslation(comment.en, config.provider);
              return (
                <div key={comment.id} className="py-3">
                  <div className="mb-1 flex items-baseline gap-2 text-xs">
                    <span className="font-semibold text-slate-900">{comment.author}</span>
                    <span className="text-slate-500">{comment.time}</span>
                  </div>
                  <BilingualBlock
                    original={comment.en}
                    translated={zh}
                    decision={d}
                    config={config}
                    sourceTag="p"
                  />
                </div>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}

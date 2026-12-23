import { useEffect, useMemo, useState } from 'react';
import { TopBar, type WorkspaceTab } from './components/TopBar';
import { InspectorSidebar } from './components/InspectorSidebar';
import { XFeedScene, getXSceneDecisions } from './components/XFeedScene';
import { YouTubeScene, getYouTubeSceneDecisions } from './components/YouTubeScene';
import { ArticleScene, getArticleSceneDecisions } from './components/ArticleScene';
import { RuleTesterScene } from './components/RuleTesterScene';
import { DartSourceView } from './components/DartSourceView';
import { InstallGuideView } from './components/InstallGuideView';
import { downloadExtensionZip } from './data/extensionBundle';
import {
  DEFAULT_CONFIG,
  summarizeDecisions,
  type BilinguaXConfig,
  type SceneMode,
} from './utils/bilinguaxEngine';

const STORAGE_KEY = 'bilinguax.studio.config.v1';

const SCENE_TABS: Array<{ id: SceneMode; label: string }> = [
  { id: 'x', label: 'X Feed' },
  { id: 'youtube', label: 'YouTube' },
  { id: 'article', label: 'Web Article' },
  { id: 'tester', label: 'Rule Tester' },
];

const WORKSPACE_TABS: Array<{ id: WorkspaceTab; label: string }> = [
  { id: 'simulator', label: 'Simulator' },
  { id: 'source', label: 'Dart Source' },
  { id: 'guide', label: 'Install Guide' },
];

function loadSavedConfig(): BilinguaXConfig {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return DEFAULT_CONFIG;
    const parsed = JSON.parse(raw) as Partial<BilinguaXConfig>;
    return { ...DEFAULT_CONFIG, ...parsed };
  } catch {
    return DEFAULT_CONFIG;
  }
}

export default function App() {
  const [config, setConfig] = useState<BilinguaXConfig>(loadSavedConfig);
  const [activeTab, setActiveTab] = useState<WorkspaceTab>('simulator');
  const [scene, setScene] = useState<SceneMode>('x');
  const [isDownloading, setIsDownloading] = useState(false);
  const [downloadNotice, setDownloadNotice] = useState<string | null>(null);
  const [mobileInspectorOpen, setMobileInspectorOpen] = useState(false);

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(config));
    } catch {
      // Ignore storage quota errors in private contexts.
    }
  }, [config]);

  const stats = useMemo(() => {
    const decisions =
      scene === 'youtube'
        ? getYouTubeSceneDecisions(config)
        : scene === 'article'
          ? getArticleSceneDecisions(config)
          : getXSceneDecisions(config);
    return summarizeDecisions(decisions);
  }, [config, scene]);

  const handleDownloadZip = async () => {
    setIsDownloading(true);
    setDownloadNotice(null);
    try {
      await downloadExtensionZip(config);
      setDownloadNotice('Downloaded bilinguax-dart-extension.zip with your current settings.');
      setTimeout(() => setDownloadNotice(null), 4000);
    } catch {
      setDownloadNotice('Unable to build ZIP archive in this browser.');
    } finally {
      setIsDownloading(false);
    }
  };

  return (
    <div className="flex min-h-screen flex-col bg-slate-50 text-slate-900">
      <TopBar
        activeTab={activeTab}
        onSelectTab={setActiveTab}
        onDownloadZip={handleDownloadZip}
        isDownloading={isDownloading}
        onToggleMobileInspector={() => setMobileInspectorOpen(true)}
      />

      {/* Mobile primary view switcher */}
      <nav
        aria-label="Mobile navigation"
        className="flex items-center gap-1 border-b border-slate-200 bg-white px-4 py-2 sm:hidden"
      >
        {WORKSPACE_TABS.map((tab) => {
          const active = activeTab === tab.id;
          return (
            <button
              key={tab.id}
              type="button"
              onClick={() => setActiveTab(tab.id)}
              className={`flex-1 rounded-md px-2.5 py-1.5 text-xs font-medium whitespace-nowrap ${
                active ? 'bg-slate-900 text-white' : 'text-slate-600'
              }`}
            >
              {tab.label}
            </button>
          );
        })}
      </nav>

      {/* Main Split Workspace */}
      <div className="flex flex-1 min-h-0">
        {/* Desktop Persistent Inspector Sidebar */}
        <div className="hidden lg:block lg:sticky lg:top-14 lg:h-[calc(100vh-3.5rem)]">
          <InspectorSidebar config={config} onChange={setConfig} stats={stats} />
        </div>

        {/* Mobile Inspector Drawer */}
        {mobileInspectorOpen && (
          <div className="fixed inset-0 z-50 flex lg:hidden">
            <div
              className="fixed inset-0 bg-slate-900/40"
              onClick={() => setMobileInspectorOpen(false)}
              aria-hidden="true"
            />
            <div className="relative z-10 h-full w-[min(320px,90vw)] bg-white shadow-xl">
              <InspectorSidebar
                config={config}
                onChange={setConfig}
                stats={stats}
                onCloseMobile={() => setMobileInspectorOpen(false)}
              />
            </div>
          </div>
        )}

        {/* Main Content Stage */}
        <main className="min-w-0 flex-1 px-4 py-6 sm:px-6 lg:px-8">
          <div className="mx-auto flex max-w-[1040px] flex-col gap-5">
            {downloadNotice && (
              <div
                role="status"
                className="rounded-lg border border-blue-200 bg-blue-50 px-4 py-2.5 text-xs font-medium text-blue-900"
              >
                {downloadNotice}
              </div>
            )}

            {activeTab === 'simulator' && (
              <>
                <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
                  <div>
                    <h1 className="text-2xl font-bold tracking-tight text-slate-900">
                      Bilingual Extension Simulator
                    </h1>
                    <p className="mt-1 text-sm text-slate-600">
                      Appends Traditional Chinese via {config.provider === 'google' ? 'Google Translate' : 'Bing Translator'} in{' '}
                      <code className="font-mono text-xs text-slate-800">&lt;{config.appendTag}&gt;</code> without replacing English.
                    </p>
                  </div>

                  {/* Scene Segmented Tabs */}
                  <div
                    role="tablist"
                    aria-label="Simulated webpage scenes"
                    className="inline-flex shrink-0 items-center gap-1 rounded-lg bg-slate-200/70 p-1"
                  >
                    {SCENE_TABS.map((tab) => {
                      const active = scene === tab.id;
                      return (
                        <button
                          key={tab.id}
                          type="button"
                          role="tab"
                          aria-selected={active}
                          onClick={() => setScene(tab.id)}
                          className={`rounded-md px-3 py-1.5 text-xs font-medium transition-colors whitespace-nowrap shrink-0 ${
                            active
                              ? 'bg-white text-slate-900 shadow-xs'
                              : 'text-slate-600 hover:text-slate-900'
                          }`}
                        >
                          {tab.label}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {scene === 'x' && <XFeedScene config={config} />}
                {scene === 'youtube' && <YouTubeScene config={config} />}
                {scene === 'article' && <ArticleScene config={config} />}
                {scene === 'tester' && <RuleTesterScene config={config} />}
              </>
            )}

            {activeTab === 'source' && <DartSourceView config={config} />}

            {activeTab === 'guide' && (
              <InstallGuideView
                config={config}
                onDownloadZip={handleDownloadZip}
                isDownloading={isDownloading}
              />
            )}
          </div>
        </main>
      </div>
    </div>
  );
}

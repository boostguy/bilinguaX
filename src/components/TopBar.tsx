import { Download, Menu } from 'lucide-react';

export type WorkspaceTab = 'simulator' | 'source' | 'guide';

interface TopBarProps {
  activeTab: WorkspaceTab;
  onSelectTab: (tab: WorkspaceTab) => void;
  onDownloadZip: () => void;
  isDownloading: boolean;
  onToggleMobileInspector?: () => void;
}

const NAV_ITEMS: Array<{ id: WorkspaceTab; label: string }> = [
  { id: 'simulator', label: 'Simulator' },
  { id: 'source', label: 'Dart Source' },
  { id: 'guide', label: 'Install Guide' },
];

export function TopBar({
  activeTab,
  onSelectTab,
  onDownloadZip,
  isDownloading,
  onToggleMobileInspector,
}: TopBarProps) {
  return (
    <header className="sticky top-0 z-30 flex h-14 items-center justify-between gap-4 border-b border-slate-200 bg-white/95 px-4 backdrop-blur md:gap-8 md:px-6">
      {/* Zone 1: Single text element wordmark */}
      <div className="flex items-center gap-3 shrink-0">
        {onToggleMobileInspector && (
          <button
            type="button"
            onClick={onToggleMobileInspector}
            aria-label="Open extension settings"
            className="flex h-9 w-9 items-center justify-center rounded-md border border-slate-200 text-slate-700 hover:bg-slate-50 lg:hidden"
          >
            <Menu className="h-4 w-4" />
          </button>
        )}
        <a
          href="#simulator"
          onClick={(e) => {
            e.preventDefault();
            onSelectTab('simulator');
          }}
          className="text-lg font-bold tracking-tight text-slate-900 whitespace-nowrap shrink-0"
        >
          BilinguaX
        </a>
      </div>

      {/* Zone 2: Concise single-line navigation links */}
      <nav aria-label="Primary" className="hidden items-center gap-6 sm:flex">
        {NAV_ITEMS.map((item) => {
          const isActive = activeTab === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => onSelectTab(item.id)}
              aria-current={isActive ? 'page' : undefined}
              className={`relative py-4 text-sm font-medium transition-colors whitespace-nowrap shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-blue-600 focus-visible:ring-offset-2 ${
                isActive ? 'text-slate-900' : 'text-slate-500 hover:text-slate-900'
              }`}
            >
              {item.label}
              {isActive && (
                <span className="absolute inset-x-0 bottom-0 h-0.5 bg-blue-700" />
              )}
            </button>
          );
        })}
      </nav>

      {/* Zone 3: Single primary action */}
      <div className="flex items-center shrink-0">
        <button
          type="button"
          onClick={onDownloadZip}
          disabled={isDownloading}
          className="inline-flex items-center gap-2 rounded-md bg-blue-700 px-3.5 py-2 text-xs font-semibold text-white transition-colors hover:bg-blue-800 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-blue-600 focus-visible:ring-offset-2 disabled:opacity-60 whitespace-nowrap shrink-0"
        >
          <Download className="h-3.5 w-3.5" />
          <span>{isDownloading ? 'Packaging...' : 'Download ZIP'}</span>
        </button>
      </div>
    </header>
  );
}

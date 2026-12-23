import { useState } from 'react';
import { Check, Copy, FileCode2 } from 'lucide-react';
import { getExtensionFiles } from '../data/extensionBundle';
import type { BilinguaXConfig } from '../utils/bilinguaxEngine';

interface DartSourceViewProps {
  config: BilinguaXConfig;
}

export function DartSourceView({ config }: DartSourceViewProps) {
  const files = getExtensionFiles(config);
  const [selectedPath, setSelectedPath] = useState(files[0].path);
  const [copied, setCopied] = useState(false);

  const activeFile = files.find((f) => f.path === selectedPath) ?? files[0];
  const lines = activeFile.content.split('\n');

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(activeFile.content);
      setCopied(true);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      // Clipboard API may be unavailable in restricted contexts.
    }
  };

  return (
    <div className="overflow-hidden rounded-xl border border-slate-200 bg-white">
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-slate-200 bg-slate-50 px-4 py-3">
        <div>
          <h2 className="text-sm font-semibold text-slate-900">Dart 3 Extension Source</h2>
          <p className="text-xs text-slate-500">
            100% authored in Dart 3 · {files.filter((f) => f.language === 'dart').length} Dart files · 0 hand-written JS/TS files
          </p>
        </div>
        <div className="font-mono text-xs text-slate-500">
          Compiles via <span className="text-slate-900">dart compile js</span>
        </div>
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-[312px_minmax(0,1fr)]">
        {/* File Tree */}
        <nav aria-label="Extension source files" className="max-h-[420px] overflow-y-auto border-b border-slate-200 p-2 lg:max-h-[700px] lg:border-b-0 lg:border-r">
          {files.map((file) => {
            const active = file.path === activeFile.path;
            return (
              <button
                key={file.path}
                type="button"
                onClick={() => {
                  setSelectedPath(file.path);
                  setCopied(false);
                }}
                aria-current={active ? 'true' : undefined}
                className={`flex w-full items-center gap-2 rounded-md px-2.5 py-2 text-left font-mono text-xs transition-colors ${
                  active
                    ? 'bg-blue-50 font-medium text-blue-800'
                    : 'text-slate-600 hover:bg-slate-50 hover:text-slate-900'
                }`}
              >
                <FileCode2 className="h-3.5 w-3.5 shrink-0 opacity-70" />
                <span className="truncate">{file.path}</span>
              </button>
            );
          })}
        </nav>

        {/* Code Viewer */}
        <div className="flex min-w-0 flex-col bg-slate-950 text-slate-100">
          <div className="flex items-center justify-between gap-3 border-b border-slate-800 px-4 py-2.5">
            <div className="min-w-0">
              <div className="truncate font-mono text-xs font-medium text-white">
                {activeFile.path}
              </div>
              <div className="truncate text-[11px] text-slate-400">
                {activeFile.description} · {lines.length} lines
              </div>
            </div>
            <button
              type="button"
              onClick={handleCopy}
              className="inline-flex shrink-0 items-center gap-1.5 rounded-md border border-slate-700 bg-slate-900 px-2.5 py-1.5 text-xs font-medium text-slate-200 transition-colors hover:bg-slate-800"
            >
              {copied ? <Check className="h-3.5 w-3.5 text-emerald-400" /> : <Copy className="h-3.5 w-3.5" />}
              <span>{copied ? 'Copied' : 'Copy'}</span>
            </button>
          </div>

          <div className="max-h-[620px] overflow-auto p-4">
            <pre className="font-mono text-[12.5px] leading-relaxed">
              <code>
                {lines.map((line, idx) => (
                  <div key={idx} className="table-row">
                    <span className="table-cell select-none pr-4 text-right text-slate-600 tabular-nums">
                      {idx + 1}
                    </span>
                    <span className="table-cell whitespace-pre text-slate-100">{line || ' '}</span>
                  </div>
                ))}
              </code>
            </pre>
          </div>
        </div>
      </div>
    </div>
  );
}

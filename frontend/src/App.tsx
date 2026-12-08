import { useCallback, useEffect, useRef, useState } from 'react';
import {
  Activity,
  CalendarDays,
  Download,
  Film,
  LayoutDashboard,
} from 'lucide-react';
import { api, resolveHostIp } from './api';
import { CalendarWanted } from './components/CalendarWanted';
import { CommandSearch } from './components/CommandSearch';
import { DownloadCenter } from './components/DownloadCenter';
import { HeaderBar } from './components/HeaderBar';
import { LibraryMedia } from './components/LibraryMedia';
import { AddDownloadModal, ContainerLogsModal, SettingsModal } from './components/Modals';
import { PipelineHealth } from './components/PipelineHealth';
import { ServiceDock } from './components/ServiceDock';
import type { DashboardSnapshot } from './types';

type TabKey = 'overview' | 'downloads' | 'calendar' | 'library';

interface ToastItem {
  id: number;
  msg: string;
  ok: boolean;
}

export function App() {
  const [data, setData] = useState<DashboardSnapshot | null>(null);
  const [sseConnected, setSseConnected] = useState(false);
  const [tab, setTab] = useState<TabKey>('overview');
  const [refreshing, setRefreshing] = useState(false);

  const [searchOpen, setSearchOpen] = useState(false);
  const [addDownloadOpen, setAddDownloadOpen] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [logsContainer, setLogsContainer] = useState<string | null>(null);

  const [hostIpOverride, setHostIpOverride] = useState(
    () => localStorage.getItem('amd_host_ip_override') || ''
  );
  const [toasts, setToasts] = useState<ToastItem[]>([]);
  const toastSeq = useRef(1);

  const showToast = useCallback((msg: string, ok = true) => {
    const id = toastSeq.current++;
    setToasts((prev) => [...prev.slice(-3), { id, msg, ok }]);
    setTimeout(() => {
      setToasts((prev) => prev.filter((t) => t.id !== id));
    }, 3200);
  }, []);

  // Initial ultra-fast snapshot + persistent SSE stream
  useEffect(() => {
    let es: EventSource | null = null;
    let alive = true;

    api.getSnapshot().then((snap) => {
      if (alive) setData(snap);
    }).catch(() => {});

    const connectSSE = () => {
      es = new EventSource('/api/events');
      es.addEventListener('snapshot', (ev) => {
        if (!alive) return;
        setSseConnected(true);
        try {
          const parsed = JSON.parse((ev as MessageEvent).data) as DashboardSnapshot;
          setData(parsed);
        } catch {
          // ignore malformed frame
        }
      });
      es.onopen = () => {
        if (alive) setSseConnected(true);
      };
      es.onerror = () => {
        if (alive) setSseConnected(false);
      };
    };

    connectSSE();
    return () => {
      alive = false;
      es?.close();
    };
  }, []);

  const handleRefresh = useCallback(async () => {
    setRefreshing(true);
    try {
      await api.refresh();
      const snap = await api.getSnapshot();
      setData(snap);
      showToast('全链路状态已更新');
    } catch (e) {
      showToast((e as Error).message, false);
    } finally {
      setRefreshing(false);
    }
  }, [showToast]);

  // Global keyboard shortcuts
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      const inInput =
        target &&
        (target.tagName === 'INPUT' ||
          target.tagName === 'TEXTAREA' ||
          target.isContentEditable);

      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setSearchOpen((v) => !v);
        return;
      }
      if (e.key === 'Escape') {
        setSearchOpen(false);
        setAddDownloadOpen(false);
        setSettingsOpen(false);
        setLogsContainer(null);
        return;
      }
      if (inInput) return;

      if (e.key === '/') {
        e.preventDefault();
        setSearchOpen(true);
      } else if (e.key.toLowerCase() === 'r') {
        e.preventDefault();
        handleRefresh();
      } else if (e.key === '1') {
        setTab('overview');
      } else if (e.key === '2') {
        setTab('downloads');
      } else if (e.key === '3') {
        setTab('calendar');
      } else if (e.key === '4') {
        setTab('library');
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [handleRefresh]);

  const saveHostOverride = (ip: string) => {
    const clean = ip.trim();
    setHostIpOverride(clean);
    if (clean) {
      localStorage.setItem('amd_host_ip_override', clean);
    } else {
      localStorage.removeItem('amd_host_ip_override');
    }
    showToast('主机跳转地址设置已保存');
  };

  if (!data) {
    return (
      <div
        style={{
          minHeight: '100vh',
          display: 'grid',
          placeItems: 'center',
          color: 'var(--text-secondary)',
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <Activity size={18} />
          <span>正在连接控制台内核...</span>
        </div>
      </div>
    );
  }

  const hostIp = resolveHostIp(data.host.configuredIp, hostIpOverride);
  const activeDownloads = data.downloads.items.filter(
    (d) => d.state === 'downloading' || d.state === 'queued'
  ).length;

  return (
    <div className="app-shell">
      <HeaderBar
        data={data}
        sseConnected={sseConnected}
        refreshing={refreshing}
        onRefresh={handleRefresh}
        onOpenSearch={() => setSearchOpen(true)}
        onOpenAddDownload={() => setAddDownloadOpen(true)}
        onOpenSettings={() => setSettingsOpen(true)}
      />

      <nav className="nav-tabs-wrap" aria-label="主功能导航">
        <div className="container nav-tabs">
          <button
            id="tab-overview"
            type="button"
            className={`nav-tab ${tab === 'overview' ? 'active' : ''}`}
            onClick={() => setTab('overview')}
          >
            <LayoutDashboard size={15} />
            <span>一屏总览</span>
            {data.health.alertsCount > 0 && (
              <span className="tab-badge warn">{data.health.alertsCount} 告警</span>
            )}
          </button>

          <button
            id="tab-downloads"
            type="button"
            className={`nav-tab ${tab === 'downloads' ? 'active' : ''}`}
            onClick={() => setTab('downloads')}
          >
            <Download size={15} />
            <span>下载中心</span>
            <span className="tab-badge accent">{activeDownloads} 活跃</span>
          </button>

          <button
            id="tab-calendar"
            type="button"
            className={`nav-tab ${tab === 'calendar' ? 'active' : ''}`}
            onClick={() => setTab('calendar')}
          >
            <CalendarDays size={15} />
            <span>追更日历 & 缺失</span>
            {data.wanted.length > 0 && (
              <span className="tab-badge">{data.wanted.length}</span>
            )}
          </button>

          <button
            id="tab-library"
            type="button"
            className={`nav-tab ${tab === 'library' ? 'active' : ''}`}
            onClick={() => setTab('library')}
          >
            <Film size={15} />
            <span>媒体库 & Jellyfin</span>
            <span className="tab-badge">{data.library.length}</span>
          </button>
        </div>
      </nav>

      <main className="main-content">
        <div className="container stack-lg">
          {tab === 'overview' && (
            <>
              <ServiceDock data={data} hostIp={hostIp} />
              <PipelineHealth
                data={data}
                onViewLogs={(name) => setLogsContainer(name)}
                onToast={showToast}
              />
              {data.downloads.items.length > 0 && (
                <DownloadCenter
                  data={data}
                  onOpenAddDownload={() => setAddDownloadOpen(true)}
                  onToast={showToast}
                />
              )}
            </>
          )}

          {tab === 'downloads' && (
            <DownloadCenter
              data={data}
              onOpenAddDownload={() => setAddDownloadOpen(true)}
              onToast={showToast}
            />
          )}

          {tab === 'calendar' && (
            <CalendarWanted data={data} onToast={showToast} />
          )}

          {tab === 'library' && <LibraryMedia data={data} hostIp={hostIp} />}
        </div>
      </main>

      <CommandSearch
        open={searchOpen}
        data={data}
        onClose={() => setSearchOpen(false)}
        onToast={showToast}
      />

      <AddDownloadModal
        open={addDownloadOpen}
        onClose={() => setAddDownloadOpen(false)}
        onToast={showToast}
      />

      <ContainerLogsModal
        containerName={logsContainer}
        onClose={() => setLogsContainer(null)}
      />

      <SettingsModal
        open={settingsOpen}
        data={data}
        hostIpOverride={hostIpOverride}
        resolvedIp={hostIp}
        onSaveOverride={saveHostOverride}
        onClose={() => setSettingsOpen(false)}
      />

      <div className="toast-wrap" aria-live="polite">
        {toasts.map((t) => (
          <div key={t.id} className={`toast ${t.ok ? 'ok' : 'err'}`}>
            <span>{t.msg}</span>
          </div>
        ))}
      </div>
    </div>
  );
}

import type { DashboardSnapshot, DiscoverItem, LookupResult, ProwlarrSearchResult } from './types';

async function apiFetch<T>(url: string, init?: RequestInit): Promise<T> {
  const res = await fetch(url, init);
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error((data as { error?: string }).error || `请求失败 (${res.status})`);
  }
  return data as T;
}

export const api = {
  getSnapshot: () => apiFetch<DashboardSnapshot>('/api/snapshot'),
  refresh: () => apiFetch<{ ok: boolean }>('/api/refresh', { method: 'POST' }),

  lookupMedia: (q: string, type: 'all' | 'movie' | 'tv' = 'all') =>
    apiFetch<LookupResult[]>(`/api/search/lookup?q=${encodeURIComponent(q)}&type=${type}`),

  searchProwlarr: (q: string) =>
    apiFetch<ProwlarrSearchResult[]>(`/api/search/prowlarr?q=${encodeURIComponent(q)}`),

  addMovie: (raw: Record<string, unknown>, qualityProfileId: number, rootFolderPath: string) =>
    apiFetch<{ ok: boolean }>('/api/radarr/add', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ raw, qualityProfileId, rootFolderPath }),
    }),

  addSeries: (raw: Record<string, unknown>, qualityProfileId: number, rootFolderPath: string) =>
    apiFetch<{ ok: boolean }>('/api/sonarr/add', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ raw, qualityProfileId, rootFolderPath }),
    }),

  triggerArrSearch: (service: 'radarr' | 'sonarr' | 'sonarr_series', itemId: number) =>
    apiFetch<{ ok: boolean }>('/api/arr/search', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ service, itemId }),
    }),

  removeQueueItem: (service: 'radarr' | 'sonarr', id: number, blocklist = false) =>
    apiFetch<{ ok: boolean }>('/api/arr/queue/remove', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ service, id, blocklist }),
    }),

  testAllIndexers: () =>
    apiFetch<{ ok: boolean }>('/api/prowlarr/test-all', { method: 'POST' }),

  addDownload: (source: 'qb' | 'aria2', url: string, savePath?: string, category?: string) =>
    apiFetch<{ ok: boolean }>('/api/downloads/add', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ source, url, savePath, category }),
    }),

  downloadAction: (
    source: 'qb' | 'aria2',
    action: 'pause' | 'resume' | 'delete' | 'delete_with_files' | 'recheck' | 'pause_all' | 'resume_all',
    id = ''
  ) =>
    apiFetch<{ ok: boolean }>('/api/downloads/action', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ source, action, id }),
    }),

  restartContainer: (name: string) =>
    apiFetch<{ ok: boolean }>('/api/containers/restart', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ name }),
    }),

  getContainerLogs: (name: string, tail = 150) =>
    apiFetch<{ name: string; logs: string }>(`/api/containers/logs?name=${encodeURIComponent(name)}&tail=${tail}`),

  discover: (refresh = false) =>
    apiFetch<DiscoverItem[]>(`/api/discover${refresh ? '?refresh=1' : ''}`),
};

export function formatBytes(bytes: number, decimals = 1): string {
  if (!bytes || bytes <= 0) return '0 B';
  const k = 1024;
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  const i = Math.min(Math.floor(Math.log(bytes) / Math.log(k)), units.length - 1);
  return `${(bytes / Math.pow(k, i)).toFixed(i === 0 ? 0 : decimals)} ${units[i]}`;
}

export function formatSpeed(bytesPerSec: number): string {
  if (!bytesPerSec || bytesPerSec <= 0) return '0 B/s';
  return `${formatBytes(bytesPerSec, bytesPerSec > 10 * 1024 * 1024 ? 1 : 0)}/s`;
}

export function formatETA(seconds: number): string {
  if (!seconds || seconds <= 0 || seconds >= 8640000) return '∞';
  const h = Math.floor(seconds / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = Math.floor(seconds % 60);
  if (h > 24) return `${Math.floor(h / 24)}d ${h % 24}h`;
  if (h > 0) return `${h}h ${m}m`;
  if (m > 0) return `${m}m ${s}s`;
  return `${s}s`;
}

export function formatUptime(seconds: number): string {
  if (!seconds || seconds <= 0) return '--';
  const d = Math.floor(seconds / 86400);
  const h = Math.floor((seconds % 86400) / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  if (d > 0) return `${d}天 ${h}时`;
  if (h > 0) return `${h}时 ${m}分`;
  return `${m}分`;
}

export function resolveHostIp(configuredIp: string, overrideIp: string): string {
  if (overrideIp.trim()) return overrideIp.trim();
  const c = (configuredIp || '').trim();
  if (c && c !== '127.0.0.1' && c !== 'localhost' && c !== '0.0.0.0') {
    return c;
  }
  return window.location.hostname || '127.0.0.1';
}

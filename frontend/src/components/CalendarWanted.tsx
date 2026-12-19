import { useEffect, useMemo, useState } from 'react';
import {
  Calendar,
  CheckCircle2,
  Film,
  Flame,
  Plus,
  RefreshCw,
  Search,
  Sparkles,
  Tv,
} from 'lucide-react';
import { api } from '../api';
import type { DashboardSnapshot, DiscoverItem } from '../types';

interface Props {
  data: DashboardSnapshot;
  onToast: (msg: string, ok?: boolean) => void;
}

type SubTab = 'recommended' | 'trending' | 'calendar' | 'missing';

export function CalendarWanted({ data, onToast }: Props) {
  const [tab, setTab] = useState<SubTab>('recommended');
  const [discoverItems, setDiscoverItems] = useState<DiscoverItem[]>([]);
  const [loadingDiscover, setLoadingDiscover] = useState(false);
  const [addingId, setAddingId] = useState<number | null>(null);
  const [searchingKey, setSearchingKey] = useState<string | null>(null);
  const [batchSearching, setBatchSearching] = useState(false);

  const loadDiscover = async (force = false) => {
    setLoadingDiscover(true);
    try {
      const list = await api.discover(force);
      setDiscoverItems(list || []);
    } catch (e) {
      onToast(`加载推荐失败: ${(e as Error).message}`, false);
    } finally {
      setLoadingDiscover(false);
    }
  };

  useEffect(() => {
    loadDiscover(false);
  }, []);

  const recommendedList = useMemo(
    () =>
      discoverItems
        .filter((it) => it.isRecommendation && !it.inLibrary)
        .sort((a, b) => (b.rating || 0) - (a.rating || 0))
        .slice(0, 36),
    [discoverItems]
  );

  const trendingList = useMemo(
    () =>
      discoverItems
        .filter((it) => (it.isTrending || it.isPopular) && !it.inLibrary)
        .sort((a, b) => (b.isTrending ? 1 : 0) - (a.isTrending ? 1 : 0) || (b.rating || 0) - (a.rating || 0))
        .slice(0, 36),
    [discoverItems]
  );

  // Group missing items by title so a 40-episode missing show is 1 clean row instead of 40 noisy rows
  const groupedMissing = useMemo(() => {
    const map = new Map<
      string,
      {
        key: string;
        service: 'radarr' | 'sonarr';
        title: string;
        count: number;
        firstItemId: number;
        sampleSub: string;
      }
    >();
    for (const w of data.wanted) {
      const k = `${w.service}:${w.title}`;
      const prev = map.get(k);
      if (prev) {
        prev.count += 1;
      } else {
        map.set(k, {
          key: k,
          service: w.service,
          title: w.title,
          count: 1,
          firstItemId: w.itemId,
          sampleSub: w.subTitle || '缺失文件',
        });
      }
    }
    return Array.from(map.values());
  }, [data.wanted]);

  const handleAddDiscover = async (item: DiscoverItem) => {
    setAddingId(item.tmdbId);
    try {
      const prof = data.services.radarr.qualityProfiles[0]?.id || 1;
      const root = data.services.radarr.rootFolders[0]?.path || '/movies';
      await api.addMovie(item.raw, prof, root);
      setDiscoverItems((prev) =>
        prev.map((x) => (x.tmdbId === item.tmdbId ? { ...x, inLibrary: true } : x))
      );
      onToast(`已将《${item.title}》加入 Radarr 并自动搜种`);
    } catch (e) {
      onToast((e as Error).message, false);
    } finally {
      setAddingId(null);
    }
  };

  const triggerSearch = async (service: 'radarr' | 'sonarr', itemId: number, title: string) => {
    const key = `${service}-${itemId}`;
    setSearchingKey(key);
    try {
      await api.triggerArrSearch(service, itemId);
      onToast(`已触发搜种: ${title}`);
    } catch (e) {
      onToast((e as Error).message, false);
    } finally {
      setSearchingKey(null);
    }
  };

  const handleSearchAllMissing = async () => {
    if (groupedMissing.length === 0) return;
    setBatchSearching(true);
    let ok = 0;
    for (const g of groupedMissing.slice(0, 10)) {
      try {
        await api.triggerArrSearch(g.service, g.firstItemId);
        ok++;
      } catch {
        // ignore individual errors
      }
    }
    setBatchSearching(false);
    onToast(`已为 ${ok} 个缺失项目触发搜种`);
  };

  const renderDiscoverGrid = (list: DiscoverItem[], emptyText: string) => (
    <div className="panel">
      <div className="panel-header">
        <h2 className="panel-title">
          {tab === 'recommended' ? (
            <>
              <Sparkles size={16} color="#f59e0b" />
              猜你喜欢（基于你的媒体库口味智能推荐）
            </>
          ) : (
            <>
              <Flame size={16} color="#f43f5e" />
              全网热门 & 本周飙升电影
            </>
          )}
        </h2>
        <button
          type="button"
          className="btn btn-xs"
          disabled={loadingDiscover}
          onClick={() => loadDiscover(true)}
        >
          <RefreshCw size={12} className={loadingDiscover ? 'spin' : ''} />
          {loadingDiscover ? '刷新中...' : '换一批 / 刷新'}
        </button>
      </div>
      <div className="panel-body">
        {loadingDiscover && list.length === 0 ? (
          <div className="empty-state">正在从 Radarr / TMDB 拉取个性化推荐...</div>
        ) : list.length === 0 ? (
          <div className="empty-state">{emptyText}</div>
        ) : (
          <div className="media-grid">
            {list.map((it) => (
              <div key={it.tmdbId} className="media-card">
                <div className="media-poster">
                  {it.posterUrl ? (
                    <img src={it.posterUrl} alt={it.title} loading="lazy" />
                  ) : (
                    <Film size={28} />
                  )}
                  <span className={`badge media-poster-tag ${it.isTrending ? 'red' : 'amber'}`}>
                    {it.isTrending ? '热门' : '推荐'}
                  </span>
                  {it.rating > 0 && (
                    <span className="media-poster-rating">★ {it.rating.toFixed(1)}</span>
                  )}
                </div>
                <div className="media-body" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                  <div className="media-title" title={it.title}>
                    {it.title}
                  </div>
                  <div className="media-sub mono">
                    <span>{it.year || '--'}</span>
                    <span>{it.genres?.slice(0, 2).join(' / ') || '电影'}</span>
                  </div>
                  {!data.readOnly && (
                    <button
                      type="button"
                      className={`btn btn-xs ${it.inLibrary ? '' : 'btn-primary'}`}
                      style={{ width: '100%', justifyContent: 'center', marginTop: 2 }}
                      disabled={it.inLibrary || addingId === it.tmdbId}
                      onClick={() => handleAddDiscover(it)}
                    >
                      {it.inLibrary ? (
                        <>
                          <CheckCircle2 size={12} /> 已在库中
                        </>
                      ) : addingId === it.tmdbId ? (
                        '添加中...'
                      ) : (
                        <>
                          <Plus size={12} /> 一键追片下载
                        </>
                      )}
                    </button>
                  )}
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  );

  return (
    <div className="stack-md">
      {/* Top Sub-Navigation */}
      <div className="panel">
        <div className="panel-header">
          <div className="chip-group">
            <button
              type="button"
              className={`chip ${tab === 'recommended' ? 'active' : ''}`}
              onClick={() => setTab('recommended')}
            >
              <Sparkles size={12} style={{ marginRight: 4, verticalAlign: -1 }} />
              为你推荐 ({recommendedList.length})
            </button>
            <button
              type="button"
              className={`chip ${tab === 'trending' ? 'active' : ''}`}
              onClick={() => setTab('trending')}
            >
              <Flame size={12} style={{ marginRight: 4, verticalAlign: -1 }} />
              本周热门 ({trendingList.length})
            </button>
            <button
              type="button"
              className={`chip ${tab === 'calendar' ? 'active' : ''}`}
              onClick={() => setTab('calendar')}
            >
              <Calendar size={12} style={{ marginRight: 4, verticalAlign: -1 }} />
              追更日历 ({data.calendar.length})
            </button>
            <button
              type="button"
              className={`chip ${tab === 'missing' ? 'active' : ''}`}
              onClick={() => setTab('missing')}
            >
              <Search size={12} style={{ marginRight: 4, verticalAlign: -1 }} />
              缺失补全 ({groupedMissing.length})
            </button>
          </div>
        </div>
      </div>

      {tab === 'recommended' &&
        renderDiscoverGrid(recommendedList, '暂无个性化推荐，先在媒体库添加几部喜欢的电影即可生成推荐')}

      {tab === 'trending' && renderDiscoverGrid(trendingList, '暂无热门榜单数据，请点击右上角刷新重试')}

      {tab === 'calendar' && (
        <div className="panel">
          <div className="panel-header">
            <h2 className="panel-title">
              <Calendar size={16} />
              未来 14 天追更 / 上映日历
            </h2>
            <span className="badge neutral">{data.calendar.length} 项</span>
          </div>
          <div className="panel-body">
            <div className="list-rows">
              {data.calendar.map((c) => {
                const dt = c.releaseDate
                  ? new Date(c.releaseDate).toLocaleDateString('zh-CN', {
                      month: 'short',
                      day: 'numeric',
                      weekday: 'short',
                    })
                  : '待定';
                return (
                  <div key={`${c.service}-${c.id}`} className="list-row">
                    <div className="list-row-left">
                      {c.service === 'radarr' ? (
                        <Film size={15} color="#f59e0b" />
                      ) : (
                        <Tv size={15} color="#38bdf8" />
                      )}
                      <div style={{ minWidth: 0 }}>
                        <div className="list-row-title">{c.title}</div>
                        <div className="list-row-sub">
                          {c.subTitle ? `${c.subTitle} · ` : ''}
                          {dt}
                        </div>
                      </div>
                    </div>
                    <span className={`badge ${c.hasFile ? 'green' : 'blue'}`}>
                      {c.hasFile ? '已下载' : '待播出/抓取'}
                    </span>
                  </div>
                );
              })}
              {data.calendar.length === 0 && (
                <div className="empty-state">未来 14 天暂无追踪上映或更新的影视</div>
              )}
            </div>
          </div>
        </div>
      )}

      {tab === 'missing' && (
        <div className="panel">
          <div className="panel-header">
            <h2 className="panel-title">
              <Search size={16} />
              缺失影视（已按影片/剧集智能合并）
            </h2>
            {!data.readOnly && groupedMissing.length > 0 && (
              <button
                type="button"
                className="btn btn-xs btn-primary"
                disabled={batchSearching}
                onClick={handleSearchAllMissing}
              >
                <Search size={12} />
                {batchSearching ? '批量搜种中...' : '一键全部搜种'}
              </button>
            )}
          </div>
          <div className="panel-body">
            <div className="list-rows">
              {groupedMissing.map((g) => {
                const key = `${g.service}-${g.firstItemId}`;
                return (
                  <div key={g.key} className="list-row">
                    <div className="list-row-left">
                      <span className={`badge ${g.service === 'radarr' ? 'amber' : 'blue'}`}>
                        {g.service === 'radarr' ? '电影' : '剧集'}
                      </span>
                      <div style={{ minWidth: 0 }}>
                        <div className="list-row-title">{g.title}</div>
                        <div className="list-row-sub">
                          {g.count > 1 ? `共缺失 ${g.count} 集（例如 ${g.sampleSub}）` : g.sampleSub}
                        </div>
                      </div>
                    </div>
                    {!data.readOnly && (
                      <button
                        type="button"
                        className="btn btn-xs btn-primary"
                        disabled={searchingKey === key}
                        onClick={() => triggerSearch(g.service, g.firstItemId, g.title)}
                      >
                        <Search size={12} />
                        {searchingKey === key ? '搜索中' : '立即搜种'}
                      </button>
                    )}
                  </div>
                );
              })}
              {groupedMissing.length === 0 && (
                <div className="empty-state" style={{ color: 'var(--green)' }}>
                  <CheckCircle2 size={18} style={{ verticalAlign: -4, marginRight: 6 }} />
                  所有已追踪影视均已完整入库！
                </div>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

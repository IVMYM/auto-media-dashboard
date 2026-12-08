import { useState } from 'react';
import { Calendar, CheckCircle2, Film, Search, Tv } from 'lucide-react';
import { api } from '../api';
import type { DashboardSnapshot } from '../types';

interface Props {
  data: DashboardSnapshot;
  onToast: (msg: string, ok?: boolean) => void;
}

export function CalendarWanted({ data, onToast }: Props) {
  const [searchingKey, setSearchingKey] = useState<string | null>(null);

  const triggerSearch = async (service: 'radarr' | 'sonarr', itemId: number, title: string) => {
    const key = `${service}-${itemId}`;
    setSearchingKey(key);
    try {
      await api.triggerArrSearch(service, itemId);
      onToast(`已触发搜索: ${title}`);
    } catch (e) {
      onToast((e as Error).message, false);
    } finally {
      setSearchingKey(null);
    }
  };

  return (
    <div className="grid-2">
      {/* Upcoming Calendar */}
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
              const dt = c.releaseDate ? new Date(c.releaseDate).toLocaleDateString('zh-CN', { month: 'short', day: 'numeric', weekday: 'short' }) : '待定';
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

      {/* Missing / Wanted */}
      <div className="panel">
        <div className="panel-header">
          <h2 className="panel-title">
            <Search size={16} />
            缺失影视 / 一键补全
          </h2>
          <span className="badge amber">{data.wanted.length} 项缺失</span>
        </div>
        <div className="panel-body">
          <div className="list-rows">
            {data.wanted.map((w) => {
              const key = `${w.service}-${w.itemId}`;
              return (
                <div key={`${w.service}-${w.id}`} className="list-row">
                  <div className="list-row-left">
                    <span className={`badge ${w.service === 'radarr' ? 'amber' : 'blue'}`}>
                      {w.service === 'radarr' ? '电影' : '剧集'}
                    </span>
                    <div style={{ minWidth: 0 }}>
                      <div className="list-row-title">{w.title}</div>
                      <div className="list-row-sub">{w.subTitle || '缺失文件'}</div>
                    </div>
                  </div>

                  {!data.readOnly && (
                    <button
                      type="button"
                      className="btn btn-xs btn-primary"
                      disabled={searchingKey === key}
                      onClick={() => triggerSearch(w.service, w.itemId, w.title)}
                    >
                      <Search size={12} />
                      {searchingKey === key ? '搜索中' : '立即搜种'}
                    </button>
                  )}
                </div>
              );
            })}
            {data.wanted.length === 0 && (
              <div className="empty-state" style={{ color: 'var(--green)' }}>
                <CheckCircle2 size={18} style={{ verticalAlign: -4, marginRight: 6 }} />
                所有已追踪影视均已完整入库！
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

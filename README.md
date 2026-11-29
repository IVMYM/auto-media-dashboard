# GDrive NAS Dashboard (Port 3000)

一个轻量、开箱即用的 **在线 NAS 影音自动化一屏控制台**，基于 [Homepage](https://gethomepage.dev/) 与自定义 `media-health` 全链路健康检测服务构建，专为 **Prowlarr + Radarr + Sonarr + qBittorrent + Aria2 + Rclone (Google Drive) + Jellyfin** 媒体栈设计。

## 架构概览

```mermaid
flowchart LR
    U["Homepage (:3000)"] --> H["media-health (:9999)"]
    U --> P["Prowlarr (:9696)"]
    U --> R["Radarr (:7878)"]
    U --> S["Sonarr (:8989)"]
    U --> Q["qBittorrent (:8090)"]
    U --> A["AriaNg / Aria2 (:6880 / :6800)"]
    U --> J["Jellyfin (:8096)"]
    H --> G["/mnt/gdrive (Rclone Mount)"]
```

## 功能特性

- **全链路健康监控卡片（`media-health`）**：每 30 秒自动检查核心容器状态、Prowlarr 索引器健康数、Radarr/Sonarr/Prowlarr 系统告警数以及 Google Drive 挂载点状态。
- **实时媒体栈卡片**：
  - **Prowlarr**：索引器数量、抓取次数、失败统计
  - **Radarr / Sonarr**：影片与剧集数量、缺失统计、下载队列
  - **qBittorrent**：实时下载/上传速度、活跃任务数
  - **AriaNg (Aria2)**：通过 `customapi` 调用 `aria2.getGlobalStat` 实时显示下载/上传速度与队列数
- **系统与云盘资源栏**：实时显示宿主机 CPU / 内存 / 磁盘及 `/mnt/gdrive` 空间。
- **TMDB 影视榜单快捷入口**：一键直达 TMDB 热门/高分电影与剧集中文榜单。
- **安全脱敏设计**：所有密钥与 IP 均通过 `.env`（`HOMEPAGE_VAR_*`）注入，不写入 YAML 配置文件。

## 快速开始

### 1. 克隆仓库并配置环境变量

```bash
git clone https://github.com/<你的用户名>/gdrive-nas-dashboard.git
cd gdrive-nas-dashboard
cp .env.example .env
```

编辑 `.env`，填入你的服务器 IP（如局域网或 Tailscale IP）以及各服务的 API Key / 密码。

### 2. 启动服务

```bash
docker compose up -d
```

启动完成后，浏览器访问 `http://<你的IP>:3000` 即可打开控制台。

> **网络说明**：如果你的 `prowlarr`、`radarr`、`sonarr` 运行在同一个 Docker 网络（如 `media-net`）中，请确保 `docker-compose.yml` 中的外部网络名一致；如果它们直接映射在宿主机端口，可将 `.env` 中的服务 URL 改为 `http://host.docker.internal:<端口>`。

## 目录结构

```text
.
├── docker-compose.yml       # Homepage + media-health 编排配置
├── .env.example             # 环境变量模板（含 API Key 与地址占位符）
├── config/
│   ├── settings.yaml        # 仪表盘主题与布局
│   ├── widgets.yaml         # 顶部系统资源与 Google Drive 监控栏
│   ├── services.yaml        # 各服务实时卡片（使用 HOMEPAGE_VAR_* 注入密钥）
│   └── bookmarks.yaml       # Google Drive 与 TMDB 影视榜单快捷入口
└── media-health/
    ├── Dockerfile           # 轻量 Python 健康检测服务镜像
    └── server.py            # 聚合检测服务、索引器、告警与挂载点 JSON API
```

## License

MIT

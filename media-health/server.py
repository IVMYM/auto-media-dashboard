#!/usr/bin/env python3
"""High-performance cached health aggregation API (backward-compatible standalone fallback)."""

from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout
import http.client
import http.server
import json
import os
import socket
import threading
import time
import urllib.request


_CACHE_LOCK = threading.Lock()
_CACHE_TS = 0.0
_CACHE_PAYLOAD = b""
_CACHE_TTL = float(os.getenv("CACHE_TTL_SECONDS", "5.0"))
_POOL = ThreadPoolExecutor(max_workers=8)


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, socket_path: str, timeout: float = 2.0):
        super().__init__("localhost", timeout=timeout)
        self.socket_path = socket_path

    def connect(self):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        sock.connect(self.socket_path)
        self.sock = sock


def check_all_containers(targets: list[str], sock_path: str = "/var/run/docker.sock") -> dict[str, bool]:
    res = {c: False for c in targets}
    if not targets or not os.path.exists(sock_path):
        return res
    conn = None
    try:
        conn = UnixHTTPConnection(sock_path, timeout=2.0)
        conn.request("GET", "/containers/json?all=1")
        resp = conn.getresponse()
        if resp.status != 200:
            return res
        items = json.loads(resp.read().decode("utf-8"))
        running_names = set()
        for it in items:
            if str(it.get("State", "")).lower() == "running":
                for name in it.get("Names", []):
                    running_names.add(name.lstrip("/"))
        for c in targets:
            res[c] = c in running_names
        return res
    except Exception:
        return res
    finally:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass


def api_get(base_url: str, path: str, api_key: str):
    if not base_url or not api_key or api_key.startswith("your_"):
        return None
    try:
        req = urllib.request.Request(
            f"{base_url.rstrip('/')}{path}",
            headers={"X-Api-Key": api_key},
        )
        with urllib.request.urlopen(req, timeout=3.0) as r:
            return json.loads(r.read().decode("utf-8"))
    except Exception:
        return None


def check_gdrive_nonblocking(mount_path: str) -> tuple[str, bool]:
    def _probe():
        if not os.path.isdir(mount_path):
            return False
        with os.scandir(mount_path) as it:
            return next(it, None) is not None

    fut = _POOL.submit(_probe)
    try:
        ok = fut.result(timeout=1.2)
        return ("在线" if ok else "断连"), ok
    except FutureTimeout:
        return "超时", False
    except Exception:
        return "断连", False


def collect() -> dict:
    prowlarr_url = os.getenv("PROWLARR_URL", "http://prowlarr:9696")
    prowlarr_key = os.getenv("PROWLARR_API_KEY", "")
    radarr_url = os.getenv("RADARR_URL", "http://radarr:7878")
    radarr_key = os.getenv("RADARR_API_KEY", "")
    sonarr_url = os.getenv("SONARR_URL", "http://sonarr:8989")
    sonarr_key = os.getenv("SONARR_API_KEY", "")
    mount_path = os.getenv("GDRIVE_MOUNT_PATH", "/mnt/gdrive")
    containers = [
        c.strip()
        for c in os.getenv("MONITOR_CONTAINERS", "prowlarr,radarr,sonarr,homepage").split(",")
        if c.strip()
    ]

    f_docker = _POOL.submit(check_all_containers, containers)
    f_gdrive = _POOL.submit(check_gdrive_nonblocking, mount_path)
    f_idx = _POOL.submit(api_get, prowlarr_url, "/api/v1/indexer", prowlarr_key)
    f_idx_stat = _POOL.submit(api_get, prowlarr_url, "/api/v1/indexerstatus", prowlarr_key)
    f_ph = _POOL.submit(api_get, prowlarr_url, "/api/v1/health", prowlarr_key)
    f_rh = _POOL.submit(api_get, radarr_url, "/api/v3/health", radarr_key)
    f_sh = _POOL.submit(api_get, sonarr_url, "/api/v3/health", sonarr_key)

    svc_status = f_docker.result()
    gdrive_label, _ = f_gdrive.result()
    idx_list = f_idx.result() or []
    idx_stat = f_idx_stat.result() or []
    p_h = f_ph.result() or []
    r_h = f_rh.result() or []
    s_h = f_sh.result() or []

    svc_ok = sum(1 for v in svc_status.values() if v)
    svc_total = len(svc_status)

    enabled_idx = [i for i in idx_list if i.get("enable")]
    failed_ids = {s.get("indexerId") for s in idx_stat if s.get("disabledTill")}
    idx_ok = sum(1 for i in enabled_idx if i["id"] not in failed_ids)
    idx_total = len(enabled_idx)

    alerts = p_h + r_h + s_h

    return {
        "services": f"{svc_ok}/{svc_total}",
        "indexers": f"{idx_ok}/{idx_total}",
        "alerts": len(alerts),
        "gdrive": gdrive_label,
        "details": {
            "containers": svc_status,
            "failed_indexer_ids": list(failed_ids),
            "alerts": [a.get("message") for a in alerts],
        },
    }


def get_cached_payload() -> bytes:
    global _CACHE_TS, _CACHE_PAYLOAD
    now = time.monotonic()
    with _CACHE_LOCK:
        if _CACHE_PAYLOAD and (now - _CACHE_TS) < _CACHE_TTL:
            return _CACHE_PAYLOAD
    payload = json.dumps(collect(), ensure_ascii=False).encode("utf-8")
    with _CACHE_LOCK:
        _CACHE_TS = time.monotonic()
        _CACHE_PAYLOAD = payload
    return payload


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        payload = get_cached_payload()
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    port = int(os.getenv("PORT", "9999"))
    http.server.ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()

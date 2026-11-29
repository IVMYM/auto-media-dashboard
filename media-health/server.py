#!/usr/bin/env python3
"""Lightweight health aggregation API for the GDrive NAS Dashboard (Homepage customapi)."""

import http.client
import http.server
import json
import os
import socket
import urllib.request


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, socket_path: str, timeout: float = 3.0):
        super().__init__("localhost", timeout=timeout)
        self.socket_path = socket_path

    def connect(self):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        sock.connect(self.socket_path)
        self.sock = sock


def check_container_running(name: str, sock_path: str = "/var/run/docker.sock") -> bool:
    if not os.path.exists(sock_path):
        return False
    try:
        conn = UnixHTTPConnection(sock_path)
        conn.request("GET", f"/containers/{name}/json")
        resp = conn.getresponse()
        if resp.status != 200:
            return False
        data = json.loads(resp.read().decode())
        return bool(data.get("State", {}).get("Running"))
    except Exception:
        return False


def api_get(base_url: str, path: str, api_key: str):
    if not base_url or not api_key:
        return None
    try:
        req = urllib.request.Request(
            f"{base_url.rstrip('/')}{path}",
            headers={"X-Api-Key": api_key},
        )
        with urllib.request.urlopen(req, timeout=5) as r:
            return json.loads(r.read().decode())
    except Exception:
        return None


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

    svc_status = {c: check_container_running(c) for c in containers}
    svc_ok = sum(1 for v in svc_status.values() if v)
    svc_total = len(svc_status)

    try:
        gdrive_ok = os.path.isdir(mount_path) and len(os.listdir(mount_path)) > 0
    except Exception:
        gdrive_ok = False

    idx_list = api_get(prowlarr_url, "/api/v1/indexer", prowlarr_key) or []
    idx_stat = api_get(prowlarr_url, "/api/v1/indexerstatus", prowlarr_key) or []
    enabled_idx = [i for i in idx_list if i.get("enable")]
    failed_ids = {s.get("indexerId") for s in idx_stat if s.get("disabledTill")}
    idx_ok = sum(1 for i in enabled_idx if i["id"] not in failed_ids)
    idx_total = len(enabled_idx)

    p_h = api_get(prowlarr_url, "/api/v1/health", prowlarr_key) or []
    r_h = api_get(radarr_url, "/api/v3/health", radarr_key) or []
    s_h = api_get(sonarr_url, "/api/v3/health", sonarr_key) or []
    alerts = p_h + r_h + s_h

    return {
        "services": f"{svc_ok}/{svc_total}",
        "indexers": f"{idx_ok}/{idx_total}",
        "alerts": len(alerts),
        "gdrive": "在线" if gdrive_ok else "断连",
        "details": {
            "containers": svc_status,
            "failed_indexer_ids": list(failed_ids),
            "alerts": [a.get("message") for a in alerts],
        },
    }


class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        payload = json.dumps(collect(), ensure_ascii=False).encode("utf-8")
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

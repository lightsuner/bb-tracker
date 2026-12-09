#!/usr/bin/env python3
"""Локальный тестовый сервер MoMa для нагрузочной проверки BBTracker.

Отвечает на вход, обновление токена и виджеты 43/53 JSON-ами из Tests/BBTrackerCoreTests/Fixtures
(в виджете 53 оставлены только строки в EUR). Ничего не хранит.

    python3 -I scripts/fake-moma-server.py 8765
    BBTRACKER_BASE_URL=http://127.0.0.1:8765 BBTRACKER_MOCK_COUNT=10 BBTRACKER_REFRESH_SECONDS=1 .build/debug/BBTracker
"""
import base64
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "Tests" / "BBTrackerCoreTests" / "Fixtures"
MACHINES = json.loads((ROOT / "get_dashboard_active_machines_boxes.json").read_text())
SALES = json.loads((ROOT / "get_dashboard_sales_table.json").read_text())
SALES["data"][1] = [row for row in SALES["data"][1] if row.get("currency_descr") == "EUR"]
COUNTS = {}


def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def token() -> str:
    header = b64(json.dumps({"alg": "none", "typ": "JWT"}).encode())
    payload = b64(json.dumps({"exp": int(time.time()) + 3600, "actor": 123}).encode())
    return f"{header}.{payload}.sig"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def log_request_line(self):
        print(self.command, self.path, flush=True)

    def send_json(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        COUNTS[self.path] = COUNTS.get(self.path, 0) + 1
        self.log_request_line()
        self.send_json(404, {"error": "not found"})

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        COUNTS[self.path] = COUNTS.get(self.path, 0) + 1
        self.log_request_line()
        if self.path in ("/v1/auth/signin", "/v1/users/renew-token"):
            self.send_json(200, {"data": {"token": token(), "refreshToken": "r"}})
        elif self.path == "/v1/dashboard/get-widget-data":
            widget = body.get("widgetTypeId")
            self.send_json(200, MACHINES if widget == 43 else SALES)
        else:
            self.send_json(404, {"error": "not found"})


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        print(json.dumps(COUNTS), flush=True)

#!/usr/bin/env python3
"""Локальный тестовый сервер MoMa для нагрузочной проверки BBTracker.

Отвечает на вход, обновление токена и виджеты 43/53 (23 — продажи по часам, 193 — по дням) JSON-ами из Tests/BBTrackerCoreTests/Fixtures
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


def hourly() -> dict:
    """Виджет 23: последние 24 часа, продажи с 8 до 16."""
    now = time.time()
    rows = []
    for offset in range(23, -1, -1):
        t = time.localtime(now - offset * 3600)
        busy = 8 <= t.tm_hour < 16
        rows.append({"date_hour": time.strftime("%Y-%m-%dT%H:00:00.000", t), "currency_descr": "EUR",
                     "amount": 20.0 if busy else 0, "vends": 8 if busy else 0})
    return {"data": [rows]}


def daily() -> dict:
    """Виджет 193: 31 день по 160 € картами."""
    now = time.time()
    return {"data": [[{"series_name": time.strftime("%Y-%m-%dT00:00:00", time.localtime(now - offset * 86400)),
                       "payment_service_translated": "Credit Card", "currency_descr": "EUR",
                       "aggregation_value": 160.0, "vends": 64} for offset in range(30, -1, -1)]]}


def sales_by_period(body: dict) -> dict:
    """Виджет 193: за год (48 — этот, 49 — прошлый) — итоги месяцев, иначе — дни."""
    period = next((str(f.get("value")) for f in body.get("filters", []) if f.get("name") == "time_period"), "")
    if period not in ("48", "49"):
        return daily()
    now = time.localtime()
    year, last = (now.tm_year, now.tm_mon) if period == "48" else (now.tm_year - 1, 12)
    return {"data": [[{"series_name": f"{year}-{month:02d}-01T00:00:00", "payment_service_translated": "Credit Card",
                       "currency_descr": "EUR", "aggregation_value": 4800.0, "vends": 1900} for month in range(1, last + 1)]]}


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
            self.send_json(200, MACHINES if widget == 43 else hourly() if widget == 23 else sales_by_period(body) if widget == 193 else SALES)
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

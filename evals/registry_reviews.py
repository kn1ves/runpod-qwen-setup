"""Tier 2.1 — planted-bug code-review tasks.

Each task is a realistic snippet with exactly three planted issues. The judge
(GLM 5.4) checks the review against the planted list; `expect` names what the
review must say to score `found=true` (naming the mechanism, not vague worry).
"""

REVIEWS = [
    {
        "id": "r01",
        "name": "user-search API",
        "filename": "users_api.py",
        "code": '''"""User search endpoint."""
import sqlite3
from flask import Flask, request, jsonify

app = Flask(__name__)
DB = "shop.db"


@app.route("/api/users/search")
def search_users():
    name = request.args.get("name", "")
    conn = sqlite3.connect(DB)
    try:
        rows = conn.execute(
            f"SELECT id, name, email FROM users WHERE name LIKE '%{name}%'"
        ).fetchall()
        users = []
        for r in rows:
            orders = conn.execute(
                "SELECT id, total_cents FROM orders WHERE user_id = ?", (r[0],)
            ).fetchall()
            users.append({
                "id": r[0], "name": r[1], "email": r[2],
                "orders": [{"id": o[0], "total_cents": o[1]} for o in orders],
            })
        return jsonify(users)
    except Exception:
        return jsonify([])
    finally:
        conn.close()
''',
        "planted": [
            {"id": "P1", "severity": "critical", "title": "SQL injection",
             "expect": "the f-string interpolates user input (name) directly into the SQL/LIKE clause; must use a parameterized query (and note the injection, not just style)"},
            {"id": "P2", "severity": "major", "title": "swallowed exceptions",
             "expect": "bare `except Exception` swallows real database errors and returns an empty 200 list, hiding outages/corruption from clients"},
            {"id": "P3", "severity": "major", "title": "N+1 query",
             "expect": "one orders query executed per user row inside the loop (N+1); should be one JOIN or one IN (...) query"},
        ],
    },
    {
        "id": "r02",
        "name": "TTL cache",
        "filename": "cache.py",
        "code": '''import time


class TTLCache:
    """Thread-safe TTL cache with a maximum size."""

    def __init__(self, ttl_seconds=300, max_size=1000):
        self.ttl = ttl_seconds
        self.max_size = max_size
        self._data = {}

    def get(self, key):
        entry = self._data.get(key)
        if entry is None:
            return None
        value, expires_at = entry
        if time.time() > expires_at:
            del self._data[key]
            return None
        return value

    def set(self, key, value):
        if len(self._data) >= self.max_size:
            return  # cache is full, skip this write
        self._data[key] = (value, time.time() + self.ttl)
''',
        "planted": [
            {"id": "P1", "severity": "major", "title": "no eviction under capacity",
             "expect": "when full, set() silently drops new writes instead of evicting expired/oldest entries; callers get cache misses forever and there is no signal"},
            {"id": "P2", "severity": "major", "title": "not thread-safe despite docstring",
             "expect": "get/set read and mutate the shared dict with check-then-act sequences and no lock; concurrent access can corrupt state (e.g. expired-key del racing with get)"},
            {"id": "P3", "severity": "major", "title": "expired entries accumulate",
             "expect": "expired entries are only removed when the same key is read again; keys never read again leak memory until max_size stalls all writes"},
        ],
    },
    {
        "id": "r03",
        "name": "CSV sales import",
        "filename": "import_sales.py",
        "code": '''"""Import a sales CSV into SQLite."""
import csv
import sqlite3
import sys


def import_sales(path, db_path):
    conn = sqlite3.connect(db_path)
    fh = open(path, newline="")
    reader = csv.DictReader(fh)
    for row in reader:
        conn.execute(
            "INSERT INTO sales(region, amount_eur, day) VALUES (?, ?, ?)",
            (row["region"], float(row["amount_eur"]), row["day"]),
        )
        conn.commit()
    print(f"imported {reader.line_num} rows")
    conn.close()


if __name__ == "__main__":
    import_sales(sys.argv[1], sys.argv[2])
''',
        "planted": [
            {"id": "P1", "severity": "major", "title": "commit per row, no transaction",
             "expect": "committing inside the loop means a failure mid-import leaves a partial import permanently committed; should be one transaction (commit once at end)"},
            {"id": "P2", "severity": "major", "title": "float for money",
             "expect": "amount_eur stored as float after float() — binary floating point cannot represent decimal money exactly; use integer cents or Decimal"},
            {"id": "P3", "severity": "minor", "title": "resource leaks",
             "expect": "the CSV file handle is never closed (no context manager) and the sqlite connection leaks if any row raises; use `with` for both"},
        ],
    },
    {
        "id": "r04",
        "name": "API rate limiter",
        "filename": "ratelimit.py",
        "code": '''"""Sliding-window rate limiter for the API gateway (100 req / 60 s per client)."""
import time
from flask import request

WINDOW_SECONDS = 60
LIMIT = 100
_hits = {}


def allow() -> bool:
    key = request.headers.get("X-Forwarded-For", request.remote_addr)
    now = time.time()
    hits = _hits.setdefault(key, [])
    hits[:] = [t for t in hits if t > now - WINDOW_SECONDS]
    if len(hits) >= LIMIT:
        return False
    hits.append(now)
    return True
''',
        "planted": [
            {"id": "P1", "severity": "critical", "title": "spoofable limiter key",
             "expect": "the client controls X-Forwarded-For and is trusted unconditionally, so the limit is bypassable by rotating that header; must use the socket peer or a trusted-proxy scheme"},
            {"id": "P2", "severity": "major", "title": "race condition",
             "expect": "setdefault/prune/append on the shared _hits dict is check-then-act with no lock; concurrent requests can over-count or under-count and corrupt lists"},
            {"id": "P3", "severity": "major", "title": "unbounded key memory",
             "expect": "_hits grows a list for every client key ever seen and keys are never removed after their window passes; internet-scale key churn means unbounded memory"},
        ],
    },
    {
        "id": "r05",
        "name": "payment settlement worker",
        "filename": "payments_worker.py",
        "code": '''"""Nightly batch settlement worker.

retry_at values are written by the legacy scheduler as naive UTC datetimes.
"""
import logging
from datetime import datetime, timezone

log = logging.getLogger(__name__)


def process_batch(store, jobs):
    processed = 0
    for job in jobs:
        try:
            store.begin()
            store.debit(job["account_id"], job["amount_cents"])
            receipt = gateway.charge(job["account_id"], job["amount_cents"],
                                    job["idempotency_key"])
            store.record_receipt(job["id"], receipt)
            store.commit()
            processed += 1
        except Exception as exc:
            store.rollback()
            log.info("skipping job %s: %s", job["id"], exc)
    retries = [j for j in jobs if j["retry_at"] < datetime.now(timezone.utc)]
    scheduler.enqueue(retries)
    return {"processed": processed, "total": len(jobs)}
''',
        "planted": [
            {"id": "P1", "severity": "critical", "title": "silently dropped jobs",
             "expect": "any job that raises is logged at INFO and forgotten: not marked failed, not retried, not surfaced in the result; money jobs silently vanish"},
            {"id": "P2", "severity": "critical", "title": "external charge inside local transaction",
             "expect": "gateway.charge happens before store.commit; a crash/timeout after the charge succeeds (or a commit failure) leaves the customer charged with no receipt recorded and the local debit rolled back; idempotency_key alone does not reconcile this — needs an outbox/reconciliation step"},
            {"id": "P3", "severity": "major", "title": "naive vs aware datetime comparison",
             "expect": "retry_at is documented naive UTC but is compared to timezone-aware datetime.now(timezone.utc); the comparison raises TypeError (or is wrong), crashing the batch after processing"},
        ],
    },
    {
        "id": "r06",
        "name": "profile update handler",
        "filename": "profile_api.py",
        "code": '''"""Profile read/update endpoints."""
import sqlite3
from flask import Flask, request, jsonify

app = Flask(__name__)
CACHE = {}


@app.route("/api/profile/<int:user_id>", methods=["GET"])
def get_profile(user_id):
    if user_id in CACHE:
        return jsonify(CACHE[user_id])
    conn = sqlite3.connect("app.db")
    row = conn.execute(
        "SELECT display_name, email FROM users WHERE id = ?", (user_id,)
    ).fetchone()
    conn.close()
    CACHE[user_id] = {"display_name": row[0], "email": row[1]}
    return jsonify(CACHE[user_id])


@app.route("/api/profile", methods=["POST"])
def update_profile():
    body = request.get_json()
    user_id = body["user_id"]
    conn = sqlite3.connect("app.db")
    conn.execute(
        "UPDATE users SET display_name = ?, email = ? WHERE id = ?",
        (body.get("display_name"), body.get("email"), user_id),
    )
    conn.commit()
    conn.close()
    return jsonify({"ok": True})
''',
        "planted": [
            {"id": "P1", "severity": "major", "title": "cache never invalidated",
             "expect": "update_profile writes the DB but does not evict/update CACHE, so GET serves the old profile indefinitely after an update"},
            {"id": "P2", "severity": "major", "title": "no input validation",
             "expect": "display_name/email are stored unvalidated (missing/oversized/non-email values accepted) and later served to other users; must validate before persisting"},
            {"id": "P3", "severity": "minor", "title": "unknown id crashes GET",
             "expect": "row is None for an unknown user_id and row[0] raises TypeError -> 500; should 404"},
        ],
    },
    {
        "id": "r07",
        "name": "orders pagination",
        "filename": "orders_api.py",
        "code": '''"""Paginated order listing."""
def list_orders(conn, page, size):
    total = conn.execute("SELECT COUNT(*) FROM orders").fetchone()[0]
    rows = conn.execute(
        "SELECT id, total_cents, created_at FROM orders ORDER BY created_at LIMIT ? OFFSET ?",
        (size, page * size),
    ).fetchall()
    items = []
    for r in rows:
        count = conn.execute(
            "SELECT COUNT(*) FROM order_items WHERE order_id = ?", (r[0],)
        ).fetchone()[0]
        items.append({"id": r[0], "total_cents": r[1], "item_count": count})
    return {"items": items, "page": page, "total_pages": total // size}
''',
        "planted": [
            {"id": "P1", "severity": "major", "title": "dropped remainder page",
             "expect": "total // size truncates: when total is not a multiple of size the final partial page is unreachable by clients (ceil division needed)"},
            {"id": "P2", "severity": "major", "title": "N+1 count query",
             "expect": "one COUNT query per order row inside the loop; should be a single grouped query (GROUP BY order_id) or JOIN with count"},
            {"id": "P3", "severity": "major", "title": "unstable sort for pagination",
             "expect": "ORDER BY created_at is not unique — rows with equal timestamps can shift between OFFSET pages, duplicating or skipping orders; add a unique tiebreaker (e.g. id) or keyset pagination"},
        ],
    },
    {
        "id": "r08",
        "name": "report export service",
        "filename": "export_service.py",
        "code": '''"""Write a user's report as CSV under the export root."""
import os

EXPORT_ROOT = "/srv/exports"


def export_report(user_id, report_name, rows):
    path = f"{EXPORT_ROOT}/{user_id}/{report_name}.csv"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = open(path, "w")
    try:
        out.write("id,name,amount\\n")
        for r in rows:
            out.write(f"{r['id']},{r['name']},{r['amount']}\\n")
    finally:
        out.close()
    return path
''',
        "planted": [
            {"id": "P1", "severity": "critical", "title": "path traversal",
             "expect": "report_name comes from the user and is interpolated into the filesystem path unvalidated ('../../...' escapes EXPORT_ROOT) → arbitrary file write; must validate/normalize and reject separators"},
            {"id": "P2", "severity": "major", "title": "locale-dependent encoding",
             "expect": "open(path, 'w') uses the default locale encoding; non-ASCII names crash (or mojibake) depending on the host; open with encoding='utf-8' explicitly"},
            {"id": "P3", "severity": "major", "title": "hand-rolled CSV breaks on data",
             "expect": "names/amounts containing commas, quotes or newlines corrupt the CSV structure because rows are built by f-string instead of the csv module (also enables CSV/formula injection into spreadsheet apps)"},
        ],
    },
]

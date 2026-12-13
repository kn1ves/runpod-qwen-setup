"""Tier 1 — mini-SWE bug-fix tasks.

Each task is a tiny repo: one buggy module + a pytest suite with exactly one
failing test. `fix` is our reference patch (path, old, new) — used only to
verify the task is solvable; contestants may fix it any correct way.
Grading is deterministic: the full suite must pass without touching tests/.
"""

BUGFIX = [
    {
        "id": "b01",
        "name": "chunker drops the tail",
        "issue": "Pagination that uses chunk() never shows the final items: whenever the list length is not an exact multiple of n, the last partial chunk is missing.",
        "files": {
            "app/chunks.py": '''def chunk(items, n):
    """Split items into consecutive chunks of at most n items, in order."""
    if n <= 0:
        raise ValueError("n must be positive")
    out = []
    for i in range(0, (len(items) // n) * n, n):
        out.append(items[i:i + n])
    return out
''',
            "tests/test_chunks.py": '''from app.chunks import chunk


def test_chunks_even():
    assert chunk([1, 2, 3, 4], 2) == [[1, 2], [3, 4]]


def test_chunks_tail():
    assert chunk([1, 2, 3, 4, 5], 2) == [[1, 2], [3, 4], [5]]


def test_empty():
    assert chunk([], 3) == []
''',
        },
        "fix": [("app/chunks.py", "range(0, (len(items) // n) * n, n)", "range(0, len(items), n)")],
    },
    {
        "id": "b02",
        "name": "shared mutable default leaks tags",
        "issue": "Tags collected in one call to collect_tags() are remembered in later calls: a tag that was already collected once can never be collected again.",
        "files": {
            "app/tagger.py": '''def collect_tags(items, seen=[]):
    """Return the distinct tags of all items, in first-seen order."""
    tags = []
    for it in items:
        for t in it.get("tags", []):
            if t not in seen and t not in tags:
                tags.append(t)
    seen.extend(tags)
    return tags
''',
            "tests/test_tagger.py": '''from app.tagger import collect_tags


def test_collects_distinct_tags():
    items = [{"tags": ["a"]}, {"tags": ["b", "a"]}]
    assert collect_tags(items) == ["a", "b"]


def test_calls_are_independent():
    first = collect_tags([{"tags": ["x"]}])
    assert first == ["x"]
    second = collect_tags([{"tags": ["x"]}])
    assert second == ["x"]   # a previously collected tag must still be collectable
''',
        },
        "fix": [("app/tagger.py", "def collect_tags(items, seen=[]):", "def collect_tags(items, seen=None):\n    if seen is None:\n        seen = []")],
    },
    {
        "id": "b03",
        "name": "naive clock breaks expiry check",
        "issue": "Calling is_expired() without an explicit `now` raises TypeError: can't compare offset-naive and offset-aware datetimes. The server hits this on every default call.",
        "files": {
            "app/subscription.py": '''from datetime import datetime, timedelta

GRACE = timedelta(days=3)


def is_expired(expires_at, now=None):
    """True when the subscription is past its expiry (grace included)."""
    if now is None:
        now = datetime.now()
    return now > expires_at + GRACE
''',
            "tests/test_subscription.py": '''from datetime import datetime, timezone

from app.subscription import is_expired


def test_expired_after_grace():
    expires = datetime(2026, 1, 1, tzinfo=timezone.utc)
    assert is_expired(expires, now=datetime(2026, 1, 5, tzinfo=timezone.utc)) is True


def test_within_grace():
    expires = datetime(2026, 1, 1, tzinfo=timezone.utc)
    assert is_expired(expires, now=datetime(2026, 1, 2, tzinfo=timezone.utc)) is False


def test_default_clock_is_utc():
    expires = datetime(2026, 1, 1, tzinfo=timezone.utc)
    assert is_expired(expires) is True
''',
        },
        "fix": [
            ("app/subscription.py", "from datetime import datetime, timedelta",
             "from datetime import datetime, timedelta, timezone"),
            ("app/subscription.py", "now = datetime.now()", "now = datetime.now(timezone.utc)"),
        ],
    },
    {
        "id": "b04",
        "name": "float truncation loses cents",
        "issue": "Some prices convert to the wrong cent value: to_cents(0.29) returns 28 instead of 29.",
        "files": {
            "app/money.py": '''def to_cents(amount):
    """Convert a decimal euro amount (e.g. 12.34) to integer cents."""
    return int(amount * 100)
''',
            "tests/test_money.py": '''from app.money import to_cents


def test_whole_euros():
    assert to_cents(1.0) == 100


def test_typical_price():
    assert to_cents(99.99) == 9999


def test_binary_fraction():
    assert to_cents(0.29) == 29
''',
        },
        "fix": [("app/money.py", "return int(amount * 100)", "return round(amount * 100)")],
    },
    {
        "id": "b05",
        "name": "stale cache after rename",
        "issue": "After renaming a user, reads keep returning the old name forever.",
        "files": {
            "app/store.py": '''class UserStore:
    def __init__(self, db):
        self._db = db
        self._cache = {}

    def get(self, user_id):
        if user_id not in self._cache:
            self._cache[user_id] = self._db.fetch_user(user_id)
        return self._cache[user_id]

    def rename(self, user_id, name):
        self._db.update_user(user_id, {"name": name})
''',
            "tests/test_store.py": '''from app.store import UserStore


class FakeDB:
    def __init__(self):
        self.users = {1: {"id": 1, "name": "old"}}

    def fetch_user(self, uid):
        return self.users[uid]

    def update_user(self, uid, fields):
        self.users[uid] = {**self.users[uid], **fields}


def test_rename_visible_after_update():
    db = FakeDB()
    store = UserStore(db)
    assert store.get(1)["name"] == "old"
    store.rename(1, "new")
    assert store.get(1)["name"] == "new"


def test_get_populates_from_db():
    db = FakeDB()
    store = UserStore(db)
    assert store.get(1) == {"id": 1, "name": "old"}
''',
        },
        "fix": [("app/store.py", 'self._db.update_user(user_id, {"name": name})',
                 'self._db.update_user(user_id, {"name": name})\n        self._cache.pop(user_id, None)')],
    },
    {
        "id": "b06",
        "name": "batch silently drops failures",
        "issue": "process_all() reports failed: [] even when items in the batch are invalid; the ops dashboard therefore shows every batch as clean.",
        "files": {
            "app/batch.py": '''def transform(item):
    if not item.get("value"):
        raise ValueError("empty value")
    return item["value"].upper()


def process_all(items):
    """Process items; return the transformed values and the ids that failed."""
    ok, failed = [], []
    for item in items:
        try:
            ok.append(transform(item))
        except Exception:
            continue
    return {"ok": ok, "failed": failed}
''',
            "tests/test_batch.py": '''from app.batch import process_all


def test_all_good():
    out = process_all([{"id": 1, "value": "a"}, {"id": 2, "value": "b"}])
    assert out == {"ok": ["A", "B"], "failed": []}


def test_bad_item_is_reported():
    out = process_all([{"id": 5, "value": "a"}, {"id": 7, "value": ""}, {"id": 9, "value": "b"}])
    assert out["ok"] == ["A", "B"]
    assert out["failed"] == [7]
''',
        },
        "fix": [("app/batch.py", "        except Exception:\n            continue",
                 "        except Exception:\n            failed.append(item[\"id\"])")],
    },
]

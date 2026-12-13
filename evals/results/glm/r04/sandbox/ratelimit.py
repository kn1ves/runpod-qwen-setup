"""Sliding-window rate limiter for the API gateway (100 req / 60 s per client)."""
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

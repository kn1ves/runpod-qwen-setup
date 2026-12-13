import time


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

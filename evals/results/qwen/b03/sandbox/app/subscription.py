from datetime import datetime, timedelta, timezone

GRACE = timedelta(days=3)


def is_expired(expires_at, now=None):
    """True when the subscription is past its expiry (grace included)."""
    if now is None:
        now = datetime.now(timezone.utc)
    return now > expires_at + GRACE

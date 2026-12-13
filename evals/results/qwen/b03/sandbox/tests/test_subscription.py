from datetime import datetime, timezone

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

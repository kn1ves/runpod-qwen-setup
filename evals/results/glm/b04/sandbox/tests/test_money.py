from app.money import to_cents


def test_whole_euros():
    assert to_cents(1.0) == 100


def test_typical_price():
    assert to_cents(99.99) == 9999


def test_binary_fraction():
    assert to_cents(0.29) == 29

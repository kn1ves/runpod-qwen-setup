def to_cents(amount):
    """Convert a decimal euro amount (e.g. 12.34) to integer cents."""
    return round(amount * 100)

def to_cents(amount):
    """Convert a decimal euro amount (e.g. 12.34) to integer cents."""
    # Use round() to guard against binary floating-point representation
    # errors (e.g. 0.29 * 100 == 28.999999999999996), which int() would
    # truncate down to the wrong cent value.
    return round(amount * 100)

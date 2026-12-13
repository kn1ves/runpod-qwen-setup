def chunk(items, n):
    """Split items into consecutive chunks of at most n items, in order."""
    if n <= 0:
        raise ValueError("n must be positive")
    out = []
    for i in range(0, len(items), n):
        out.append(items[i:i + n])
    return out

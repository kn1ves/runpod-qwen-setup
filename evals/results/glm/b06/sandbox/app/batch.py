def transform(item):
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
            failed.append(item.get("id"))
            continue
    return {"ok": ok, "failed": failed}

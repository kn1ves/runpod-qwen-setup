def collect_tags(items, seen=None):
    """Return the distinct tags of all items, in first-seen order."""
    if seen is None:
        seen = []
    tags = []
    for it in items:
        for t in it.get("tags", []):
            if t not in seen and t not in tags:
                tags.append(t)
    seen.extend(tags)
    return tags

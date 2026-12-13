def collect_tags(items):
    """Return the distinct tags of all items, in first-seen order."""
    tags = []
    for it in items:
        for t in it.get("tags", []):
            if t not in tags:
                tags.append(t)
    return tags

"""Paginated order listing."""
def list_orders(conn, page, size):
    total = conn.execute("SELECT COUNT(*) FROM orders").fetchone()[0]
    rows = conn.execute(
        "SELECT id, total_cents, created_at FROM orders ORDER BY created_at LIMIT ? OFFSET ?",
        (size, page * size),
    ).fetchall()
    items = []
    for r in rows:
        count = conn.execute(
            "SELECT COUNT(*) FROM order_items WHERE order_id = ?", (r[0],)
        ).fetchone()[0]
        items.append({"id": r[0], "total_cents": r[1], "item_count": count})
    return {"items": items, "page": page, "total_pages": total // size}

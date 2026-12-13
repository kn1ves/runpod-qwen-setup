"""User search endpoint."""
import sqlite3
from flask import Flask, request, jsonify

app = Flask(__name__)
DB = "shop.db"


@app.route("/api/users/search")
def search_users():
    name = request.args.get("name", "")
    conn = sqlite3.connect(DB)
    try:
        rows = conn.execute(
            f"SELECT id, name, email FROM users WHERE name LIKE '%{name}%'"
        ).fetchall()
        users = []
        for r in rows:
            orders = conn.execute(
                "SELECT id, total_cents FROM orders WHERE user_id = ?", (r[0],)
            ).fetchall()
            users.append({
                "id": r[0], "name": r[1], "email": r[2],
                "orders": [{"id": o[0], "total_cents": o[1]} for o in orders],
            })
        return jsonify(users)
    except Exception:
        return jsonify([])
    finally:
        conn.close()

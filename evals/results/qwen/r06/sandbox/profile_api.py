"""Profile read/update endpoints."""
import sqlite3
from flask import Flask, request, jsonify

app = Flask(__name__)
CACHE = {}


@app.route("/api/profile/<int:user_id>", methods=["GET"])
def get_profile(user_id):
    if user_id in CACHE:
        return jsonify(CACHE[user_id])
    conn = sqlite3.connect("app.db")
    row = conn.execute(
        "SELECT display_name, email FROM users WHERE id = ?", (user_id,)
    ).fetchone()
    conn.close()
    CACHE[user_id] = {"display_name": row[0], "email": row[1]}
    return jsonify(CACHE[user_id])


@app.route("/api/profile", methods=["POST"])
def update_profile():
    body = request.get_json()
    user_id = body["user_id"]
    conn = sqlite3.connect("app.db")
    conn.execute(
        "UPDATE users SET display_name = ?, email = ? WHERE id = ?",
        (body.get("display_name"), body.get("email"), user_id),
    )
    conn.commit()
    conn.close()
    return jsonify({"ok": True})

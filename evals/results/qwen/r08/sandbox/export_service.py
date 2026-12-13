"""Write a user's report as CSV under the export root."""
import os

EXPORT_ROOT = "/srv/exports"


def export_report(user_id, report_name, rows):
    path = f"{EXPORT_ROOT}/{user_id}/{report_name}.csv"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out = open(path, "w")
    try:
        out.write("id,name,amount\n")
        for r in rows:
            out.write(f"{r['id']},{r['name']},{r['amount']}\n")
    finally:
        out.close()
    return path

"""Import a sales CSV into SQLite."""
import csv
import sqlite3
import sys


def import_sales(path, db_path):
    conn = sqlite3.connect(db_path)
    fh = open(path, newline="")
    reader = csv.DictReader(fh)
    for row in reader:
        conn.execute(
            "INSERT INTO sales(region, amount_eur, day) VALUES (?, ?, ?)",
            (row["region"], float(row["amount_eur"]), row["day"]),
        )
        conn.commit()
    print(f"imported {reader.line_num} rows")
    conn.close()


if __name__ == "__main__":
    import_sales(sys.argv[1], sys.argv[2])

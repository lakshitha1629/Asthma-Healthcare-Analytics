"""Rebuild the modelling table from the original synthetic records."""
import csv
import sqlite3
from pathlib import Path

root = Path(__file__).resolve().parent
output = root / "output/data"
output.mkdir(parents=True, exist_ok=True)

with sqlite3.connect(":memory:") as db:
    with (root / "input/asthma_records.csv").open(encoding="utf-8-sig", newline="") as src:
        rows = csv.reader(src)
        header = next(rows)
        columns = ", ".join('"' + name.replace('"', '""') + '" TEXT' for name in header)
        db.execute(f"CREATE TABLE patients_raw ({columns})")
        params = ", ".join("?" for _ in header)
        db.executemany(f"INSERT INTO patients_raw VALUES ({params})", rows)

    for script in sorted((root / "sql").glob("*.sql")):
        db.executescript(script.read_text(encoding="utf-8"))
    count, unique, positive = db.execute(
        "SELECT COUNT(*), COUNT(DISTINCT patient_id), SUM(asthma_worsened) FROM vw_asthma_model"
    ).fetchone()
    if count != unique or count != 10000 or positive != 1414:
        raise ValueError("Unexpected cohort size, duplicates or outcome count")
    data = db.execute("SELECT * FROM vw_asthma_model ORDER BY patient_id")
    with (output / "model_data.csv").open("w", newline="", encoding="utf-8") as dest:
        writer = csv.writer(dest)
        writer.writerow([col[0] for col in data.description])
        writer.writerows(data)
    print(f"Exported {count} synthetic records, including {positive} worsening events.")

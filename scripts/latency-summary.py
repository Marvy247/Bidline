#!/usr/bin/env python3
"""Write dashboard/data/latency-summary.json from results/latency.csv.

Percentiles use nearest rank over the confirmed runs, so with n = 10 the p95 is the
maximum observed value. record-run.py calls this after every recorded run.
"""
import csv
import json
import math
import os
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "results", "latency.csv")
OUT_PATH = os.path.join(ROOT, "dashboard", "data", "latency-summary.json")

SEGMENTS = [
    ("open", "Auction open", "open_ms", "client_open_ms"),
    ("settle", "Close → settled", "settle_ms", "client_settle_ms"),
    ("confirm", "Confirmation", "confirm_ms", "client_confirm_ms"),
    ("coordination", "Coordination total", "coordination_ms", "client_coordination_ms"),
]


def nearest_rank(values, percentile):
    ordered = sorted(values)
    rank = max(1, math.ceil(percentile * len(ordered)))
    return ordered[rank - 1]


def main():
    with open(CSV_PATH, newline="") as handle:
        rows = [row for row in csv.DictReader(handle) if row["status"] == "confirmed"]

    segments = []
    for key, label, onchain_key, client_key in SEGMENTS:
        onchain = [int(row[onchain_key]) for row in rows if row[onchain_key] != ""]
        client = [int(row[client_key]) for row in rows if row[client_key] != ""]
        segments.append(
            {
                "key": key,
                "label": label,
                "onchain": {
                    "p50Ms": nearest_rank(onchain, 0.5) if onchain else None,
                    "p95Ms": nearest_rank(onchain, 0.95) if onchain else None,
                },
                "client": {
                    "p50Ms": nearest_rank(client, 0.5) if client else None,
                    "p95Ms": nearest_rank(client, 0.95) if client else None,
                },
            }
        )

    client_n = len([row for row in rows if row["client_coordination_ms"] != ""])

    summary = {
        "source": "results/latency.csv",
        "method": "nearest rank over confirmed runs",
        "n": len(rows),
        "clientN": client_n,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "segments": segments,
    }

    with open(OUT_PATH, "w") as handle:
        handle.write(json.dumps(summary, indent=2) + "\n")
    print(f"latency summary: n={summary['n']} -> {os.path.relpath(OUT_PATH, ROOT)}")


if __name__ == "__main__":
    main()

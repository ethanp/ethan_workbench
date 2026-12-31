"""Read Workbench's local ledger and report deploy iteration timings."""

import argparse
import json
import math
import sqlite3
import time
from collections import defaultdict
from pathlib import Path


def percentiles(milliseconds):
    ordered = sorted(milliseconds)
    result = {"sample_count": len(ordered)}
    if ordered:
        for percentile in (50, 95):
            index = math.ceil(len(ordered) * percentile / 100) - 1
            result[f"p{percentile}_seconds"] = round(ordered[index] / 1000, 2)
    return result


def summarize(rows):
    metrics = defaultdict(list)
    statuses = defaultdict(int)
    batches = defaultdict(list)
    for row in rows:
        statuses[row["status"]] += 1
        requested = row["requested_at"]
        dispatched = row["dispatched_at"]
        started = row["started_at"]
        finished = row["finished_at"]
        if dispatched is not None and requested is not None and dispatched >= requested:
            metrics["request_to_dispatch"].append(dispatched - requested)

        checklist = json.loads(row["checklist"] or "[]")
        installed = next(
            (item for item in checklist
             if item["id"] == "installing" and item["status"] == "done"
             and item.get("startedAt")),
            None,
        )
        if row["status"] == "succeeded" and installed and finished and requested:
            kind = "fleet_target" if row["batch_id"] else "individual"
            metrics[f"{kind}_request_to_verified_install"].append(finished - requested)
        if row["batch_id"] and requested and finished:
            batches[row["batch_id"]].append((requested, finished))
        for stage, duration in json.loads(row["stage_durations"] or "{}").items():
            metrics[f"stage_{stage}"].append(duration)
        if dispatched is not None and started >= dispatched:
            metrics["dispatch_to_start"].append(started - dispatched)

    return {
        "terminal_outcomes": dict(statuses),
        "timings": {key: percentiles(values) for key, values in sorted(metrics.items())},
        "fleet_observed_spans_seconds": {
            batch: round((max(end for _, end in runs) -
                          min(start for start, _ in runs)) / 1000, 2)
            for batch, runs in batches.items()
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--database", type=Path,
        default=Path.home()
        / "Library/Application Support/com.ethan.workbench/workbench_powersync.db",
    )
    parser.add_argument("--days", type=int, default=7)
    args = parser.parse_args()
    if args.days < 1:
        parser.error("--days must be positive")
    with sqlite3.connect(args.database.resolve().as_uri() + "?mode=ro", uri=True) as db:
        db.row_factory = sqlite3.Row
        columns = {row["name"] for row in db.execute("PRAGMA table_info(deploy_runs)")}
        if not columns:
            parser.error("deploy_runs is missing from the selected database")
        optional_columns = ("batch_id", "requested_at", "dispatched_at", "checklist")
        optional_fields = ", ".join(
            column if column in columns else f"NULL AS {column}"
            for column in optional_columns
        )
        cutoff = int((time.time() - args.days * 86400) * 1000)
        rows = db.execute(
            f"SELECT status, started_at, finished_at, stage_durations, {optional_fields} "
            "FROM deploy_runs WHERE finished_at IS NOT NULL AND started_at >= ?",
            (cutoff,),
        )
        print(json.dumps(summarize(rows), indent=2))


if __name__ == "__main__":
    main()

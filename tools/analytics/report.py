#!/usr/bin/env python3
"""Read-only analytics readout from an exported D1 SQLite DB and store CSV.

Dates are UTC, start inclusive and end exclusive. No network calls or secrets.
Store CSV contains daily additive counts, never cumulative console snapshots.
"""
import argparse
import csv
import datetime as dt
import json
import sqlite3
import math
from collections import Counter, defaultdict
from pathlib import Path

STORE_METRICS = {
    "impressions", "product_page_views", "first_time_downloads", "redownloads",
    "sessions", "crashed_sessions", "revenue", "refunds",
}


def percentile(values, fraction):
    ordered = sorted(values)
    return ordered[max(0, math.ceil(len(ordered) * fraction) - 1)] if ordered else None


def store_metrics(path, start, end):
    if path is None:
        return {"status": "unavailable", "reason": "No store export supplied"}
    totals = Counter()
    seen = set()
    coverage = defaultdict(set)
    with open(path, newline="", encoding="utf-8-sig") as stream:
        reader = csv.DictReader(stream)
        required = {"date", "platform", "metric", "value", "unit", "source"}
        if set(reader.fieldnames or []) != required:
            raise ValueError("Store CSV columns must be date,platform,metric,value,unit,source")
        for row in reader:
            date = dt.date.fromisoformat(row["date"]).isoformat()
            platform, metric, unit = row["platform"], row["metric"], row["unit"]
            if platform not in {"ios", "android"} or metric not in STORE_METRICS:
                raise ValueError("Unknown store platform or metric")
            if not row["source"].strip():
                raise ValueError("Store source is required")
            if metric in {"revenue", "refunds"}:
                if len(unit) != 3 or not unit.isascii() or not unit.isupper() or not unit.isalpha():
                    raise ValueError("Money requires ISO currency unit, e.g. USD")
            elif unit != "count":
                raise ValueError("Count metric requires count unit")
            from decimal import Decimal
            value = Decimal(row["value"])
            if not value.is_finite() or value < 0 or (unit == "count" and value != value.to_integral_value()):
                raise ValueError("Invalid store value")
            key = (date, platform, metric, unit)
            if key in seen:
                raise ValueError("Duplicate daily store metric; overlapping exports are not additive")
            seen.add(key)
            if start <= date < end:
                totals[(platform, metric, unit)] += value
                coverage[(platform, metric, unit)].add(date)
    crash_free = {}
    for platform in ("ios", "android"):
        total_key, crash_key = (platform, "sessions", "count"), (platform, "crashed_sessions", "count")
        if total_key in totals and crash_key in totals and coverage[total_key] == coverage[crash_key]:
            total, crashed = totals[total_key], totals[crash_key]
            if crashed > total:
                raise ValueError("Crashed sessions exceeds sessions")
            crash_free[platform] = {"sessions": int(total), "crashed_sessions": int(crashed),
                "rate": float((total - crashed) / total) if total else None}
    return {"status": "provided", "crash_free_sessions": crash_free, "metrics": [
        {"platform": p, "metric": m, "unit": u, "value": str(v),
         "covered_days": sorted(coverage[(p, m, u)])}
        for (p, m, u), v in sorted(totals.items())
    ], "missing_metrics_are_zero": False}


def readout(db, start, end, stores=None):
    start_date, end_date = dt.date.fromisoformat(start), dt.date.fromisoformat(end)
    if start_date >= end_date:
        raise ValueError("end must be after start")
    if end_date > dt.datetime.now(dt.timezone.utc).date():
        raise ValueError("end must exclude the current incomplete UTC day")
    # URI mode=ro ensures a typo cannot create an empty DB or mutate production.
    con = sqlite3.connect(Path(db).resolve().as_uri() + "?mode=ro", uri=True)
    con.row_factory = sqlite3.Row
    try:
        rows = [dict(r) for r in con.execute(
            "SELECT * FROM analytics_events WHERE environment='production' "
            "AND received_at >= ? AND received_at < ? ORDER BY received_at,event_id",
            (start + "T00:00:00.000Z", end + "T00:00:00.000Z"))]
        cohorts = [dict(r) for r in con.execute("SELECT * FROM analytics_installations")]
        commerce = [dict(r) for r in con.execute(
            "SELECT platform,provider,outcome,currency,COUNT(*) AS transactions,SUM(amount_minor) AS amount_minor, "
            "SUM(CASE WHEN amount_minor IS NULL THEN 1 ELSE 0 END) AS unknown_amount_transactions "
            "FROM analytics_commerce WHERE received_at >= ? AND received_at < ? "
            "GROUP BY platform,provider,outcome,currency", (start + "T00:00:00.000Z", end + "T00:00:00.000Z"))]
        oldest = con.execute("SELECT MIN(received_at) FROM analytics_events").fetchone()[0]
    finally:
        con.close()
    sessions = defaultdict(list)
    for row in rows:
        sessions[(row["platform"], row["session_id"])].append(row)
    platforms = {}
    for platform in ("web", "ios", "android"):
        selected = [r for r in rows if r["platform"] == platform]
        game_markers = {"load_start", "app_open", "menu_ready", "run_start"}
        platform_sessions = [rs for (p, _), rs in sessions.items()
                             if p == platform and any(r["event"] in game_markers for r in rs)]
        reach = Counter()
        for rs in platform_sessions:
            reach.update({r["event"] for r in rs})
        ended = [r for r in selected if r["event"] == "run_end"]
        starts = {(r["session_id"], r["run_id"]) for r in selected if r["event"] == "run_start" and r["run_id"]}
        paired = [r for r in ended if r["run_id"] and (r["session_id"], r["run_id"]) in starts]
        durations = [r["duration_ms"] for r in paired if r["duration_ms"] is not None]
        loads = [r["duration_ms"] for r in selected if r["event"] == "menu_ready" and r["duration_ms"] is not None]
        session_lengths = [r["duration_ms"] for r in selected if r["event"] == "session_end" and r["duration_ms"] is not None]
        source_funnel = defaultdict(Counter)
        acquisition_funnel = defaultdict(Counter)
        sequential_menu_to_run = 0
        first_run_ended = 0
        replay_after_end = 0
        for rs in platform_sessions:
            source = next((r["source"] for r in rs if r["source"]), "unknown")
            source_funnel[source]["sessions"] += 1
            acquisition = tuple(next((r[k] for r in rs if r[k]), "unknown") for k in ("source", "medium", "campaign"))
            acquisition_funnel[acquisition]["sessions"] += 1
            events = {r["event"] for r in rs}
            for event in ("load_start", "menu_ready", "run_start", "run_end", "replay", "shop_view", "purchase_attempt"):
                source_funnel[source][event] += event in events
                acquisition_funnel[acquisition][event] += event in events
            menus = [r["received_at"] for r in rs if r["event"] == "menu_ready"]
            if menus and any(r["event"] == "run_start" and r["received_at"] >= min(menus) for r in rs):
                sequential_menu_to_run += 1
            first_run = next((r for r in rs if r["event"] == "run_start" and r["run_id"]), None)
            if first_run:
                first_end = next((r for r in rs if r["event"] == "run_end" and r["run_id"] == first_run["run_id"] and r["received_at"] >= first_run["received_at"]), None)
                if first_end:
                    first_run_ended += 1
                    replay_after_end += any(r["event"] == "run_start" and r["run_id"] != first_run["run_id"] and r["received_at"] >= first_end["received_at"] for r in rs)
        identified = {r["install_id"] for r in selected if r["install_id"]}
        cohort_map = {r["install_id"]: r for r in cohorts if r["platform"] == platform}
        new = sum(1 for i in identified if i in cohort_map and start <= cohort_map[i]["first_seen"][:10] < end)
        known_returning = sum(1 for i in identified if i in cohort_map and cohort_map[i]["first_seen"][:10] < start)
        retention = {}
        active_dates = defaultdict(set)
        for r in selected:
            if r["install_id"]:
                active_dates[r["install_id"]].add(r["received_at"][:10])
        for day in (1, 7):
            eligible, returned = 0, 0
            for i, cohort in cohort_map.items():
                first = dt.date.fromisoformat(cohort["first_seen"][:10])
                target = first + dt.timedelta(days=day)
                if start_date <= target < end_date:
                    eligible += 1
                    returned += target.isoformat() in active_dates[i]
            retention[f"day_{day}"] = {"eligible": eligible, "returned": returned,
                "rate": returned / eligible if eligible else None}
        platforms[platform] = {
            "status": "observed" if selected else "no_events_observed",
            "events": dict(Counter(r["event"] for r in selected)),
            "sessions": len(platform_sessions), "session_event_reach": dict(reach),
            "sessions_with_menu_then_run": sequential_menu_to_run,
            "sessions_with_first_run_end": first_run_ended,
            "sessions_with_next_run_after_first_end": replay_after_end,
            "runs_per_observed_session": sum(r["event"] == "run_start" for r in selected) / len(platform_sessions) if platform_sessions else None,
            "load_duration_ms": {"samples": len(loads), "median": percentile(loads, .5), "p95": percentile(loads, .95)},
            "session_duration_ms": {"completed_samples": len(session_lengths), "median": percentile(session_lengths, .5)},
            "error_categories": dict(Counter(r["code"] for r in selected if r["event"] == "client_error")),
            "source_funnel": {s: dict(v) for s, v in source_funnel.items()},
            "campaign_funnel": [{"source": k[0], "medium": k[1], "campaign": k[2], **dict(v)} for k, v in sorted(acquisition_funnel.items())],
            "cta_clicks": [{"source": k[0], "medium": k[1], "campaign": k[2], "destination": k[3], "placement": k[4], "clicks": v}
                           for k, v in sorted(Counter(tuple(r[k] or "unknown" for k in ("source", "medium", "campaign", "destination", "placement"))
                                                       for r in selected if r["event"] == "cta_click").items())],
            "run_starts_with_id": len(starts), "matched_run_ends": len(paired),
            "mean_ended_run_duration_ms": sum(durations) / len(durations) if durations else None,
            "run_end_reasons": dict(Counter(r["reason"] or "unknown" for r in ended)),
            "opted_in_installations": len(identified), "newly_observed_installations": new,
            "returning_installations": known_returning, "retention": retention,
            "sources": dict(Counter(r["source"] or "unknown" for r in selected if r["event"] == "session_start")),
            "builds": sorted({r["build"] for r in selected}),
            "mode_events": {mode: dict(Counter(r["event"] for r in selected if (r["mode"] or "unknown") == mode)) for mode in sorted({r["mode"] or "unknown" for r in selected})},
            "build_events": {build: dict(Counter(r["event"] for r in selected if r["build"] == build)) for build in sorted({r["build"] for r in selected})},
        }
    return {"window": {"start_inclusive_utc": start, "end_exclusive_utc": end},
            "oldest_retained_event": oldest, "platforms": platforms,
            "verified_commerce": commerce, "stores": store_metrics(stores, start, end),
            "caveats": ["No events does not prove zero users; inspect rollout and telemetry health.",
                        "Session reach is event presence, not a sequential conversion funnel.",
                        "Retention covers opted-in installations first observed after consent; not all players.",
                        "Retention denominators include cohorts whose exact return day falls inside this completed UTC window.",
                        "Storage clears and installation expiry reset identity; devices are not people.",
                        "Reports outside event retention coverage are incomplete.",
                        "Commerce timestamps are first verified observation; restores can represent older purchases.",
                        "Client events are untrusted; only verified_commerce contains server-verified outcomes."]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", required=True)
    parser.add_argument("--start", required=True)
    parser.add_argument("--end", required=True)
    parser.add_argument("--store-csv")
    args = parser.parse_args()
    print(json.dumps(readout(args.database, args.start, args.end, args.store_csv), indent=2))


if __name__ == "__main__":
    main()

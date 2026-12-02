#!/usr/bin/env python3
"""SLO maths for /slo-review — attainment, multi-window burn, budget consumers.

Usage:
  slo-report.py <sli-file> [--target 99.9] [--service NAME] [--mode attain|burn|breakdown]

Input: CSV with columns timestamp,service,good,total (optionally endpoint/region/
error_code/route for --mode breakdown), or a JSON list of the same objects.
Computed against a rolling window ending at the last timestamp in the file.
"""
import argparse, csv, json, sys
from collections import defaultdict
from datetime import datetime, timezone


def load(path):
    if path.endswith(".json"):
        return json.load(open(path))
    return list(csv.DictReader(open(path)))


def parse_ts(t):
    try:
        return datetime.fromisoformat(t.replace("Z", "+00:00"))
    except ValueError:
        return datetime.strptime(t, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)


def attain(rows, target, service):
    agg = defaultdict(lambda: [0.0, 0.0])
    for r in rows:
        if service and r["service"] != service:
            continue
        agg[r["service"]][0] += float(r["good"])
        agg[r["service"]][1] += float(r["total"])
    allow_bad = 1 - target / 100.0
    out = []
    for svc, (good, total) in agg.items():
        if total == 0:
            continue
        at = 100.0 * good / total
        consumed = ((1 - good / total) / allow_bad * 100) if allow_bad else float("inf")
        out.append((svc, at, consumed))
    return out


def burn(rows, target, service):
    rows = [r for r in rows if not service or r["service"] == service]
    if not rows:
        return (0.0, 0.0)
    rows.sort(key=lambda r: parse_ts(r["timestamp"]))
    now = parse_ts(rows[-1]["timestamp"]).timestamp()
    allow = 1 - target / 100.0

    def rate(hours):
        lo = now - hours * 3600
        g = t = 0.0
        for r in rows:
            if parse_ts(r["timestamp"]).timestamp() >= lo:
                g += float(r["good"])
                t += float(r["total"])
        return ((1 - (g / t)) / allow) if t else 0.0

    return (rate(1), rate(6))


def breakdown(rows):
    keys = rows[0].keys() if rows else []
    dims = [k for k in ("endpoint", "region", "error_code", "route") if k in keys]
    if not dims:
        print("no breakdown dimension in export")
        return
    bad = defaultdict(float)
    for r in rows:
        bad[(r["service"], r[dims[0]])] += float(r["total"]) - float(r["good"])
    for (svc, d), v in sorted(bad.items(), key=lambda kv: -kv[1])[:20]:
        print(f"{svc}\t{d}\tbad_events={v:.0f}")


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("path")
    p.add_argument("--target", type=float, default=99.9)
    p.add_argument("--service", default="")
    p.add_argument("--mode", choices=["attain", "burn", "breakdown"], default="attain")
    a = p.parse_args(argv)
    rows = load(a.path)
    if not rows:
        print("ERROR: empty input", file=sys.stderr)
        return 1
    if a.mode == "attain":
        for svc, at, consumed in attain(rows, a.target, a.service):
            print(f"{svc}\tattainment={at:.4f}%\tbudget_used={consumed:.1f}%")
    elif a.mode == "burn":
        fast, slow = burn(rows, a.target, a.service)
        print(f"fast(1h)_burn={fast:.2f}\tslow(6h)_burn={slow:.2f}")
    else:
        breakdown(rows)
    return 0


if __name__ == "__main__":
    sys.exit(main())

---
description: Review SLO health from a metrics export — error-budget burn rate, fast/slow burn alerts, attainment, and a prioritised reliability plan. Read-only analysis, generates a markdown report.
argument-hint: "INPUT=<file|-> [WINDOW=28d] [BUDGET_TARGET=99.9] [SERVICE=...] [REPORT_DIR=...]"
category: observability
---

# /slo-review — SLO & Error-Budget Review

Turn SLI data (a metrics export, Prometheus query results, or a CSV of good/total events) into an SLO review: attainment over the window, **error-budget consumed**, **burn rate** (fast and slow windows), and a prioritised list of what's eating the budget. Uses the Google SRE multi-window burn-rate model. **Read-only** — analyses the export; never queries production on its own.

## Prerequisites

- An input file containing SLI data (CSV/JSON) per service: either raw good/total event counts over time, or pre-aggregated `(timestamp, good, total)` rows.
- Optional: `jq` for JSON, `python3` for computation (used for the math).

## Inputs

- **INPUT** *(required)* — path to the SLI export, or `-` for stdin.
- **WINDOW** — rolling SLO window. Default: `28d`.
- **BUDGET_TARGET** — target availability, e.g. `99.9`. Default: `99.9`.
- **SERVICE** — filter to one service. Default: all services in the file.
- **REPORT_DIR** — report output directory. Default: `./slo-review-reports`.

Expected input schema (CSV): `timestamp,service,good,total`. JSON: a list of objects with the same keys.

---

## Step 1 — Validate input

```bash
src=${INPUT}
head -3 "$src"
python3 - "$src" <<'PY'
import csv, sys, json
p = sys.argv[1]
if p.endswith('.json'):
    d = json.load(open(p))
else:
    d = list(csv.DictReader(open(p)))
need = {'timestamp','service','good','total'}
if not d or not need.issubset(d[0].keys()):
    print("ERROR: expected columns", need, "got", (list(d[0].keys()) if d else "empty")); sys.exit(1)
print("rows:", len(d), "services:", len({r['service'] for r in d}))
PY
```

Stop if the schema doesn't match — do not guess a format.

---

## Step 2 — Compute attainment and budget

```bash
./scripts/slo-report.py "$src" --target "${BUDGET_TARGET:-99.9}" ${SERVICE:+--service "$SERVICE"}
```

The maths lives in [`scripts/slo-report.py`](../scripts/slo-report.py) (covered by smoke tests); `--mode attain` is the default.

Flag services where **budget_used > 100%** (SLO breached) or > 80% (at risk).

---

## Step 3 — Multi-window burn rate

The SRE workbook uses two windows: a **fast** burn (1h) catches acute incidents, a **slow** burn (6h) catches chronic slowness.

```bash
./scripts/slo-report.py "$src" --target "${BUDGET_TARGET:-99.9}" ${SERVICE:+--service "$SERVICE"} --mode burn
```

Flag thresholds (multiplied by budget):

- Fast burn (1h) > 14.4× → **page now**.
- Slow burn (6h) > 6× → ticket/investigation.
- State the multipliers used so the numbers are interpretable.

---

## Step 4 — What's eating the budget

```bash
./scripts/slo-report.py "$src" --mode breakdown
```

If the export has no `endpoint`/`region`/`error_code`/`route` column, the script says so — ask for a breakdown rather than speculate.

---

## Step 5 — Generate report

```text
$REPORT_DIR/slo-review-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# SLO Review

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Window | <28d> |
| Target | <99.9%> |
| Services | <n> |
| Breaching | <n> |

## Summary
<verdict: 🟢 within budget / 🟡 at risk / 🔴 breaching>

## Attainment & budget
| Service | Attainment | Budget used |

## Burn rate
| Service | Fast (1h) | Slow (6h) | Action |

## Budget consumers
<top dimensions driving bad events>

## Recommended actions
1. Page/respond on fast-burn services; open tickets for slow burn.
2. Address the top budget consumers first.
3. Review whether the SLO target is realistic (too tight = alert fatigue).
```

---

## Safety rules

- Read-only: analyses the provided export only; never queries Prometheus or your services.
- Never invent data: if a dimension or window isn't present, say so.
- Treat the numbers as decision support, not truth — state the window, target, and multipliers used.
- Redact any sensitive labels that appear in the export (customer IDs, tokens).

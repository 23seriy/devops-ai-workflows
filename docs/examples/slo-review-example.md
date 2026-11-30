# SLO Review

> Example output from `/slo-review`. Services and numbers are fictional, computed from a sample SLI export (`timestamp,service,endpoint,good,total`).

| Field | Value |
|---|---|
| Generated | 2026-03-14 12:00:00 UTC |
| Window | 28d |
| Target | 99.9% |
| Services | 2 |
| Breaching | 1 |

## Summary

🔴 **`checkout-api` is breaching its 99.9% target.** Attainment is 98.50%, so the entire 28-day error budget is consumed (and more). The burn is slow rather than acute: the 6h burn rate is 15× budget while the 1h burn rate is currently 0×. `catalog-api` is healthy.

## Attainment & budget

| Service | Attainment | Target | Budget used |
|---|---|---|---|
| checkout-api | 98.5000% | 99.9% | **1500.0%** |
| catalog-api | 100.0000% | 99.9% | 0.0% |

## Burn rate

Multipliers per the Google SRE workbook (thresholds × budget).

| Service | Fast (1h) | Slow (6h) | Action |
|---|---|---|---|
| checkout-api | 0.00× | 15.00× | Slow burn > 6× → open ticket; investigate chronic errors |
| catalog-api | 0.00× | 0.00× | None |

## Budget consumers

Grouped by the `endpoint` dimension in the export:

| Service | Endpoint | Bad events |
|---|---|---|
| checkout-api | `/checkout` | 600 |
| catalog-api | `/catalog` | 0 |

The `/checkout` endpoint accounts for **all** of the bad events in this window.

## Recommended actions

1. Investigate `/checkout` errors — 600 failed requests over the window is the entire breach.
2. Confirm whether the 99.9% target is realistic for this endpoint (if the product expectation is lower, a 99.5% SLO may be more honest and reduce alert fatigue).
3. Add a fast-burn alert (1h > 14.4×) so a sudden spike pages immediately rather than only showing up in the slow burn.

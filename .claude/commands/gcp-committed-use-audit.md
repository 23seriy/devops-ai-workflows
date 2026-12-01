---
description: Audit GCP committed-use discount (CUD) coverage and cost allocation — under-covered services, expiring commitments, idle/zombie resources, and label coverage. Read-only, generates a markdown report.
argument-hint: "[PROJECT=...] [BILLING_ACCOUNT=...] [LOOKBACK_DAYS=30] [REQUIRED_LABELS=env,team,cost-center] [REPORT_DIR=...]"
category: multicloud
---

# /gcp-committed-use-audit — GCP CUD Coverage & Cost Hygiene

Find where committed-use discounts are leaving money on the table — and where you're over-committed. Analyses Billing export data for consumption by SKU/service, compares it against active commitments, flags near-expiry commitments, and highlights idle resources and missing labels. **Read-only.**

## Prerequisites

- `gcloud` CLI authenticated (`gcloud auth list` shows an active account) **and** `gcloud beta billing` access, or a BigQuery billing export for detailed SKU analysis.
- IAM: `billing.accounts.get*`, `compute.commitments.list`, `recommender.costInsights.*` (read).
- Optional: `bq` for the billing-export path, `jq`.

## Inputs

- **PROJECT** — project to audit for compute commitments. Default: current `gcloud config` project.
- **BILLING_ACCOUNT** — billing account ID for cost queries. Default: none (skip cost queries).
- **LOOKBACK_DAYS** — window for usage/cost. Default: `30`.
- **REQUIRED_LABELS** — labels that must be present for cost attribution. Default: `env,team,cost-center`.
- **REPORT_DIR** — report output directory. Default: `./gcp-committed-use-audit-reports`.

Confirm the project/billing account with the user **before running anything**.

---

## Step 1 — Verify identity and target

```bash
gcloud auth list --filter=status:ACTIVE --format='value(account)'
PROJECT=${PROJECT:-$(gcloud config get-value project 2>/dev/null)}
echo "project=$PROJECT billing=${BILLING_ACCOUNT:-unset}"
gcloud compute commitments list --project "$PROJECT" --regions - --format=json 2>/dev/null \
  || gcloud compute commitments list --project "$PROJECT" --format='table(name,region,status,plan,commitmentEndTimestamp)' 2>/dev/null \
  || echo "no commitments found or insufficient permission"
```

Stop if no active account.

---

## Step 2 — Active commitments and expiry

```bash
gcloud compute commitments list --project "$PROJECT" --format=json 2>/dev/null \
| jq -r '
  .[]
  | "\(.name)\t\(.region // "-")\t\(.plan)\t\(.status)\tends=\(.commitmentEndTimestamp // "-")"' 2>/dev/null
```

Flag:

- Commitments **expiring within 30 days** — decide renew/let-lapse now; a lapse resets to on-demand pricing.
- `status: EXPIRED` or `NOT_YET_ACTIVE` — paying for nothing / waiting.
- Commitments much larger than current usage (over-commitment) — track by comparing to Step 3 usage.
- Commitments in a region with no matching workloads.

---

## Step 3 — On-demand spend by service (coverage gap)

With `BILLING_ACCOUNT` and BigQuery export:

```bash
if [ -n "${BILLING_ACCOUNT:-}" ] && command -v bq >/dev/null 2>&1; then
  bq query --use_legacy_sql=false --format=prettyjson "
    SELECT service.description AS service,
           SUM(cost) AS on_demand_cost,
           SUM(IF(cost_type='regular', cost, 0)) AS regular_cost
    FROM \`${BQ_PROJECT}.${BQ_DATASET}.gcp_billing_export_v1_*\`
    WHERE _TABLE_SUFFIX BETWEEN FORMAT_DATE('%Y%m%d', DATE_SUB(CURRENT_DATE(), INTERVAL ${LOOKBACK_DAYS:-30} DAY))
                            AND FORMAT_DATE('%Y%m%d', CURRENT_DATE())
      AND billing_account_id='${BILLING_ACCOUNT}'
    GROUP BY service ORDER BY on_demand_cost DESC LIMIT 20" 2>/dev/null
else
  echo "Set BQ_PROJECT/BQ_DATASET and a BigQuery billing export, or use the Cloud Billing console for SKU-level cost."
fi
```

Flag services with large **regular (on-demand) cost** that are CUD-eligible (Compute Engine, GKE, Cloud SQL, Memorystore) — those are the candidates for a new commitment. Note CUD coverage is not per-service directly; use Recommender (Step 4) for the authoritative recommendation.

---

## Step 4 — Recommender cost insights (authoritative)

```bash
gcloud recommender insights list \
  --insight-type=google.billing.Accounts.CostInsight \
  --billing-account "${BILLING_ACCOUNT:-}" --location=global \
  --format=json 2>/dev/null \
| jq -r '.[] | "\(.name)\t\(.insightSubtype // "-")\t\(.description // "-")"' 2>/dev/null | head -20 || true

# Also: committed use discount recommendations, when available
gcloud recommender recommendations list \
  --recommender=google.compute.CommitmentRecommender \
  --project "$PROJECT" --location=- --format=json 2>/dev/null \
| jq -r '.[] | "\(.name)\t\(.description // "-")"' 2>/dev/null | head -20 || true
```

If Recommender is unavailable, say so and rely on Step 3 + Step 2 comparison (state the confidence is lower).

---

## Step 5 — Idle / zombie resources

```bash
echo "=== unattached disks ==="
gcloud compute disks list --project "$PROJECT" --filter='-users:*' \
  --format='table(name,zone,sizeGb,status)' 2>/dev/null | head -20

echo "=== static IPs not in use ==="
gcloud compute addresses list --project "$PROJECT" --filter='status=RESERVED' \
  --format='table(name,region,address,status)' 2>/dev/null | head -20

echo "=== stopped instances (still billed for disks) ==="
gcloud compute instances list --project "$PROJECT" --filter='status=TERMINATED' \
  --format='table(name,zone,machineType)' 2>/dev/null | head -20
```

Flag unattached PDs, reserved-but-unused external IPs, and long-terminated instances (disk cost only, but often forgotten).

---

## Step 6 — Label coverage (for allocation)

```bash
gcloud asset search-all-resources --scope="projects/$PROJECT" \
  --format=json 2>/dev/null \
| jq -r --arg labels "${REQUIRED_LABELS:-env,team,cost-center}" '
  ($labels | split(",")) as $req
  | .[]
  | .labels // {} as $l
  | select([$req[] | $l[.] // ""] | any(. == ""))
  | "\(.name)\tassettType" ' 2>/dev/null | head -30 \
  || echo "cloud asset inventory unavailable — skipping label check"
```

Flag resources missing any required label — cost reports will show them as untagged.

---

## Step 7 — Generate report

```text
$REPORT_DIR/gcp-committed-use-audit-<project>-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# GCP CUD & Cost Hygiene Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Project | <project> |
| Billing account | <id or "not set"> |
| Commitments | <n> |
| Expiring ≤30d | <n> |
| Untagged resources | <n> |

## Executive summary
<verdict: 🟢 well covered / 🟡 under/over-committed / 🔴 expiring + idle>

## Commitments
| Name | Region | Plan | Status | Expires | vs. usage |

## Coverage gaps
<services with large on-demand cost that are CUD-eligible + Recommender output>

## Idle resources
<disks, IPs, terminated instances>

## Label coverage
<resources missing required labels>

## Recommended actions
1. Renew/replace commitments expiring ≤30 days (based on current run-rate).
2. Buy CUDs for the top on-demand eligible services (per Recommender, if available).
3. Delete unattached disks and release unused IPs.
4. Apply required labels; add `default_labels` / org policy to sustain coverage.
```

---

## Safety rules

- Read-only: `list`/`describe` and BigQuery `SELECT` only. No commitment purchase, no resource deletion, no label writes.
- Never print billing account credentials or OAuth tokens.
- If Recommender or Billing export is unavailable, state the gap and lower confidence — do not estimate prices.
- Confirm project/billing account with the user before running.

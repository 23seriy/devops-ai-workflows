---
description: Compare AWS cost allocation tag coverage across accounts and services — untagged spend, conflicting values, missing activation, and drift vs a required tag policy. Read-only, generates a markdown report.
argument-hint: "[PROFILE=...] [REGION=...] [REQUIRED_TAGS=Environment,Team,CostCenter] [LOOKBACK_DAYS=30] [REPORT_DIR=...]"
category: aws
---

# /aws-open-cost-allocation — Cost Allocation Tag Coverage

Measure how much of an account's spend is attributable to tags. Names without a `Team`/`Environment`/`CostCenter` tag are invisible in cost reports and split bills; this workflow quantifies that gap per service, flags untagged resources, detects inconsistent tag values, and checks whether the required tags are activated as cost allocation tags. **Read-only.**

## Prerequisites

- `aws` CLI v2 configured (`aws sts get-caller-identity` succeeds).
- IAM permissions: `ce:GetCostAndUsage`, `ce:GetTags`, `ce:ListCostAllocationTags`, `ce:GetCostAllocationTagStatus` (Cost Explorer must be enabled), `tag:GetResources`.
- Optional: `jq` for readable output.

## Inputs

- **PROFILE** — AWS CLI profile. Default: current default profile.
- **REGION** — region for the tag APIs. Default: current default region.
- **REQUIRED_TAGS** — comma-separated tag keys that must be present. Default: `Environment,Team,CostCenter`.
- **LOOKBACK_DAYS** — Cost Explorer window. Default: `30`.
- **REPORT_DIR** — report output directory. Default: `./aws-open-cost-allocation-reports`.

Confirm identity, account, and the required tag policy with the user **before running anything**.

---

## Step 1 — Verify identity and Cost Explorer availability

```bash
aws sts get-caller-identity 2>/dev/null

ENDPOINT=$(date -u -d "-${LOOKBACK_DAYS:-30} days" +%Y-%m-%d 2>/dev/null \
  || date -u -v-"${LOOKBACK_DAYS:-30}"d +%Y-%m-%d)
aws ce get-cost-and-usage \
  --time-period Start="$ENDPOINT",End="$(date -u +%Y-%m-%d)" \
  --granularity MONTHLY --metrics UnblendedCost 2>&1 | head -5 \
  || echo "ERROR: Cost Explorer unavailable or not enabled"
```

Stop if Cost Explorer is disabled or the identity check fails.

---

## Step 2 — Are the required tags activated for cost allocation?

```bash
aws ce list-cost-allocation-tags --status Active --max-results 100 \
  --query 'CostAllocationTags[].TagKey' --output text 2>/dev/null
aws ce list-cost-allocation-tags --max-results 100 \
  --query 'CostAllocationTags[].[TagKey,Status,Type]' --output text 2>/dev/null
```

Flag:

- A required tag that is **not `Active`** — spend is not split by it in cost reports, regardless of how well resources are tagged.
- Tags of type `User` (activates slowly, backfill only from activation date) vs `AWSGenerated` (e.g. `aws:createdBy`).

---

## Step 3 — Untagged vs tagged spend per service

```bash
for tag in $(echo "$REQUIRED_TAGS" | tr ',' ' '); do
  echo "=== coverage for $tag ==="
  # Tagged spend
  aws ce get-cost-and-usage \
    --time-period Start="$ENDPOINT",End="$(date -u +%Y-%m-%d)" \
    --granularity MONTHLY --metrics UnblendedCost \
    --group-by Type=TAG,Key="$tag" 2>/dev/null \
    --query 'ResultsByTime[].Groups[].[Keys[0],Metrics.UnblendedCost.Amount]' --output text \
    | awk '$1=="NoTagKey"||$1=="<none>"{u+=$2;next}{t+=$2}END{printf "tagged=%.2f untagged=%.2f untagged_pct=%.1f%%\n", t, u, (t+u)>0?100*u/(t+u):0}'
done
```

Flag:

- Untagged share above ~10% of total spend for a required tag.
- Growth in the untagged share month over month (tagging regressed after a new service launch).

---

## Step 4 — Per-service untagged spend

```bash
aws ce get-cost-and-usage \
  --time-period Start="$ENDPOINT",End="$(date -u +%Y-%m-%d)" \
  --granularity MONTHLY --metrics UnblendedCost \
  --group-by Type=DIMENSION,Key=SERVICE Type=TAG,Key=Team 2>/dev/null \
  --query 'ResultsByTime[].Groups[].[Keys[0],Keys[1],Metrics.UnblendedCost.Amount]' --output text \
  | awk '$2=="NoTagKey"||$2=="<none>"{print $1, $3}' | sort -k2 -rn | head -20
```

Flag the top services by untagged cost — these are the cheapest places to add tags for the biggest reporting gain.

---

## Step 5 — Inconsistent tag values

```bash
aws resourcegroupstaggingapi get-tag-values --key Team --region "$REGION" \
  --query 'TagValues[]' --output text 2>/dev/null | tr '\t' '\n' | sort
aws resourcegroupstaggingapi get-tag-values --key Environment --region "$REGION" \
  --query 'TagValues[]' --output text 2>/dev/null | tr '\t' '\n' | sort
```

Flag variants that fragment reports: `prod` / `production` / `Prod` / `prd`, empty strings, `unknown`, `n/a`, and team names with spaces vs slugs. Recommend a canonical value set + AWS Tag Policies to enforce it.

---

## Step 6 — Untagged resource inventory (sampled)

```bash
# Resources missing a required tag (sampled; the tagging API paginates).
aws resourcegroupstaggingapi get-resources --region "$REGION" \
  --query 'ResourceTagMappingList[].[ResourceARN,Tags[].Key]' --output text 2>/dev/null \
  | awk -v req="$REQUIRED_TAGS" '
      BEGIN{n=split(req,r,",")}
      {arn=$1; have=$0; missing="";
       for(i=1;i<=n;i++) if(index(have, r[i])==0) missing=missing" "r[i];
       if(missing!="") print arn" missing:"missing}' \
  | head -30
```

Do not enumerate the whole account if it's large — sample and report the count, and say the list is sampled.

---

## Step 7 — Generate report

```text
$REPORT_DIR/aws-open-cost-allocation-<account>-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# Cost Allocation Tag Coverage Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Account | <account-id> |
| Window | <30 days> |
| Required tags | <list> |
| Untagged spend | <n>% |

## Executive summary
<verdict: 🟢 well tagged / 🟡 gaps / 🔴 mostly unattributable>

## Coverage per required tag
| Tag | Activated | Tagged $ | Untagged $ | Untagged % |

## Top services by untagged spend
| Service | Untagged $ | Suggested first fix |

## Tag value inconsistencies
| Tag | Variants found | Canonical value recommended |

## Recommended actions
1. Activate any missing required tag for cost allocation.
2. Tag the top-N untagged services (owner + ticket each).
3. Enforce a Tag Policy for canonical values.
4. Add `default_tags` in Terraform / provider defaults so new resources inherit tags.
```

---

## Safety rules

- Read-only: only `ce:Get*`, `ce:List*`, `tag:Get*` calls. No tag writes (`resourcegroupstaggingapi tag-resources`), no Tag Policy changes.
- Never print account billing details beyond aggregate cost figures already visible to the caller.
- If Cost Explorer is not enabled, report it as a prerequisite gap — do not estimate costs.
- Confirm the account and required-tag policy with the user before running.

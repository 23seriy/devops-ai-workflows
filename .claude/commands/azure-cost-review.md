---
description: Review Azure spend for waste and coverage — idle/oversized VMs, unattached disks, unused public IPs, reservation/savings-plan gaps, and untagged spend. Read-only, generates a markdown report.
argument-hint: "[SUBSCRIPTION=...] [LOOKBACK_DAYS=30] [REQUIRED_TAGS=env,team,cost-center] [REPORT_DIR=...]"
category: multicloud
---

# /azure-cost-review — Azure Cost Waste & Coverage Review

Find Azure waste and savings opportunities: idle or oversized VMs, unattached managed disks, unused public IPs and load balancers, on-demand spend that reservations or savings plans would cover, and spend that can't be attributed because resources are untagged. **Read-only.**

## Prerequisites

- `az` CLI logged in (`az account show` succeeds).
- Reader + Cost Management Reader on the subscription (`Microsoft.CostManagement/*/read`).
- Optional: `jq`; Azure Advisor is used for resize/right-size signals.

## Inputs

- **SUBSCRIPTION** — subscription ID or name. Default: current `az` subscription.
- **LOOKBACK_DAYS** — cost window. Default: `30`.
- **REQUIRED_TAGS** — tags required for cost attribution. Default: `env,team,cost-center`.
- **REPORT_DIR** — report output directory. Default: `./azure-cost-review-reports`.

Confirm the subscription (and tenant) with the user **before running anything**.

---

## Step 1 — Confirm context

```bash
az account show --query '{name:name,id:id,tenantId:tenantId}' -o json 2>/dev/null
SUB=${SUBSCRIPTION:-$(az account show --query id -o tsv 2>/dev/null)}
echo "subscription=$SUB"
```

Stop if not logged in or the subscription doesn't resolve.

---

## Step 2 — Spend by service and by tag

```bash
START=$(date -u -d "-${LOOKBACK_DAYS:-30} days" +%Y-%m-%d 2>/dev/null || date -u -v-"${LOOKBACK_DAYS:-30}"d +%Y-%m-%d)
END=$(date -u +%Y-%m-%d)

az costmanagement query --type ActualCost --scope "/subscriptions/$SUB" \
  --timeframe Custom --time-period from="$START" to="$END" \
  --dataset-grouping name=ServiceName type=Dimension \
  --query 'properties.rows' -o json 2>/dev/null | head -c 4000; echo

# Untagged spend: grouping by tag env (untagged shows as empty)
az costmanagement query --type ActualCost --scope "/subscriptions/$SUB" \
  --timeframe Custom --time-period from="$START" to="$END" \
  --dataset-grouping name=env type=TagKey \
  --query 'properties.rows' -o json 2>/dev/null | head -c 4000; echo
```

Flag top services and the size of the untagged bucket (empty tag value).

---

## Step 3 — Idle and oversized compute

```bash
echo "=== deallocated VMs (still billed for disks/IPs) ==="
az vm list -d --query "[?powerState=='VM deallocated' || powerState=='VM stopped'].{name:name,rg:resourceGroup,size:hardwareProfile.vmSize}" -o table 2>/dev/null | head -20

echo "=== Advisor: cost recommendations (right-size / shutdown) ==="
az advisor recommendation list --category Cost \
  --query "[].{impact:impact,problem:shortDescription.problem,solution:shortDescription.solution,resource:resourceMetadata.resourceId}" \
  -o table 2>/dev/null | head -30
```

Flag deallocated-but-retained VMs and Advisor right-size (under-utilized) recommendations.

---

## Step 4 — Unattached storage and unused network

```bash
echo "=== unattached managed disks ==="
az disk list --query "[?diskState=='Unattached'].{name:name,rg:resourceGroup,sizeGb:diskSizeGb,sku:sku.name}" -o table 2>/dev/null | head -20

echo "=== unused public IPs ==="
az network public-ip list --query "[?ipConfiguration==null].{name:name,rg:resourceGroup,alloc:publicIPAllocationMethod}" -o table 2>/dev/null | head -20

echo "=== idle load balancers (no backend pool members) ==="
az network lb list --query "[?backendAddressPools[0].loadBalancerBackendAddresses==null && backendAddressPools[0].backendIPConfigurations==null].{name:name,rg:resourceGroup}" -o table 2>/dev/null | head -20
```

Flag each category as recoverable spend.

---

## Step 5 — Reservation / savings-plan coverage

```bash
# Active reservations
az reservations reservation list --query "[].{name:name,sku:sku.name,quantity:quantity,state:provisioningState,expiry:expiryDateTime}" -o table 2>/dev/null | head -20

# Savings plan utilization (requires billing scope)
az consumption usage list --top 5 --query "[].{name:instanceName,cost:pretaxCost}" -o table 2>/dev/null | head
```

Flag:

- High on-demand VM/app-service spend with **no** matching reservation or savings plan — candidate for a 1-year or 3-year commitment.
- Reservations **expiring within 30–60 days**.
- Reservations with low utilization (scope mismatch or size change) — adjust scope/size rather than repurchase.

---

## Step 6 — Tag coverage

```bash
az resource list --query "[?tags.env==null || tags.team==null].{name:name,type:type,rg:resourceGroup}" -o table 2>/dev/null | head -30
```

Flag resources missing any required tag — those appear as untagged in cost reports. Recommend Azure Policy `require tag` initiatives to sustain coverage.

---

## Step 7 — Generate report

```text
$REPORT_DIR/azure-cost-review-<subscription-slug>-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# Azure Cost Review

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Subscription | <name / id> |
| Window | <30 days> |
| Top service | <name ($)> |
| Untagged spend | <$ / %> |

## Executive summary
<verdict: 🟢 efficient / 🟡 recoverable waste / 🔴 large on-demand + idle>

## Top spend
| Service | Cost |

## Waste
| Category | Resource | Est. monthly saving | Risk |

## Coverage
<reservations/savings plans: gaps and expiries>

## Tag coverage
<resources missing required tags>

## Recommended actions
1. Delete unattached disks / release unused IPs.
2. Right-size or deallocate idle VMs (fill: after owner confirmation).
3. Buy reservations/savings plans for steady on-demand workloads.
4. Enforce required tags via Azure Policy.
```

---

## Safety rules

- Read-only: `az ... list/show` and Cost Management queries only. No deletes, no resizes, no reservation purchases, no tag writes.
- Never print subscription secrets, service principal credentials, or customer IDs beyond the subscription identifier.
- Do not claim a resource is "unused" from a single signal — usage metrics can lag; mark as "verify before deletion".
- Confirm subscription and tenant with the user before running.

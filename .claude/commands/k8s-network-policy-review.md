---
description: Audit Kubernetes NetworkPolicies for default-deny coverage, over-broad ingress/egress rules, and unprotected namespaces/workloads. Read-only, generates a markdown report.
argument-hint: "[NAMESPACE=all] [CONTEXT=...] [REPORT_DIR=...]"
category: kubernetes
---

# /k8s-network-policy-review — NetworkPolicy Coverage & Risk Audit

Find the namespaces and workloads that have **no network isolation**, and the NetworkPolicies that are **too permissive** (allow-all ingress/egress, wide `0.0.0.0/0`, open pod selectors). NetworkPolicy is opt-in per namespace; this workflow shows where "zero trust" is claimed vs. actually enforced. **Read-only** — only `get`/`describe`/`list`.

## Prerequisites

- `kubectl` with `get`/`list` on `networkpolicies.networking.k8s.io`, `pods`, `namespaces`, `services`.
- `jq`.
- Note: NetworkPolicy support depends on the CNI (Calico, Cilium, etc.). If the cluster's CNI ignores NetworkPolicy, policies exist but do nothing — this workflow checks for the CNI when possible and flags it.

## Inputs

- **NAMESPACE** — namespace to review, or `all`. Default: `all`.
- **CONTEXT** — kubectl context. Default: current context (verify it first).
- **REPORT_DIR** — report output directory. Default: `./k8s-network-policy-review-reports`.

---

## Step 1 — Confirm context and CNI awareness

```bash
kubectl config current-context
echo "=== CNI (heuristic) ==="
kubectl get pods -n kube-system -o name 2>/dev/null | grep -iE 'calico|cilium|weave|antrea|kube-router' || echo "CNI not detected — verify NetworkPolicy enforcement manually"
```

If no policy-capable CNI is present, say so prominently: **NetworkPolicies may be unenforced**.

---

## Step 2 — Default-deny coverage per namespace

A namespace is "isolated" only if it has a NetworkPolicy that selects all pods (`podSelector: {}`) with an empty `ingress: []` and/or `egress: []` (deny-all baseline).

```bash
kubectl get networkpolicy -A -o json 2>/dev/null \
| jq -r '
  .items
  | group_by(.metadata.namespace)
  | map({
      ns: .[0].metadata.namespace,
      count: length,
      deny_ingress: any(.[]; (.spec.podSelector|length==0) and (.spec.ingress == [] or .spec.ingress == null)),
      deny_egress:  any(.[]; (.spec.podSelector|length==0) and (.spec.egress  == [] or .spec.egress  == null))
    })
  | .[] | "\(.ns)\tpolicies=\(.count)\tdenyIngress=\(.deny_ingress)\tdenyEgress=\(.deny_egress)"'
```

Flag namespaces with **zero policies** and namespaces that have policies but **no default-deny**. Also list namespaces with pods that have policies-none-at-all:

```bash
comm -23 \
  <(kubectl get ns -o name | sed 's#namespace/##' | sort) \
  <(kubectl get networkpolicy -A -o jsonpath='{range .items[*]}{.metadata.namespace}{"\n"}{end}' | sort -u)
```

---

## Step 3 — Over-broad ingress rules

```bash
kubectl get networkpolicy -A -o json 2>/dev/null \
| jq -r '
  .items[] as $p
  | ($p.spec.ingress // [])[]
  | select((.from // []) | length == 0)                     # empty from => allow from anywhere
      or any(.from[]?; .ipBlock.cidr == "0.0.0.0/0")
      or any(.from[]?; .namespaceSelector == {} and .podSelector == {})
  | "\($p.metadata.namespace)/\($p.metadata.name): allow-from-anywhere"'
```

Flag:

- Ingress rule with **no `from`** → allows all sources (a common mistake that makes the policy a no-op).
- `ipBlock` with `0.0.0.0/0` (or `::/0`) and no `except`.
- `namespaceSelector: {}` combined with `podSelector: {}` (allow from every namespace).
- Empty `ports: []` with a wide `from` (all ports open).

---

## Step 4 — Over-broad egress rules

```bash
kubectl get networkpolicy -A -o json 2>/dev/null \
| jq -r '
  .items[] as $p
  | ($p.spec.egress // [])[]
  | select((.to // []) | length == 0
           or any(.to[]?; .ipBlock.cidr == "0.0.0.0/0")
           or any(.to[]?; .namespaceSelector == {} and .podSelector == {}))
  | "\($p.metadata.namespace)/\($p.metadata.name): allow-egress-anywhere"'
```

Flag especially:

- **Egress to `0.0.0.0/0`** without exceptions — allows data exfiltration and C2. Suggest restricting to known CIDRs (e.g. via a `except` list) or a DNS/proxy path.
- Egress allow-all with no port restriction.

---

## Step 5 — Workloads exposed despite policies

```bash
# Services of type LoadBalancer / NodePort with no matching policy for their pods
kubectl get svc -A -o json 2>/dev/null \
| jq -r '.items[] | select(.spec.type=="LoadBalancer" or .spec.type=="NodePort") | "\(.metadata.namespace)/\(.metadata.name) type=\(.spec.type)"' | head -50
```

For each internet-exposed service, check that a NetworkPolicy selects its pods with a restricted ingress. Flag exposed services whose pods are covered by no policy.

---

## Step 6 — Policy inventory summary

```bash
kubectl get networkpolicy -A 2>/dev/null
kubectl get networkpolicy -A -o json 2>/dev/null | jq '[.items[] | .spec.policyTypes[]?] | group_by(.) | map({(.[0]): length}) | add'
```

Report total policies, namespaces covered, and the Ingress/Egress split.

---

## Step 7 — Generate report

```text
$REPORT_DIR/k8s-network-policy-review-<context>-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# NetworkPolicy Review Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Context | <context> |
| CNI | <calico/cilium/unknown> |
| Namespaces | <n> |
| With policies | <n> |
| Default-deny | <n> |

## Executive summary
<verdict: 🟢 isolated / 🟡 partial / 🔴 wide open>

## Coverage
| Namespace | Policies | Default-deny ingress | Default-deny egress | Exposed services |

## Over-broad rules
### Ingress
### Egress

## Recommended actions
1. Add a default-deny ingress+egress policy per namespace (baseline).
2. Replace allow-all rules with explicit selectors/CIDRs.
3. Fix internet-exposed services missing policy coverage.
4. Verify the CNI enforces NetworkPolicy (no CNI support = policies are inert).
```

---

## Safety rules

- Every command is **read-only** (`get`/`describe`/`list`). Never create, patch, or delete NetworkPolicies.
- Confirm the cluster context before running anything.
- Do not attempt to test enforcement by sending traffic.
- Never print Secret/ConfigMap contents; only policy metadata and rules.

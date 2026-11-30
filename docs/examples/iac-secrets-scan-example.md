# IaC Secrets Scan Report

> Example output from `/iac-secrets-scan`. All findings are fictional; values are masked exactly as the workflow reports them.

| Field | Value |
|---|---|
| Generated | 2026-03-14 15:22:40 UTC |
| Path | `./infra` |
| Files scanned | 128 |
| Scanner | gitleaks (+ regex supplement) |
| Findings | 3 (critical 2) |

## Executive summary

🔴 **Confirmed secrets in committed IaC.** Two findings are in files that are applied as-is (a Terraform `.tfvars` and a Kubernetes `Secret` manifest), which means the values are already in state/cluster and should be treated as compromised.

## Findings

| Severity | Rule | File:Line | Masked preview | Suggested fix |
|---|---|---|---|---|
| 🔴 Critical | generic_assign | `env/prod.tfvars:12` | `db_pa…` | Rotate DB password; move to Secrets Manager; reference via data source |
| 🔴 Critical | generic_assign | `manifests/api-secret.yaml:8` | `sk_li…` | Rotate API key; use External Secrets / Sealed Secrets |
| 🟡 Warning | github_token | `.github/workflows/deploy.yml:41` | `ghp_…` | Move to repository secret; reference `${{ secrets.X }}` |

## Recommended remediation

- **Rotate first.** Assume all three values are compromised — the `.tfvars` and the `Secret` manifest are in git history.
- **Move secrets out of code:** AWS Secrets Manager or SSM for Terraform; External Secrets, SOPS, or Sealed Secrets for the manifest.
- **Prevent recurrence:** add a `gitleaks` pre-commit hook and a CI gate (`.github/workflows/ci.yml`) that runs this scan on every PR.
- **History:** if these were pushed to a shared remote, plan a history rewrite (e.g. `git filter-repo`) coordinated with the team.

## Recommended actions

1. Rotate the DB password and API key now.
2. Replace the three hardcoded values with references to a secret store.
3. Add the pre-commit hook + CI gate so the next one is blocked at review time.

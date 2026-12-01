---
description: Scan infrastructure-as-code for hardcoded secrets — Terraform, Helm, K8s manifests, CI configs, and .env files — with redaction and remediation guidance. Read-only, generates a markdown report.
argument-hint: "PATH=<dir> [INCLUDE=*.tf,*.yaml,...] [EXCLUDE=...] [ENTROPY=yes|no] [REPORT_DIR=...]"
category: iac
---

# /iac-secrets-scan — Infrastructure-as-Code Secret Sweep

Find hardcoded secrets in infrastructure definitions before they reach a repo or a cluster: Terraform variables/state, Helm values, Kubernetes manifests, cloud-init, CI configs, and `.env` files. Uses `gitleaks`/`trufflehog` when available, with a built-in regex pass as a fallback. **Read-only** — files are read, never modified, and any match is **redacted** in the report.

## Prerequisites

- A directory of IaC files to scan.
- Optional: `gitleaks` (preferred — has IaC-aware rules), `trufflehog`, `git` for history scanning.
- No network access is required.

## Inputs

- **PATH** *(required)* — directory (or file) to scan.
- **INCLUDE** — comma-separated globs to scan. Default: `*.tf,*.tfvars,*.yaml,*.yml,*.json,*.env,*.sh,*.tpl`.
- **EXCLUDE** — comma-separated globs to skip (e.g. `.terraform,node_modules,*.lock`). Default: `.terraform,node_modules,.git,vendor,dist`.
- **ENTROPY** — `yes` runs high-entropy string detection (more false positives). Default: `no`.
- **REPORT_DIR** — report output directory. Default: `./iac-secrets-scan-reports`.

Confirm the path with the user before scanning. **Never print a full secret value** — the report shows a masked preview only.

---

## Step 1 — Enumerate target files

```bash
EXCLUDES=$(printf -- '--exclude-dir=%s ' $(echo "${EXCLUDE:-.terraform,node_modules,.git,vendor,dist}" | tr ',' ' '))
find "$PATH" -type f \( -name '*.tf' -o -name '*.tfvars' -o -name '*.yaml' -o -name '*.yml' \
  -o -name '*.json' -o -name '*.env' -o -name '*.sh' -o -name '*.tpl' \) \
  $EXCLUDES 2>/dev/null | sort | head -1000
```

Report the file count and scope before scanning.

---

## Step 2 — Scanner pass (preferred)

```bash
if command -v gitleaks >/dev/null 2>&1; then
  echo "== gitleaks (no-git, redacted) =="
  gitleaks detect --source "$PATH" --no-git --redact -f json -r /tmp/gitleaks.$$.json >/dev/null 2>&1 || true
  python3 -c 'import json,sys
try: d=json.load(open(sys.argv[1]))
except Exception: d=[]
for f in d: print(f.get("RuleID"), f.get("File"), f.get("StartLine"))' /tmp/gitleaks.$$.json 2>/dev/null | head -100
  rm -f /tmp/gitleaks.$$.json
elif command -v trufflehog >/dev/null 2>&1; then
  trufflehog filesystem "$PATH" --no-verification --json 2>/dev/null \
    | python3 -c 'import sys,json
for line in sys.stdin:
    try: e=json.loads(line)
    except: continue
    print(e.get("DetectorName"), e.get("SourceMetadata",{}).get("Data",{}).get("Filesystem",{}).get("file"))' 2>/dev/null | sort -u | head -100
else
  echo "No gitleaks/trufflehog — using regex fallback (Step 3)"
fi
```

`--redact` / `--no-verification` keep the output to rule + location — never values.

---

## Step 3 — Regex fallback / supplement

Detect common high-risk patterns. Report **rule, file, line, and a masked preview** (first 4 chars + `…`), never the full value.

```bash
PATTERNS=(
  'private_key:-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----'
  'aws_access_key:AKIA[0-9A-Z]{16}'
  'aws_secret:(aws_secret_access_key|SecretAccessKey)["'"'"']?\s*[:=]\s*["'"'"']?[A-Za-z0-9/+=]{40}'
  'github_token:gh[pousr]_[A-Za-z0-9]{36,}'
  'slack_token:xox[baprs]-[A-Za-z0-9-]{10,}'
  'generic_assign:(password|passwd|secret|token|api[_-]?key)["'"'"']?\s*[:=]\s*["'"'"'][^"'"'"' ]{8,}'
  'tf_var:(variable\s+"[^"]*(password|secret|token|key)[^"]*"\s*\{[^}]*default\s*=\s*")[^"]+'
)
for entry in "${PATTERNS[@]}"; do
  rule=${entry%%:*}; re=${entry#*:}
  grep -rniE "$re" "$PATH" $EXCLUDES 2>/dev/null \
    | grep -vE '(example|placeholder|changeme|xxxx|your[_-]|<.*>|\$\{)' \
    | while IFS=: read -r file line _rest; do
        echo "$rule $file:$line"
      done
done | sort -u | head -100
```

Flag as **critical** when the match is in a committed `.tfvars`, `values.yaml`, or K8s `Secret` manifest (these are frequently applied as-is and leak into state/cluster).

---

## Step 4 — Classify by IaC risk

Group findings by where they live:

- **Terraform `.tfvars` / `.tf` defaults** — secrets in variable defaults end up in state; critical.
- **Helm `values.yaml` / templates** — applied to the cluster; critical.
- **K8s `Secret` manifests** (esp. `stringData:`, base64 `data:`) — plaintext in git; critical (recommend External Secrets / SOPS / Sealed Secrets).
- **CI configs** (`.github/workflows`, `.gitlab-ci.yml`, `Jenkinsfile`) — secrets should come from the CI secret store.
- **`.env*` files** — ensure they're gitignored; flag if tracked.
- **`cloud-init` / user-data / scripts** — often embedded in instance metadata; high.

---

## Step 5 — Generate report

Compile all findings into a timestamped Markdown report:

```text
$REPORT_DIR/iac-secrets-scan-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# IaC Secrets Scan Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Path | <path> |
| Files scanned | <n> |
| Scanner | gitleaks / trufflehog / regex |
| Findings | <n> (critical <n>) |

## Executive summary
<verdict: 🟢 clean / 🟡 possible secrets / 🔴 confirmed secrets>

## Findings
| Severity | Rule | File:Line | Masked preview | Suggested fix |
|---|---|---|---|---|

## Recommended remediation (per finding)
- **Rotate** the credential first — assume it's compromised if it was ever committed.
- Move it to a secret store (Vault, AWS Secrets Manager, SOPS/Sealed Secrets for GitOps).
- Add a pre-commit hook (gitleaks) and a CI gate.
- If in git history, plan a history rewrite coordinated with the team.

## Recommended actions
<prioritized>
```

---

## Safety rules

- **Never** print a full secret value — only rule, location, and a short masked preview.
- Never modify, stage, or commit files; this is a read pass.
- Do not scan outside `PATH`; do not follow symlinks out of the tree.
- Scanning git history is opt-in — say the cost (slow on large repos) and default to working-tree only.
- Do not attempt to validate (use) a discovered credential against a live service.

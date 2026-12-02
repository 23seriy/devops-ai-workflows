---
description: Security and reliability review of GitHub Actions workflow files — untrusted input injection, excessive permissions, unpinned actions, pull_request_target risks, secret handling, and cache poisoning. Read-only static analysis.
argument-hint: "WORKFLOW_PATH=<file|glob|dir> (required) [REPO_ROOT=...] [DEEP=yes|no] [LEARNING=yes|no] [REPORT_DIR=...]"
category: cicd
---

# /github-actions-review — GitHub Actions Security & Reliability Review

Static analysis of GitHub Actions workflow files (`.github/workflows/*.yml`) for security and reliability problems before they happen. Focuses on the classes of issue that cause real supply-chain incidents: expression injection, over-broad tokens, mutable action refs, `pull_request_target` footguns, secret exposure, and cache poisoning. **Read-only** — no workflows are modified or run.

## How to run a good review

- **Missing input:** if `WORKFLOW_PATH` was not given, discover the files, list them, and **ask before writing the report** (a slash command often arrives with no arguments).
- **Verify, don't assume.** A grep hit is a lead, not a finding. Open the file and confirm the surrounding job, `if:`, and block before reporting; cite `file:line`.
- **Check whether the pipeline can actually fail.** Separate "unsafe" (injection, unpinned refs) from "can't gate" (jobs ending in `|| true`, lint with `-d relaxed`, steps the ruleset does not require). A green run with no enforced required check is advisory — say so.
- **No workflows at all?** Say so, then review what *is* there (Dependabot config, CI-less build scripts, base images) rather than returning "nothing to do".
- **Stay read-only.** End with a hardening checklist; offer to open a PR only when the user asks.

## Prerequisites

- One or more workflow files (or a directory containing them) to review. If omitted, the files are discovered and confirmed with the user first.
- Optional: `actionlint` for structural validation.
- Optional: `gh` CLI — resolves action SHAs to tags **and** reads run history / ruleset required checks (strongly recommended; without it the "does it gate?" step is guesswork).
- Optional: `yq` for structured YAML queries.

## Inputs

### Step 0 — Resolve inputs before doing any work

**This is a hard gate.** If the invocation has no arguments (bare `/github-actions-review`), or any required input is missing, **stop before Step 1** and ask — preferring the runtime's question tool over plain text:

- **Claude Code / Copilot SDK:** call `AskUserQuestion` (Claude Code) or `ask_user` (Copilot SDK) in a single call, with one field per input: `WORKFLOW_PATH` (required; put the detected path first), `DEEP` (`no`/`yes`), `LEARNING` (`no`/`yes`). This blocks until answered, so the gate cannot be skipped.
- **Other / no such tool:** ask in one short text block (below) and wait. Do **not** proceed on a guess.

Use the detected file only as a *pre-filled default* in the question — detection happens at Step 1, so at this point read **at most** a directory listing of `.github/workflows/` to populate the option; do not read files, grep, or analyse.

> Run `/github-actions-review` with:
>
> - **WORKFLOW_PATH** (required) — the workflow file/dir to review. Detected: `.github/workflows/validate.yml` *(suggest; still confirm)*.
> - **REPO_ROOT** (optional) — default: nearest `.git` ancestor.
> - **DEEP** (optional) — `yes` to also review local/composite actions. Default: `no`.
> - **LEARNING** (optional) — `yes` to add the docs-linked Learning path. Default: `no`.
> - **REPORT_DIR** (optional) — default: `./github-actions-review-reports`.

After the answer:

- If `WORKFLOW_PATH` was passed **or confirmed**, echo the resolved inputs back in one line and proceed without asking again.
- If the repo has no workflow files at all, say so and ask whether to review what *is* there (Dependabot config, Dockerfiles, build scripts) instead of returning "nothing to do".

| Input | Required | Default |
| --- | --- | --- |
| `WORKFLOW_PATH` | ✅ | — (must be asked) |
| `REPO_ROOT` | — | nearest `.git` ancestor |
| `DEEP` | — | `no` |
| `LEARNING` | — | `no` |
| `REPORT_DIR` | — | `./github-actions-review-reports` |

`WORKFLOW_PATH` accepts a file, glob, or directory (searched recursively for `*.yml` / `*.yaml`). `DEEP=yes` also reviews referenced composite/local actions and reusable workflows.

---

## Step 1 — Discover workflow files

```bash
if [ -d "$WORKFLOW_PATH" ]; then
  find "$WORKFLOW_PATH" -type f \( -name '*.yml' -o -name '*.yaml' \) \
    -not -path '*/.git/*' -not -path '*/node_modules/*' | sort
elif [ -f "$WORKFLOW_PATH" ]; then
  echo "$WORKFLOW_PATH"
else
  # shellcheck disable=SC2086  # glob is intentional
  ls $WORKFLOW_PATH 2>/dev/null
fi
```

Report the list of files reviewed up front. If none are found, stop and report.

---

## Step 2 — Structural validation

```bash
if command -v actionlint >/dev/null 2>&1; then
  actionlint -oneline $FILES || true
else
  echo "actionlint not installed — skipping structural checks (install: https://github.com/rhysd/actionlint)"
fi
```

If `actionlint` is missing, still do the static checks below — they cover the security-relevant classes.

---

## Step 2b — Does the pipeline actually gate?

A workflow can be green and still enforce nothing. This is the finding maintainers most often miss, so check it explicitly before the security passes:

```bash
grep -nE '\|\|[[:space:]]*(true|:)|continue-on-error:[[:space:]]*true|-d[[:space:]]+relaxed|--no-fail' $FILES 2>/dev/null
grep -nE 'curl[^|]*\|[[:space:]]*(tar|bash|sh)\b' $FILES 2>/dev/null
```

Flag:

- A lint/test step that swallows failure (`|| true`, `continue-on-error: true`, `--no-fail`, a tool download with `curl … | tar` and no checksum).
- Jobs that are not in the ruleset's `required_status_checks` — even a working job is **advisory** until required. Call this out and, if `gh` is available, read the ruleset to confirm.
- A job that installs the tool it is meant to run but is allowed to fail on the install (so a broken toolchain reads as "pass").
- Suggest the fix as a checklist item (make it fail; add the check to the ruleset), not an auto-edit.

---

## Step 3 — Permission scope

```bash
grep -nE '^(permissions|  permissions):' -A6 $FILES 2>/dev/null
grep -nE 'permissions: *write-all' $FILES 2>/dev/null
grep -nE '^[^#]*\bpermissions:' -A0 $FILES 2>/dev/null | head -40
```

Flag:

- No `permissions:` block at all (workflow inherits the repo/org default, often `write-all`).
- `permissions: write-all` — should be scoped per job.
- `contents: write` / `packages: write` / `id-token: write` on jobs that only read.
- `pull_request_target` with `id-token: write` or write `contents` (combines untrusted trigger with privileged token — see Step 5).
- Renovate/Release jobs that only *need* `contents: write` to push a tag — check they are not also granted `packages`/`id-token`.

> Indentation matters less than job ownership: attribute a `permissions:` entry to the job whose `jobs.<id>:` block it sits under, not just the nearest match.

---

## Step 4 — Action pinning and trust

```bash
# Any `uses:` that is not pinned to a 40-char SHA (tags, branches, majors).
grep -nE 'uses: *[^#]*@v[0-9]+\b' $FILES 2>/dev/null | grep -v '@[0-9a-f]\{40\}'
grep -nE 'uses: *[^#]*@(main|master|latest)\b' $FILES 2>/dev/null
grep -nE 'uses: *docker://' $FILES 2>/dev/null
```

Flag:

- `uses:` referencing a tag or major version (`@v4`, `@main`, `@v3.5.0`) instead of a full 40-character commit SHA — mutable refs are a classic supply-chain risk. Report the **count** alongside the list (a repo with 12 such pins reads very differently from one with 12 SHAs).
- `uses: docker://...` images without a sha256 digest.
- Third-party actions not owned by a verified publisher org (`actions/*`, `github/*`, `docker/*`, or a known vendor) — flag for review.
- Local `uses: ./.github/...` actions — verify the action's own `action.yml` (DEEP).

---

## Step 5 — Event trigger and injection risks

```bash
grep -nE '^on:' -A12 $FILES 2>/dev/null
grep -nE 'pull_request_target' $FILES 2>/dev/null
grep -nE 'workflow_run' $FILES 2>/dev/null
```

Flag:

- **`pull_request_target`** combined with `actions/checkout` of the PR's head ref (`ref: ${{ github.event.pull_request.head.sha }}` or `head.ref`) — gives untrusted PR code access to write tokens and secrets. This is the #1 GitHub Actions RCE pattern.
- `workflow_run` without verifying `github.event.workflow_run.head_repository.full_name == github.repository`.
- `issue_comment` / `discussion_comment` triggers running untrusted comment text.
- Missing `if: github.event.pull_request.head.repo.full_name == github.repository` guard on fork-prone workflows.

---

## Step 6 — Expression injection (script injection)

```bash
grep -nE '\$\{\{[^}]*github\.event\.(issue|pull_request|comment|review|head_commit)\.' $FILES 2>/dev/null
grep -nE '\$\{\{[^}]*github\.(head_ref|ref_name)' $FILES 2>/dev/null
grep -nE '^\s*(run|script):' -A3 $FILES 2>/dev/null | grep -E '\$\{\{'
```

Flag:

- Untrusted GitHub context values (`github.event.*.title`, `body`, `head_ref`, `comment.body`, branch names) interpolated directly into `run:` / `script:` blocks — attacker-controlled strings execute as shell (or JS in `actions/github-script`).
- Recommend passing through an `env:` var (`env: { TITLE: ${{ github.event.issue.title }} }` then `"$TITLE"`) instead of inline interpolation.
- `github.event.pull_request.head.ref` used in a checkout `ref:` without a commit SHA — branch names can contain shell-special characters.

---

## Step 7 — Secret handling

```bash
grep -nE 'secrets\.[A-Za-z0-9_]+' $FILES 2>/dev/null
grep -nE 'secrets\.(GITHUB_TOKEN|ACTIONS_TOKEN)' $FILES 2>/dev/null
grep -nE 'echo .*secrets\.|>>? *\$GITHUB_(OUTPUT|ENV)' $FILES 2>/dev/null
grep -nE '^\s*env:' -A20 $FILES 2>/dev/null | grep -iE 'secret|token|key|pass'
```

Flag:

- `secrets.*` passed into `run:` via `env:` without `set +x` where echo/`set -x` could leak them.
- Secrets written to `$GITHUB_ENV` / `$GITHUB_OUTPUT` (persisted into subsequent steps and visible in logs if logged).
- Secrets referenced from `pull_request_target` workflows (available to untrusted code).
- `GITHUB_TOKEN` used where a scoped app token is required (e.g. `pull_request` from forks with write needed).
- Secret names that suggest static cloud credentials instead of OIDC federation (`AWS_ACCESS_KEY_ID` vs `id-token: write` + `role-to-assume`).
- Never print secret values — report only the expression/name.

---

## Step 8 — Cache and artifact risks

```bash
grep -nE 'actions/cache' -A6 $FILES 2>/dev/null
grep -nE 'actions/upload-artifact|actions/download-artifact' -A4 $FILES 2>/dev/null
grep -nE 'actions/checkout' -A6 $FILES 2>/dev/null | grep -iE 'persist-credentials|submodules|token'
```

Flag:

- `actions/cache` keyed on a value derived from untrusted input (PR title, issue body) without isolation — cache poisoning between trusted/untrusted runs.
- `actions/checkout` on `pull_request_target` with `persist-credentials: true` (default) — token retained in the workspace for PR code.
- `actions/download-artifact` from a `workflow_run` that consumes artifacts from a fork without verifying provenance.
- Artifacts uploaded from untrusted runs and later executed by a privileged workflow.

---

## Step 9 — DEEP: referenced local/composite actions

Only when `DEEP=yes`:

```bash
grep -nE 'uses: *\./' $FILES 2>/dev/null
for a in $(grep -hoE 'uses: *\./[^ ]+' $FILES 2>/dev/null | awk '{print $2}' | sort -u); do
  f="$(git rev-parse --show-toplevel 2>/dev/null)/${a#./}/action.yml"
  [ -f "$f" ] && echo "--- $f" && cat "$f"
done
```

Apply Steps 5–8 to the composite action's `run:` steps too — a composite action can reintroduce injection that the workflow file itself avoids.

---

## Step 10 — Generate report

Compile all findings into a timestamped Markdown report:

```text
$REPORT_DIR/github-actions-review-<YYYYMMDD-HHMMSS>.md
```

### Report structure

```markdown
# GitHub Actions Review Report

| Field | Value |
|---|---|
| Generated | <timestamp> |
| Files reviewed | <n> |
| Highest severity | 🔴 / 🟡 / 🟢 |

## Summary
<1-2 sentence overall assessment>

## Enforcement
<Which checks actually gate merges, and which jobs can never fail. Link the
latest run + the ruleset's required checks. This section is what tells the
reader whether a green badge means anything.>

## Findings

Each finding cites `file:line` and states **why** it is that severity.

### 🔴 Critical
<`pull_request_target` + checkout head, expression injection in run, secrets in untrusted contexts>

### 🟡 Warning
<unpinned actions, broad permissions, missing permissions block, cache poisoning, checks that cannot fail>

### 🔵 Info
<actionlint suggestions, minor hardening>

## File-by-file breakdown
<per-workflow analysis with line references>

## Hardening checklist
<ordered list of concrete edits to apply, highest impact first>
```

---

## Learning path

This workflow is also a teaching tool. When there are no critical findings:

- name the **one or two habits** that would have prevented the 🟡 warnings (e.g. "pin to SHA with `pinact`/Renovate", "run `actionlint` in pre-commit");
- link the relevant GitHub docs section rather than paraphrasing it;
- finish with the single highest-leverage next change, not a wall of nits.

---

## Safety rules

- This workflow is **entirely read-only**. No workflow file is modified, no action is run, no cache/artifact is touched.
- Never print secret values or environment values — report only expression text and secret names.
- Never suggest auto-editing files; provide a hardening checklist for the maintainer to apply.
- Do not attempt to resolve network-hosted action SHAs unless `gh` is available and the user asked for it.
- If a file cannot be parsed, report it and continue with the remaining files.

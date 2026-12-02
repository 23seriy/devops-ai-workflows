#!/usr/bin/env bats
# Tests for scripts/validate-repo.sh
# Run: bats scripts/tests/validate-repo.bats   (or: ./scripts/test-validate.sh)

setup() {
  REPO_ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
  FIXTURE=$(mktemp -d)
  mkdir -p "$FIXTURE/.claude/commands" "$FIXTURE/.claude/agents" "$FIXTURE/scripts"
  # Minimal files the validator expects.
  printf '{}' > "$FIXTURE/.claude/settings.json"
  printf '# readme\n\n## Available workflows\n\n### Kubernetes\n\n| Workflow |\n| --- |\n| [good](./.claude/commands/%s.md) |\n' "good" > "$FIXTURE/README.md"
}

teardown() {
  rm -rf "$FIXTURE"
}

write_workflow() {
  local name=$1 body=$2 cat=${3:-kubernetes}
  cat > "$FIXTURE/.claude/commands/$name.md" <<EOF
---
description: test workflow
argument-hint: "X=..."
category: $cat
---

# /$name

## Prerequisites

- none

$body

## Safety rules

- read-only
EOF
}

run_validator() {
  cd "$FIXTURE" || exit 1
  run "$REPO_ROOT/scripts/validate-repo.sh"
}

@test "passes for a well-formed workflow with a report and no mutations" {
  write_workflow good '## Step 1

```bash
kubectl get pods -n bar
```

## Step 2 — report

Write `./good-reports/x.md`.'
  run_validator
  [ "$status" -eq 0 ]
}

@test "fails when a workflow is not registered in the README" {
  write_workflow good 'Write `./good-reports/x.md`.'
  write_workflow orphan 'Write `./orphan-reports/x.md`.'
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"not listed in README table: /orphan"* ]]
}

@test "fails when a workflow has no report/artifact path" {
  write_workflow good '## Step 1

```bash
kubectl get pods
```'
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not describe a report"* ]]
}

@test "fails on an ungated mutating command in a code fence" {
  write_workflow good '## Step 1

```bash
kubectl delete pod foo -n bar
```

Write `./good-reports/x.md`.'
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Ungated mutating command"* ]]
}

@test "passes when the mutating command is gated by DEEP=yes" {
  write_workflow good '## Step 1 — apply (DEEP=yes)

```bash
APPLY=yes
kubectl apply -f manifest.yaml
```

Write `./good-reports/x.md`.'
  run_validator
  [ "$status" -eq 0 ]
}

@test "ignores mutating commands mentioned only in prose" {
  write_workflow good '## Safety

Never run `helm upgrade` or `kubectl delete` from this workflow.

Write `./good-reports/x.md`.'
  run_validator
  [ "$status" -eq 0 ]
}

@test "fails on an odd number of code fences" {
  write_workflow good '## Step 1

```bash
echo hi
```

Write `./good-reports/x.md`.'
  printf '\n```bash\nunclosed\n' >> "$FIXTURE/.claude/commands/good.md"
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Odd number of code fences"* ]]
}

@test "fails when frontmatter is missing argument-hint" {
  cat > "$FIXTURE/.claude/commands/good.md" <<'EOF'
---
description: no hint
---

Write `./good-reports/x.md`.
EOF
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Missing 'argument-hint:'"* ]]
}

@test "fails when a release tag has no CHANGELOG section" {
  write_workflow good 'Write `./good-reports/x.md`.'
  ( cd "$FIXTURE" && git init -q && git add -A \
    && git -c user.email=t@t -c user.name=t commit -qm init \
    && git tag v9.9.9 ) >/dev/null 2>&1
  printf '## [Unreleased]\n\n- x\n' > "$FIXTURE/CHANGELOG.md"
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Tag v9.9.9 has no"* ]]
}

@test "passes when every release tag has a CHANGELOG section" {
  write_workflow good 'Write `./good-reports/x.md`.'
  printf '## [Unreleased]\n\n- x\n\n## [9.9.9] — 2026-01-01\n\n- y\n' > "$FIXTURE/CHANGELOG.md"
  ( cd "$FIXTURE" && git init -q && git add -A \
    && git -c user.email=t@t -c user.name=t commit -qm init \
    && git tag v9.9.9 ) >/dev/null 2>&1
  run_validator
  [ "$status" -eq 0 ]
}

@test "fails on a duplicate subheading within one CHANGELOG version" {
  write_workflow good 'Write `./good-reports/x.md`.'
  printf '## [Unreleased]\n\n### Added\n\n- a\n\n### Added\n\n- b\n' > "$FIXTURE/CHANGELOG.md"
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Duplicate subheading"* ]]
}

@test "allows the same subheading in different CHANGELOG versions" {
  write_workflow good 'Write `./good-reports/x.md`.'
  printf '## [Unreleased]\n\n### Added\n\n- a\n\n## [1.0.0] — 2026-01-01\n\n### Added\n\n- b\n' > "$FIXTURE/CHANGELOG.md"
  run_validator
  [ "$status" -eq 0 ]
}

@test "fails when a workflow is missing category frontmatter" {
  cat > "$FIXTURE/.claude/commands/good.md" <<'MD'
---
description: test workflow
argument-hint: "X=..."
---

Write `./good-reports/x.md`.
MD
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Missing 'category:'"* ]]
}

@test "fails when a workflow category mismatches its README section" {
  write_workflow good 'Write `./good-reports/x.md`.' aws
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Category mismatch for /good"* ]]
}

@test "fails when a workflow lacks a Safety section" {
  write_workflow good 'Write `./good-reports/x.md`.'
  # strip the Safety section the fixture does not have; simulate a missing one
  cat > "$FIXTURE/.claude/commands/good.md" <<'MD'
---
description: test workflow
argument-hint: "X=..."
category: kubernetes
---

## Prerequisites

- none

## Step 1

Write `./good-reports/x.md`.
MD
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Missing '## Safety rules' section"* ]]
}

@test "passes when a workflow documents prerequisites, safety, and output" {
  cat > "$FIXTURE/.claude/commands/good.md" <<'MD'
---
description: test workflow
argument-hint: "X=..."
category: kubernetes
---

## Prerequisites

- none

## Step 1

Write `./good-reports/x.md` to **REPORT_DIR**.

## Safety rules

- read-only
MD
  run_validator
  [ "$status" -eq 0 ]
}

@test "an opt-in APPLY=yes workflow may omit the read-only Safety section" {
  write_workflow good '## Step 1 — fix (opt-in APPLY=yes)

```bash
APPLY=yes
kubectl delete pod foo -n bar
```

Write `./good-reports/x.md`.'
  run_validator
  [ "$status" -eq 0 ]

  # …Prerequisites and the report destination are still mandatory.
  cat > "$FIXTURE/.claude/commands/good.md" <<'MD'
---
description: test workflow
argument-hint: "X=..."
category: kubernetes
---

# /good

## Step 1 — fix (opt-in APPLY=yes)

```bash
APPLY=yes
kubectl delete pod foo -n bar
```
MD
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not describe a report"* ]]
}

@test "a read-only workflow still requires the Safety section" {
  write_workflow good 'Write `./good-reports/x.md`.'
  awk '/^## Safety rules/{exit} {print}' "$FIXTURE/.claude/commands/good.md" > "$FIXTURE/tmp"
  mv "$FIXTURE/tmp" "$FIXTURE/.claude/commands/good.md"
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"Missing '## Safety rules' section"* ]]
}

@test "a workflow with a required input needs an ask-before-starting gate" {
  write_workflow good '`WORKFLOW_PATH` is required; write `./good-reports/x.md`.'
  sed -i.bak 's/^argument-hint: .*/argument-hint: "X=... (required) [REPORT_DIR=...]"/' \
    "$FIXTURE/.claude/commands/good.md"
  printf '\n| Input | Required |\n| --- | --- |\n| `X` | yes |\n' >> "$FIXTURE/.claude/commands/good.md"
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"no ask-before-starting gate"* ]]
}

@test "a required input with a gate and Inputs table passes" {
  write_workflow good '## Inputs

Ask the user for the following and stop before Step 1 if it is missing.

| Input | Required | Default |
|---|---|---|
| `X` | yes | — |

Write `./good-reports/x.md`.'
  sed -i.bak 's/^argument-hint: .*/argument-hint: "X=... (required) [REPORT_DIR=...]"/' \
    "$FIXTURE/.claude/commands/good.md"
  run_validator
  [ "$status" -eq 0 ]
}

@test "naming a question tool without instructing a call fails" {
  write_workflow good '## Inputs

Stop before Step 1 if it is missing.

| Input | Required | Default |
| --- | --- | --- |
| `X` | yes | — |

Runtimes may expose AskUserQuestion.

Write `./good-reports/x.md`.'
  sed -i.bak 's/^argument-hint: .*/argument-hint: "X=... (required) [REPORT_DIR=...]"/' \
    "$FIXTURE/.claude/commands/good.md"
  run_validator
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not instruct calling it"* ]]
}

@test "naming a question tool and instructing a call passes" {
  write_workflow good '## Inputs

Call AskUserQuestion with the inputs and stop before Step 1 if they are missing.

| Input | Required | Default |
| --- | --- | --- |
| `X` | yes | — |

Write `./good-reports/x.md`.'
  sed -i.bak 's/^argument-hint: .*/argument-hint: "X=... (required) [REPORT_DIR=...]"/' \
    "$FIXTURE/.claude/commands/good.md"
  run_validator
  [ "$status" -eq 0 ]
}

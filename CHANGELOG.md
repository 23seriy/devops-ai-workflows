# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Improved

- **Input gate now uses the runtime question tool** — the Step 0 gate prefers `AskUserQuestion` (Claude Code) / `ask_user` (Copilot SDK), which blocks until answered, and falls back to a text prompt elsewhere. `validate-repo.sh` also fails a workflow that *names* one of those tools without instructing a call, so the gate cannot be described but never invoked.
- **`/github-actions-review` now hard-gates its inputs** — a bare invocation, or one missing `WORKFLOW_PATH`, stops at a **Step 0** and asks (detection happens only to *suggest* a path, never to authorize starting). The convention is now enforceable: `argument-hint` can mark an arg `(required)`, and `validate-repo.sh`'s new `check_required_inputs_declared` fails a workflow that declares a required input without an ask-before-starting gate and a `Required` column in its `## Inputs` table.

- **`/github-actions-review`** — sharper after several real runs: a **Step 2b** pass that reports whether the pipeline can actually fail (`|| true`, `-d relaxed`, `continue-on-error`, unrequired checks), a `LEARNING=yes` mode that adds a docs-linked "Learning path", an **Enforcement** section in the report, and guidance to confirm files (and findings) before writing. Fixed the Step 1 discovery snippet (the `elif` could never be false) and the Step 4 pinning grep now reports counts.

### Fixed

- `validate-repo.sh` no longer flags an opt-in `APPLY=yes` workflow for omitting the "read-only" `## Safety rules` section — that section contradicted the mutation, so the policy check was the one enforcing it. `## Prerequisites` and a report destination are still required.

## [1.7.0] — 2026-12-01

### Improved

- **`validate-repo.sh`** — checks that the example-report index only links to files that exist, so the gallery can't silently reference a renamed/removed workflow.

### Fixed

- `/jira-my-tasks` gained the standard `## Safety rules` section (it already handled credentials correctly via a 0600 curl config; this documents it).

### Added — Tests

- **Smoke tests** (`scripts/tests/smoke.bats`) for the parsing logic workflows depend on, so a refactor can't silently break a report.
- Parsers extracted into tested scripts: `kafka-partition-report.sh`, `log-pattern-extract.sh`, `slo-report.py` (the workflows now call these instead of inline `awk`/`python3`).
- `scripts/tests/fixtures/` with sample Kafka describe output, SLI CSV, and an app log.
- `validate-repo.sh` enforces workflow **structure** the `workflow-author` subagent reviews for: a `## Prerequisites` section, a `## Safety rules` section, and a documented report/output destination (+2 bats tests).

### Added — Docs

- `docs/getting-started.md` — a linear onboarding path (requirements → pick a workflow → run → find the report → guardrails), linked from the top of the README
- `python3` documented as a prerequisite in `CONTRIBUTING.md` (9 workflows require it)
- Two more example reports: `/redis-health` and `/image-cve-triage` (6 examples total)

## [1.6.0] — 2026-12-01

### Changed

- **`scripts/validate-repo.sh`** is now a thin dispatcher over `scripts/checks/` (`workflows.sh`, `docs.sh`, `policy.sh`, `repo.sh`). Each check is an isolated function that returns its own failure count, so checks can be tested and evolved independently. Behaviour and output are unchanged.
- Shellcheck (CI and the validator) now also covers `scripts/checks/*.sh`.
- Every workflow now carries a `category:` frontmatter field, and `validate-repo.sh` fails when it doesn't match the README table section the workflow is listed under.
- README gained a **Multi-Cloud Cost** section; `gcp-committed-use-audit`, `azure-cost-review`, and `secrets-leak-scan` moved to their correct sections.
- Renamed the prompt `prompts/runbook-from-incident.md` → `prompts/runbook-writer.md` to remove the name collision with the `/runbook-from-incident` workflow.

### Added — Docs

- Two more example reports: `/slo-review` and `/iac-secrets-scan` (`docs/examples/`)

### Improved

- **`scripts/validate-repo.sh`** — fails when a CHANGELOG version block repeats a `###` subheading (prevents the "two `### Added` sections" slip); covered by 2 new bats tests

## [1.5.0] — 2026-11-28

### Added — Workflows

- `/gcp-committed-use-audit` — GCP CUD coverage & cost hygiene (commitments, expiry, idle resources, labels)
- `/azure-cost-review` — Azure cost waste & coverage (idle VMs, unattached disks, unused IPs, reservations, tags)
- `/slo-review` — SLO attainment and error-budget burn (fast/slow windows) from a metrics export
- `/kafka-health` — read-only Kafka health: consumer lag, under-replicated/offline partitions, controller state, disk/retention, topic config risks
- `/mongo-health` — read-only MongoDB health: replica-set lag, connections, WiredTiger cache, oplog window, index usage and slow queries
- `/k8s-network-policy-review` — audit NetworkPolicies: default-deny coverage per namespace, over-broad ingress/egress, exposed services without policy
- `/argocd-app-health` — ArgoCD fleet health: OutOfSync drift, Degraded apps, failed syncs, stuck operations, prune risk

## [1.4.0] — 2026-11-28

### Added — Workflows

- `/aws-open-cost-allocation` — cost-allocation tag coverage: untagged spend, per-service gaps, inconsistent values, activation status
- `/postmortem` — blameless post-mortem from a transcript (timeline, impact, root cause, detection, action items)
- `/runbook-from-incident` — turn a resolved incident into a reusable runbook (diagnosis, mitigation, rollback, escalation)
- `/cve-impact-assessment` — given a CVE, assess stack impact across repos/images and prioritise remediation

This completes the original roadmap (42 workflows total); the README roadmap now lists fresh ideas.

### Improved

- **`scripts/tag-release.sh`** — works with branch protection: instead of requiring you to be *on* `main`, it verifies HEAD is already contained in `origin/main` (fetched first). Tags can now be cut from `main` or a detached HEAD at the merged commit, and local-only commits are refused. Refactored into a sourceable `main()` and covered by 6 bats tests.

## [1.3.0] — 2026-11-28

### Added — Workflows

- `/iac-secrets-scan` — scan IaC (Terraform, Helm, manifests, CI, .env) for hardcoded secrets with redaction and remediation
- `/image-cve-triage` — prioritise container-image CVEs by exploitability (KEV/EPSS/CVSS) and fix availability with a batching plan
- `/log-pattern-extract` — cluster and rank repeated errors from a large log dump with counts and redacted samples
- `/dependency-upgrade-plan` — risk-grouped dependency upgrade plan (safe patch/minor batches, CVE-driven, isolated majors)

## [1.2.0] — 2026-11-27

### Added — Prompts

- `cost-optimization.md` — prioritized cloud/cluster savings plan from billing or inventory data
- `dora-metrics.md` — compute/interpret the four DORA metrics with explicit definitions and confidence
- `change-advisory.md` — RFC-style change advisory with blast radius, rollback, and approve/reject

### Added — Rules

- `rules/database.md` — PostgreSQL/MySQL/Redis guardrails (read-only investigation, expand/contract, lock timeouts)
- `rules/mcp-safety.md` — agent tool/MCP safety (least privilege, confirmation, no exfiltration, untrusted output)

### Added — Release automation

- **`.github/workflows/release.yml`** — on a `v*` tag push, extracts the version's `CHANGELOG.md` section and creates a GitHub Release
- **`scripts/changelog-release-notes.sh`** — print a version's release notes from `CHANGELOG.md`
- **`scripts/tag-release.sh`** — cut an annotated release tag after checking the changelog section, clean tree, and `main`
- `validate-repo.sh` now fails if any `v*` tag has no matching `## [x.y.z]` changelog section

### Added — Docs

- Scenario-based workflow index ("Something is down → …") at the top of the README
- `docs/examples/` with anonymised sample reports from `/k8s-debug` and `/terraform-plan-review`
- CI, release, and license badges in the README

### Added — Workflows

- `/aws-s3-audit` — read-only S3 security & hygiene audit: public access, bucket policies, ACLs, encryption, versioning, lifecycle, logging, and replication
- `/github-actions-review` — security & reliability static analysis of GitHub Actions workflows: expression injection, permissions, unpinned actions, `pull_request_target` risks, secrets, cache poisoning
- `/postgres-health` — read-only PostgreSQL health check: bloat, long/idle transactions, lock waits, replication lag, connections, index candidates, autovacuum
- `/terraform-state-debug` — read-only Terraform state diagnostics: locks, drift, orphans, workspace mapping, backend health
- `/tls-cert-audit` — TLS audit across hosts: chain validity, expiry, weak protocols/ciphers, hostname match, HSTS
- `/dns-debug` — DNS resolution diagnostics across resolvers: delegation, propagation, CNAME chains, DNSSEC
- `/redis-health` — read-only Redis health: memory/eviction, slow log, persistence, replication, clients, config
- `/db-migration-review` — static review of DB migrations: locking DDL, destructive/irreversible changes, unbatched backfills
- `/prometheus-query-helper` — turns a plain-English intent into a validated PromQL query with rationale and cardinality notes

### Added — Repo

- **`AGENTS.md`** — cross-tool entry point (Codex, Cursor, Windsurf, Gemini CLI) that imports the safety rules and repo conventions
- **`rules/aws.md`** — AWS-specific agent guardrails: identity/account verification, IAM change caution, secret redaction, destructive-op confirmation, cost awareness
- **`scripts/tests/validate-repo.bats`** + `scripts/test-validate.sh` — unit tests for the validator (8 cases)
- **`.pre-commit-config.yaml`** — markdownlint, shellcheck, actionlint, and validate-repo hooks mirroring CI
- Workflow request issue template and pull request checklist
- `SECURITY.md`, `CODEOWNERS`, and `dependabot.yml` now listed in the README repo layout
- New *Networking / Database* section in the README workflow tables

### Improved

- **`scripts/validate-repo.sh`** — content-as-code checks on top of the structural ones:
  - every workflow must describe a report/artifact path
  - **read-only policy**: fails on ungated mutating commands (`kubectl delete/apply/scale`, `terraform apply/destroy`, `helm install/upgrade`, `aws … create/put/delete/terminate`, …) inside code fences unless the surrounding step opts in (`DEEP=yes`, `APPLY=yes`, `--dry-run`, or a "suggest/optional/confirm" gate); prose mentions are ignored
  - still fails when a workflow is missing from the README table or a markdown file has unbalanced fences
  - body extracted into a sourceable `check_repo()` function so it can be unit-tested
- **CI** — plus an `actionlint` job and a bats test step; all Actions are now pinned to full commit SHAs (resolved with `gh api`)
- README roadmap pruned of already-shipped workflows

### Removed

- Stale `prompts/.gitkeep`, `rules/.gitkeep`, `scripts/.gitkeep` (directories are populated)

## [1.1.0] — 2026-06-02

### Added — Repo

- **`SECURITY.md`** — vulnerability disclosure policy using GitHub Security Advisories
- **`.github/CODEOWNERS`** — review routing for PRs
- **`.github/dependabot.yml`** — weekly GitHub Actions dependency updates

### Added — Workflows

- **`/helm-chart-review`** — review Helm charts for security, reliability, and best practices (kubernetes/)
- **`/secrets-leak-scan`** — scan git repos for leaked secrets using gitleaks, trufflehog, or regex (security/)
- **`/incident-triage`** — guided first 15 minutes of a production incident (observability/)
- **`/release-checklist`** — pre-release safety gate covering scope, deploy order, rollback, tests, monitoring, and communication (cicd/)
- **`/repo-health`** — repository hygiene audit for docs, CI, ownership, branch/release hygiene, and secrets risk (security/)

### Added — Prompts

- **`pr-description.md`** — generate PR descriptions from diffs
- **`explain-like-a-senior.md`** — explain infrastructure code to junior engineers
- **`runbook-from-incident.md`** — turn incident notes or post-mortems into reusable runbooks

### Added — Scripts

- **`aws-whoami.sh`** — quick AWS identity and account context check
- **`stale-branches.sh`** — list git branches older than N days
- **`validate-repo.sh`** — local validation for workflow frontmatter, README links, executable scripts, and optional lint checks

### Added — CI

- GitHub Actions CI: markdown lint, link check, frontmatter validation, README link verification

### Improved

- **`/aws-account-audit`** — added `FAST=yes` input to skip slow per-policy IAM loops on large accounts
- **`/aws-cost-quickscan`** — added `DEEP=yes` input for per-instance CPU utilization analysis
- **`/terraform-plan-review`** — added Step 0 with plan generation commands (including Terragrunt)
- **`/k8s-debug`** — enhanced log analysis (Step 5) with init container logs, structured error extraction, severity classification, and "noisiest pods" scan; added restart timeline analysis (Step 6a) and HPA health check (Step 6b); expanded triage cheat-sheet with startup-order, Redis, autoscaling, and webhook patterns
- **`/k8s-workload-debug`** — added init/sidecar analysis and GitOps/controller ownership checks
- **`/k8s-rbac-audit`** — added ServiceAccount token exposure checks
- **`/helm-release-debug`** — added ArgoCD/Flux ownership checks before suggesting manual Helm recovery
- **`/aws-vpc-debug`** — clarified source/destination variable resolution for VPC, subnet, security groups, and destination IP
- **`postmortem-writer.md`** — added SLO/data impact, recurrence risk, and action item type classification
- **`explain-like-a-senior.md`** — added prerequisite knowledge, safe validation, and team-question sections

---

## [1.0.0] — 2026-05-15

### Added

- Initial tagged release: the Kubernetes, AWS, Helm, and IaC workflows, reusable prompts, and the `k8s-snapshot.sh` helper described under 0.1.0 (this entry back-fills the tag that was cut without a changelog section).

## [0.1.0] — 2026-05-04

### Added — Workflows

- **`/k8s-debug`** — general-purpose Kubernetes cluster debugger (kubernetes/)
- **`/k8s-workload-debug`** — deep-dive on a single workload (kubernetes/)
- **`/k8s-rbac-audit`** — RBAC security audit (kubernetes/)
- **`/k8s-cost-hotspots`** — cost and waste analysis (kubernetes/)
- **`/k8s-upgrade-readiness`** — pre-flight checks for K8s upgrades (kubernetes/)
- **`/helm-release-debug`** — diagnose stuck or failed Helm releases (kubernetes/)
- **`/aws-account-audit`** — AWS account security audit (aws/)
- **`/aws-cost-quickscan`** — AWS cost waste analysis (aws/)
- **`/aws-vpc-debug`** — VPC connectivity triage (aws/)
- **`/aws-iam-policy-review`** — IAM policy risk analysis (aws/)
- **`/terraform-plan-review`** — Terraform plan risk analysis (iac/)
- **`/ci-debug`** — CI/CD pipeline failure diagnosis (cicd/)
- **`/jenkins-pipeline-review`** — Jenkinsfile code review (cicd/)
- **`/dockerfile-review`** — Dockerfile security and optimization review (containers/)

### Added — Prompts

- **`incident-commander.md`** — incident commander system prompt
- **`postmortem-writer.md`** — blameless post-mortem generator
- **`code-review-devops.md`** — DevOps code review prompt

### Added — Rules

- **`devops-agent.md`** rule set — AI safety guardrails for DevOps repos

### Added — Scripts

- **`k8s-snapshot.sh`** — cluster state snapshot to Markdown

### Added — Repo

- Repository structure: workflows/, prompts/, rules/, scripts/
- README.md with full documentation
- CONTRIBUTING.md with workflow design rules
- MIT License

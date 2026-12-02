# GitHub Actions Review Report

> Example output from `/github-actions-review`. Repository, SHAs, and run IDs are fictional.

| Field | Value |
|---|---|
| Generated | 2026-03-14 09:02:10 UTC |
| Files reviewed | 2 (`.github/workflows/validate.yml`, `.github/workflows/release.yml`) |
| Highest severity | 🟡 |

## Summary

Two workflows, six jobs, all green on the last ten runs — but four jobs can never fail, and two of the four `Validate` jobs are not required by the ruleset. The supply-chain posture is otherwise reasonable: permissions are scoped and there is no `pull_request_target`.

## Enforcement

| Check | Required on `main`? | Can fail? |
|---|---|---|
| `shellcheck` | ✅ | ✅ |
| `yaml-lint` | ❌ | ❌ (`yamllint -d relaxed` + `|| true`) |
| `docker-lint` | ❌ | ❌ (`hadolint … || true`) |
| `docs` | ❌ | ✅ |

A green badge currently proves shellcheck passed. Latest run: `validate` / `1042` on `main`.

## Findings

### 🔴 Critical

None.

### 🟡 Warning

1. **`yaml-lint` cannot fail** — `.github/workflows/validate.yml:29`
   `yamllint -d relaxed` accepts tabs, duplicate keys, and indentation errors, and the step ends in `|| true`. Fix: commit a `.yamllint.yml` extending `default` and drop `|| true`.
2. **`docker-lint` swallows failures** — `.github/workflows/validate.yml:93`
   `hadolint apps/scoreboard-api/Dockerfile || true`. A broken Dockerfile ships silently.
3. **Only `shellcheck` is enforced** — the `main` ruleset lists one required status check. Even the jobs that *can* fail are advisory.
4. **Actions pinned to tags, not SHAs** — 12 `uses:` refs (`actions/checkout@v4`, `actions/setup-python@v5`, …). A moved tag is a supply-chain risk; consider Renovate's `pinDigests`.

### 🔵 Info

- `actionlint` reports no structural problems.
- `release.yml` grants `permissions: contents: write` workflow-wide; only the `publish` job needs it.

## File-by-file breakdown

### `.github/workflows/validate.yml`

| Job | Fails CI? | Notes |
|---|---|---|
| `shellcheck` | ✅ | Required; the only real gate |
| `yaml-lint` | ❌ | `-d relaxed` + `|| true` |
| `docker-lint` | ❌ | `manual curl` of x86_64 binary + `|| true` |
| `docs` | ✅ | Not required |

### `.github/workflows/release.yml`

- `permissions: contents: write` at workflow scope; scope it to the `publish` job.
- Actions unpinned (4 refs).

## Hardening checklist

1. Make `yaml-lint` fail: add `.yamllint.yml` (`extends: default`), remove `|| true`.
2. Make `docker-lint` fail: use `hadolint/hadolint-action` (recursive), remove `|| true`.
3. Add `shellcheck`, `yaml-lint`, `docker-lint`, `docs` to the ruleset's required status checks.
4. Pin actions to 40-char SHAs (Renovate `pinDigests: true`).
5. Move `contents: write` from workflow scope to the `publish` job.

## Learning path

The patterns behind the 🟡 findings:

- [Security hardening for GitHub Actions](https://docs.github.com/en/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions) — pinning and least-privilege tokens.
- `actionlint` in pre-commit catches the `|| true` habit before CI does.

Highest-leverage next change: **make `yaml-lint` and `docker-lint` fail**. Two of six jobs being unfailable is the difference between a pipeline and a green light.

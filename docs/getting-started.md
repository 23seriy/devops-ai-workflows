# Getting started

This repo is a collection of **read-only diagnostic and review workflows** you invoke as AI-agent slash commands (Claude Code, and portable to other agents). Nothing here deploys or mutates your infrastructure.

This page walks you from a fresh clone to your first useful report in a few minutes.

## 1. What you need

| Requirement | Why | Check |
| --- | --- | --- |
| [Claude Code](https://docs.anthropic.com/en/docs/claude-code) (or another agent that can read files) | Runs the workflows | `claude --version` |
| `git` | Clone the repo | `git --version` |
| A CLI for whatever you're diagnosing | Each workflow lists its own prerequisites | e.g. `kubectl version --client`, `aws --version` |
| `python3` | 9 workflows parse JSON/CSV output with it | `python3 --version` |
| `jq` (optional) | Richer output for many workflows | `jq --version` |

Workflows **degrade gracefully** when optional tools are missing — they say what they're skipping rather than failing. `python3` is required for the parsing-heavy ones (`iac-secrets-scan`, `image-cve-triage`, `log-pattern-extract`, `slo-review`, among others).

## 2. Pick the right workflow

Start from the **scenario index** at the top of [the README](../README.md#available-workflows) — e.g. "Something is down → `/incident-triage`". Each workflow's `description` also appears in the `/`-picker.

If you're unsure, the three safest general-purpose entry points are:

- **`/k8s-debug`** — where is my cluster unhealthy?
- **`/aws-account-audit`** — what does my AWS account look like security-wise?
- **`/repo-health`** — is this repository in good shape?

## 3. Run it

From the repo root:

```bash
# In Claude Code, workflows are auto-discovered:
/k8s-debug NAMESPACE=payments CONTEXT=staging-eu-1
```

Each workflow:

1. Confirms the target with you (cluster context, AWS account, host) before running anything.
2. Runs **only read-only** commands (`get`, `describe`, `list`, `logs`, `plan`).
3. Writes a timestamped Markdown report.

You can also read any workflow as plain Markdown and run the commands yourself — no AI required. See [Using a workflow](../README.md#using-a-workflow).

## 4. Find your report

Reports land in a per-workflow directory at the repo root:

```text
./<workflow>-reports/<workflow>-<YYYYMMDD-HHMMSS>.md
```

Those directories are git-ignored. Browse [`docs/examples/`](./examples) first if you want to see the output shape before running anything — there are sample reports for `/k8s-debug`, `/terraform-plan-review`, `/slo-review`, and `/iac-secrets-scan`.

## 5. Understand the guardrails

This repo's whole value is that it's safe in production:

- **Read-only by default.** Anything mutating must be gated behind an opt-in flag (`DEEP=yes`, `APPLY=yes`).
- **No secrets printed.** Names, types, key lists, and counts only.
- **Idempotent.** Running twice doesn't change state.
- **Policy-enforced.** `validate-repo.sh` fails CI if a workflow contains an ungated mutating command, or if its structure drifts.

Read [`rules/`](../rules) for the full safety posture, and [`.claude/settings.json`](../.claude/settings.json) for the tool-level allow/deny lists.

## 6. Using it in another agent (not Claude Code)

Workflows are plain Markdown. Either paste the relevant section into the agent's chat, or include the file as context and ask the agent to follow it. [`AGENTS.md`](../AGENTS.md) is the cross-tool entry point.

## Next steps

- **Browse:** the scenario index in [the README](../README.md).
- **Contribute:** [CONTRIBUTING.md](../CONTRIBUTING.md) — the short version is "read-only, write a report, register it in the README".
- **Release history:** [CHANGELOG.md](../CHANGELOG.md).

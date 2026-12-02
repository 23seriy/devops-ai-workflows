#!/usr/bin/env bash
# ────────────────────────────────────────────────────────────────
# validate-repo.sh — Local validation for devops-ai-workflows
# ────────────────────────────────────────────────────────────────
# Usage: ./scripts/validate-repo.sh
#
# Orchestrates the individual checks in scripts/checks/. Each check is a
# function that prints its own findings and returns the number of failures;
# this script runs them all and summarises.
#
#   checks/workflows.sh  frontmatter, subagents, README links, registration, categories
#   checks/docs.sh       code-fence balance, release tags, CHANGELOG subheadings
#   checks/policy.sh     report/artifact path, read-only policy
#   checks/repo.sh       script perms, settings JSON, optional linters
# ────────────────────────────────────────────────────────────────
set -euo pipefail

# Where this script (and its check modules) live — independent of the cwd.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# shellcheck source=scripts/checks/workflows.sh
. "$SCRIPT_DIR/checks/workflows.sh"
# shellcheck source=scripts/checks/docs.sh
. "$SCRIPT_DIR/checks/docs.sh"
# shellcheck source=scripts/checks/policy.sh
. "$SCRIPT_DIR/checks/policy.sh"
# shellcheck source=scripts/checks/repo.sh
. "$SCRIPT_DIR/checks/repo.sh"

# The repo being validated is the git root of the *cwd* (so tests can run this
# script against a fixture while the modules resolve from SCRIPT_DIR).
ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
cd "$ROOT_DIR"

check_repo() {
  local errors=0 n

  echo "🔎 Validating devops-ai-workflows repo"
  echo "Root: $ROOT_DIR"
  echo ""

  for check in \
    check_workflow_frontmatter \
    check_agent_frontmatter \
    check_readme_links \
    check_readme_registration \
    check_workflow_categories \
    check_code_fences \
    check_workflow_reports \
    check_workflow_sections \
    check_required_inputs_declared \
    check_read_only_policy \
    check_release_tags_documented \
    check_changelog_subheadings \
    check_example_links \
    check_script_executability \
    check_settings_json \
    check_optional_linters
  do
    # `|| n=$?` keeps `set -e` from aborting on a failing check.
    n=0
    "$check" || n=$?
    errors=$((errors + n))
  done

  if [ "$errors" -eq 0 ]; then
    echo "✅ Validation passed"
    return 0
  fi
  echo "❌ Validation failed with $errors issue(s)"
  return 1
}

# Run only when executed directly, so tests can source the functions.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  check_repo
fi

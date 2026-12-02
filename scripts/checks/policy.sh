# shellcheck shell=bash
# The repo's core promise, enforced: workflows are read-only by default,
# write a report, and never contain ungated mutating commands.

check_workflow_reports() {
  echo "== Workflow report/artifact step =="
  local errors=0 file
  while IFS= read -r file; do
    # A workflow must persist findings: either a -reports/ dir or an explicit written file.
    if ! grep -qiE 'reports?/|-reports|OUTPUT_FILE|open\([^)]*[, ]*["'"'"']w' "$file"; then
      echo "❌ Workflow does not describe a report/artifact path: $file"
      errors=$((errors + 1))
    fi
  done < <(find .claude/commands -name '*.md' | sort)
  [ "$errors" -eq 0 ] && echo "✅ All workflows write a report"
  echo ""
  return "$errors"
}

check_read_only_policy() {
  echo "== Read-only policy =="
  local mutation_re policy_violations=0 file lines line idx lineno start context in_fence
  mutation_re='(kubectl[[:space:]]+(apply|delete|scale|drain|cordon|taint|patch|replace)|terraform[[:space:]]+(apply|destroy|import|state[[:space:]]+(rm|mv|push))|helm[[:space:]]+(install|upgrade|uninstall|rollback)|aws[[:space:]]+[a-z0-9-]+[[:space:]]+(create|delete|put|update|modify|terminate|run|start|stop|reboot)[a-z-]*|aws[[:space:]]+s3[[:space:]]+(rm|mv|cp))'
  while IFS= read -r file; do
    # bash 3.2-safe: slurp into a newline-split array without mapfile.
    IFS=$'\n' read -r -d '' -a lines < "$file" || true
    # Inside fenced code blocks only — prose mentions ("never run helm upgrade") are documentation.
    in_fence=0
    for idx in "${!lines[@]}"; do
      line=${lines[$idx]}
      if [[ "$line" =~ ^[[:space:]]*\`\`\` ]]; then
        if [ "$in_fence" -eq 1 ]; then in_fence=0; else in_fence=1; fi
        continue
      fi
      [ "$in_fence" -eq 1 ] || continue
      [[ "$line" =~ ^[[:space:]]*# ]] && continue
      grep -qE "$mutation_re" <<<"$line" || continue
      # Allowed only inside a step/section gated by an opt-in flag (e.g. DEEP=yes, APPLY=yes).
      lineno=$((idx + 1))
      start=$((idx - 19)); [ "$start" -lt 0 ] && start=0
      context=$(printf '%s\n' "${lines[@]:start:lineno-start}")
      if ! grep -qiE 'DEEP[[:space:]]*=[[:space:]]*yes|APPLY[[:space:]]*=[[:space:]]*yes|--dry-run|opt-in|gated|[Oo]ptional|suggest|don.t execute|confirm' <<<"$context"; then
        echo "❌ Ungated mutating command in $file:$lineno — $line"
        policy_violations=$((policy_violations + 1))
      fi
    done
  done < <(find .claude/commands -name '*.md' | sort)
  [ "$policy_violations" -eq 0 ] && echo "✅ No ungated mutating commands"
  echo ""
  return "$policy_violations"
}

# Structural completeness the workflow-author subagent checks for: every
# workflow must document prerequisites and a safety section, and expose a
# report/output destination input.
check_workflow_sections() {
  echo "== Workflow sections =="
  local errors=0 file
  while IFS= read -r file; do
    if ! grep -q '^## Prerequisites' "$file"; then
      echo "❌ Missing '## Prerequisites' section: $file"
      errors=$((errors + 1))
    fi
    if ! grep -qiE '^## Safety( rules)?[[:space:]]*$' "$file"; then
      echo "❌ Missing '## Safety rules' section: $file"
      errors=$((errors + 1))
    fi
    # Accept either an explicit REPORT_DIR/OUTPUT_DIR input or a -reports/ path.
    if ! grep -qE 'REPORT_DIR|OUTPUT_DIR|-reports/|reports/[a-z]' "$file"; then
      echo "❌ No report/output destination documented: $file"
      errors=$((errors + 1))
    fi
  done < <(find .claude/commands -name '*.md' | sort)
  [ "$errors" -eq 0 ] && echo "✅ All workflows document prerequisites, safety, and output"
  echo ""
  return "$errors"
}

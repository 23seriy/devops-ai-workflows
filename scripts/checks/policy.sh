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
    IFS=$'\n' read -r -d '' -a lines < "$file" || true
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
# read-only workflow must document prerequisites and a safety section, and
# expose a report/output destination input. A workflow that intentionally
# ships opt-in fix commands (APPLY=yes) still needs Prerequisites and a report
# destination, but not a "read-only" Safety section — a mutating workflow that
# claims to be read-only contradicts check_read_only_policy below.
check_workflow_sections() {
  echo "== Workflow sections =="
  local errors=0 file mutate=0
  while IFS= read -r file; do
    mutate=0
    grep -qE 'APPLY[[:space:]]*=[[:space:]]*yes|DEEP[[:space:]]*=[[:space:]]*yes' "$file" && mutate=1
    if ! grep -q '^## Prerequisites' "$file"; then
      echo "❌ Missing '## Prerequisites' section: $file"
      errors=$((errors + 1))
    fi
    if [ "$mutate" -eq 0 ] && ! grep -qiE '^## Safety( rules)?[[:space:]]*$' "$file"; then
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

# A workflow with a required argument must say so in argument-hint (mark it
# "(required)" and, by convention, in a "## Inputs" table with a Required
# column) and must carry an explicit "before starting"/"ask the user" gate.
# That is what makes a bare `/command` stop and ask instead of guessing.
check_required_inputs_declared() {
  echo "== Required inputs =="
  local errors=0 file hint gate
  while IFS= read -r file; do
    hint=$(awk '/^argument-hint:/{sub(/^argument-hint:[[:space:]]*/,""); print; exit}' "$file")
    case $hint in
      *required*)
        gate=$(grep -cE '(stop|do not (begin|start|proceed)) before|must ask .*before|ask the user .*before' "$file")
        if [ "$gate" -eq 0 ]; then
          echo "❌ Required input declared but no ask-before-starting gate: $file"
          errors=$((errors + 1))
        fi
        if ! grep -qE '^\|[[:space:]]*Input[[:space:]]*\|.*Required' "$file"; then
          echo "❌ Required input declared but no Inputs table with a Required column: $file"
          errors=$((errors + 1))
        fi
        # An interactive tool call (AskUserQuestion / ask_user) is the stronger
        # gate. It is optional, but if the file names one it must also say to
        # call it — otherwise the runtime never blocks.
        if grep -qE 'AskUserQuestion|ask_user' "$file" && \
           ! grep -qiE '(call|use|invoke)[^.]{0,40}(AskUserQuestion|ask_user)' "$file"; then
          echo "❌ $file mentions a question tool but does not instruct calling it"
          errors=$((errors + 1))
        fi
        ;;
    esac
  done < <(find .claude/commands -name '*.md' | sort)
  [ "$errors" -eq 0 ] && echo "✅ Required-input workflows declare the gate"
  echo ""
  return "$errors"
}

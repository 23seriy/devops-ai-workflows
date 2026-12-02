# shellcheck shell=bash
# Workflow frontmatter, agents, registration, and category checks.
# Each function prints its own findings and returns the number of failures
# (0 = pass), so the dispatcher can sum them.

# frontmatter_ok <file> — prints the YAML frontmatter block (between the first
# two '---' lines). Empty output means missing/empty frontmatter.
frontmatter_of() {
  awk '/^---$/{c++; if (c==2) exit; next} c==1' "$1"
}

check_workflow_frontmatter() {
  echo "== Workflow frontmatter =="
  local errors=0 count=0 file fm bad_key
  while IFS= read -r file; do
    count=$((count + 1))
    fm=$(frontmatter_of "$file")

    if [ -z "$fm" ]; then
      echo "❌ Missing or empty frontmatter: $file"
      errors=$((errors + 1))
      continue
    fi

    if ! grep -q '^description:' <<<"$fm"; then
      echo "❌ Missing 'description:' in frontmatter: $file"
      errors=$((errors + 1))
    fi

    if ! grep -q '^argument-hint:' <<<"$fm"; then
      echo "❌ Missing 'argument-hint:' in frontmatter: $file"
      errors=$((errors + 1))
    fi

    for bad_key in auto_execution_mode model_provider; do
      if grep -q "^${bad_key}:" <<<"$fm"; then
        echo "❌ Obsolete frontmatter key '${bad_key}' in: $file"
        errors=$((errors + 1))
      fi
    done
  done < <(find .claude/commands -name '*.md' | sort)
  echo "Checked $count workflow file(s)"
  [ "$errors" -eq 0 ] && echo "✅ Workflow frontmatter OK"
  echo ""
  return "$errors"
}

check_agent_frontmatter() {
  [ -d .claude/agents ] || return 0
  echo "== Subagent frontmatter =="
  local errors=0 count=0 file fm required
  while IFS= read -r file; do
    count=$((count + 1))
    fm=$(frontmatter_of "$file")

    if [ -z "$fm" ]; then
      echo "❌ Missing frontmatter: $file"
      errors=$((errors + 1))
      continue
    fi

    for required in name description; do
      if ! grep -q "^${required}:" <<<"$fm"; then
        echo "❌ Missing '${required}:' in subagent: $file"
        errors=$((errors + 1))
      fi
    done
  done < <(find .claude/agents -name '*.md' 2>/dev/null | sort)
  echo "Checked $count subagent file(s)"
  [ "$errors" -eq 0 ] && echo "✅ Subagent frontmatter OK"
  echo ""
  return "$errors"
}

check_readme_links() {
  echo "== README local links =="
  local errors=0 link path
  while IFS= read -r link; do
    path=${link#./}
    if [ ! -e "$path" ]; then
      echo "❌ Broken README link: $link"
      errors=$((errors + 1))
    fi
  done < <(grep -oE '\]\(\./[^)]+\)' README.md | sed -E 's/^.*\((.*)\)$/\1/' | sort -u)
  [ "$errors" -eq 0 ] && echo "✅ README local links OK"
  echo ""
  return "$errors"
}

check_readme_registration() {
  echo "== Workflow registration in README =="
  local errors=0 file name
  while IFS= read -r file; do
    name=$(basename "$file" .md)
    if ! grep -q "\.claude/commands/${name}\.md" README.md; then
      echo "❌ Workflow not listed in README table: /$name ($file)"
      errors=$((errors + 1))
    fi
  done < <(find .claude/commands -name '*.md' | sort)
  [ "$errors" -eq 0 ] && echo "✅ All workflows registered in README"
  echo ""
  return "$errors"
}

# Map a README "### Section" heading to the frontmatter category slug.
category_for_section() {
  local slug=$1
  case "$slug" in
    aws-cloud)              echo aws ;;
    multi-cloud-cost)       echo multicloud ;;
    kubernetes)             echo kubernetes ;;
    iac)                    echo iac ;;
    containers-ci-cd)       echo cicd ;;
    networking-database)    echo database ;;
    security)               echo security ;;
    observability-incident) echo observability ;;
    productivity)           echo productivity ;;
    *)                      echo "$slug" ;;
  esac
}

check_workflow_categories() {
  echo "== Workflow categories =="
  local errors=0 file name fm cat row_line section section_slug want
  while IFS= read -r file; do
    name=$(basename "$file" .md)
    fm=$(frontmatter_of "$file")
    cat=$(grep -E '^category:' <<<"$fm" | head -1 | sed -E 's/^category:[[:space:]]*//' || true)
    if [ -z "$cat" ]; then
      echo "❌ Missing 'category:' in frontmatter: $file"
      errors=$((errors + 1)); continue
    fi
    # Find the README *table row* for this workflow, then the last "### "
    # heading above it (skips the scenario index, which also links workflows).
    row_line=$(grep -nF "| [${name}](./.claude/commands/${name}.md)" README.md | head -1 | cut -d: -f1 || true)
    if [ -z "$row_line" ]; then
      continue  # registration check reports a missing row
    fi
    section=$(head -n "$row_line" README.md | grep '^### ' | tail -1 | sed -E 's/^###[[:space:]]+//')
    section_slug=$(printf '%s' "$section" | tr '[:upper:]' '[:lower:]' \
      | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
    want=$(category_for_section "$section_slug")
    if [ "$cat" != "$want" ]; then
      echo "❌ Category mismatch for /$name: frontmatter 'category: $cat' but listed under '$section' (expected '$want')"
      errors=$((errors + 1))
    fi
  done < <(find .claude/commands -name '*.md' | sort)
  [ "$errors" -eq 0 ] && echo "✅ Workflow categories match README sections"
  echo ""
  return "$errors"
}

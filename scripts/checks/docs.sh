# shellcheck shell=bash
# Documentation checks: code-fence balance and CHANGELOG consistency.

check_code_fences() {
  echo "== Code fence balance =="
  local errors=0 file fences
  while IFS= read -r file; do
    fences=$(grep -cE '^```' "$file" || true)
    if [ $((fences % 2)) -ne 0 ]; then
      echo "❌ Odd number of code fences ($fences) in: $file"
      errors=$((errors + 1))
    fi
  done < <(find . -path ./.git -prune -o -name '*.md' -print | sort)
  [ "$errors" -eq 0 ] && echo "✅ Code fences balanced"
  echo ""
  return "$errors"
}

check_release_tags_documented() {
  git rev-parse --git-dir >/dev/null 2>&1 || return 0
  [ -f CHANGELOG.md ] || return 0
  echo "== Release tags vs CHANGELOG =="
  local errors=0 tag
  for tag in $(git tag -l 'v*' 2>/dev/null); do
    if ! grep -q "^## \[${tag#v}\]" CHANGELOG.md; then
      echo "❌ Tag $tag has no '## [${tag#v}]' section in CHANGELOG.md"
      errors=$((errors + 1))
    fi
  done
  [ "$errors" -eq 0 ] && echo "✅ All release tags documented in CHANGELOG"
  echo ""
  return "$errors"
}

check_changelog_subheadings() {
  [ -f CHANGELOG.md ] || return 0
  echo "== CHANGELOG subheadings =="
  local errors=0 dup_report line
  dup_report=$(
    awk '
      /^## \[/ { block=$0; delete seen; next }
      /^### / {
        if (block == "") next
        key = block "||" $0
        if (key in seen) { print block " repeats: " $0; next }
        seen[key] = 1
      }' CHANGELOG.md | sort -u
  )
  if [ -n "$dup_report" ]; then
    while IFS= read -r line; do
      echo "❌ Duplicate subheading — $line"
      errors=$((errors + 1))
    done <<<"$dup_report"
  else
    echo "✅ No duplicate subheadings in CHANGELOG versions"
  fi
  echo ""
  return "$errors"
}

# Example reports must link to workflows that actually exist, so the gallery
# can't silently reference a renamed/removed workflow.
check_example_links() {
  [ -f docs/examples/README.md ] || return 0
  echo "== Example report links =="
  local errors=0 link target
  while IFS= read -r link; do
    target=${link#../../}          # strip ../../ -> .claude/commands/x.md
    if [ ! -e "$target" ]; then
      echo "❌ Example index links to a missing file: $link"
      errors=$((errors + 1))
    fi
  done < <(grep -oE '\]\(\.\./\.\./[^)]+\)' docs/examples/README.md \
             | sed -E 's/^.*\((.*)\)$/\1/' | sort -u)
  [ "$errors" -eq 0 ] && echo "✅ Example report links resolve"
  echo ""
  return "$errors"
}

# shellcheck shell=bash
# Repository hygiene: script permissions, settings JSON, optional linters.
# (checks/*.sh are sourced modules, not executables, so they are not checked here.)

check_script_executability() {
  echo "== Script executability =="
  local errors=0 file
  while IFS= read -r file; do
    if [ ! -x "$file" ]; then
      echo "❌ Script not executable: $file"
      errors=$((errors + 1))
    fi
  done < <(find scripts -maxdepth 1 -name '*.sh' | sort)
  [ "$errors" -eq 0 ] && echo "✅ Scripts executable"
  echo ""
  return "$errors"
}

check_settings_json() {
  [ -f .claude/settings.json ] || return 0
  echo "== .claude/settings.json =="
  local errors=0
  if command -v python3 >/dev/null 2>&1; then
    if python3 -c 'import json,sys; json.load(open(".claude/settings.json"))' 2>/dev/null; then
      echo "✅ .claude/settings.json is valid JSON"
    else
      echo "❌ .claude/settings.json is not valid JSON"
      errors=$((errors + 1))
    fi
  elif command -v jq >/dev/null 2>&1; then
    if jq empty .claude/settings.json >/dev/null 2>&1; then
      echo "✅ .claude/settings.json is valid JSON"
    else
      echo "❌ .claude/settings.json is not valid JSON"
      errors=$((errors + 1))
    fi
  else
    echo "ℹ️ python3 / jq not installed; skipping JSON parse check"
  fi
  echo ""
  return "$errors"
}

check_optional_linters() {
  local errors=0
  if command -v markdownlint-cli2 >/dev/null 2>&1; then
    echo "== markdownlint-cli2 =="
    # CHANGELOG is excluded to match .markdownlintignore in CI.
    markdownlint-cli2 '**/*.md' '#CHANGELOG.md' --config .github/.markdownlint.json || errors=$((errors + 1))
    echo ""
  elif command -v markdownlint >/dev/null 2>&1; then
    echo "== markdownlint =="
    markdownlint '**/*.md' --ignore CHANGELOG.md --config .github/.markdownlint.json || errors=$((errors + 1))
    echo ""
  else
    echo "ℹ️ markdownlint not installed; skipping"
    echo ""
  fi

  if command -v shellcheck >/dev/null 2>&1 && compgen -G "scripts/*.sh" >/dev/null; then
    echo "== shellcheck =="
    # Includes the sourced check modules.
    shellcheck scripts/*.sh scripts/checks/*.sh || errors=$((errors + 1))
    echo ""
  else
    echo "ℹ️ shellcheck not installed; skipping"
    echo ""
  fi
  return "$errors"
}

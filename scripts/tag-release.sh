#!/usr/bin/env bash
# ────────────────────────────────────────────────────────────────
# tag-release.sh — cut a release tag from CHANGELOG.md
# ────────────────────────────────────────────────────────────────
# Usage: ./scripts/tag-release.sh <version> [--push]
#   version   e.g. 1.3.0 (the 'v' prefix is added if missing)
#   --push    push the tag to origin (triggers the Release workflow)
#
# Pre-flight:
#   - CHANGELOG.md has a "## [<version>]" section
#   - the working tree is clean
#   - HEAD is already on the default branch as published to origin
#     (origin/main or origin/master). This works with branch protection:
#     merge your release PR first, then run this from main (or detached at
#     the merged commit). It refuses to tag local-only commits.
# Then creates an annotated tag. With --push, pushes it.
# ────────────────────────────────────────────────────────────────
set -euo pipefail

usage() {
  echo "Usage: $0 <version> [--push]" >&2
  exit 2
}

# Resolve the origin default branch (main or master).
origin_default_branch() {
  local ref
  ref=$(git symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null || true)
  if [ -n "$ref" ]; then
    echo "${ref#refs/remotes/origin/}"
    return 0
  fi
  for cand in main master; do
    if git rev-parse --verify -q "refs/remotes/origin/$cand" >/dev/null; then
      echo "$cand"
      return 0
    fi
  done
  return 1
}

main() {
  cd "$(git rev-parse --show-toplevel)"

  [ $# -ge 1 ] || usage
  local version tag push=no
  version=${1#v}
  tag="v${version}"
  [ "${2:-}" = "--push" ] && push=yes

  if ! grep -q "^## \[${version}\]" CHANGELOG.md; then
    echo "ERROR: CHANGELOG.md has no '## [${version}]' section" >&2
    return 1
  fi

  if [ -n "$(git status --porcelain)" ]; then
    echo "ERROR: working tree is not clean — commit or stash first" >&2
    return 1
  fi

  local branch
  if ! branch=$(origin_default_branch); then
    echo "ERROR: cannot determine origin default branch (main/master)" >&2
    return 1
  fi

  # Refresh the remote ref so the ancestry check reflects what is published.
  git fetch -q origin "$branch" || { echo "ERROR: git fetch origin $branch failed" >&2; return 1; }

  if ! git merge-base --is-ancestor HEAD "origin/${branch}"; then
    echo "ERROR: HEAD is not on origin/${branch} — merge your release PR first (protected branches)." >&2
    echo "       (tip: git switch ${branch} && git pull --ff-only)" >&2
    return 1
  fi

  if git rev-parse "$tag" >/dev/null 2>&1; then
    echo "ERROR: tag $tag already exists" >&2
    return 1
  fi

  git tag -a "$tag" -m "Release $tag"
  echo "Tagged $tag"

  if [ "$push" = "yes" ]; then
    git push origin "$tag"
    echo "Pushed $tag — the Release workflow will publish notes from CHANGELOG.md"
  else
    echo "Not pushed. Run: git push origin $tag"
  fi
}

# Run only when executed directly, so tests can source the functions.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
fi

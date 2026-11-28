#!/usr/bin/env bats
# Tests for scripts/tag-release.sh
# Uses a throwaway "origin" bare repo to exercise ancestry checks.

setup() {
  REPO_ROOT=$(cd "$BATS_TEST_DIRNAME/../.." && pwd)
  WORK=$(mktemp -d)
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
  git init -q --bare "$WORK/origin.git"
  git init -q "$WORK/repo"
  cd "$WORK/repo"
  git symbolic-ref HEAD refs/heads/main
  git remote add origin "$WORK/origin.git"
  printf '# Changelog\n\n## [Unreleased]\n\n## [9.9.9] — 2026-01-01\n\n- x\n' > CHANGELOG.md
  git add -A && git commit -qm init
  git push -q -u origin main
  git --git-dir="$WORK/origin.git" symbolic-ref HEAD refs/heads/main
  git fetch -q origin
}

teardown() {
  cd /
  rm -rf "$WORK"
}

@test "tags a version present in the changelog when HEAD is on origin/main" {
  run "$REPO_ROOT/scripts/tag-release.sh" 9.9.9
  [ "$status" -eq 0 ]
  [[ "$output" == *"Tagged v9.9.9"* ]]
  git rev-parse -q --verify refs/tags/v9.9.9 >/dev/null
}

@test "refuses when the changelog has no matching section" {
  run "$REPO_ROOT/scripts/tag-release.sh" 1.2.3
  [ "$status" -ne 0 ]
  [[ "$output" == *"no '## [1.2.3]' section"* ]]
}

@test "refuses a dirty working tree" {
  echo "junk" > extra.txt
  run "$REPO_ROOT/scripts/tag-release.sh" 9.9.9
  [ "$status" -ne 0 ]
  [[ "$output" == *"not clean"* ]]
}

@test "refuses to tag a local commit that is not on origin/main (protected main)" {
  echo y >> file.txt && git add -A && git commit -qm local-only
  run "$REPO_ROOT/scripts/tag-release.sh" 9.9.9
  [ "$status" -ne 0 ]
  [[ "$output" == *"not on origin/main"* ]]
}

@test "tags from a detached HEAD that is on the merged commit" {
  git checkout -q --detach HEAD
  run "$REPO_ROOT/scripts/tag-release.sh" 9.9.9
  [ "$status" -eq 0 ]
  [[ "$output" == *"Tagged v9.9.9"* ]]
}

@test "refuses when the tag already exists" {
  git tag v9.9.9
  run "$REPO_ROOT/scripts/tag-release.sh" 9.9.9
  [ "$status" -ne 0 ]
  [[ "$output" == *"already exists"* ]]
}

#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd -P)"
FETCH_CONTEXT="$SCRIPT_DIR/../skills/model-serving-review/scripts/fetch-context.sh"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT
REPO_DIR="$TMP_DIR/repo"

git init -q "$REPO_DIR"
git -C "$REPO_DIR" config user.email "eval@test.local"
git -C "$REPO_DIR" config user.name "Eval Bot"
git -C "$REPO_DIR" config commit.gpgsign false
git -C "$REPO_DIR" remote add origin https://github.com/kserve/kserve.git

printf 'base\n' > "$REPO_DIR/base.txt"
git -C "$REPO_DIR" add base.txt
git -C "$REPO_DIR" commit --no-verify -q -m "base"
BASE_SHA=$(git -C "$REPO_DIR" rev-parse HEAD)

mkdir -p "$REPO_DIR/pkg/controller"
printf 'first PR commit\n' > "$REPO_DIR/pkg/controller/controller.go"
git -C "$REPO_DIR" add pkg/controller/controller.go
git -C "$REPO_DIR" commit --no-verify -q -m "first PR commit"

printf 'second PR commit\n' >> "$REPO_DIR/pkg/controller/controller.go"
printf 'test\n' > "$REPO_DIR/pkg/controller/controller_test.go"
git -C "$REPO_DIR" add pkg/controller
git -C "$REPO_DIR" commit --no-verify -q -m "second PR commit"

git -C "$REPO_DIR" checkout -q --detach HEAD
git -C "$REPO_DIR" branch -q -D master

METADATA=$(bash "$FETCH_CONTEXT" \
  https://github.com/kserve/kserve/pull/1234 \
  --repo "$REPO_DIR" \
  --pr-base "$BASE_SHA")
REVIEW_DIR=$(dirname "$METADATA")
NO_REMOTE_DIR="$TMP_DIR/no-remote"

git init -q "$NO_REMOTE_DIR"
git -C "$NO_REMOTE_DIR" config user.email "eval@test.local"
git -C "$NO_REMOTE_DIR" config user.name "Eval Bot"
git -C "$NO_REMOTE_DIR" config commit.gpgsign false
printf 'base\n' > "$NO_REMOTE_DIR/base.txt"
git -C "$NO_REMOTE_DIR" add base.txt
git -C "$NO_REMOTE_DIR" commit --no-verify -q -m "base"
git -C "$NO_REMOTE_DIR" checkout -q -b archive-key
printf 'change\n' >> "$NO_REMOTE_DIR/base.txt"
git -C "$NO_REMOTE_DIR" add base.txt

NO_REMOTE_METADATA=$(bash "$FETCH_CONTEXT" --repo "$NO_REMOTE_DIR" --staged)
jq -e '.git_host == "unknown"' "$NO_REMOTE_METADATA" >/dev/null
jq -e '.repo_owner == "local"' "$NO_REMOTE_METADATA" >/dev/null
jq -e '.repo_name == "unknown"' "$NO_REMOTE_METADATA" >/dev/null
jq -e '.pr_number == ""' "$NO_REMOTE_METADATA" >/dev/null
jq -e '.base_branch == ""' "$NO_REMOTE_METADATA" >/dev/null
jq -e '.review_key == "archive-key"' "$NO_REMOTE_METADATA" >/dev/null

[[ "$(jq -r '.files | length' "$METADATA")" == "2" ]] || {
  echo "FAIL: expected both PR commits in the diff" >&2
  exit 1
}
jq -e '.files | index("pkg/controller/controller.go") != null' "$METADATA" >/dev/null
jq -e '.files | index("pkg/controller/controller_test.go") != null' "$METADATA" >/dev/null
[[ "$(jq -r '.source_desc' "$METADATA")" == "PR #1234 ($(git -C "$REPO_DIR" rev-parse --short "$BASE_SHA")..$(git -C "$REPO_DIR" rev-parse --short HEAD))" ]] || {
  echo "FAIL: source description does not identify the exact PR base" >&2
  exit 1
}
jq -e '.git_host == "github.com"' "$METADATA" >/dev/null
jq -e '.repo_owner == "kserve"' "$METADATA" >/dev/null
jq -e '.repo_name == "kserve"' "$METADATA" >/dev/null
jq -e '.pr_number == "1234"' "$METADATA" >/dev/null
jq -e '.review_key == "1234"' "$METADATA" >/dev/null

if bash "$FETCH_CONTEXT" --repo "$REPO_DIR" --branch > "$TMP_DIR/branch.out" 2> "$TMP_DIR/branch.err"; then
  echo "FAIL: branch mode silently fell back without a default-branch ref" >&2
  exit 1
fi
grep -q "unable to resolve default branch ref" "$TMP_DIR/branch.err"

git -C "$REPO_DIR" update-ref refs/remotes/origin/main "$BASE_SHA"
BRANCH_METADATA=$(bash "$FETCH_CONTEXT" --repo "$REPO_DIR" --branch)
jq -e '.base_branch == "main"' "$BRANCH_METADATA" >/dev/null
jq -e '.review_key == "main"' "$BRANCH_METADATA" >/dev/null

echo "PASS: PR diff uses the exact base commit and local reviews key by base branch"

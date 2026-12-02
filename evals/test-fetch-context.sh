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

MAAS_DIR="$TMP_DIR/maas-repo"
git init -q "$MAAS_DIR"
git -C "$MAAS_DIR" config user.email "eval@test.local"
git -C "$MAAS_DIR" config user.name "Eval Bot"
git -C "$MAAS_DIR" config commit.gpgsign false
git -C "$MAAS_DIR" remote add origin https://github.com/opendatahub-io/models-as-a-service.git

printf 'base\n' > "$MAAS_DIR/base.txt"
git -C "$MAAS_DIR" add base.txt
git -C "$MAAS_DIR" commit --no-verify -q -m "base"
MAAS_BASE_SHA=$(git -C "$MAAS_DIR" rev-parse HEAD)

mkdir -p "$MAAS_DIR/maas-controller/pkg/platform/tenantreconcile" \
  "$MAAS_DIR/maas-api/internal/api_keys" \
  "$MAAS_DIR/deployment/base/maas-api/rbac" \
  "$MAAS_DIR/test/e2e/tests"
printf 'package tenantreconcile\n' > "$MAAS_DIR/maas-controller/pkg/platform/tenantreconcile/reconciler.go"
printf 'package api_keys\n' > "$MAAS_DIR/maas-api/internal/api_keys/handler.go"
printf 'apiVersion: rbac.authorization.k8s.io/v1\n' > "$MAAS_DIR/deployment/base/maas-api/rbac/role.yaml"
printf 'def test_api_keys():\n    pass\n' > "$MAAS_DIR/test/e2e/tests/test_api_keys.py"
git -C "$MAAS_DIR" add maas-controller maas-api deployment test
git -C "$MAAS_DIR" commit --no-verify -q -m "add MaaS dimensions"

MAAS_METADATA=$(bash "$FETCH_CONTEXT" --repo "$MAAS_DIR" --base "$MAAS_BASE_SHA")
MAAS_REVIEW_DIR=$(dirname "$MAAS_METADATA")
jq -e '.is_maas == true' "$MAAS_METADATA" >/dev/null
[[ "$(jq -r '.files | length' "$MAAS_METADATA")" == "4" ]]
jq -e '.go_files | index("maas-controller/pkg/platform/tenantreconcile/reconciler.go") != null' "$MAAS_METADATA" >/dev/null
jq -e '.api_files | index("maas-api/internal/api_keys/handler.go") != null' "$MAAS_METADATA" >/dev/null
jq -e '.config_files | index("deployment/base/maas-api/rbac/role.yaml") != null' "$MAAS_METADATA" >/dev/null
jq -e '.test_files | index("test/e2e/tests/test_api_keys.py") != null' "$MAAS_METADATA" >/dev/null
jq -e '.observability_files | index("maas-controller/pkg/platform/tenantreconcile/reconciler.go") != null' "$MAAS_METADATA" >/dev/null
jq -e '.observability_files | index("deployment/base/maas-api/rbac/role.yaml") != null' "$MAAS_METADATA" >/dev/null
[[ -s "$MAAS_REVIEW_DIR/controller.diff" ]]
[[ -s "$MAAS_REVIEW_DIR/api.diff" ]]
[[ -s "$MAAS_REVIEW_DIR/config.diff" ]]

AI_GATEWAY_DIR="$TMP_DIR/ai-gateway-controller"
git init -q "$AI_GATEWAY_DIR"
git -C "$AI_GATEWAY_DIR" config user.email "eval@test.local"
git -C "$AI_GATEWAY_DIR" config user.name "Eval Bot"
git -C "$AI_GATEWAY_DIR" config commit.gpgsign false
git -C "$AI_GATEWAY_DIR" remote add origin https://github.com/opendatahub-io/ai-gateway-controller.git

printf 'base\n' > "$AI_GATEWAY_DIR/base.txt"
git -C "$AI_GATEWAY_DIR" add base.txt
git -C "$AI_GATEWAY_DIR" commit --no-verify -q -m "base"
AI_GATEWAY_BASE_SHA=$(git -C "$AI_GATEWAY_DIR" rev-parse HEAD)

mkdir -p "$AI_GATEWAY_DIR/pkg/tenant" \
  "$AI_GATEWAY_DIR/api/inference/v1alpha1" \
  "$AI_GATEWAY_DIR/config/manifests/praxis-extproc/rbac" \
  "$AI_GATEWAY_DIR/test/envtest"
printf 'package tenant\n' > "$AI_GATEWAY_DIR/pkg/tenant/reconciler.go"
printf 'package v1alpha1\n' > "$AI_GATEWAY_DIR/api/inference/v1alpha1/types.go"
printf 'apiVersion: rbac.authorization.k8s.io/v1\n' > "$AI_GATEWAY_DIR/config/manifests/praxis-extproc/rbac/role.yaml"
printf 'package envtest\n' > "$AI_GATEWAY_DIR/test/envtest/tenant_test.go"
git -C "$AI_GATEWAY_DIR" add pkg api config test
git -C "$AI_GATEWAY_DIR" commit --no-verify -q -m "add gateway dimensions"

AI_GATEWAY_METADATA=$(bash "$FETCH_CONTEXT" --repo "$AI_GATEWAY_DIR" --base "$AI_GATEWAY_BASE_SHA")
AI_GATEWAY_REVIEW_DIR=$(dirname "$AI_GATEWAY_METADATA")
jq -e '.is_maas == true' "$AI_GATEWAY_METADATA" >/dev/null
jq -e '.go_files | index("pkg/tenant/reconciler.go") != null' "$AI_GATEWAY_METADATA" >/dev/null
jq -e '.api_files | index("api/inference/v1alpha1/types.go") != null' "$AI_GATEWAY_METADATA" >/dev/null
jq -e '.config_files | index("config/manifests/praxis-extproc/rbac/role.yaml") != null' "$AI_GATEWAY_METADATA" >/dev/null
jq -e '.test_files | index("test/envtest/tenant_test.go") != null' "$AI_GATEWAY_METADATA" >/dev/null
jq -e '.observability_files | index("pkg/tenant/reconciler.go") != null' "$AI_GATEWAY_METADATA" >/dev/null
jq -e '.observability_files | index("config/manifests/praxis-extproc/rbac/role.yaml") != null' "$AI_GATEWAY_METADATA" >/dev/null
grep -q 'pkg/tenant/reconciler.go' "$AI_GATEWAY_REVIEW_DIR/controller.diff"
grep -q 'api/inference/v1alpha1/types.go' "$AI_GATEWAY_REVIEW_DIR/api.diff"
grep -q 'config/manifests/praxis-extproc/rbac/role.yaml' "$AI_GATEWAY_REVIEW_DIR/config.diff"

[[ "$(jq -r '.files | length' "$METADATA")" == "2" ]] || {
  echo "FAIL: expected both PR commits in the diff" >&2
  exit 1
}
jq -e '.files | index("pkg/controller/controller.go") != null' "$METADATA" >/dev/null
jq -e '.files | index("pkg/controller/controller_test.go") != null' "$METADATA" >/dev/null
jq -e '.observability_files | index("pkg/controller/controller.go") != null' "$METADATA" >/dev/null
jq -e '.observability_files | index("pkg/controller/controller_test.go") == null' "$METADATA" >/dev/null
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

echo "PASS: PR diff uses the exact base commit, local reviews key by base branch, and MaaS dimensions are classified"

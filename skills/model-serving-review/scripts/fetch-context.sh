#!/usr/bin/env bash
set -euo pipefail

SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd -P)"

# fetch-context.sh — Gathers review context and writes it to a review directory.
# Outputs the path to metadata.json (read it with the Read tool — no jq needed).
# Diffs are written as separate files, not embedded in JSON.

MODE=""
BASE_REF=""
PR_URL=""
PR_BASE_SHA=""
PR_NUMBER=""
WORK_DIR=""
REPO_PATH=""
GIT_HOST="unknown"
REPO_OWNER="local"
REPO_NAME="unknown"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --staged)   MODE="staged"; shift ;;
    --unstaged) MODE="unstaged"; shift ;;
    --branch)   MODE="branch"; shift ;;
    --base)     MODE="base"; BASE_REF="$2"; shift 2 ;;
    --pr-base)  PR_BASE_SHA="$2"; shift 2 ;;
    --repo)     REPO_PATH="$2"; shift 2 ;;
    https://github.com/*/pull/*)
      PR_URL="$1"; shift ;;
    *)          shift ;;
  esac
done

# Always create a review directory under /tmp
REVIEW_DIR=$(mktemp -d "/tmp/model-serving-review-XXXXXX")

# If a PR URL was given, use the pre-checked-out repository supplied by --repo.
if [[ -n "$PR_URL" ]]; then
  PR_REPO=$(echo "$PR_URL" | sed -E 's|https://github.com/([^/]+/[^/]+)/pull/.*|\1|')
  PR_NUMBER=$(echo "$PR_URL" | sed -E 's|.*/pull/([0-9]+).*|\1|')

  if [[ -n "$REPO_PATH" ]]; then
    WORK_DIR="$REPO_PATH"
  elif [[ -n "${MODEL_SERVING_REVIEW_REPO:-}" ]]; then
    WORK_DIR="$MODEL_SERVING_REVIEW_REPO"
  else
    echo "error: PR URL mode requires --repo <path> pointing to a pre-checked-out PR head" >&2
    exit 2
  fi
  cd "$WORK_DIR"
  if [[ -z "$PR_BASE_SHA" ]]; then
    echo "error: PR URL mode requires --pr-base <commit SHA> (use the REST PR .base.sha)" >&2
    exit 2
  fi
  if [[ ! "$PR_BASE_SHA" =~ ^[0-9a-fA-F]{40}$ ]]; then
    echo "error: --pr-base must be a 40-character commit SHA" >&2
    exit 2
  fi
  if ! git cat-file -e "${PR_BASE_SHA}^{commit}" 2>/dev/null; then
    echo "error: PR base commit is not present in the checked-out repository: $PR_BASE_SHA" >&2
    exit 2
  fi
  MODE="base"
  BASE_REF="$PR_BASE_SHA"
else
  if [[ -n "$REPO_PATH" ]]; then
    WORK_DIR="$REPO_PATH"
  else
    WORK_DIR=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
  fi
  cd "$WORK_DIR"
fi

detect_repo_identity() {
  local url=""
  for remote in upstream origin; do
    if url=$(git remote get-url "$remote" 2>/dev/null); then
      break
    fi
  done

  url="${url%%#*}"
  url="${url%%\?*}"
  url="${url%.git}"
  url="${url%/}"

  if [[ "$url" =~ ^https?://([^@]+@)?([^/:@]+)(:[0-9]+)?/([^/]+)/([^/]+)$ ]]; then
    GIT_HOST="${BASH_REMATCH[2]}"
    REPO_OWNER="${BASH_REMATCH[4]}"
    REPO_NAME="${BASH_REMATCH[5]}"
  elif [[ "$url" =~ ^ssh://([^@]+@)?([^:/]+)(:[0-9]+)?/([^/]+)/([^/]+)$ ]]; then
    GIT_HOST="${BASH_REMATCH[2]}"
    REPO_OWNER="${BASH_REMATCH[4]}"
    REPO_NAME="${BASH_REMATCH[5]}"
  elif [[ "$url" =~ ^([^@]+@)?([^:]+):([^/]+)/([^/]+)$ ]]; then
    GIT_HOST="${BASH_REMATCH[2]}"
    REPO_OWNER="${BASH_REMATCH[3]}"
    REPO_NAME="${BASH_REMATCH[4]}"
  fi
}

default_branch() {
  local ref
  for remote in upstream origin; do
    ref=$(git symbolic-ref "refs/remotes/${remote}/HEAD" 2>/dev/null || echo "")
    if [[ -n "$ref" ]]; then
      echo "${ref##*/}"
      return
    fi
    for candidate in main master; do
      if git rev-parse --verify "${remote}/${candidate}" &>/dev/null; then
        echo "${remote}/${candidate}"
        return
      fi
    done
  done
  echo "master"
}

detect_repo_identity
GIT_HOST="${GIT_HOST,,}"
if [[ "$REPO_OWNER" =~ ^[A-Za-z0-9_.-]+$ && "$REPO_NAME" =~ ^[A-Za-z0-9_.-]+$ && "$REPO_OWNER" != "." && "$REPO_OWNER" != ".." && "$REPO_NAME" != "." && "$REPO_NAME" != ".." ]]; then
  REPO="${REPO_OWNER}/${REPO_NAME}"
else
  GIT_HOST="unknown"
  REPO_OWNER="local"
  REPO_NAME="unknown"
  REPO="unknown"
fi
IS_ODH="false"
[[ "$REPO" == *opendatahub* ]] && IS_ODH="true"
IS_MAAS="false"
case "$REPO" in
  opendatahub-io/models-as-a-service|opendatahub-io/ai-gateway-controller|opendatahub-io/ai-gateway-operator)
    IS_MAAS="true"
    ;;
esac

LOCAL_BRANCH=$(git branch --show-current 2>/dev/null || echo "HEAD")
DB=$(default_branch)

[[ -z "$MODE" ]] && MODE="branch"

DIFF_ARGS=""
SOURCE_DESC=""
BASE_BRANCH=""
REVIEW_KEY=""

case "$MODE" in
  staged)
    DIFF_ARGS="--cached"
    SOURCE_DESC="staged changes"
    BASE_BRANCH=""
    ;;
  unstaged)
    DIFF_ARGS=""
    SOURCE_DESC="unstaged changes"
    BASE_BRANCH=""
    ;;
  branch)
    if ! DB_COMMIT=$(git rev-parse --verify --quiet "${DB}^{commit}"); then
      echo "error: unable to resolve default branch ref: $DB (fetch the default branch first)" >&2
      exit 2
    fi
    if ! MERGE_BASE=$(git merge-base HEAD "$DB_COMMIT"); then
      echo "error: unable to find merge base between HEAD and $DB" >&2
      exit 2
    fi
    DIFF_ARGS="${MERGE_BASE}..HEAD"
    SOURCE_DESC="branch ${LOCAL_BRANCH} vs ${DB} ($(git rev-parse --short "${MERGE_BASE}")..$(git rev-parse --short HEAD))"
    BASE_BRANCH="${DB##*/}"
    ;;
  base)
    if ! git rev-parse --verify --quiet "${BASE_REF}^{commit}" >/dev/null; then
      echo "error: unable to resolve base ref: ${BASE_REF}" >&2
      exit 2
    fi
    DIFF_ARGS="${BASE_REF}..HEAD"
    if [[ -n "$PR_NUMBER" ]]; then
      SOURCE_DESC="PR #${PR_NUMBER} ($(git rev-parse --short "${BASE_REF}")..$(git rev-parse --short HEAD))"
    else
      SOURCE_DESC="HEAD vs ${BASE_REF}"
    fi
    BASE_BRANCH="$BASE_REF"
    ;;
esac

if [[ -n "$PR_NUMBER" ]]; then
  REVIEW_KEY="$PR_NUMBER"
else
  REVIEW_KEY="${BASE_BRANCH:-$LOCAL_BRANCH}"
fi

# Get all changed files
if [[ "$MODE" == "unstaged" ]]; then
  FILES=$(git diff --name-only)
elif [[ "$MODE" == "staged" ]]; then
  FILES=$(git diff --cached --name-only)
else
  FILES=$(git diff --name-only $DIFF_ARGS)
fi

# Filter out generated files marked in .gitattributes
if [[ -f .gitattributes ]]; then
  GENERATED_PATTERNS=$(grep -E 'linguist-generated|^[^ ]+ .*generated' .gitattributes | awk '{print $1}' || true)
  if [[ -n "$GENERATED_PATTERNS" ]]; then
    FILTER_FILE=$(mktemp)
    echo "$GENERATED_PATTERNS" > "$FILTER_FILE"
    FILES=$(echo "$FILES" | grep -v -f "$FILTER_FILE" || true)
    rm -f "$FILTER_FILE"
  fi
fi

# Write full diff
if [[ "$MODE" == "unstaged" ]]; then
  git diff > "$REVIEW_DIR/full.diff"
elif [[ "$MODE" == "staged" ]]; then
  git diff --cached > "$REVIEW_DIR/full.diff"
else
  git diff $DIFF_ARGS > "$REVIEW_DIR/full.diff"
fi

DIFF_LINES=$(wc -l < "$REVIEW_DIR/full.diff")

# Per-file added/removed line counts (for triage without ad-hoc bash loops).
if [[ "$MODE" == "unstaged" ]]; then
  git diff --numstat > "$REVIEW_DIR/numstat.txt" 2>/dev/null || true
elif [[ "$MODE" == "staged" ]]; then
  git diff --cached --numstat > "$REVIEW_DIR/numstat.txt" 2>/dev/null || true
else
  git diff $DIFF_ARGS --numstat > "$REVIEW_DIR/numstat.txt" 2>/dev/null || true
fi

# Write per-dimension filtered diffs
if [[ "$MODE" == "unstaged" ]]; then
  git diff -- 'pkg/controller/' 'pkg/tenant/' 'internal/controller/' 'maas-controller/pkg/controller/' 'maas-controller/pkg/platform/' 'maas-controller/pkg/reconciler/' 'cmd/' 'maas-api/cmd/' 'maas-discovery/cmd/' > "$REVIEW_DIR/controller.diff" 2>/dev/null || true
  git diff -- 'pkg/apis/' 'api/' 'maas-api/internal/' '*_types.go' '*_types_func.go' '*_lifecycle.go' > "$REVIEW_DIR/api.diff" 2>/dev/null || true
  git diff -- 'config/' 'deployment/' 'maas-api/deploy/' 'maas-controller/deploy/' '*.yaml' '*.yml' 'params.env' ':!test/' ':!.github/' ':!docs/' > "$REVIEW_DIR/config.diff" 2>/dev/null || true
elif [[ "$MODE" == "staged" ]]; then
  git diff --cached -- 'pkg/controller/' 'pkg/tenant/' 'internal/controller/' 'maas-controller/pkg/controller/' 'maas-controller/pkg/platform/' 'maas-controller/pkg/reconciler/' 'cmd/' 'maas-api/cmd/' 'maas-discovery/cmd/' > "$REVIEW_DIR/controller.diff" 2>/dev/null || true
  git diff --cached -- 'pkg/apis/' 'api/' 'maas-api/internal/' '*_types.go' '*_types_func.go' '*_lifecycle.go' > "$REVIEW_DIR/api.diff" 2>/dev/null || true
  git diff --cached -- 'config/' 'deployment/' 'maas-api/deploy/' 'maas-controller/deploy/' '*.yaml' '*.yml' 'params.env' ':!test/' ':!.github/' ':!docs/' > "$REVIEW_DIR/config.diff" 2>/dev/null || true
else
  git diff $DIFF_ARGS -- 'pkg/controller/' 'pkg/tenant/' 'internal/controller/' 'maas-controller/pkg/controller/' 'maas-controller/pkg/platform/' 'maas-controller/pkg/reconciler/' 'cmd/' 'maas-api/cmd/' 'maas-discovery/cmd/' > "$REVIEW_DIR/controller.diff" 2>/dev/null || true
  git diff $DIFF_ARGS -- 'pkg/apis/' 'api/' 'maas-api/internal/' '*_types.go' '*_types_func.go' '*_lifecycle.go' > "$REVIEW_DIR/api.diff" 2>/dev/null || true
  git diff $DIFF_ARGS -- 'config/' 'deployment/' 'maas-api/deploy/' 'maas-controller/deploy/' '*.yaml' '*.yml' 'params.env' ':!test/' ':!.github/' ':!docs/' > "$REVIEW_DIR/config.diff" 2>/dev/null || true
fi

# Classify files
GO_FILES=$(echo "$FILES" | grep -E '\.go$' | grep -v '_test\.go$' || true)
TEST_FILES=$(echo "$FILES" | grep -E '(_test\.go$|^test/)' || true)
CONFIG_FILES=$(echo "$FILES" | grep -E '(^config/|^deployment/|^maas-api/deploy/|^maas-controller/deploy/|\.yaml$|\.yml$|kustomization|params\.env)' || true)
API_FILES=$(echo "$FILES" | grep -E '(^api/|^pkg/apis/|^maas-api/internal/|_types\.go$|_types_func\.go$|_lifecycle\.go$)' || true)
CI_FILES=$(echo "$FILES" | grep -E '(^\.github/|^Makefile$|^hack/)' || true)

# Observability is inferred from runtime behavior, not only direct condition/event/metric/log calls.
# Exclude artifacts that do not define runtime behavior; when uncertain, keep the file for reviewer judgment.
OBSERVABILITY_EXCLUDED_RE='(^test/|_test\.go$|\.md$|^docs/|^\.github/|(^|/)testdata/|(^|/)vendor/|zz_generated|\.pb\.go$|mock_[^/]*\.go$)'
OBSERVABILITY_FILES=$(echo "$FILES" | grep -Ev "$OBSERVABILITY_EXCLUDED_RE" || true)

# Fetch cross-repo reference files (small static files, always fetched)
mkdir -p "$REVIEW_DIR/refs"
curl -sfL "https://raw.githubusercontent.com/kubernetes/community/refs/heads/main/contributors/devel/sig-architecture/api-conventions.md" \
  > "$REVIEW_DIR/refs/k8s-api-conventions.md" 2>/dev/null || true
curl -sfL "https://raw.githubusercontent.com/opendatahub-io/architecture-context/refs/heads/main/overlays/0011-kserve-llm-d-architecture.md" \
  > "$REVIEW_DIR/refs/llmisvc-architecture.md" 2>/dev/null || true
curl -sfL "https://raw.githubusercontent.com/kserve/kserve/refs/heads/master/config/llmisvcconfig/config-llm-router-route.yaml" \
  > "$REVIEW_DIR/refs/httproute-config.yaml" 2>/dev/null || true
curl -sfL "https://raw.githubusercontent.com/opendatahub-io/odh-model-controller/refs/heads/incubating/internal/controller/resources/template/authpolicy_llm_isvc_userdefined.yaml" \
  > "$REVIEW_DIR/refs/authpolicy-template.yaml" 2>/dev/null || true

# Write metadata JSON (no diff embedded — diffs are separate files)
to_json_array() {
  local input="$1"
  if [[ -z "$input" ]]; then
    echo "[]"
  else
    echo "$input" | jq -R . | jq -s .
  fi
}

jq -n \
  --arg scripts_dir "$SCRIPTS_DIR" \
  --arg git_host "$GIT_HOST" \
  --arg repo_owner "$REPO_OWNER" \
  --arg repo_name "$REPO_NAME" \
  --arg pr_number "$PR_NUMBER" \
  --arg base_branch "$BASE_BRANCH" \
  --arg review_key "$REVIEW_KEY" \
  --arg repo "$REPO" \
  --arg is_odh "$IS_ODH" \
  --arg is_maas "$IS_MAAS" \
  --arg branch "$LOCAL_BRANCH" \
  --arg source_desc "$SOURCE_DESC" \
  --arg work_dir "$WORK_DIR" \
  --arg review_dir "$REVIEW_DIR" \
  --argjson diff_lines "$DIFF_LINES" \
  --argjson files "$(to_json_array "$FILES")" \
  --argjson go_files "$(to_json_array "$GO_FILES")" \
  --argjson test_files "$(to_json_array "$TEST_FILES")" \
  --argjson config_files "$(to_json_array "$CONFIG_FILES")" \
  --argjson api_files "$(to_json_array "$API_FILES")" \
  --argjson ci_files "$(to_json_array "$CI_FILES")" \
  --argjson observability_files "$(to_json_array "$OBSERVABILITY_FILES")" \
  '{
    scripts_dir: $scripts_dir,
    git_host: $git_host,
    repo_owner: $repo_owner,
    repo_name: $repo_name,
    pr_number: $pr_number,
    base_branch: $base_branch,
    review_key: $review_key,
    repo: $repo,
    is_odh: ($is_odh == "true"),
    is_maas: ($is_maas == "true"),
    branch: $branch,
    source_desc: $source_desc,
    work_dir: $work_dir,
    review_dir: $review_dir,
    diff_lines: $diff_lines,
    files: $files,
    go_files: $go_files,
    test_files: $test_files,
    config_files: $config_files,
    api_files: $api_files,
    ci_files: $ci_files,
    observability_files: $observability_files
  }' > "$REVIEW_DIR/metadata.json"

# Output the path — the orchestrator reads this with the Read tool
echo "$REVIEW_DIR/metadata.json"

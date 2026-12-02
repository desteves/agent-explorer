#!/usr/bin/env bash
# Build and deploy the agent through the Atlas Agent Engine API, following
# https://www.mongodb.com/docs/agentengine/deploy/ci-cd/ :
#   archive -> archive-init -> upload -> start -> poll build -> deploy -> verify deployment
# Written for GitHub Actions but runnable locally. Credentials come ONLY from the environment.
#
# Required env:
#   AGENTENGINE_CLIENT_ID, AGENTENGINE_CLIENT_SECRET   service-account credentials
#   AGENTENGINE_PROJECT_ID, AGENTENGINE_WORKSPACE_ID   target project and ARCHIVE-source workspace
#   AGENT_DIR                                          directory containing agent.yaml
#   COMMIT_SHA, BRANCH                                 recorded on the build (reproducibility)
# Optional env:
#   AGENTENGINE_BASE_URL        default https://agentengine.mongodb.com
#   BUILD_TIMEOUT_SECONDS       default 1800
#   DEPLOY_TIMEOUT_SECONDS      default 900
#   POLL_INTERVAL_SECONDS       default 5
#   BUILD_LABEL                 default ci-<timestamp>
#   DRY_RUN=1                   validate and create the archive, then stop before any network call
set -euo pipefail

BASE_URL="${AGENTENGINE_BASE_URL:-https://agentengine.mongodb.com}"
BUILD_TIMEOUT_SECONDS="${BUILD_TIMEOUT_SECONDS:-1800}"
DEPLOY_TIMEOUT_SECONDS="${DEPLOY_TIMEOUT_SECONDS:-900}"
POLL_INTERVAL_SECONDS="${POLL_INTERVAL_SECONDS:-5}"
BUILD_LABEL="${BUILD_LABEL:-ci-$(date -u +%Y%m%dT%H%M%SZ)}"
DRY_RUN="${DRY_RUN:-0}"

log() { printf '%s\n' "$*" >&2; }
die() { log "error: $*"; exit 1; }
mask() { if [[ -n "${GITHUB_ACTIONS:-}" ]]; then printf '::add-mask::%s\n' "$1"; fi; }

for var in AGENTENGINE_PROJECT_ID AGENTENGINE_WORKSPACE_ID AGENT_DIR COMMIT_SHA BRANCH; do
  [[ -n "${!var:-}" ]] || die "$var is required"
done
if [[ "$DRY_RUN" != "1" ]]; then
  for var in AGENTENGINE_CLIENT_ID AGENTENGINE_CLIENT_SECRET; do
    [[ -n "${!var:-}" ]] || die "$var is required"
  done
fi
for tool in curl jq tar; do command -v "$tool" >/dev/null || die "$tool is required"; done
[[ -f "$AGENT_DIR/agent.yaml" ]] || die "$AGENT_DIR/agent.yaml not found (AGENT_DIR must be the agent directory)"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/agentengine-deploy.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
umask 077

# --- 1. Version hygiene: the release tag, agent.yaml and main.py must agree -------------------
VERSION="$(awk '/^version:/ {print $2; exit}' "$AGENT_DIR/agent.yaml")"
[[ -n "$VERSION" ]] || die "no version: found in $AGENT_DIR/agent.yaml"
if [[ "${GITHUB_REF_TYPE:-}" == "tag" ]]; then
  [[ "${GITHUB_REF_NAME#v}" == "$VERSION" ]] \
    || die "tag ${GITHUB_REF_NAME} does not match agent.yaml version ${VERSION}. Bump the version, commit, and re-tag."
fi
APP_VERSIONS="$(grep -rhoE 'app_version="[^"]*"' "$AGENT_DIR/src" 2>/dev/null | sort -u || true)"
if [[ -n "$APP_VERSIONS" && "$APP_VERSIONS" != "app_version=\"$VERSION\"" ]]; then
  die "app_version in source (${APP_VERSIONS}) does not match agent.yaml version ${VERSION}"
fi
log "Deploying version ${VERSION} (commit ${COMMIT_SHA}, ref ${BRANCH})"

# --- 2. Archive the agent directory (the platform builds exactly this archive) ----------------
ARCHIVE="$WORK_DIR/agent.tar.gz"
tar --exclude='.venv' --exclude='__pycache__' --exclude='.agentengine' --exclude='.env' \
    --exclude='.env.*' --exclude='.git' --exclude='.pytest_cache' --exclude='.ruff_cache' \
    --exclude='.pyright' -czf "$ARCHIVE" -C "$AGENT_DIR" .
log "Archive: $(du -h "$ARCHIVE" | cut -f1)"

if [[ "$DRY_RUN" == "1" ]]; then
  log "DRY_RUN=1: archive created and version checks passed; no network calls made."
  tar -tzf "$ARCHIVE" | head -20 >&2
  exit 0
fi

# --- 3. Access token (valid 1 hour; request a fresh one every run) -----------------------------
# Credentials go through a curl config on stdin so they never appear in process arguments.
TOKEN="$(printf 'user = "%s:%s"\n' "$AGENTENGINE_CLIENT_ID" "$AGENTENGINE_CLIENT_SECRET" \
  | curl -sS --fail-with-body -K - -X POST "$BASE_URL/api/v1/oauth/token" -d 'grant_type=client_credentials' \
  | jq -r '.access_token // empty')"
[[ -n "$TOKEN" ]] || die "could not obtain an access token (check the client id/secret and that the service account is active)"
mask "$TOKEN"
HEADER_FILE="$WORK_DIR/auth-header"
printf 'Authorization: Bearer %s\n' "$TOKEN" > "$HEADER_FILE"
unset TOKEN

WS_URL="$BASE_URL/api/v1/projects/$AGENTENGINE_PROJECT_ID/workspaces/$AGENTENGINE_WORKSPACE_ID"
API_STATUS=""
API_BODY=""
api() { # api METHOD PATH [JSON_BODY]; sets API_STATUS and API_BODY (call directly, not in a subshell)
  local method="$1" path="$2" body="${3:-}" out
  out="$WORK_DIR/response"
  local args=(-sS -X "$method" -o "$out" -w '%{http_code}' -H "@$HEADER_FILE" "$WS_URL$path")
  if [[ -n "$body" ]]; then args+=(-H 'Content-Type: application/json' -d "$body"); fi
  API_STATUS="$(curl "${args[@]}")"
  API_BODY="$(cat "$out")"
}
fail_api() { die "$1 failed: HTTP $API_STATUS: $API_BODY"; }

# --- 4. archive-init -> upload -----------------------------------------------------------------
INIT_BODY="$(jq -n --arg label "$BUILD_LABEL" --arg sha "$COMMIT_SHA" --arg branch "$BRANCH" \
  '{label: $label, git_info: {commit_sha: $sha, branch: $branch, dirty: false}, build_target: {subdirectory: ""}, auto_deploy: false}')"
api POST /builds/archive-init "$INIT_BODY"
if [[ "$API_STATUS" == "401" ]]; then
  # Diagnostics for auth failures: token claims (never the token) and a read call with the same header.
  log "diagnostics: token claims (token not shown)"
  sed 's/^Authorization: Bearer //' "$HEADER_FILE" \
    | jq -cR 'split(".")[1] | gsub("-";"+") | gsub("_";"/") | @base64d | fromjson | {iss,aud,sub,iat,exp,now: now}' >&2 \
    || log "(token is not a decodable JWT)"
  DIAG_CODE="$(curl -sS -o /dev/null -w '%{http_code}' -H "@$HEADER_FILE" "$WS_URL/builds" || true)"
  log "diagnostics: GET builds with the same token -> HTTP ${DIAG_CODE}"
fi
[[ "$API_STATUS" == "201" ]] || fail_api "archive-init (a 409 UNSUPPORTED_SOURCE_TYPE means the workspace is GitHub-connected; use an archive-source workspace)"
BUILD_ID="$(jq -r '.build_id' <<<"$API_BODY")"
UPLOAD_URL="$(jq -r '.upload_url' <<<"$API_BODY")"
[[ "$BUILD_ID" != "null" && "$UPLOAD_URL" != "null" ]] || fail_api "archive-init (unexpected response)"
mask "$UPLOAD_URL"
log "Build record: $BUILD_ID"

# The presigned URL is the credential: no Authorization header on the upload. It is signed with
# SignedHeaders=host;if-none-match, so the PUT must send `If-None-Match: *` (the docs example omits it).
UP_CODE="$(curl -sS -o "$WORK_DIR/upload-response" -w '%{http_code}' -X PUT --upload-file "$ARCHIVE" \
  -H 'Content-Type: application/gzip' -H 'If-None-Match: *' "$UPLOAD_URL" || true)"
if [[ "$UP_CODE" != 200 ]]; then
  # S3-style error bodies name the cause (SignatureDoesNotMatch, AccessDenied, ExpiredToken); they contain no credentials.
  UP_BODY="$(tr '\n' ' ' < "$WORK_DIR/upload-response")"
  log "upload response (HTTP ${UP_CODE}): $(sed -n 's#.*<Code>\([^<]*\)</Code>.*#\1#p' <<<"$UP_BODY" | head -c 200)"
  log "canonical request S3 computed: $(sed -n 's#.*<CanonicalRequest>\(.*\)</CanonicalRequest>.*#\1#p' <<<"$UP_BODY" | sed 's/&#10;/ | /g' | head -c 1800)"
  log "signed headers: $(sed -n 's#.*<SignedHeaders>\([^<]*\)</SignedHeaders>.*#\1#p' <<<"$UP_BODY" | head -c 300)"
  die "archive upload failed (HTTP ${UP_CODE}; the presigned URL may have expired; re-run)"
fi

# --- 5. start (handle the duplicate-build guard) -----------------------------------------------
api POST "/builds/$BUILD_ID/start"
if [[ "$API_STATUS" == "409" && "$(jq -r '.code // empty' <<<"$API_BODY")" == "BUILD_ALREADY_ACTIVE" ]]; then
  EXISTING="$(jq -r '.details.existing_build_id // empty' <<<"$API_BODY")"
  if [[ -z "$EXISTING" ]]; then
    api GET "/builds?limit=100"
    EXISTING="$(jq -r --arg c "$COMMIT_SHA" '[.builds[] | select(.commit_sha == $c)
      | select(.status == "queued" or .status == "in_progress" or .status == "waiting")][0].build_id // empty' <<<"$API_BODY")"
  fi
  [[ -n "$EXISTING" ]] || die "a build for this commit is already active but its id could not be found"
  log "A build for this commit is already running; following $EXISTING instead"
  BUILD_ID="$EXISTING"
elif [[ "$API_STATUS" != "202" ]]; then
  fail_api "build start"
fi

# --- 6. Poll the build -------------------------------------------------------------------------
elapsed=0
while true; do
  api GET "/builds/$BUILD_ID"
  [[ "$API_STATUS" == "200" ]] || fail_api "build status"
  status="$(jq -r '.status' <<<"$API_BODY")"
  case "$status" in
    succeeded) break ;;
    failed|cancelled) die "build $BUILD_ID ended with status $status: $(jq -r '.error_message // "no message"' <<<"$API_BODY")" ;;
  esac
  (( elapsed < BUILD_TIMEOUT_SECONDS )) || die "timed out after ${BUILD_TIMEOUT_SECONDS}s waiting for build $BUILD_ID (status: $status)"
  sleep "$POLL_INTERVAL_SECONDS"; elapsed=$(( elapsed + POLL_INTERVAL_SECONDS ))
done
log "Build $BUILD_ID succeeded (lockfile_mode: $(jq -r '.lockfile_mode // "n/a"' <<<"$API_BODY"))"

# --- 7. Deploy ---------------------------------------------------------------------------------
api POST /deployments "$(jq -n --arg b "$BUILD_ID" '{build_id: $b}')"
[[ "$API_STATUS" == "202" ]] || fail_api "deploy (409 DEPLOY_IN_PROGRESS: another deployment is running; 400 INVALID_BUILD_STATE: the build did not succeed)"
DEPLOYMENT_ID="$(jq -r '.deployment_id' <<<"$API_BODY")"
log "Deployment accepted: $DEPLOYMENT_ID"

# --- 8. Verify THIS deployment is healthy (not a previous one that is still current) -----------
elapsed=0
while true; do
  api GET /deployments/current
  if [[ "$API_STATUS" == "200" ]]; then
    dep="$(jq -r '.deployment_id // empty' <<<"$API_BODY")"
    status="$(jq -r '.status // empty' <<<"$API_BODY")"
    if [[ "$dep" == "$DEPLOYMENT_ID" ]]; then
      # The CLI reports `succeeded` while the CI/CD docs show `successful`; accept either.
      if [[ "$status" != "${LAST_STATUS:-}" ]]; then log "Deployment status: $status"; LAST_STATUS="$status"; fi
      if jq -e '(.status == "successful" or .status == "succeeded") and ((.components // []) | all(.available == true and .ready_replicas == .replicas)) and ((.health.available // true) == true)' \
          <<<"$API_BODY" >/dev/null; then
        break
      fi
      case "$status" in failed|rolled_back|cancelled) die "deployment $DEPLOYMENT_ID ended with status $status" ;; esac
    fi
  fi
  if (( elapsed >= DEPLOY_TIMEOUT_SECONDS )); then
    log "last /deployments/current response: $(jq -c '{deployment_id,status,health,components}' <<<"$API_BODY" 2>/dev/null | head -c 1500)"
  fi
  (( elapsed < DEPLOY_TIMEOUT_SECONDS )) || die "timed out after ${DEPLOY_TIMEOUT_SECONDS}s waiting for deployment $DEPLOYMENT_ID to become healthy"
  sleep "$POLL_INTERVAL_SECONDS"; elapsed=$(( elapsed + POLL_INTERVAL_SECONDS ))
done
log "Deployment $DEPLOYMENT_ID is healthy"

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "### Agent deployed"
    echo "| | |"; echo "|---|---|"
    echo "| Version | \`$VERSION\` |"
    echo "| Commit | \`$COMMIT_SHA\` |"
    echo "| Build | \`$BUILD_ID\` |"
    echo "| Deployment | \`$DEPLOYMENT_ID\` |"
  } >> "$GITHUB_STEP_SUMMARY"
fi

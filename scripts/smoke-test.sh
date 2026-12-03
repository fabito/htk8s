#!/usr/bin/env bash
# Smoke tests for a running htk8s deployment.
#
# Usage: scripts/smoke-test.sh [http|stability|all]
#
#   http       Request every app through the Traefik ingress, under its base
#              path. The *arr apps are called with the shared API key from the
#              arr-apps-api-key ConfigMap, and must reject a wrong key with 401.
#   stability  Wait a while, then fail if any pod is not ready or any container
#              (including init containers) has restarted.
#   all        Both, in that order (default).
#
# Environment:
#   NAMESPACE          namespace the apps run in (default: htpc)
#   BASE_URL           ingress URL (default: the Traefik LoadBalancer address)
#   API_KEY            *arr API key (default: read from the ConfigMap)
#   CHECK_TIMEOUT      total seconds the HTTP checks may spend waiting for apps
#                      that are still starting (no connection, 502, 503, 504);
#                      once it is used up, each remaining check gets one
#                      attempt (default: 180)
#   CONFIRM_SECONDS    how long any other wrong status (401, 403, 404, 500,
#                      ...) must persist before the check fails (default: 15)
#   STABILITY_SECONDS  seconds to wait before the stability check (default: 60)

set -o errexit -o nounset -o pipefail

NAMESPACE="${NAMESPACE:-htpc}"
CHECK_TIMEOUT="${CHECK_TIMEOUT:-180}"
STABILITY_SECONDS="${STABILITY_SECONDS:-60}"
CONFIRM_SECONDS="${CONFIRM_SECONDS:-15}"

# Statuses that mean "not up yet": no connection, or Traefik can't reach the app.
STARTING_STATUSES='000|502|503|504'

# "<app> <path>": API endpoints that need the shared API key.
ARR_APPS=(
  "sonarr /sonarr/api/v3/system/status"
  "radarr /radarr/api/v3/system/status"
  "lidarr /lidarr/api/v1/system/status"
  "prowlarr /prowlarr/api/v1/system/status"
  "readarr /readarr/api/v1/system/status"
)

# "<app> <path>": pages that must answer 2xx without credentials.
WEB_APPS=(
  "bazarr /bazarr/"
  "kavita /kavita/api/health"
  "transmission /transmission/web/"
  "jellyfin /health"
)

log() { echo "$(date +%H:%M:%S) $*"; }

resolve_base_url() {
  if [ -n "${BASE_URL:-}" ]; then return; fi
  local ip="" waited=0
  until [ -n "$ip" ]; do
    ip=$(kubectl get svc traefik -n kube-system \
      -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
    if [ -z "$ip" ] && [ "$waited" -ge 60 ]; then
      log "Traefik has no LoadBalancer address after 60s, falling back to localhost"
      ip=localhost
    elif [ -z "$ip" ]; then
      sleep 5
      waited=$((waited + 5))
    fi
  done
  BASE_URL="http://${ip}"
}

resolve_api_key() {
  if [ -n "${API_KEY:-}" ]; then return; fi
  API_KEY=$(kubectl get configmap -n "$NAMESPACE" -o json \
    | jq -r '.items[] | select(.metadata.name | startswith("arr-apps-api-key")) | .data.api_key' \
    | head -n 1)
  if [ -z "$API_KEY" ]; then
    log "FAIL could not read api_key from the arr-apps-api-key ConfigMap in $NAMESPACE"
    exit 1
  fi
}

# expect_status <label> <expected status regex> <deadline> <path> [curl args...]
# Always makes at least one attempt. While the app is still starting, retries
# until $SECONDS reaches the deadline; any other wrong status fails once it has
# persisted for CONFIRM_SECONDS.
expect_status() {
  local label="$1" expected="$2" deadline="$3" path="$4"
  shift 4
  local started=$SECONDS wrong_since="" code
  while :; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$@" "${BASE_URL}${path}" || true)
    if [[ "$code" =~ ^${expected}$ ]]; then
      log "PASS $label: GET $path -> $code"
      return 0
    fi
    if [[ "$code" =~ ^(${STARTING_STATUSES})$ ]]; then
      wrong_since=""
    elif [ -z "$wrong_since" ]; then
      wrong_since=$SECONDS
    fi
    if [ "$SECONDS" -ge "$deadline" ] \
      || { [ -n "$wrong_since" ] && [ $((SECONDS - wrong_since)) -ge "$CONFIRM_SECONDS" ]; }; then
      log "FAIL $label: GET $path -> $code (expected $expected, gave up after $((SECONDS - started))s)"
      return 1
    fi
    sleep 5
  done
}

run_http_checks() {
  resolve_base_url
  resolve_api_key
  log "Checking apps through ${BASE_URL} (retry budget ${CHECK_TIMEOUT}s)"

  # One budget shared by all checks, so a few broken apps can't add up to a
  # very long run.
  local deadline=$((SECONDS + CHECK_TIMEOUT))
  local failures=0 entry app path
  for entry in "${ARR_APPS[@]}"; do
    read -r app path <<<"$entry"
    expect_status "$app" 200 "$deadline" "$path" -H "X-Api-Key: ${API_KEY}" \
      || failures=$((failures + 1))
  done
  # The apps are up by now, so a short timeout is enough.
  for entry in "${ARR_APPS[@]}"; do
    read -r app path <<<"$entry"
    expect_status "$app (wrong key)" 401 $((SECONDS + 10)) "$path" -H "X-Api-Key: wrong-key" \
      || failures=$((failures + 1))
  done
  for entry in "${WEB_APPS[@]}"; do
    read -r app path <<<"$entry"
    expect_status "$app" '2[0-9][0-9]' "$deadline" "$path" -L \
      || failures=$((failures + 1))
  done

  if [ "$failures" -gt 0 ]; then
    log "$failures HTTP check(s) failed"
    return 1
  fi
  log "All HTTP checks passed"
}

run_stability_check() {
  log "Waiting ${STABILITY_SECONDS}s before checking pod stability"
  sleep "$STABILITY_SECONDS"
  kubectl get pods -n "$NAMESPACE"

  local problems
  problems=$(kubectl get pods -n "$NAMESPACE" -o json | jq -r '
    .items[] | .metadata.name as $pod |
    (
      ((.status.initContainerStatuses // []) + (.status.containerStatuses // []))[]
      | select(.restartCount > 0)
      | "\($pod)/\(.name) restarted \(.restartCount) time(s), last exit: \(.lastState.terminated.reason // "unknown") (code \(.lastState.terminated.exitCode // "?"))"
    ),
    (
      select([.status.conditions[]? | select(.type == "Ready" and .status == "True")] | length == 0)
      | "\($pod) is not ready (phase \(.status.phase))"
    )')

  if [ -n "$problems" ]; then
    while IFS= read -r line; do log "FAIL $line"; done <<<"$problems"
    return 1
  fi
  log "PASS all pods ready, no container restarts"
}

case "${1:-all}" in
  http) run_http_checks ;;
  stability) run_stability_check ;;
  all)
    run_http_checks
    run_stability_check
    ;;
  *)
    echo "usage: $0 [http|stability|all]" >&2
    exit 2
    ;;
esac

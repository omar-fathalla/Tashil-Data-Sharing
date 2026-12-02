#!/usr/bin/env bash
# Unit tests for wait_ci_flutter_before_smoke.sh defaults / heartbeat wiring.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/wait_ci_flutter_before_smoke.sh"
PASS=0
FAIL=0

assert_contains() {
  local hay="$1" needle="$2" msg="$3"
  if printf '%s' "$hay" | grep -Fq -- "$needle"; then
    PASS=$((PASS + 1))
    echo "ok - $msg"
  else
    FAIL=$((FAIL + 1))
    echo "FAIL - $msg (missing '$needle' in: $hay)" >&2
  fi
}

src="$(cat "$SCRIPT")"
assert_contains "$src" "WAIT_CI_FLUTTER_DEADLINE_MIN:-40" "default deadline 40m (≤ job timeout)"
assert_contains "$src" "ci_mac_diag.sh" "uses ci_mac_diag heartbeat"
assert_contains "$src" "wait-ci-flutter-poll-" "heartbeat label per poll"

# Missing token fails fast (no hang).
set +e
out="$(GITHUB_REPOSITORY=o/r GITHUB_SHA=abc123 env -u GH_TOKEN -u GITHUB_TOKEN \
  bash "$SCRIPT" 2>&1)"
rc=$?
set -e
assert_contains "$out" "GH_TOKEN/GITHUB_TOKEN required" "requires token"
[[ "$rc" -ne 0 ]]
PASS=$((PASS + 1))
echo "ok - exits non-zero without token"

# --- Behavioural tests with a mocked gh (no network) -------------------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
cat >"$TMP/bin/gh" <<'MOCK'
#!/usr/bin/env bash
# Routes by subcommand/URL to fixture files; MOCK_*_RC sets exit codes.
case "$1" in
  api)
    case "$2" in
      *"/jobs"*) cat "${MOCK_JOBS:?}" ;;
      *"/actions/runs?"*) cat "${MOCK_RUNS_API:?}"; exit "${MOCK_RUNS_API_RC:-0}" ;;
    esac ;;
  run) cat "${MOCK_RUN_LIST:?}"; exit "${MOCK_RUN_LIST_RC:-0}" ;;
esac
MOCK
chmod +x "$TMP/bin/gh"

SHA=3cb79efd648e87ec92267b22984a2d85be09d6e8
echo '{"total_count":0,"workflow_runs":[]}' >"$TMP/runs_empty.json"
echo '[]' >"$TMP/list_empty.json"
echo '{"jobs":[]}' >"$TMP/jobs_none.json"
cat >"$TMP/runs_found.json" <<JSON
{"total_count":2,"workflow_runs":[
 {"id":111,"path":".github/workflows/playwright_smoke.yml","status":"in_progress","conclusion":null},
 {"id":46929189440,"path":".github/workflows/ci.yml","event":"pull_request","status":"completed","conclusion":"success"}]}
JSON
cat >"$TMP/jobs_done.json" <<JSON
{"jobs":[{"name":"test-flutter (1)","status":"completed","conclusion":"success"},
 {"name":"test-flutter (2)","status":"completed","conclusion":"success"},
 {"name":"test-flutter-gate","status":"completed","conclusion":"success"}]}
JSON
cat >"$TMP/jobs_running.json" <<JSON
{"jobs":[{"name":"test-flutter (1)","status":"in_progress","conclusion":null}]}
JSON
echo '[{"databaseId":46929189440,"status":"completed","conclusion":"success"}]' >"$TMP/list_found.json"

# run_gate <name> -> sets out / rc; extra env via caller prefix.
run_gate() {
  set +e
  out="$(PATH="$TMP/bin:$PATH" GITHUB_REPOSITORY=o/r GITHUB_SHA=f7431f2 HEAD_SHA=$SHA \
    GH_TOKEN=x WAIT_CI_FLUTTER_POLL_SEC=0 WAIT_CI_FLUTTER_NO_RUN_SEC=0 \
    MOCK_JOBS="$TMP/jobs_none.json" MOCK_RUNS_API="$TMP/runs_empty.json" \
    MOCK_RUN_LIST="$TMP/list_empty.json" "$@" bash "$SCRIPT" 2>&1)"
  rc=$?
  set -e
}
assert_rc() {
  if [[ "$rc" -eq "$1" ]]; then PASS=$((PASS + 1)); echo "ok - $2"
  else FAIL=$((FAIL + 1)); echo "FAIL - $2 (rc=$rc, want $1): $out" >&2; fi
}

# found: pull_request-triggered ci.yml run located via REST head_sha lookup.
run_gate env MOCK_RUNS_API="$TMP/runs_found.json" MOCK_JOBS="$TMP/jobs_done.json"
assert_rc 0 "found: ci.yml run for head SHA proceeds"
assert_contains "$out" "CI run=46929189440" "found: picked the ci.yml run, not the smoke run"
assert_contains "$out" "proceeding" "found: reports completed test-flutter"

# found while in progress: safe to proceed.
run_gate env MOCK_RUNS_API="$TMP/runs_found.json" MOCK_JOBS="$TMP/jobs_running.json"
assert_rc 0 "found: in-progress test-flutter proceeds"

# fallback: REST lookup empty/failing but gh run list finds it.
run_gate env MOCK_RUNS_API="$TMP/runs_empty.json" MOCK_RUN_LIST="$TMP/list_found.json" \
  MOCK_JOBS="$TMP/jobs_done.json"
assert_rc 0 "fallback: gh run list finds run when REST lookup is empty"
run_gate env MOCK_RUNS_API="$TMP/runs_empty.json" MOCK_RUNS_API_RC=1 \
  MOCK_RUN_LIST="$TMP/list_found.json" MOCK_JOBS="$TMP/jobs_done.json"
assert_rc 0 "fallback: REST api error does not abort the gate"

# not found / empty list: fail fast with raw responses and a clear error.
run_gate env
assert_rc 1 "empty list: fails fast instead of polling to the deadline"
assert_contains "$out" "No 'ci.yml' run found for head $SHA" "empty list: clear error message"
assert_contains "$out" '"workflow_runs":[]' "empty list: logs raw API response"

# not found only because the only run is another workflow's.
run_gate env MOCK_RUNS_API="$TMP/runs_found.json" MOCK_JOBS="$TMP/jobs_none.json" \
  WAIT_CI_FLUTTER_WORKFLOW_FILE=other.yml
assert_rc 1 "not found: runs from other workflows are ignored"

# not found yet, within grace: keeps polling then times out via deadline (no loop forever).
run_gate env WAIT_CI_FLUTTER_NO_RUN_SEC=3600 WAIT_CI_FLUTTER_DEADLINE_MIN=0
assert_rc 1 "empty list within grace: exits at overall deadline"
assert_contains "$out" "Timed out waiting for CI test-flutter" "deadline: timeout message"

echo ""
echo "passed=$PASS failed=$FAIL"
[[ "$FAIL" -eq 0 ]]

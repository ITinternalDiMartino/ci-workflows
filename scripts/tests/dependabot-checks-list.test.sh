#!/bin/sh
# Suite di scripts/dependabot-checks-list.sh.
#
# Ogni caso passa allo script le pagine di check-runs e di status e controlla la
# lista stampata e l'exit code.
#
# Uso: scripts/tests/dependabot-checks-list.test.sh
# Ambiente:
#   TEST_SHELL  la shell con cui lanciare lo script (default: dash se c'è,
#               altrimenti sh)
#
# Dipendenze: jq.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../dependabot-checks-list.sh"
if [ -z "${TEST_SHELL:-}" ]; then
  if command -v dash > /dev/null 2>&1; then TEST_SHELL='dash'; else TEST_SHELL='sh'; fi
fi

SELF='Dependabot Merge When Green'
RUN_ID=100
NO_STATUS='[{"statuses":[]}]'

PASSED=0
FAILED=0
CURRENT_FAILED=''
OUT=""
RC=""

fail() {
  CURRENT_FAILED=1
  echo "    ✗ $*"
}

# Lancia lo script con le pagine di check-runs ($1) e di status ($2).
list() {
  OUT="$(printf '%s\n%s' "$1" "$2" | "$TEST_SHELL" "$SCRIPT" "$RUN_ID" "$SELF" 2> /dev/null)"
  RC=$?
}

expect() {
  [ "$RC" = "$2" ] || fail "exit code $RC, atteso $2"
  [ "$OUT" = "$1" ] || fail "lista '$OUT', attesa '$1'"
}

# run <nome> <status> <conclusion> <run-id>
run() {
  printf '{"name":"%s","status":"%s","conclusion":"%s","details_url":"https://github.com/o/r/actions/runs/%s/job/1"}' "$1" "$2" "$3" "$4"
}

item() {
  printf '{"name":"%s","bucket":"%s","workflow":"%s"}' "$1" "$2" "$3"
}

expect_bucket() {
  list "[{\"check_runs\":[$(run PHPStan "$1" "$2" 7)]}]" "$NO_STATUS"
  expect "[$(item PHPStan "$3" '')]" 0
}

test_conclusions_become_buckets() {
  expect_bucket completed success pass
  expect_bucket completed skipped skipping
  expect_bucket completed neutral skipping
  expect_bucket completed cancelled cancel
  expect_bucket completed failure fail
  expect_bucket completed timed_out fail
  expect_bucket completed action_required fail
  expect_bucket completed startup_failure fail
  expect_bucket in_progress '' pending
  expect_bucket queued '' pending
}

test_own_run_is_marked() {
  list "[{\"check_runs\":[$(run 'dependabot / merge' in_progress '' 100),$(run PHPStan completed success 7)]}]" "$NO_STATUS"
  expect "[$(item 'dependabot / merge' pending "$SELF"),$(item PHPStan pass '')]" 0
}

# Un run precedente dello stesso workflow, annullato, non deve bloccare il merge.
test_previous_own_run_is_marked() {
  list "[{\"check_runs\":[$(run 'dependabot / merge' in_progress '' 100),$(run 'dependabot / merge' completed cancelled 99)]}]" "$NO_STATUS"
  expect "[$(item 'dependabot / merge' pending "$SELF"),$(item 'dependabot / merge' cancel "$SELF")]" 0
}

test_run_id_is_not_matched_by_prefix() {
  list "[{\"check_runs\":[$(run PHPStan completed success 1001)]}]" "$NO_STATUS"
  expect "[$(item PHPStan pass '')]" 0
}

test_all_pages_are_read() {
  list "[{\"check_runs\":[$(run A completed success 7)]},{\"check_runs\":[$(run B completed failure 8)]}]" "$NO_STATUS"
  expect "[$(item A pass ''),$(item B fail '')]" 0
}

test_statuses_are_listed() {
  list '[{"check_runs":[]}]' '[{"statuses":[{"context":"a","state":"success"},{"context":"b","state":"pending"},{"context":"c","state":"error"}]}]'
  expect "[$(item a pass ''),$(item b pending ''),$(item c fail '')]" 0
}

test_no_checks_is_an_empty_list() {
  list '[{"check_runs":[]}]' "$NO_STATUS"
  expect '[]' 0
}

# --- errori -------------------------------------------------------------------

test_missing_document_is_an_error() {
  list '[{"check_runs":[]}]' ''
  expect '' 2
}

test_api_error_is_an_error() {
  list '[{"message":"Resource not accessible by integration"}]' "$NO_STATUS"
  expect '' 2
}

test_missing_arguments_is_usage() {
  OUT="$(printf '[]' | "$TEST_SHELL" "$SCRIPT" 2>&1)"
  RC=$?
  [ "$RC" = 2 ] || fail "exit code $RC, atteso 2"
  case "$OUT" in
    *"uso:"*) ;;
    *) fail "nell'output manca l'uso" ;;
  esac
}

# --- esecuzione ---------------------------------------------------------------

TESTS="$(grep -oE '^test_[a-z0-9_]+\(\)' "$0" | tr -d '()')"
for t in $TESTS; do
  CURRENT_FAILED=''
  echo "• $t"
  "$t"
  if [ -n "$CURRENT_FAILED" ]; then
    FAILED=$((FAILED + 1))
    printf '%s\n' "$OUT" | sed 's/^/      | /'
  else
    PASSED=$((PASSED + 1))
  fi
done

echo
echo "superati: $PASSED · falliti: $FAILED"
[ "$FAILED" -eq 0 ]

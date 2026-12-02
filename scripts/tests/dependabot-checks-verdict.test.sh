#!/bin/sh
# Suite di scripts/dependabot-checks-verdict.sh.
#
# Ogni caso passa allo script il JSON di 'gh pr checks --json name,bucket,workflow'
# e controlla il verdetto stampato e l'exit code.
#
# Uso: scripts/tests/dependabot-checks-verdict.test.sh
# Ambiente:
#   TEST_SHELL  la shell con cui lanciare lo script (default: dash se c'è,
#               altrimenti sh)
#
# Dipendenze: jq.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../dependabot-checks-verdict.sh"
if [ -z "${TEST_SHELL:-}" ]; then
  if command -v dash > /dev/null 2>&1; then TEST_SHELL='dash'; else TEST_SHELL='sh'; fi
fi

SELF='Dependabot Merge When Green'

PASSED=0
FAILED=0
CURRENT_FAILED=''
OUT=""
RC=""

fail() {
  CURRENT_FAILED=1
  echo "    ✗ $*"
}

# Lancia lo script con il JSON dato su stdin; il workflow da escludere è SELF.
verdict() {
  OUT="$(printf '%s' "$1" | "$TEST_SHELL" "$SCRIPT" "$SELF" 2>&1)"
  RC=$?
}

expect() {
  [ "$RC" = "$2" ] || fail "exit code $RC, atteso $2"
  [ "$OUT" = "$1" ] || fail "verdetto '$OUT', atteso '$1'"
}

check() {
  printf '{"name":"%s","bucket":"%s","workflow":"%s"}' "$1" "$2" "$3"
}

SELF_PENDING="$(check 'dependabot / merge' pending "$SELF")"

# --- merge --------------------------------------------------------------------

test_all_passed_merges() {
  verdict "[$(check 'call-workflow / PHPStan' pass 'PHPStan check'),$(check 'formatters / pint-check' pass 'Pint check')]"
  expect merge 0
}

test_skipped_checks_do_not_block_merge() {
  verdict "[$(check 'call-workflow / PHPStan' pass 'PHPStan check'),$(check 'call-workflow / PHP 8.4' skipping 'Run Laravel Tests')]"
  expect merge 0
}

test_own_pending_job_is_ignored() {
  verdict "[$SELF_PENDING,$(check 'call-workflow / Run ESLint' pass 'Run Eslint')]"
  expect merge 0
}

# --- wait ---------------------------------------------------------------------

test_pending_check_waits() {
  verdict "[$(check 'call-workflow / PHPStan' pass 'PHPStan check'),$(check 'call-workflow / PHP 8.4' pending 'Run Laravel Tests')]"
  expect wait 0
}

# --- blocked ------------------------------------------------------------------

test_failed_check_blocks() {
  verdict "[$(check 'call-workflow / PHPStan' fail 'PHPStan check'),$(check 'formatters / pint-check' pass 'Pint check')]"
  expect blocked 0
}

test_cancelled_check_blocks() {
  verdict "[$(check 'call-workflow / PHPStan' cancel 'PHPStan check'),$(check 'formatters / pint-check' pass 'Pint check')]"
  expect blocked 0
}

# Un check fallito decide subito: aspettare gli altri non cambierebbe l'esito.
test_failure_wins_over_pending() {
  verdict "[$(check 'call-workflow / PHPStan' fail 'PHPStan check'),$(check 'call-workflow / PHP 8.4' pending 'Run Laravel Tests')]"
  expect blocked 0
}

test_own_failure_is_ignored() {
  verdict "[$(check 'dependabot / merge' fail "$SELF"),$(check 'formatters / pint-check' pass 'Pint check')]"
  expect merge 0
}

# --- no-checks ----------------------------------------------------------------

test_empty_list_has_no_checks() {
  verdict '[]'
  expect no-checks 0
}

test_only_own_job_has_no_checks() {
  verdict "[$SELF_PENDING]"
  expect no-checks 0
}

# Solo check saltati: nessuno ha verificato il commit, quindi non si unisce.
test_only_skipped_has_no_checks() {
  verdict "[$(check 'call-workflow / PHP 8.4' skipping 'Run Laravel Tests')]"
  expect no-checks 0
}

# --- errori -------------------------------------------------------------------

test_invalid_json_is_an_error() {
  verdict 'no checks reported on the branch'
  expect invalid 2
}

test_unknown_bucket_is_an_error() {
  verdict "[$(check 'call-workflow / PHPStan' strano 'PHPStan check')]"
  expect invalid 2
}

test_missing_workflow_argument_is_usage() {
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

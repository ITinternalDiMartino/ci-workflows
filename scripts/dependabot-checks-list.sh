#!/bin/sh
# Prepara la lista dei check di un commit per dependabot-checks-verdict.sh.
#
# Sostituisce 'gh pr checks --json name,bucket,workflow': per il nome del
# workflow quel comando ha bisogno di actions: read, che i caller non concedono,
# e nei repository privati fallisce. Le API usate qui chiedono solo checks: read
# e statuses: read.
#
# Legge su stdin due documenti JSON, nell'ordine, ognuno una lista di pagine:
#   gh api --paginate --slurp repos/<repo>/commits/<sha>/check-runs
#   gh api --paginate --slurp repos/<repo>/commits/<sha>/status
# e stampa [{name, bucket, workflow}], con gli stessi bucket di 'gh pr checks'.
#
# 'workflow' vale <workflow-da-escludere> per i check di questo run e per quelli
# con lo stesso nome, cioè i run precedenti sullo stesso commit; altrimenti è
# vuoto. Un input inatteso non stampa nulla ed esce con 2: non deve sembrare una
# lista vuota.
#
# Uso: dependabot-checks-list.sh <run-id> <workflow-da-escludere> < pagine.json
#
# Dipendenze: jq.
set -u

if [ $# -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "uso: dependabot-checks-list.sh <run-id> <workflow-da-escludere> < pagine.json" >&2
  exit 2
fi

jq -c -s --arg run "$1" --arg self "$2" '
  if length != 2 then error("servono due documenti: check-runs e status") else . end
  | [.[0][] | .check_runs | if type == "array" then .[] else error("check_runs mancante") end] as $runs
  | [.[1][] | .statuses | if type == "array" then .[] else error("statuses mancante") end] as $statuses
  | [$runs[] | select((.details_url // "") | contains("/actions/runs/" + $run + "/")) | .name] as $own
  | [$runs[] | .name as $name | {
      name: $name,
      bucket: (
        if .status != "completed" then "pending"
        elif .conclusion == "success" then "pass"
        elif .conclusion == "skipped" or .conclusion == "neutral" then "skipping"
        elif .conclusion == "cancelled" then "cancel"
        elif .conclusion == "stale" then "pending"
        else "fail"
        end),
      workflow: (if any($own[]; . == $name) then $self else "" end)
    }]
  + [$statuses[] | {
      name: .context,
      bucket: (
        if .state == "success" then "pass"
        elif .state == "pending" then "pending"
        else "fail"
        end),
      workflow: ""
    }]
' || exit 2

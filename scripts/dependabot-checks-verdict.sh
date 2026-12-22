#!/bin/sh
# Decide se una PR di Dependabot si può unire, dai suoi check.
#
# Legge su stdin la lista di dependabot-checks-list.sh, [{name, bucket, workflow}],
# e stampa uno fra:
#   merge      almeno un check verde, gli altri verdi o saltati
#   wait       nessun check fallito, almeno uno ancora in corso
#   blocked    almeno un check fallito o annullato
#   no-checks  nessun check, o solo check saltati: nessuno ha verificato il commit
#   invalid    l'input non è la lista attesa (exit 2)
#
# I check del workflow che lancia lo script si ignorano: il suo job è in corso
# finché aspetta gli altri, e non deve aspettare sé stesso.
#
# Uso: dependabot-checks-verdict.sh <workflow-da-escludere> < checks.json
#
# Dipendenze: jq.
set -u

if [ $# -ne 1 ] || [ -z "$1" ]; then
  echo "uso: dependabot-checks-verdict.sh <workflow-da-escludere> < checks.json" >&2
  exit 2
fi

# Senza 'set -e': un errore di jq deve diventare 'invalid', non uno script
# interrotto a metà.
verdict="$(jq -r --arg self "$1" '
  if type != "array" then error("not an array") else . end
  | map(select(.workflow != $self) | .bucket)
  | if any(.[]; . != "pass" and . != "skipping" and . != "pending"
                and . != "fail" and . != "cancel") then error("unknown bucket")
    elif any(.[]; . == "fail" or . == "cancel") then "blocked"
    elif any(.[]; . == "pending") then "wait"
    elif any(.[]; . == "pass") then "merge"
    else "no-checks"
    end
' 2> /dev/null)"

case "$verdict" in
  merge | wait | blocked | no-checks)
    echo "$verdict"
    ;;
  *)
    echo invalid
    exit 2
    ;;
esac

#!/usr/bin/env bash
# Prüft, ob die letzte Sicherung jünger als 24 Stunden ist (RPO, A1).
set -euo pipefail
set -a; . /etc/restic/restic.env; set +a

LAST=$(restic snapshots --json | jq -r 'map(.time) | sort | last // empty')
if [ -z "$LAST" ]; then
  echo "FEHLER: keine Sicherung im Repository"
  exit 2
fi

AGE_MIN=$(( ( $(date +%s) - $(date -d "$LAST" +%s) ) / 60 ))
echo "Letzte Sicherung: $LAST (vor $((AGE_MIN / 60)) h $((AGE_MIN % 60)) min)"
echo "Anzahl Stände:    $(restic snapshots --json | jq length)"

if (( AGE_MIN >= 24 * 60 )); then
  echo "WARNUNG: RPO von 24 h überschritten!"
  exit 1
fi
echo "OK: RPO ≤ 24 h eingehalten"

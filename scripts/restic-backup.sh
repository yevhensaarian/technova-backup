#!/usr/bin/env bash
# Sicherung des TechNova-Webservers mit restic. Wird vom systemd-Timer gestartet.
set -euo pipefail
set -a; . /etc/restic/restic.env; set +a

APP_DIR=/opt/technova
META="$APP_DIR/backup-meta"
mkdir -p "$META"

# Metadaten für den Wiederaufbau
dpkg --get-selections > "$META/packages.list"
docker compose -f "$APP_DIR/docker-compose.yml" config --images > "$META/images.txt" 2>/dev/null || true

# Platz für einen Datenbank-Dump, falls später eine DB dazukommt, z. B.:
# docker compose -f "$APP_DIR/docker-compose.yml" exec -T db mariadb-dump --all-databases > "$META/db.sql"

restic unlock   # entfernt nur veraltete Sperren abgebrochener Läufe

restic backup --tag auto --exclude-caches \
  "$APP_DIR" \
  /etc/restic/restic.env \
  /etc/systemd/system/restic-backup.service \
  /etc/systemd/system/restic-backup.timer \
  /usr/local/sbin/restic-backup.sh \
  /usr/local/sbin/restic-status.sh \
  /root/.ssh/config

# Aufbewahrung: 7 Tagesstände, 4 Wochenstände (A5)
restic forget --tag auto --keep-daily 7 --keep-weekly 4 --prune

# Integritätsprüfung (Stichprobe von 10 % der Daten)
restic check --read-data-subset=10%

date -Is > /var/lib/restic-last-success
echo "Sicherung erfolgreich: $(cat /var/lib/restic-last-success)"

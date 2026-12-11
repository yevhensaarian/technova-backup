#!/usr/bin/env bash
# Wiederherstellung des TechNova-Webservers in einem NEUEN, leeren Debian-13-LXC.
# Als root ausführen:
#   bash restore.sh <IP-des-Backup-LXC> [Snapshot-ID, Standard: latest]
# Benötigt: restic-Passwort (Passwortmanager) und Zugriff auf die Konsole des Backup-LXC.
set -euo pipefail

BACKUP_HOST="${1:?Aufruf: $0 <IP-des-Backup-LXC> [Snapshot-ID]}"
SNAPSHOT="${2:-latest}"
START=$(date +%s)
step() { echo; echo "== [$(( $(date +%s) - START )) s] $*"; }

install_docker() {
  if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then return; fi
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
}

step "1/7 Pakete"
apt-get update
apt-get install -y ca-certificates curl restic jq openssh-client

step "2/7 Docker"
install_docker

step "3/7 SSH-Schlüssel"
install -d -m 700 /root/.ssh
[ -f /root/.ssh/id_restic ] || ssh-keygen -t ed25519 -N '' -C "restic@$(hostname)" -f /root/.ssh/id_restic
cat > /root/.ssh/config <<EOF
Host backup-target
    HostName $BACKUP_HOST
    User restic
    IdentityFile /root/.ssh/id_restic
    IdentitiesOnly yes
    StrictHostKeyChecking accept-new
    ServerAliveInterval 30
EOF
chmod 600 /root/.ssh/config
echo "Diesen Befehl im Backup-LXC als root ausführen:"
echo "  echo 'restrict $(cat /root/.ssh/id_restic.pub)' >> /srv/restic/.ssh/authorized_keys"
read -rp "Enter drücken, wenn erledigt ... "

step "4/7 restic-Zugang"
install -d -m 700 /etc/restic
read -rsp "restic-Passwort: " PW; echo
printf '%s' "$PW" > /etc/restic/password
chmod 600 /etc/restic/password
unset PW
cat > /etc/restic/restic.env <<EOF
RESTIC_REPOSITORY=sftp:backup-target:/srv/restic/web
RESTIC_PASSWORD_FILE=/etc/restic/password
RESTIC_CACHE_DIR=/var/cache/restic
EOF
set -a; . /etc/restic/restic.env; set +a
restic snapshots

step "5/7 Daten wiederherstellen ($SNAPSHOT)"
# SSH-Konfiguration nicht überschreiben: sie enthält die aktuelle IP des Backup-LXC
restic restore "$SNAPSHOT" --target / --exclude /root/.ssh/config

step "6/7 Dienste starten"
systemctl daemon-reload
systemctl enable --now restic-backup.timer
docker compose -f /opt/technova/docker-compose.yml up -d

step "7/7 Funktionstest"
sleep 3
curl -fsS -o /dev/null -w "Webserver antwortet: HTTP %{http_code}\n" http://localhost/
curl -fsS http://localhost/ | grep -o 'Inhaltsstand: <code>[^<]*' || true

DUR=$(( $(date +%s) - START ))
echo
echo "Wiederherstellung abgeschlossen in $((DUR / 60)) min $((DUR % 60)) s (reine Skriptlaufzeit)."

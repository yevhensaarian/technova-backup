#!/usr/bin/env bash
# Einrichtung lxc-web: Docker, Landingpage, restic-Sicherung mit systemd-Timer.
# Als root im geklonten Repo ausführen:
#   ./scripts/setup-web.sh <IP-des-Backup-LXC>
set -euo pipefail

BACKUP_HOST="${1:?Aufruf: $0 <IP-des-Backup-LXC>}"
SRC_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR=/opt/technova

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

echo "== 1/5 Pakete und Docker"
apt-get update
apt-get install -y ca-certificates curl restic jq openssh-client
install_docker

echo "== 2/5 Landingpage"
mkdir -p "$APP_DIR"
cp -r "$SRC_DIR/web/." "$APP_DIR/"
docker compose -f "$APP_DIR/docker-compose.yml" up -d

echo "== 3/5 SSH-Schlüssel für das Sicherungsziel"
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
echo
echo "Diesen Befehl im Backup-LXC als root ausführen:"
echo "  echo 'restrict $(cat /root/.ssh/id_restic.pub)' >> /srv/restic/.ssh/authorized_keys"
read -rp "Enter drücken, wenn erledigt ... "

echo "== 4/5 restic-Repository"
install -d -m 700 /etc/restic
if [ ! -s /etc/restic/password ]; then
  read -rsp "restic-Passwort festlegen (im Passwortmanager ablegen!): " PW; echo
  read -rsp "Passwort wiederholen: " PW2; echo
  [ "$PW" = "$PW2" ] || { echo "Passwörter stimmen nicht überein."; exit 1; }
  printf '%s' "$PW" > /etc/restic/password
  chmod 600 /etc/restic/password
  unset PW PW2
fi
cat > /etc/restic/restic.env <<EOF
RESTIC_REPOSITORY=sftp:backup-target:/srv/restic/web
RESTIC_PASSWORD_FILE=/etc/restic/password
RESTIC_CACHE_DIR=/var/cache/restic
EOF
set -a; . /etc/restic/restic.env; set +a
restic cat config >/dev/null 2>&1 || restic init

echo "== 5/5 Automatisierung"
install -m 755 "$SRC_DIR/scripts/restic-backup.sh" "$SRC_DIR/scripts/restic-status.sh" /usr/local/sbin/
install -m 644 "$SRC_DIR/systemd/restic-backup.service" "$SRC_DIR/systemd/restic-backup.timer" /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now restic-backup.timer
echo "Erste Sicherung läuft ..."
systemctl start restic-backup.service
/usr/local/sbin/restic-status.sh
systemctl list-timers restic-backup.timer --no-pager

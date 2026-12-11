#!/usr/bin/env bash
# Einrichtung des Sicherungsziels (lxc-backup). Als root ausführen.
# Legt den Benutzer "restic" an (nur SFTP, nur SSH-Schlüssel) und das Repository-Verzeichnis.
# Hinweis: Den Benutzer "backup" gibt es unter Debian bereits als Systembenutzer, daher "restic".
set -euo pipefail

REPO_USER=restic
REPO_HOME=/srv/restic

echo "== Pakete"
apt-get update
apt-get install -y openssh-server

echo "== Benutzer $REPO_USER"
if ! id "$REPO_USER" &>/dev/null; then
  useradd --create-home --home-dir "$REPO_HOME" --shell /usr/sbin/nologin "$REPO_USER"
fi
chmod 750 "$REPO_HOME"
install -d -m 700 -o "$REPO_USER" -g "$REPO_USER" "$REPO_HOME/web" "$REPO_HOME/.ssh"
touch "$REPO_HOME/.ssh/authorized_keys"
chown "$REPO_USER:$REPO_USER" "$REPO_HOME/.ssh/authorized_keys"
chmod 600 "$REPO_HOME/.ssh/authorized_keys"

echo "== SSH: $REPO_USER darf nur SFTP, keine Shell, kein Passwort"
cat > /etc/ssh/sshd_config.d/restic.conf <<EOF
Match User $REPO_USER
    ForceCommand internal-sftp
    PasswordAuthentication no
    AllowTcpForwarding no
    X11Forwarding no
    PermitTTY no
EOF
sshd -t
systemctl restart ssh

echo
echo "Fertig. IP-Adressen dieses Containers:"
hostname -I
echo
echo "Öffentlichen Schlüssel des Web-LXC eintragen mit:"
echo "  echo 'restrict <SCHLÜSSEL>' >> $REPO_HOME/.ssh/authorized_keys"

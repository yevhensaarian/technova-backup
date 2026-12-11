# TechNova Webserver – Sicherung mit restic

Landingpage (nginx in Docker) in einem LXC-Container, tägliche verschlüsselte Sicherung mit restic per SFTP auf einen zweiten LXC.

| Anforderung | Umsetzung |
|---|---|
| A1 RPO ≤ 24 h | systemd-Timer alle 6 h, `Persistent=true`; Prüfung mit `restic-status.sh` |
| A2 RTO ≤ 60 min | `restore.sh` baut den Webserver in einem leeren LXC automatisch wieder auf |
| A3 0 € / automatisch | restic (BSD-Lizenz), systemd-Timer |
| A4 Restore nach Anleitung | Abschnitt „Notfall: Wiederherstellung“ |
| A5 7 Tage / 4 Wochen | `restic forget --keep-daily 7 --keep-weekly 4 --prune` |

```
lxc-web-01 (Docker: nginx)  ──restic über SFTP (Port 22)──▶  lxc-backup-02:/srv/restic/web
```

## Aufbau des Repositorys

```
web/docker-compose.yml          Compose-Datei der Landingpage
web/site/index.html             Inhalt der Landingpage
scripts/setup-backup-target.sh  Einrichtung Backup-LXC (Benutzer "restic", nur SFTP)
scripts/setup-web.sh            Einrichtung Web-LXC (Docker, Seite, restic, Timer)
scripts/restic-backup.sh        Sicherungsskript (Backup, Aufbewahrung, Prüfung)
scripts/restic-status.sh        Alter der letzten Sicherung prüfen (RPO)
scripts/restore.sh              Wiederherstellung in einem neuen LXC
systemd/restic-backup.*         Service und Timer
```

Keine Passwörter oder Schlüssel in dieses Repository einchecken.

## Einrichtung

**Container (Proxmox):** Debian 13 (`debian-13-standard`), unprivilegiert, Feature `nesting=1`, Pool `yevhen_saarian`, Rootdisk auf `TrueNAS-NFS`, `eth0` an `v0062` (DHCP), `eth1` an `zugang` (DHCP).

| | lxc-web-01 | lxc-backup-02 |
|---|---|---|
| CPU / RAM | 2 Kerne / 1024 MB | 1 Kern / 512 MB |
| Disk | 8 GB | 10 GB |

1. **Backup-LXC:** `apt update && apt install -y git`, `git clone https://github.com/yevhensaarian/technova-backup.git && cd technova-backup`, `bash scripts/setup-backup-target.sh`. IP notieren.
2. **Web-LXC:** `apt update && apt install -y git`, `git clone https://github.com/yevhensaarian/technova-backup.git && cd technova-backup`, `bash scripts/setup-web.sh <IP-Backup-LXC>`. Den angezeigten Befehl im Backup-LXC ausführen. restic-Passwort festlegen und im Passwortmanager ablegen.
3. Kontrolle: `systemctl list-timers restic-backup.timer`, `journalctl -u restic-backup -n 30`, `restic-status.sh`.

## Notfall: Wiederherstellung

**Vorher bereitlegen:** restic-Passwort, IP des Backup-LXC, Zugriff auf die Proxmox-Weboberfläche.

| Schritt | Aktion | Zeit (Ist) |
|---|---|---|
| 0 | Startzeit notieren | |
| 1 | Neuen LXC wie oben anlegen (Debian 13, nesting, v0062 + zugang) und starten | |
| 2 | In der Konsole als root: `apt update && apt install -y curl` | |
| 3 | `curl -fsSLO https://raw.githubusercontent.com/yevhensaarian/technova-backup/main/scripts/restore.sh` | |
| 4 | `bash restore.sh <IP-Backup-LXC>` | |
| 5 | Angezeigten `echo 'restrict ssh-ed25519 …'`-Befehl im Backup-LXC ausführen, Enter drücken | |
| 6 | restic-Passwort eingeben | |
| 7 | Skript stellt wieder her, startet Docker und testet `http://localhost/` | |
| 8 | Seite im Browser über die IP des neuen LXC prüfen (`hostname -I`), Endzeit notieren | |

Einen älteren Stand wiederherstellen: `restic snapshots` anzeigen, dann `bash restore.sh <IP> <Snapshot-ID>`.

Nur einzelne Dateien zurückholen (Container läuft noch):

```bash
set -a; . /etc/restic/restic.env; set +a
restic snapshots
restic restore latest --target /tmp/restore --include /opt/technova/site
```

## Fehlerbehebung

| Meldung | Lösung |
|---|---|
| `repository is already locked` | `restic unlock` (passiert automatisch vor jeder Sicherung) |
| `Permission denied (publickey)` | Schlüssel im Backup-LXC in `/srv/restic/.ssh/authorized_keys` eintragen |
| Backup-LXC hat neue IP (DHCP) | `HostName` in `/root/.ssh/config` anpassen |
| Docker startet nicht im LXC | In Proxmox: Optionen → Features → `nesting` (ggf. `keyctl`) aktivieren, LXC neu starten |

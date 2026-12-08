#!/usr/bin/env bash
# Respalda los servicios de TU vulnbox antes de tocar nada (primer minuto del CTF),
# para poder restaurar si rompes algo parcheando.
#   ./backup_services.sh usuario@mi-vulnbox [/root /home /opt /srv]
set -euo pipefail
HOST="${1:?uso: $0 usuario@vulnbox [rutas...]}"; shift
PATHS=("$@"); ((${#PATHS[@]})) || PATHS=(/root /home /opt /srv)
DEST="$HOME/ctf/backups/$(date +%H%M%S)"
mkdir -p "$DEST"
# shellcheck disable=SC2029
ssh "$HOST" "tar czf - ${PATHS[*]} 2>/dev/null" > "$DEST/services.tar.gz"
echo "[ok] guardado en $DEST/services.tar.gz"
echo "    restaurar:  ssh $HOST 'tar xzf - -C /' < $DEST/services.tar.gz"

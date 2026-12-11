#!/usr/bin/env bash
# Trae a la laptop los pcaps que capture.sh va rotando en la vulnbox, para que
# tulip (que vigila ~/ctf/captures con inotify) los procese solo.
#   ./pcap-sync.sh root@VULNBOX [cada_segundos] [dir_remoto]
# Solo copia los pcaps ya cerrados: el que tcpdump está escribiendo se salta.
set -uo pipefail
HOST="${1:?uso: $0 usuario@vulnbox [segundos] [dir_remoto]}"
EVERY="${2:-30}"
REMOTE="${3:-/tmp/pcaps}"
DEST="$HOME/ctf/captures"
mkdir -p "$DEST"

echo "[*] $HOST:$REMOTE -> $DEST cada ${EVERY}s (Ctrl+C para parar)"
while :; do
    # lista los pcaps menos el más nuevo (todavía abierto por tcpdump)
    files=$(ssh -o ConnectTimeout=5 "$HOST" "ls -1tr '$REMOTE'/*.pcap 2>/dev/null | head -n -1") || {
        echo "[!] sin conexión con $HOST, reintento"; sleep "$EVERY"; continue; }
    if [[ -n $files ]]; then
        # --no-relative: deja los pcaps sueltos en $DEST; --ignore-existing: no re-copiar
        rsync -a --no-relative --ignore-existing --files-from=<(printf '%s\n' "$files") \
            "$HOST:/" "$DEST/" || echo "[!] rsync falló, reintento"
    fi
    sleep "$EVERY"
done

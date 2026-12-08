#!/usr/bin/env bash
# =============================================================================
#  Empaqueta los SECRETOS y assets pesados en un .tar.zst cifrado (gpg AES-256)
#  para pasar por USB. Esto NUNCA se sube a GitHub. Correr en la MAQUINA PRINCIPAL.
#
#     ./pack-usb.sh [/ruta/destino]     (por defecto: junto al script)
#
#  Usa gpg (viene en base) en modo simetrico: te pide una contrasena, no usa
#  tus llaves. La misma contrasena la pediras al restaurar con unpack-usb.sh.
# =============================================================================
set -euo pipefail
DEST="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
OUT="$DEST/portkillothon-secretos-$(date +%Y%m%d).tar.zst.gpg"
cd "$HOME"

# Lo que se mete al paquete. Todo relativo a $HOME. Se ignora lo que no exista.
ITEMS=(
    .ssh
    .gnupg
    .git-credentials
    .gitconfig
    .config/gh
    .config/keepassxc
    .config/FortiClient
    .local/share/keyrings
    .netrc
    .npmrc
    .docker/config.json
    .config/rclone
    .aws
    .kube
    .tailscale
    # --- assets pesados que no van a git ---
    .themes
    .icons
    .local/share/fonts
    Pictures/Wallpapers
)

present=()
for i in "${ITEMS[@]}"; do [[ -e "$i" ]] && present+=("$i"); done
echo "[+] Incluyendo:"; printf '    %s\n' "${present[@]}"

mkdir -p "$DEST"
echo "[+] Comprimiendo y cifrando (gpg te pedira una contrasena)..."
# tar -> zstd -> gpg simetrico AES-256. --no-symkey-cache para que siempre pida.
tar -I 'zstd -9 -T0' -cf - "${present[@]}" \
  | gpg --symmetric --cipher-algo AES256 --no-symkey-cache -o "$OUT"
chmod 600 "$OUT"

echo
echo "[ok] Creado: $OUT"
echo "    tamano: $(du -h "$OUT" | cut -f1)"
echo "    - Pasalo a la otra maquina y corre:  usb/unpack-usb.sh <archivo.tar.zst.gpg>"
echo "    - Borralo de la USB cuando termines (lleva tus llaves privadas)."
sync

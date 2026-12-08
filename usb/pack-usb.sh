#!/usr/bin/env bash
# =============================================================================
#  Empaqueta los SECRETOS y assets pesados en un .zip cifrado para pasar por USB.
#  Esto NUNCA se sube a GitHub. Correr en la MAQUINA PRINCIPAL.
#
#     ./pack-usb.sh [/ruta/al/usb]     (por defecto: ./ junto al script)
# =============================================================================
set -euo pipefail
DEST="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
OUT="$DEST/portkillothon-secretos-$(date +%Y%m%d).zip"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$HOME"

# Lo que se mete al zip. Todo relativo a $HOME. Se ignora lo que no exista.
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

echo "[+] Define una contrasena para el zip (la pediras al restaurar):"
# -e cifra; AES-256 si tu unzip lo soporta
zip -r -e -q "$TMP/bundle.zip" "${present[@]}"
mv "$TMP/bundle.zip" "$OUT"
chmod 600 "$OUT"

echo
echo "[ok] Creado: $OUT"
echo "    - Copialo a la USB y pasalo a la otra maquina."
echo "    - Alla corre:  usb/unpack-usb.sh $(basename "$OUT")"
echo "    - Borralo de la USB cuando termines (lleva tus llaves privadas)."

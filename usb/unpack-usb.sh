#!/usr/bin/env bash
# =============================================================================
#  Restaura el paquete de secretos/assets en la MAQUINA NUEVA (ya configurada).
#     ./unpack-usb.sh /ruta/portkillothon-secretos-AAAAMMDD.tar.zst.gpg
#  Corre DESPUES de install.sh. Pide la contrasena que usaste al empaquetar.
# =============================================================================
set -euo pipefail
PKG="${1:?uso: $0 <archivo.tar.zst.gpg>}"
[[ -f "$PKG" ]] || { echo "No existe: $PKG" >&2; exit 1; }

echo "[+] Descifrando y restaurando en $HOME (gpg te pedira la contrasena)"
cd "$HOME"
gpg --decrypt --no-symkey-cache "$PKG" \
  | tar -I zstd -xf - --overwrite

# Permisos correctos (ssh/gnupg son estrictos o fallan en silencio)
chmod 700 "$HOME/.ssh" "$HOME/.gnupg" 2>/dev/null || true
chmod 600 "$HOME/.ssh/"* "$HOME/.git-credentials" 2>/dev/null || true
chmod 644 "$HOME/.ssh/"*.pub "$HOME/.ssh/known_hosts" 2>/dev/null || true
find "$HOME/.gnupg" -type f -exec chmod 600 {} + 2>/dev/null || true
find "$HOME/.gnupg" -type d -exec chmod 700 {} + 2>/dev/null || true

# Refrescar caches
command -v fc-cache &>/dev/null && fc-cache -f >/dev/null 2>&1
command -v gpg &>/dev/null && gpg --list-keys >/dev/null 2>&1 || true

echo
echo "[ok] Secretos y assets restaurados."
echo "    - git firmado:  git -C ~/Projects/portkillothon commit --allow-empty -m test -S"
echo "    - ssh:          ssh -T git@github.com"
echo "    - Llavero: usa la MISMA password de usuario que la maquina principal,"
echo "      o cambiala con 'seahorse' para el llavero 'Inicio/Login'."

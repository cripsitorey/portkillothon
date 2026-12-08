#!/usr/bin/env bash
# Prepara ~/ctf con el kit de equipo para Attack-Defense.
# Idempotente: si ya existe algo, solo hace git pull.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CTF="$HOME/ctf"
mkdir -p "$CTF"/{tools,exploits,captures,backups,patches,notes}

clone() { # clone <url> <dir>
    local url="$1" dir="$CTF/tools/$2"
    if [[ -d "$dir/.git" ]]; then
        echo "[=] $2: git pull"; git -C "$dir" pull --ff-only -q || true
    else
        echo "[+] $2: clonando"; git clone --depth 1 -q "$url" "$dir" || echo "[x] fallo: $url"
    fi
}

# Análisis de tráfico: ver y re-jugar los ataques que recibes
clone https://github.com/OpenAttackDefenseTools/tulip tulip
# Exploit farm: orquesta tus exploits y envía las flags
clone https://github.com/C4T-BuT-S4D/S4DFarm S4DFarm
clone https://github.com/DestructiveVoice/DestructiveFarm DestructiveFarm
# Proxy de capa 7 para filtrar ataques a tus servicios
clone https://github.com/ByteLeMani/ctf_proxy ctf_proxy
# Enumeración de privesc en Linux (defensa de la vulnbox)
clone https://github.com/peass-ng/PEASS-ng PEASS-ng

# Plantillas propias
cp -n "$REPO"/ctf/templates/* "$CTF/exploits/" 2>/dev/null
chmod +x "$CTF"/exploits/*.sh "$CTF"/exploits/*.py 2>/dev/null

# Pre-bajar imágenes docker de tulip para no depender del wifi del evento
if command -v docker &>/dev/null && docker info &>/dev/null; then
    echo "[+] Pre-descargando imágenes de tulip..."
    (cd "$CTF/tools/tulip" && cp -n .env.example .env 2>/dev/null; docker compose pull -q 2>/dev/null) || true
else
    echo "[!] Docker aún no activo para tu usuario (reinicia sesión). Luego:"
    echo "    cd ~/ctf/tools/tulip && docker compose pull"
fi

echo "[ok] Kit A/D en $CTF  ·  guía: $REPO/docs/herramientas.html"

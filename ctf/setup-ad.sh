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

# tulip lee los pcaps de ~/ctf/captures (ahí los deja pcap-sync.sh)
TULIP="$CTF/tools/tulip"
if [[ -f "$TULIP/.env.example" && ! -f "$TULIP/.env" ]]; then
    sed "s|^TRAFFIC_DIR_HOST=.*|TRAFFIC_DIR_HOST=\"$CTF/captures\"|" "$TULIP/.env.example" > "$TULIP/.env"
    echo "[+] tulip/.env creado (ajusta TICK_START, TICK_LENGTH y FLAG_REGEX el día del CTF)"
fi

# Parche: timescaledb:latest-pg15 compila extensiones con un clang más nuevo que el
# clang15 que instala el Dockerfile de tulip ("clang-19: No such file"). El bitcode
# LLVM solo sirve para el JIT de Postgres; tulip no lo necesita -> with_llvm=no.
TS_DOCKERFILE="$TULIP/services/timescale/Dockerfile"
if [[ -f $TS_DOCKERFILE ]] && ! grep -q 'with_llvm=no' "$TS_DOCKERFILE"; then
    sed -i 's/make USE_PGXS=1 install/make USE_PGXS=1 with_llvm=no install/g' "$TS_DOCKERFILE"
    echo "[+] tulip: parche with_llvm=no en services/timescale/Dockerfile"
fi

# Las imágenes de tulip se construyen en local (build:), un `pull` no baja nada:
# hay que construirlas ya, para no depender del wifi del evento.
if command -v docker &>/dev/null && docker info &>/dev/null; then
    echo "[+] Construyendo imágenes de tulip (tarda unos minutos la primera vez)..."
    (cd "$TULIP" && docker compose build -q) || echo "[x] falló el build de tulip"
else
    echo "[!] Docker aún no activo para tu usuario (reinicia sesión). Luego:"
    echo "    cd ~/ctf/tools/tulip && docker compose build"
fi

echo "[ok] Kit A/D en $CTF  ·  guía: $REPO/docs/herramientas.html"

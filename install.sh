#!/usr/bin/env bash
# =============================================================================
#  portkillothon - instalador del entorno (Arch + niri + GNOME respaldo + CTF)
#
#  Uso:
#     ./install.sh                 # corre todos los pasos en orden
#     ./install.sh <paso> [...]    # corre solo esos pasos
#     ./install.sh --list          # lista los pasos
#
#  Es idempotente: si algo falla a la mitad, vuelve a correrlo.
#  NO lo corras como root: usa sudo internamente.
#
#  REGLA: todo cambio del entorno (dotfile, script, servicio, paquete, archivo
#  de /etc) se refleja aqui Y en README.md en el mismo commit.
# =============================================================================
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG="$HOME/portkillothon-install.log"
FAILED="$HOME/portkillothon-fallidos.txt"
BACKUP="$HOME/.config-backup-$(date +%Y%m%d_%H%M%S)"

STEPS=(preflight pacman_conf repos aur_helper packages dotfiles keyring services theming shell extras ctf)

# ----------------------------------------------------------------------------- utilidades
c_g=$'\e[32m'; c_y=$'\e[33m'; c_r=$'\e[31m'; c_b=$'\e[1;34m'; c_0=$'\e[0m'
log()  { echo "${c_g}[+]${c_0} $*" | tee -a "$LOG"; }
warn() { echo "${c_y}[!]${c_0} $*" | tee -a "$LOG"; }
err()  { echo "${c_r}[x]${c_0} $*" | tee -a "$LOG"; }
step() { echo; echo "${c_b}==== $* ====${c_0}" | tee -a "$LOG"; }
have() { command -v "$1" &>/dev/null; }

# Lee una lista de paquetes ignorando comentarios y lineas vacias
read_list() { grep -vE '^\s*(#|$)' "$1" | sed 's/\s*#.*//' | awk '{print $1}'; }

# Instala una lista: lo que exista en algun repo (core/extra/multilib/chaotic/blackarch)
# va por pacman; lo que no, por yay (AUR). Lo que falle se anota en $FAILED.
install_pkgs() {
    local -a repo=() aur=()
    local p
    for p in "$@"; do
        pacman -Qq "$p" &>/dev/null && continue
        if pacman -Si "$p" &>/dev/null || pacman -Sg "$p" &>/dev/null; then
            repo+=("$p")
        else
            aur+=("$p")
        fi
    done

    if ((${#repo[@]})); then
        log "pacman: ${#repo[@]} paquetes"
        if ! sudo pacman -S --needed --noconfirm "${repo[@]}" >>"$LOG" 2>&1; then
            warn "fallo la instalacion en lote, reintentando uno por uno..."
            for p in "${repo[@]}"; do
                pacman -Qq "$p" &>/dev/null && continue
                sudo pacman -S --needed --noconfirm "$p" >>"$LOG" 2>&1 \
                    || { aur+=("$p"); warn "pacman fallo con $p -> se intentara con yay"; }
            done
        fi
    fi

    if ((${#aur[@]})); then
        if ! have yay; then
            for p in "${aur[@]}"; do echo "$p (sin yay)" >>"$FAILED"; done
            warn "yay no esta disponible; anotados en $FAILED"
            return
        fi
        for p in "${aur[@]}"; do
            pacman -Qq "$p" &>/dev/null && continue
            log "yay: $p"
            yay -S --needed --noconfirm --answerdiff None --answerclean None \
                --removemake "$p" >>"$LOG" 2>&1 \
                || { err "no se pudo instalar: $p"; echo "$p" >>"$FAILED"; }
        done
    fi
}

link() { # link <origen> <destino>  (respalda lo que haya en destino)
    local src="$1" dst="$2"
    if [[ -L "$dst" && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then return; fi
    if [[ -e "$dst" || -L "$dst" ]]; then
        mkdir -p "$BACKUP/$(dirname "${dst#"$HOME"/}")"
        mv "$dst" "$BACKUP/${dst#"$HOME"/}"
    fi
    mkdir -p "$(dirname "$dst")"
    ln -s "$src" "$dst"
}

# ----------------------------------------------------------------------------- pasos
preflight() {
    step "Comprobaciones previas"
    [[ $EUID -eq 0 ]] && { err "No lo corras como root."; exit 1; }
    grep -q '^ID=arch' /etc/os-release || { err "Esto es solo para Arch Linux."; exit 1; }
    ping -c1 -W3 archlinux.org &>/dev/null || { err "Sin internet."; exit 1; }
    [[ "$REPO" == "$HOME/portkillothon" ]] || warn "El repo esta en $REPO. Los dotfiles quedan enlazados ahi: NO lo muevas ni lo borres."
    sudo -v || exit 1
    # mantener sudo vivo mientras corre el script
    while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done 2>/dev/null &
    : >"$FAILED"
    log "Actualizando el sistema (pacman -Syu)..."
    sudo pacman -Syu --noconfirm >>"$LOG" 2>&1 || { err "pacman -Syu fallo, revisa $LOG"; exit 1; }
}

pacman_conf() {
    step "Ajustes de pacman.conf"
    local f=/etc/pacman.conf
    sudo cp -n "$f" "$f.orig-portkillothon"
    sudo sed -i 's/^#Color/Color/; s/^#VerbosePkgLists/VerbosePkgLists/; s/^#\?ParallelDownloads.*/ParallelDownloads = 10/' "$f"
    grep -q '^ILoveCandy' "$f" || sudo sed -i '/^Color/a ILoveCandy' "$f"
    # habilitar multilib (lib32 para pwn de 32 bits, wine, etc.)
    if ! grep -q '^\[multilib\]' "$f"; then
        sudo sed -i '/^#\[multilib\]/{s/^#//;n;s/^#//}' "$f"
    fi
    sudo pacman -Sy --noconfirm >>"$LOG" 2>&1
    log "pacman listo (Color, 10 descargas paralelas, multilib)"
}

repos() {
    step "Repos Chaotic-AUR y BlackArch"
    local f=/etc/pacman.conf
    # --- Chaotic-AUR: binarios precompilados del AUR (mucho mas rapido que compilar)
    if ! grep -q '^\[chaotic-aur\]' "$f"; then
        log "Agregando Chaotic-AUR..."
        sudo pacman-key --recv-key 3056513887B78AEB --keyserver keyserver.ubuntu.com >>"$LOG" 2>&1
        sudo pacman-key --lsign-key 3056513887B78AEB >>"$LOG" 2>&1
        sudo pacman -U --noconfirm \
            'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-keyring.pkg.tar.zst' \
            'https://cdn-mirror.chaotic.cx/chaotic-aur/chaotic-mirrorlist.pkg.tar.zst' >>"$LOG" 2>&1 \
            || { err "No se pudo instalar chaotic-keyring"; return; }
        printf '\n[chaotic-aur]\nInclude = /etc/pacman.d/chaotic-mirrorlist\n' | sudo tee -a "$f" >/dev/null
    else log "Chaotic-AUR ya estaba"; fi

    # --- BlackArch: +2800 herramientas de seguridad
    if ! grep -q '^\[blackarch\]' "$f"; then
        log "Agregando BlackArch (strap.sh oficial)..."
        local tmp; tmp=$(mktemp -d)
        curl -fsSL https://blackarch.org/strap.sh -o "$tmp/strap.sh" || { err "No se pudo bajar strap.sh"; return; }
        chmod +x "$tmp/strap.sh"
        # strap.sh pregunta "Perform full system upgrade? [Yn]" leyendo de /dev/tty,
        # y como su salida va al log la pregunta no se ve y la instalacion se queda
        # esperando. Con setsid no tiene terminal: la pregunta falla sola (= "n") y
        # el upgrade lo hace el pacman -Syu --noconfirm de abajo.
        sudo setsid -w "$tmp/strap.sh" </dev/null >>"$LOG" 2>&1 || err "strap.sh fallo (revisa $LOG)"
        rm -rf "$tmp"
    else log "BlackArch ya estaba"; fi
    # Orden: core > extra > multilib > chaotic-aur > blackarch
    # (pacman usa el primer repo que tenga el paquete)
    sudo pacman -Syu --noconfirm >>"$LOG" 2>&1
}

aur_helper() {
    step "yay (AUR helper)"
    if have yay; then log "yay ya esta instalado"; return; fi
    sudo pacman -S --needed --noconfirm yay >>"$LOG" 2>&1 && { log "yay desde chaotic-aur"; return; }
    local tmp; tmp=$(mktemp -d)
    sudo pacman -S --needed --noconfirm base-devel git >>"$LOG" 2>&1
    git clone https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin" >>"$LOG" 2>&1
    (cd "$tmp/yay-bin" && makepkg -si --noconfirm >>"$LOG" 2>&1)
    rm -rf "$tmp"
    have yay && log "yay instalado" || err "No se pudo instalar yay"
}

packages() {
    step "Paquetes"
    local f
    for f in "$REPO"/packages/0*.txt; do
        log "Lista: $(basename "$f")"
        mapfile -t pk < <(read_list "$f")
        install_pkgs "${pk[@]}"
    done
    # snapshots automaticos antes de cada pacman si elegiste snapper en archinstall
    if [[ -f /etc/snapper/configs/root ]]; then install_pkgs snap-pac; fi
    # rust toolchain
    if have rustup && ! rustup toolchain list 2>/dev/null | grep -q stable; then
        rustup default stable >>"$LOG" 2>&1
    fi
    # herramientas python aisladas (uv tool)
    if have uv && [[ -f "$REPO/packages/uv-tools.txt" ]]; then
        while read -r t; do
            uv tool list 2>/dev/null | grep -q "^${t%%[*} " && continue
            log "uv tool: $t"
            uv tool install "$t" >>"$LOG" 2>&1 || { warn "uv tool fallo: $t"; echo "uv:$t" >>"$FAILED"; }
        done < <(read_list "$REPO/packages/uv-tools.txt")
    fi
    # mise: bun/node/gh/etc. igual que en la maquina principal
    if have mise && [[ -f "$REPO/dotfiles/config/mise/config.toml" ]]; then
        mise install -y >>"$LOG" 2>&1 || warn "mise install tuvo errores"
    fi
}

dotfiles() {
    step "Dotfiles (enlaces simbolicos a $REPO/dotfiles)"
    local d
    for d in "$REPO"/dotfiles/config/*; do
        link "$d" "$HOME/.config/$(basename "$d")"
    done
    for d in "$REPO"/dotfiles/home/.[!.]*; do
        [[ -e "$d" ]] && link "$d" "$HOME/$(basename "$d")"
    done
    # scripts ejecutables
    find "$REPO/dotfiles/config/scripts" -type f \( -name '*.sh' -o -name '*.py' \) -exec chmod +x {} + 2>/dev/null
    mkdir -p "$HOME/Pictures/Screenshots" "$HOME/Pictures/Wallpapers" "$HOME/.cache/wallpaper"
    xdg-user-dirs-update 2>/dev/null || true
    [[ -d "$BACKUP" ]] && warn "Lo que existia se movio a $BACKUP"
    log "Dotfiles enlazados"
}

keyring() {
    step "Llavero (gnome-keyring) - que NO se cierren las sesiones al cambiar niri <-> GNOME"
    # 1) PAM: desbloquear el llavero 'login' con tu password al iniciar sesion.
    #    GDM ya lo trae en /etc/pam.d/gdm-password; lo agregamos tambien a login
    #    (TTY y gtklock usan 'login').
    local f=/etc/pam.d/login
    if ! grep -q pam_gnome_keyring "$f"; then
        sudo cp -n "$f" "$f.orig-portkillothon"
        sudo sed -i '/^auth.*include.*system-local-login/a auth       optional     pam_gnome_keyring.so' "$f"
        sudo sed -i '/^session.*include.*system-local-login/a session    optional     pam_gnome_keyring.so auto_start' "$f"
        log "pam_gnome_keyring agregado a $f"
    else log "PAM login ya tenia gnome-keyring"; fi
    grep -q pam_gnome_keyring /etc/pam.d/gdm-password 2>/dev/null \
        || warn "/etc/pam.d/gdm-password no tiene pam_gnome_keyring (deberia venir con gdm)"

    # 2) socket de usuario del daemon (en vez de que cada sesion arranque el suyo)
    mkdir -p "$HOME/.config/systemd/user/sockets.target.wants"
    ln -sf /usr/lib/systemd/user/gnome-keyring-daemon.socket \
        "$HOME/.config/systemd/user/sockets.target.wants/gnome-keyring-daemon.socket"

    # 3) LA CLAVE: los navegadores Chromium/Electron eligen donde guardar el
    #    secreto de cookies segun XDG_CURRENT_DESKTOP. En GNOME usan libsecret,
    #    en niri caen a 'basic' -> claves distintas -> te deslogueas de todo.
    #    Forzamos gnome-libsecret SIEMPRE (archivos *-flags.conf en dotfiles/config).
    log "Flags --password-store=gnome-libsecret: vivaldi, chromium, chrome, brave, edge, code, electron"

    # 4) niri arranca gnome-keyring-daemon y exporta el entorno a dbus/systemd
    grep -q gnome-keyring-daemon "$REPO/dotfiles/config/niri/config.kdl" \
        && log "niri/config.kdl ya arranca gnome-keyring-daemon" \
        || warn "niri/config.kdl NO arranca gnome-keyring-daemon"

    cat <<'EOF' | tee -a "$LOG"
    IMPORTANTE:
     - El llavero 'login' se desbloquea solo si su password == tu password de usuario.
     - Si restauras ~/.local/share/keyrings desde la USB, su password es la de tu
       maquina principal: usa la MISMA password para bard0x, o cambiala despues
       con 'seahorse' (Contrasenas y claves -> clic derecho en Inicio -> Cambiar).
     - Inicia sesion SIEMPRE desde GDM (no con 'niri-session' desde una TTY).
EOF
}

services() {
    step "Servicios y grupos"
    local s
    for s in gdm NetworkManager bluetooth docker tlp thermald fstrim.timer systemd-timesyncd tailscaled paccache.timer; do
        sudo systemctl enable "$s" >>"$LOG" 2>&1 && log "enable $s" || warn "no se pudo habilitar $s"
    done
    # tlp: enmascarar rfkill para evitar conflictos (recomendado por tlp)
    sudo systemctl mask systemd-rfkill.service systemd-rfkill.socket >>"$LOG" 2>&1
    # power-profiles-daemon choca con tlp
    systemctl is-enabled power-profiles-daemon &>/dev/null && sudo systemctl disable --now power-profiles-daemon >>"$LOG" 2>&1
    # zona horaria automatica segun la IP al conectarse (viajes)
    sudo install -Dm755 -o root -g root "$REPO/system/NetworkManager/dispatcher.d/90-auto-timezone" \
        /etc/NetworkManager/dispatcher.d/90-auto-timezone && log "zona horaria automatica instalada"
    sudo systemctl enable NetworkManager-dispatcher >>"$LOG" 2>&1
    # NetworkManager usa iwd como backend wifi? -> dejamos wpa_supplicant (default) para evitar sorpresas
    for g in docker wireshark video input; do
        getent group "$g" &>/dev/null && sudo usermod -aG "$g" "$USER"
    done
    log "Grupos: docker, wireshark, video, input (se aplican al volver a iniciar sesion)"

    # zram (swap comprimida en RAM, util con 16GB)
    if [[ ! -f /etc/systemd/zram-generator.conf ]]; then
        printf '[zram0]\nzram-size = ram / 2\ncompression-algorithm = zstd\n' | sudo tee /etc/systemd/zram-generator.conf >/dev/null
        log "zram configurado"
    fi
    # unidades de usuario de los dotfiles
    mkdir -p "$HOME/.config/systemd/user/default.target.wants" "$HOME/.config/systemd/user/graphical-session.target.wants"
    ln -sf "$HOME/.config/systemd/user/low-battery-notify.service" "$HOME/.config/systemd/user/default.target.wants/"
    ln -sf "$HOME/.config/systemd/user/wallpaper-panel.service" "$HOME/.config/systemd/user/graphical-session.target.wants/"
    ln -sf "$HOME/.config/systemd/user/captive-portal.service" "$HOME/.config/systemd/user/graphical-session.target.wants/"
    for u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
        systemctl --user enable "$u" &>/dev/null || true
    done
}

theming() {
    step "Tema (GTK/iconos/fuentes)"
    [[ -d "$HOME/.themes/Colloid-Dark-Nord" ]] \
        || warn "No hay temas Colloid en ~/.themes: corre usb/unpack-usb.sh (assets) o instala colloid-gtk-theme-git/colloid-icon-theme-git"
    local gs=(
        "org.gnome.desktop.interface gtk-theme Colloid-Dark-Nord"
        "org.gnome.desktop.interface icon-theme Colloid-Nord-Dark"
        "org.gnome.desktop.interface color-scheme prefer-dark"
        "org.gnome.desktop.interface font-name 'Adwaita Sans 11'"
        "org.gnome.desktop.interface monospace-font-name 'JetBrainsMono Nerd Font 11'"
    )
    local line
    for line in "${gs[@]}"; do
        eval "dbus-run-session -- gsettings set $line" >>"$LOG" 2>&1 || warn "gsettings: $line"
    done
    fc-cache -f >/dev/null 2>&1
    # Wallpapers: si no vinieron en la USB, bajamos los del upstream de los dotfiles
    if [[ -z "$(ls -A "$HOME/Pictures/Wallpapers" 2>/dev/null)" ]]; then
        warn "Sin wallpapers locales; clonando saatvik333/wallpapers (~240MB)..."
        git clone --depth 1 https://github.com/saatvik333/wallpapers "$HOME/Pictures/Wallpapers" >>"$LOG" 2>&1 \
            || warn "no se pudieron bajar wallpapers"
    fi
    log "Tema aplicado"
}

shell() {
    step "Shell fish + neovim"
    if [[ "$(getent passwd "$USER" | cut -d: -f7)" != "/usr/bin/fish" ]]; then
        sudo chsh -s /usr/bin/fish "$USER" && log "fish es tu shell por defecto"
    fi
    if have nvim; then
        log "Sincronizando plugins de neovim (lazy.nvim)..."
        timeout 300 nvim --headless "+Lazy! restore" +qa >>"$LOG" 2>&1 || warn "lazy restore no termino; abre nvim y espera"
    fi
}

extras() {
    step "Ajustes extra"
    # navegador por defecto + manejadores
    xdg-settings set default-web-browser vivaldi-stable.desktop 2>/dev/null || true
    # docker: no hace falta sudo tras re-login
    # git: credential helper 'store' requiere ~/.git-credentials (viene en la USB)
    [[ -f "$HOME/.git-credentials" ]] || warn "Falta ~/.git-credentials (corre usb/unpack-usb.sh)"
    [[ -d "$HOME/.gnupg/private-keys-v1.d" ]] || warn "Falta ~/.gnupg: tus commits firmados (gpgsign=true) fallaran hasta restaurarla"
}

ctf() {
    step "Kit Attack-Defense (~/ctf)"
    bash "$REPO/ctf/setup-ad.sh" 2>&1 | tee -a "$LOG"
}

# ----------------------------------------------------------------------------- main
main() {
    echo "== portkillothon $(date) ==" >>"$LOG"
    if [[ "${1:-}" == "--list" ]]; then printf '%s\n' "${STEPS[@]}"; exit 0; fi
    local todo=("$@"); ((${#todo[@]})) || todo=("${STEPS[@]}")
    [[ " ${todo[*]} " == *" preflight "* ]] || sudo -v
    local s
    for s in "${todo[@]}"; do
        [[ " ${STEPS[*]} " == *" $s "* ]] || { err "Paso desconocido: $s"; exit 1; }
        "$s"
    done

    step "Resumen"
    if [[ -s "$FAILED" ]]; then
        warn "Paquetes que no se pudieron instalar (ver $FAILED):"
        sort -u "$FAILED" | sed 's/^/    - /'
    else
        log "Todo instalado sin fallos"
    fi
    log "Log completo: $LOG"
    echo
    echo "Siguiente: 1) usb/unpack-usb.sh <ruta-usb>   2) reiniciar   3) en GDM elegir 'Niri'"
}
main "$@"

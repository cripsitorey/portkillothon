#!/usr/bin/env bash
# Portal cautivo: cuando NetworkManager detecta que la red pide login
# (connectivity = portal), abre la pagina de inicio de sesion en una ventana
# de navegador aislada.
#
# Uso:
#   captive-portal.sh          vigila NetworkManager (lo arranca el servicio de usuario)
#   captive-portal.sh open     abre el portal a mano, sin esperar a la deteccion
#
# Por que un perfil aparte: el navegador normal puede tener DNS seguro (DoH),
# modo solo-HTTPS o bloqueadores que impiden que el portal intercepte la
# peticion. Un perfil temporal limpio no tiene nada de eso.

set -u

FALLBACK_CHECK_URL="http://ping.archlinux.org/nm-check.txt"
PROFILE_DIR="${XDG_RUNTIME_DIR:-/tmp}/captive-portal-browser"

# URL que usa NetworkManager para comprobar la conectividad (la ultima "uri=" gana).
check_url() {
    local url
    url=$(grep -hs '^[[:space:]]*uri=' \
        /usr/lib/NetworkManager/conf.d/*.conf \
        /etc/NetworkManager/NetworkManager.conf \
        /etc/NetworkManager/conf.d/*.conf 2>/dev/null | tail -n1 | cut -d= -f2- | tr -d '[:space:]')
    printf '%s\n' "${url:-$FALLBACK_CHECK_URL}"
}

# Si el portal responde con una redireccion, devolvemos su destino; si
# intercepta sin redirigir (pagina 200 con JS/meta refresh), abrir la propia URL
# de comprobacion en el navegador ya muestra el portal.
portal_url() {
    local check redirect
    check=$(check_url)
    redirect=$(curl -s -o /dev/null --max-time 5 -w '%{redirect_url}' "$check" 2>/dev/null)
    printf '%s\n' "${redirect:-$check}"
}

open_browser() {
    local url=$1 b
    for b in chromium vivaldi-stable google-chrome-stable brave; do
        if command -v "$b" >/dev/null 2>&1; then
            setsid -f "$b" \
                --user-data-dir="$PROFILE_DIR" \
                --no-first-run --no-default-browser-check \
                --new-window "$url" >/dev/null 2>&1
            return
        fi
    done
    setsid -f xdg-open "$url" >/dev/null 2>&1
}

open_portal() {
    local url
    url=$(portal_url)
    notify-send -a "Red" -i network-wireless \
        "Esta red pide iniciar sesión" "Abriendo el portal: $url" 2>/dev/null
    open_browser "$url"
}

connectivity() {
    LC_ALL=C nmcli -t -f CONNECTIVITY general 2>/dev/null
}

watch_portal() {
    local opened=false
    handle() {
        if [[ "$(connectivity)" == portal ]]; then
            # Solo una vez por cada vez que entramos en estado portal.
            if [[ $opened == false ]]; then
                opened=true
                open_portal
            fi
        else
            opened=false
        fi
    }

    handle
    # nmcli monitor avisa en cada cambio ("Connectivity is now 'portal'").
    LC_ALL=C nmcli monitor | while IFS= read -r line; do
        case "$line" in
            *[Cc]onnectivity*) handle ;;
        esac
    done
}

case "${1:-watch}" in
    open) open_portal ;;
    watch) watch_portal ;;
    *) echo "uso: $0 [watch|open]" >&2; exit 2 ;;
esac

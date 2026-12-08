#!/bin/bash
# Fondo de pantalla para niri: imágenes y GIF (awww) + videos (mpvpaper).
#
#   wallpaper.sh set <archivo> [--no-theme]   aplica un fondo (y sincroniza el tema)
#   wallpaper.sh restore                      al iniciar sesión: reanuda el video si lo había
#   wallpaper.sh current                      imprime la ruta del fondo actual
#   wallpaper.sh frame <video>                imprime un fotograma estático del video
#
# Con un video, awww muestra un fotograma por debajo (para la transición, para
# wallust y por si mpvpaper se cae) y mpvpaper reproduce el video encima.

set -uo pipefail

readonly WALL_DIR="$HOME/Pictures/Wallpapers"
readonly STATE_DIR="$HOME/.cache/wallpaper"
readonly STATE="$STATE_DIR/current"
readonly FRAMES="$STATE_DIR/frames"
readonly VIDEO_RE='\.(mp4|webm|mkv|mov|m4v|avi)$'
# -p de mpvpaper pausa el video cuando una ventana lo tapa por completo (ahorra batería)
readonly MPV_OPTS="no-audio loop panscan=1.0 hwdec=auto-safe"
readonly TRANSITION=(-t fade --transition-duration 1.5 --transition-fps 30)

die() { echo "wallpaper: $*" >&2; notify-send -u critical "Fondo de pantalla" "$*" 2>/dev/null; exit 1; }
is_video() { [[ ${1,,} =~ $VIDEO_RE ]]; }

frame_for() {
  local video="$1" out
  out="$FRAMES/$(printf '%s' "$video" | md5sum | cut -c1-16).jpg"
  if [[ ! -s $out || $video -nt $out ]]; then
    mkdir -p "$FRAMES"
    # segundo 1 (suele verse mejor que el primer cuadro); si dura menos, el primero
    ffmpeg -loglevel error -y -ss 1 -i "$video" -frames:v 1 -q:v 3 "$out" </dev/null
    [[ -s $out ]] || ffmpeg -loglevel error -y -i "$video" -frames:v 1 -q:v 3 "$out" </dev/null
  fi
  [[ -s $out ]] || return 1
  printf '%s\n' "$out"
}

stop_video() {
  pkill -x mpvpaper 2>/dev/null || return 0
  for _ in {1..20}; do pgrep -x mpvpaper >/dev/null || return 0; sleep 0.05; done
  pkill -9 -x mpvpaper 2>/dev/null || true
}

start_video() {
  command -v mpvpaper >/dev/null || die "Falta mpvpaper para fondos de video (yay -S mpvpaper)"
  setsid -f mpvpaper -p -o "$MPV_OPTS" ALL "$1" >/dev/null 2>&1
}

cmd_set() {
  local path theme=1
  [[ ${2:-} == --no-theme ]] && theme=0
  path=$(realpath -e -- "${1:?Uso: wallpaper.sh set <archivo>}" 2>/dev/null) || die "No existe: $1"
  [[ -f $path ]] || die "No es un archivo: $1"

  stop_video
  if is_video "$path"; then
    local frame
    frame=$(frame_for "$path") || die "No pude leer el video: ${path##*/}"
    awww img "$frame" "${TRANSITION[@]}" || die "awww no respondió (¿está corriendo awww-daemon?)"
    # arrancar el video cuando termina la transición del fotograma
    (sleep 1.5; start_video "$path") &
  else
    awww img "$path" "${TRANSITION[@]}" || die "awww no respondió (¿está corriendo awww-daemon?)"
  fi

  mkdir -p "$STATE_DIR"
  printf '%s\n' "$path" >"$STATE"

  if (( theme )); then
    "$HOME/.config/scripts/theme-sync.sh"
  fi
  wait
}

cmd_restore() {
  [[ -f $STATE ]] || exit 0
  local path
  path=$(<"$STATE")
  # awww-daemon ya restaura la última imagen por su cuenta; solo falta el video
  if [[ -f $path ]] && is_video "$path"; then
    stop_video
    start_video "$path"
  fi
}

cmd_current() {
  if [[ -f $STATE && -f $(<"$STATE") ]]; then
    cat "$STATE"
  else
    awww query 2>/dev/null | grep -oP '(?<=image: ).*' | head -n1
  fi
}

case "${1:-}" in
  set)     shift; cmd_set "$@" ;;
  restore) cmd_restore ;;
  current) cmd_current ;;
  frame)   frame_for "${2:?Uso: wallpaper.sh frame <video>}" ;;
  *)       sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac

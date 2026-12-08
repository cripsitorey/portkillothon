#!/bin/bash
# Luz nocturna (gammastep) para waybar y Mod+N.
#   nightlight.sh toggle   -> pausa/reanuda (o inicia si no está corriendo)
#   nightlight.sh status   -> JSON para el módulo custom/nightlight de waybar
#
# gammastep no permite consultar si está pausado, así que guardamos el PID
# de la instancia pausada; si gammastep se reinicia, el estado deja de valer solo.

readonly STATE="${XDG_RUNTIME_DIR:-/tmp}/nightlight-paused"
readonly WAYBAR_SIGNAL=8

pid() { pgrep -x gammastep | head -1; }

paused() {
  local p
  p=$(pid)
  [[ -n $p && -f $STATE && $(<"$STATE") == "$p" ]]
}

case "${1:-status}" in
  toggle)
    p=$(pid)
    if [[ -z $p ]]; then
      rm -f "$STATE"
      setsid -f gammastep >/dev/null 2>&1
    else
      kill -USR1 "$p"
      if paused; then rm -f "$STATE"; else echo "$p" >"$STATE"; fi
    fi
    pkill -RTMIN+$WAYBAR_SIGNAL -x waybar
    ;;
  status)
    if [[ -z $(pid) ]]; then
      printf '{"text":"\U000F0599","class":"off","tooltip":"Luz nocturna: apagada (clic para iniciar)"}\n'
    elif paused; then
      printf '{"text":"\U000F0599","class":"paused","tooltip":"Luz nocturna: en pausa (clic para activar)"}\n'
    else
      printf '{"text":"\U000F0594","class":"on","tooltip":"Luz nocturna: activa (clic para pausar)"}\n'
    fi
    ;;
  *)
    echo "Uso: $0 {toggle|status}" >&2; exit 1 ;;
esac

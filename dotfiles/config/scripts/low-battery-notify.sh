#!/bin/bash
# Avisos de batería baja. Lee directo de sysfs (no necesita acpi).
# Avisa al CRUZAR cada umbral (<=), así no se salta ninguno aunque la batería
# baje varios % entre revisiones. La hibernación automática la hace UPower
# (/etc/UPower/UPower.conf.d/90-bateria-desgastada.conf, al 6%).

readonly WARN=20 CRIT=10 LAST=7
readonly INTERVAL=30

bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1)
[[ -n $bat ]] || { echo "No se encontró batería"; exit 1; }

notified=0 # nivel más bajo ya avisado en esta descarga (0 = ninguno)

while true; do
  status=$(<"$bat/status")
  level=$(<"$bat/capacity")

  if [[ $status == "Discharging" ]]; then
    if (( level <= LAST )) && (( notified != LAST )); then
      notify-send -u critical -a "Batería" -i battery-empty \
        "Batería ${level}% — guarda tu trabajo" \
        "El equipo va a hibernar en cualquier momento. Conecta el cargador."
      notified=$LAST
    elif (( level <= CRIT && level > LAST )) && (( notified == 0 || notified == WARN )); then
      notify-send -u critical -a "Batería" -i battery-caution \
        "Batería ${level}%" "Conecta el cargador ya."
      notified=$CRIT
    elif (( level <= WARN && level > CRIT )) && (( notified == 0 )); then
      notify-send -u normal -a "Batería" -i battery-low \
        "Batería ${level}%" "Conecta el cargador pronto."
      notified=$WARN
    fi
  else
    notified=0
  fi

  sleep "$INTERVAL"
done

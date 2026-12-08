#!/usr/bin/env bash
# Captura trafico de TU vulnbox rotando pcaps cada N segundos, para analizarlo
# luego con tulip/wireshark y entender que ataques recibes.
# Correr en la vulnbox, o reenviar por ssh desde la laptop:
#   ./capture.sh [interfaz] [segundos]
#   ssh root@VULNBOX "tcpdump -i game -U -w - 'not port 22'" > ~/ctf/captures/live.pcap
IFACE="${1:-any}"
ROT="${2:-60}"
OUT="${OUT:-/tmp/pcaps}"
mkdir -p "$OUT"
exec tcpdump -i "$IFACE" -s 0 -G "$ROT" -Z root -w "$OUT/cap-%Y%m%d-%H%M%S.pcap" 'not port 22'

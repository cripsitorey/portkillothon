# portkillothon

Réplica del entorno Arch (niri) + kit CTF A/D. Ver `README.md`.

## Regla obligatoria

Todo cambio del entorno (dotfile, script, servicio de systemd, paquete,
archivo que va a `/etc`) se refleja, en el mismo commit, en:

1. `install.sh`: una máquina nueva debe quedar igual sin pasos a mano.
2. `README.md`: qué hace, dónde está y cómo usarlo (tabla de pasos,
   sección correspondiente y *Estructura*).

No des un cambio por terminado si solo existe en esta máquina.

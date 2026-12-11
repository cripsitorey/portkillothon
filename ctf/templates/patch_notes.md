# Defensa de la vulnbox — checklist

Objetivo: tapar el bug sin que el servicio deje de responder (si cae, pierdes
puntos de SLA). Haz backup antes con `backup_services.sh`.

## Primeros 5 minutos
- [ ] `backup_services.sh` de `/root /home /opt /srv`.
- [ ] Cambiar credenciales por defecto (root, DB, paneles).
- [ ] `capture.sh` corriendo para grabar el trafico desde el inicio.
- [ ] En la laptop: `pcap-sync.sh root@VULNBOX` y `cd ~/ctf/tools/tulip && docker compose up -d`
      (antes, en `tulip/.env`: `TICK_START`, `TICK_LENGTH`, `FLAG_REGEX`). Tulip en http://localhost:3000.
- [ ] Inventario: `ss -tlnp` — qué servicios y en qué puertos.

## Parcheo
- [ ] Reproducir el bug en local antes de tocar el server.
- [ ] Parche mínimo: validar/filtrar la entrada, no reescribir el servicio.
- [ ] Verificar que el servicio sigue pasando el checker (SLA).
- [ ] Guardar el diff en `~/ctf/patches/`.

## Filtrado de capa 7 (sin tocar el binario)
Usar `ctf_proxy` delante del servicio para bloquear payloads con el patrón del
ataque que viste en los pcaps. Útil cuando no puedes recompilar.

## No olvidar
- No bloquees el tráfico del checker (suele venir de una IP/red conocida).
- No mates tu propio servicio “por si acaso”: SLA caído = puntos perdidos.
- Rota la captura y revísala en tulip para robar los exploits de los demás.

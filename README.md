# portkillothon

Réplica de mi entorno de Arch (niri + GNOME de respaldo) con todo el kit para un
CTF **Attack-Defense**, en una máquina nueva. Dotfiles + listas de paquetes +
instalador idempotente.

## Flujo completo en la máquina nueva

1. **Instalar Arch** con `archinstall` → ver [`system/archinstall.md`](system/archinstall.md).
2. Primer arranque, iniciar sesión en la TTY e instalar git:
   ```sh
   sudo pacman -Syu git
   git clone https://github.com/USUARIO/portkillothon ~/portkillothon
   cd ~/portkillothon
   ./install.sh
   ```
3. Pasar los secretos y assets desde la USB:
   ```sh
   ./usb/unpack-usb.sh /run/media/.../portkillothon-secretos-*.tar.zst.gpg
   ```
4. **Reiniciar** y en GDM elegir la sesión **Niri**.
5. (Opcional) Montar el kit de equipo A/D: `./install.sh ctf`.

> El repo queda en `~/portkillothon` y los dotfiles se enlazan **desde ahí**
> (symlinks). No muevas ni borres la carpeta.

## Qué hace `install.sh`

Se puede correr por pasos: `./install.sh --list`, o p.ej. `./install.sh packages ctf`.

| Paso | Qué hace |
|------|----------|
| `preflight` | Comprueba Arch/red/no-root y hace `pacman -Syu`. |
| `pacman_conf` | Color, descargas paralelas, habilita **multilib**. |
| `repos` | Añade **Chaotic-AUR** (binarios) y **BlackArch** (herramientas). |
| `aur_helper` | Instala **yay**. |
| `packages` | Instala todo lo de `packages/*.txt` (repo → pacman, AUR → yay). |
| `dotfiles` | Enlaza los dotfiles, respaldando lo que hubiera. |
| `keyring` | **Arregla el llavero** (ver abajo). |
| `services` | Habilita gdm, NetworkManager, docker, tlp…, grupos, zram, portal cautivo y zona horaria automática. |
| `theming` | Tema Colloid-Dark-Nord, iconos, fuentes, wallpapers. |
| `shell` | fish por defecto + plugins de neovim. |
| `extras` | Navegador por defecto y comprobaciones de secretos. |
| `ctf` | Monta `~/ctf` con tulip, farm, proxy y plantillas. |

Lo que no se pueda instalar queda anotado en `~/portkillothon-fallidos.txt`.

## El problema del llavero (gnome-keyring)

El síntoma que tenía: al cambiar entre niri y GNOME se cerraban las sesiones del
navegador y había que desbloquear el llavero a mano. El paso `keyring` replica la
solución que ya funciona:

- **PAM** (`login` y `gdm-password`) desbloquean el llavero *login* con tu
  contraseña de usuario al iniciar sesión.
- Los navegadores Chromium/Electron se fuerzan a `--password-store=gnome-libsecret`
  (archivos `*-flags.conf`), así usan **el mismo** almacén en niri y en GNOME y no
  se invalidan las cookies al cambiar.
- niri arranca `gnome-keyring-daemon` y exporta el entorno a D-Bus/systemd.

**Clave:** inicia sesión siempre desde **GDM** y usa la **misma contraseña** de
usuario que la máquina principal (o cámbiala con `seahorse`), para que el llavero
restaurado se abra solo.

## Red: portal cautivo y zona horaria automática

- **Portal cautivo** (wifis de hoteles, aeropuertos…): el servicio de usuario
  `captive-portal.service` vigila NetworkManager y, cuando la red pide iniciar
  sesión, avisa y abre la página de login en una ventana de Chromium con un
  perfil temporal (sin DNS seguro, solo-HTTPS ni bloqueadores que rompan la
  redirección). A mano: `~/.config/scripts/captive-portal.sh open`.
- **Zona horaria automática**: `/etc/NetworkManager/dispatcher.d/90-auto-timezone`
  consulta la zona de la IP pública (`ipinfo.io`, respaldo `ip-api.com`) cada vez
  que hay internet completo y la aplica con `timedatectl` si cambió. Con VPN o
  exit node de Tailscale pondrá la zona del servidor de salida. Los cambios
  quedan en `journalctl -t auto-timezone`.

## Ajustes del escritorio

- **Batería en waybar**: el icono cambia de color según el nivel mientras
  descarga: amarillo 31–60 %, naranja 11–30 %, rojo parpadeante ≤10 %
  (verde cargando, azul enchufado).

## Secretos — nunca van a git

Las llaves (`~/.ssh`, `~/.gnupg`, `.git-credentials`, el llavero, tokens…) y los
assets pesados (temas, iconos, fuentes, wallpapers) se pasan por USB cifrados:

```sh
# máquina principal
./usb/pack-usb.sh /run/media/.../MI_USB
# máquina nueva (tras install.sh)
./usb/unpack-usb.sh /run/media/.../portkillothon-secretos-*.tar.zst.gpg
```

## Estructura

```
install.sh              instalador por pasos
packages/*.txt          listas (base, desktop, gnome, apps, ctf, uv-tools)
dotfiles/config/        ~/.config/*  (se enlazan)
dotfiles/home/          ~/.bashrc, ~/.gitconfig, ...
system/archinstall.md   guía de instalación de Arch
system/NetworkManager/  dispatcher de zona horaria automática (va a /etc)
usb/pack-usb.sh         empaqueta secretos+assets (principal)
usb/unpack-usb.sh       los restaura (nueva)
ctf/setup-ad.sh         monta ~/ctf (tulip, farm, proxy, peass)
ctf/templates/          plantillas de exploit/captura/backup/parcheo
docs/herramientas.html  guía visual de todas las herramientas
```

## Regla: cada cambio va al instalador y a este README

Siempre que se añada o edite algo del entorno (un dotfile, script, servicio,
paquete o archivo de sistema), en el **mismo commit**:

1. **`install.sh`**: que una máquina nueva quede igual sin pasos a mano
   (enlazar, copiar a `/etc`, habilitar servicios, instalar paquetes…).
2. **`README.md`**: qué hace, dónde está y cómo usarlo o desactivarlo
   (tabla de pasos, la sección que corresponda y la *Estructura*).

Un cambio que solo existe en esta máquina no está terminado.

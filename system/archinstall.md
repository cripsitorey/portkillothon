# Instalación de Arch con `archinstall` (laptop Intel Core Ultra 7, iGPU, 16 GB, 512 GB)

Arranca el ISO oficial de Arch. Conéctate a internet (`iwctl` para wifi, o cable).
Actualiza el instalador y lánzalo:

```sh
pacman -Sy archinstall
archinstall
```

## Opciones recomendadas (una por una)

| Opción | Valor | Por qué |
|--------|-------|---------|
| **Archinstall language** | English | Da igual, solo el instalador. |
| **Mirrors** | tu país / `Worldwide`, y activa reflector | Descargas más rápidas. |
| **Locales** | Keyboard `us`; Lang `en_US`; **System lang `es_EC.UTF-8`** | Igual que tu máquina (teclado US, sistema en español). |
| **Disk configuration** | Best-effort → el SSD → **Btrfs** con subvolúmenes y **snapshots** | Btrfs te deja revertir con snapper si algo se rompe. |
| **Disk encryption** | Opcional (LUKS) | Si llevas secretos en el disco, actívalo. Apunta la passphrase. |
| **Bootloader** | **systemd-boot** (o GRUB) | systemd-boot es simple en UEFI. |
| **Swap** | On (zram) | Ya lo reconfigura `install.sh`. |
| **Hostname** | `portkillothon` | El que quieras. |
| **Root password** | — | Déjalo y usa sudo, o ponlo; a gusto. |
| **User account** | usuario **`bard0x`**, con sudo | **Importante**: varias configs tienen `/home/bard0x` escrito a mano. |
| **Profile** | **Minimal** (sin Desktop) | niri y GNOME los instala el script, no archinstall. |
| **Audio** | **Pipewire** | Igual que tu máquina. |
| **Kernels** | `linux` (y si quieres, `linux-lts` de respaldo) | — |
| **Network configuration** | **NetworkManager** | El script cuenta con NM. |
| **Additional packages** | `git base-devel vim` | Lo mínimo para clonar y correr el script. |
| **Timezone** | `America/Guayaquil` | El tuyo. |
| **Automatic time sync (NTP)** | On | — |

No elijas ningún entorno de escritorio ni GPU propietaria: esta laptop es solo
**iGPU Intel** (Arc/Xe) y el driver (`mesa`, `vulkan-intel`, `intel-media-driver`)
lo pone `install.sh`. **Nada de NVIDIA** aquí.

Instala, sal del chroot y reinicia.

## Primer arranque

```sh
# conectar a la red
nmtui                      # o: nmcli dev wifi connect "SSID" password "..."

# clonar y ejecutar
sudo pacman -Syu git       # (ya debería estar; actualiza igual)
git clone https://github.com/USUARIO/portkillothon ~/portkillothon
cd ~/portkillothon
./install.sh
```

## Sobre tu pregunta del `-Syu`

Sí, conviene, y el script **ya lo hace** en el paso `preflight` (antes de tocar
nada). En Arch nunca hagas instalaciones parciales (`-Sy paquete` suelto): siempre
`-Syu` para no romper dependencias. Si pasaron semanas desde que se generó el ISO,
el primer `-Syu` puede traer una `archlinux-keyring` nueva; si pacman se queja de
firmas, corre antes `sudo pacman -Sy archlinux-keyring` y repite.

## Consideraciones

- **Usuario `bard0x`**: no lo cambies o tendrás que editar rutas a mano.
- **Btrfs + snapshots**: si lo eliges, `install.sh` instala `snap-pac` para tener
  un snapshot automático antes de cada operación de pacman.
- **Compilación AUR**: con Chaotic-AUR casi todo viene precompilado; lo que no,
  yay lo compila (burpsuite, powershell… pueden tardar). Hazlo con tiempo.
- **Hazlo días antes** de la competencia y, si puedes, **prueba el script en una
  VM** primero. Es idempotente: si falla a la mitad, se vuelve a correr.
- Lleva **adaptador ethernet**: en los A/D la red suele ser por cable + VPN.
```

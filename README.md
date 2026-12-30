# AraOS for the ZWO ASIAIR Pro

<img src="docs/araos-logo.png" alt="AraOS logo" width="240">

AraOS for the **ZWO ASIAIR Pro** (Raspberry Pi 4B 4GB based): a
[Raspberry Pi OS Lite](https://www.raspberrypi.com/software/operating-systems/)
(arm64, no GUI, Debian 13 "Trixie") based image with a WiFi access point and everything ready for
[AlpacaBridge](https://github.com/open-astro/AlpacaBridge).

This repository is identical to
[araos-raspberrypi](https://github.com/open-astro/araos-raspberrypi),
with one difference: the ASIAIR Pro's four **12V DC power output ports are
turned on** at boot. The image bakes the following line into
`/boot/firmware/config.txt` (per the
[ASIAIR Pro install doc](https://www.openastro.net/docs/sbc-install/zwo-asiair-pro)):

```
gpio=12,13,26,18=op,dh,pu
```

The OS **runs from the microSD card** - flash it, insert it, power on.

## Supported hardware

| Device | Kernel | Status |
|--------|--------|--------|
| ZWO ASIAIR Pro | Raspberry Pi OS stock | 🚧 In progress |

See [HARDWARE.md](HARDWARE.md) for a full breakdown of the ASIAIR Pro's
internals (board, ports, GPIO map, DSLR snap port, power monitoring),
surveyed live on stock ZWO firmware.

> **ZWO EAF/EFW:** the stock Raspberry Pi OS kernel ships with HIDRAW
> enabled, and the image bakes in a udev rule granting device access, so ZWO
> HID accessories should work out of the box.

## Install

### 1. Download + flash

Grab the latest `openastro-zwo-asiair-pro.img.xz` from the
[latest release](../../releases/latest) page and flash it to a microSD card (8 GB+) with
[Raspberry Pi Imager](https://www.raspberrypi.com/software/),
[balenaEtcher](https://etcher.balena.io/), or `dd`:

```bash
xzcat openastro-zwo-asiair-pro.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

(Use Imager's "No customisation" option - credentials and WiFi are already
baked in.)

### 2. Boot

Insert the microSD and power on. The device boots and runs entirely from the
SD card - leave it in. The 12V power output ports come on at power-up.

## First boot defaults

| Setting | Value |
|---------|-------|
| Hostname | `openastro` (`openastro.local` via mDNS) |
| Login | `astro` / `astro` - **change immediately:** `passwd` |
| WiFi AP | `OpenAstro-XXXX` (2.4 GHz, ch 6), password `12345678` |
| AP address | `172.24.1.1` (DHCP for clients) |
| Ethernet | DHCP |
| 12V power ports | On (GPIO 12, 13, 26, 18 driven high at boot) |
| Buzzer | AraOS jingle plays on the piezo (GPIO 19) once the system is up (`/usr/local/sbin/openastro-beep`) |

`XXXX` is the last 4 hex digits of the board's WiFi MAC address (e.g.
`OpenAstro-915D`), applied automatically on first boot so multiple boards in
the same place each get a unique hotspot name.

**Connecting**

- **On the hotspot** (`OpenAstro-XXXX`): `ssh astro@172.24.1.1`. This always
  works: the access point starts automatically at every boot.
- **On your network** (Ethernet or WiFi): `ssh astro@openastro.local`, or the
  IP address your router assigned. `.local` names work on macOS, iOS,
  Windows 10/11 and most Linux desktops.
- **`openastro.lan`** works only if your router registers device names
  (OpenWrt and GL.iNet do; many routers do not).
- **If you change the hostname**, use `<new-name>.local`.

### WiFi: hotspot and your home network

**Can it do both at the same time? Yes.** The hotspot stays on when the
ASIAIR Pro joins your own WiFi network.

- **Join your network** from the WiFi card in AlpacaBridge's web page, or with
  `sudo nmcli dev wifi connect <SSID> password <pass>`.
- **The ASIAIR Pro is then reachable both ways**: `172.24.1.1` on the hotspot, and
  `openastro.local` on your network.
- **Both share one radio, so they also have to share one WiFi channel.** The
  hotspot starts on 2.4 GHz channel 6. If the connection drops, especially on
  a 5 GHz network, join your router's 2.4 GHz network instead or use Ethernet.
- **Ethernet works alongside the hotspot** and is the most reliable choice.

Joining a network with the hotspot on was tested on the Raspberry Pi 3B+, 4
and 5 (2026-08-17). The ASIAIR Pro uses the same WiFi setup, but this test
hasn't been repeated on it.

The hotspot runs on its own virtual interface (`ap0`) and your network on
`wlan0`, both managed by NetworkManager.

## AlpacaBridge

[AlpacaBridge](https://github.com/open-astro/AlpacaBridge) is **preinstalled**
from the OpenAstro apt repository, so the board works at a dark site straight
from the flash - no internet required. When the board does have internet, it
stays current with `sudo apt update && sudo apt upgrade`.

## Build the image yourself

The image is built from a stock Raspberry Pi OS Lite (arm64) image plus the
AraOS layer. On an **aarch64** host (an arm64 Debian box, or a Pi itself
- it's a native chroot, no emulation):

```bash
# 1. grab the latest Raspberry Pi OS Lite arm64 image
wget https://downloads.raspberrypi.com/raspios_lite_arm64/images/raspios_lite_arm64-2026-06-19/2026-06-18-raspios-trixie-arm64-lite.img.xz

# 2. bake in the OpenAstro layer and repack
sudo apt install parted e2fsprogs dosfstools
sudo build/build-openastro-image.sh 2026-06-18-raspios-trixie-arm64-lite.img.xz images/openastro-zwo-asiair-pro.img.xz
```

- [`build/build-openastro-image.sh`](build/build-openastro-image.sh) - customizes
  the Raspberry Pi OS image in a chroot and produces a compressed, flashable
  `.img.xz`.
- [`openastro/openastro-setup.sh`](openastro/openastro-setup.sh) - the AraOS
  layer (WiFi AP, baked-in credentials, ZWO udev rule, 12V power ports on).
  Idempotent; also runnable directly on a booted board.

## Sibling projects

- [araos-raspberrypi](https://github.com/open-astro/araos-raspberrypi)
  - the same AraOS layer for stock Raspberry Pi 3B+/4/5 boards.
- [araos-orangepi-4pro-a733](https://github.com/open-astro/araos-orangepi-4pro-a733)
  - same AraOS layer for the Orange Pi 4 Pro (Allwinner A733).

## License

See [LICENSE.md](LICENSE.md).

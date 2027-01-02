# AraOS for the ZWO ASIAIR Pro

<img src="docs/araos-logo.png" alt="AraOS logo" width="240">

AraOS for the **ZWO ASIAIR Pro** (Raspberry Pi 4B 4GB based): a
[Raspberry Pi OS Lite](https://www.raspberrypi.com/software/operating-systems/)
(arm64, no GUI, Debian 13 "Trixie") based image with a WiFi access point and everything ready for
[AlpacaBridge](https://github.com/open-astro/AlpacaBridge).

This repository is identical to
[araos-raspberrypi](https://github.com/open-astro/araos-raspberrypi),
with these main differences: WiFi runs either the hotspot or your own network,
[not both](#wifi-what-works-on-24-ghz-and-5-ghz), and the ASIAIR Pro's four
**12V DC power output ports are turned on** at boot. The image bakes the following line into
`/boot/firmware/config.txt` (per the
[ASIAIR Pro install doc](https://www.openastro.net/docs/sbc-install/zwo-asiair-pro)):

```
gpio=12,13,26,18=op,dh,pu
```

The OS **runs from the microSD card** - flash it, insert it, power on.

## Supported hardware

| Device | Kernel | Status |
|--------|--------|--------|
| ZWO ASIAIR Pro | Raspberry Pi OS stock | ✅ Working, tested on hardware |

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

- **On the hotspot** (`OpenAstro-XXXX`): `ssh astro@172.24.1.1`. The
  hotspot starts at boot unless the ASIAIR Pro joins a WiFi network you saved.
- **On your network** (Ethernet or WiFi): `ssh astro@openastro.local`, or the
  IP address your router assigned. `.local` names work on macOS, iOS,
  Windows 10/11 and most Linux desktops.
- **`openastro.lan`** works only if your router registers device names
  (OpenWrt and GL.iNet do; many routers do not).
- **If you change the hostname**, use `<new-name>.local`.

## WiFi: what works on 2.4 GHz and 5 GHz

The ASIAIR Pro has one WiFi radio. It can use either band, but it does one job at a time: run its own hotspot, or join your WiFi network.

Images up to `v2026.12.19` try to do both at once, which can crash the WiFi. Flash a newer image to get what's described here.

| | 2.4 GHz | 5 GHz |
|---|---|---|
| **Run its own hotspot** | ✅ Yes. It starts this way after installing | ✅ Yes, switch to it in AlpacaBridge |
| **Join your WiFi network** | ✅ Yes | ✅ Yes |
| **Hotspot and your network at the same time** | ❌ No, the WiFi chip crashed in our tests | ❌ No, not with one on each band either |
| **Search for networks while the hotspot is on** | ✅ Yes | ✅ Yes |
| **Join a network that only allows WPA3** | Not tested. Set your router to WPA2, or WPA2/WPA3 mixed | Not tested. Set your router to WPA2, or WPA2/WPA3 mixed |
| **WiFi in general** | Reaches farther, slower (72 Mbit/s link in our test, joined to a network) | Shorter reach, faster (433 Mbit/s link in our test, joined to a network) |

✅ works, tested on a real ASIAIR Pro · ❌ no

The ASIAIR Pro can't see 6 GHz networks. If you have a WiFi 6E or 7 router, use its 2.4 or 5 GHz network.

**Which one should I use?**

- **At a dark site:** the 2.4 GHz hotspot. It reaches farther, and every phone and laptop can see it.
- **At home:** join your 5 GHz network if the signal is good where the ASIAIR Pro sits, otherwise your 2.4 GHz network.
- **Hotspot and your network together:** connect the ASIAIR Pro to your network with an Ethernet cable and leave the hotspot on. If you saved a WiFi network before, press **Forget** next to it first. Otherwise the ASIAIR Pro joins it after a restart and the hotspot stays off.

### WiFi: hotspot and your home network

Everything is done from the **WiFi** card in AlpacaBridge (**Server Info** tab): pick a network, join it with its password, and manage the **Personal Hotspot**.

- **Joined to a WiFi network** (2.4 or 5 GHz): the `OpenAstro-XXXX` hotspot is off. Reach the ASIAIR Pro through that network at `http://openastro.local:6800`.
- **Hotspot on** (2.4 or 5 GHz, your choice): the ASIAIR Pro isn't on your WiFi network. Join the hotspot and open `http://172.24.1.1:6800`.
- **After a restart**, the ASIAIR Pro looks for your saved network for about 30 seconds, then starts the hotspot if it can't join, for example at a dark site. If your router comes on later than that, restart the ASIAIR Pro or join the hotspot and pick your network in AlpacaBridge.
- **Don't switch Personal Hotspot off before you join a network.** Joining turns the hotspot off for you, and it can still come back at a dark site. If you switch it off yourself, it stays off, also after a restart, and you then need an Ethernet cable to reach the ASIAIR Pro away from home.
- **If your phone says "Could not join: Load failed"**, the join may still have worked. The hotspot goes off as soon as the ASIAIR Pro starts joining, and AlpacaBridge 7.0.0 can show that as an error. Wait 30 seconds: if the hotspot doesn't come back, put your phone on your own WiFi network and open `http://openastro.local:6800`. AlpacaBridge 7.0.1 will fix the message.
- **If joining fails**, the hotspot comes back within about 30 seconds. After a wrong password, press **Forget** next to the network before you try again. Otherwise AlpacaBridge uses the same wrong password without asking (seen on 7.0.0).

### Changing the hotspot band or name

1. The image sets your country to US. If you're somewhere else, choose your country in the **WiFi** card first.
2. Choose **2.4 GHz** or **5 GHz**, or change the name or password, under **Personal Hotspot**. Your phone loses the connection for a moment; join the hotspot again.

**Only do this while the hotspot is on.** If you change it while the ASIAIR Pro is joined to a WiFi network, AlpacaBridge saves the hotspot as off. It then stays off, also after a restart, until you turn **Personal Hotspot** on again.

When you switch bands, the channel is picked from the hotspot's name. You can't choose it in AlpacaBridge. An iPhone joined on 2.4 GHz channel 6 and on 5 GHz channels 36 and 149 (2026-12-31).

### Hotspot security

The hotspot uses WPA2 after installing. In AlpacaBridge 7.0.0, any change to the hotspot (name, password, band, or turning it on or off) makes it accept the older, weaker WPA1 too. AlpacaBridge 7.0.1 will fix this, but it isn't out yet. Once you have it, and while the hotspot is on, tap the band you already use under **Personal Hotspot** and confirm, then join the hotspot again. Don't turn the hotspot off while you're connected through it.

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

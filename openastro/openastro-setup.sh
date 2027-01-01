#!/bin/bash
# OpenAstro layer for the ZWO ASIAIR Pro (Raspberry Pi 4B 4GB based).
# Identical to the araos-raspberrypi layer, except that the hotspot shares
# wlan0 with the user's network (see below) and the ASIAIR Pro's 12V DC output
# ports are switched on via GPIO in config.txt.
#
# This turns a stock Raspberry Pi OS Lite (arm64, Trixie) image into the
# OpenAstro OS: a WiFi access point (OpenAstro-XXXX / 12345678), baked-in
# credentials (astro/astro, no first-boot wizard), and the plumbing
# AlpacaBridge expects. The OS runs from the microSD card. On first boot the
# SSID gains a per-board suffix from the wlan0 MAC (e.g. OpenAstro-915D) so
# multiple boards don't collide.
#
# AlpacaBridge is preinstalled from the OpenAstro apt repository
# (apt.openastro.net) and stays current with apt upgrade.
#
# The AP is a NetworkManager keyfile connection (mode=ap, ipv4.method=shared)
# on wlan0, which it shares with the user's own network: one or the other, not
# both. Earlier images ran the hotspot on a virtual interface (ap0) beside it.
# Joining a network with phones on the hotspot then moved it to the router's
# channel, and the BCM4345/6 firmware (7.45.265) crashed 8-20 s later, on a
# 2.4 GHz and on a 5 GHz network (2026-12-31). After a restart the board joins a
# saved network first; the hotspot starts if none connects. Raspberry Pi OS
# (Bookworm onwards) already uses NetworkManager for all interfaces, so unlike
# the Orange Pi image there is no systemd-networkd split: ethernet stays on NM's
# default DHCP.
#
# Idempotent: safe to re-run. Runs as root, either in the image-build chroot
# (build/build-openastro-image.sh) or post-flash on a booted board.

set -euo pipefail

# --- Config (override via env) ---
AP_SSID="${AP_SSID:-OpenAstro}"
AP_PASSPHRASE="${AP_PASSPHRASE:-12345678}"
AP_IP="${AP_IP:-172.24.1.1}"                # pinned (not NM's 10.42.0.1 default) so docs can give a fixed bridge IP
AP_BAND="${AP_BAND:-bg}"                    # 2.4 GHz for range; "a"/36 = 5 GHz
AP_CHANNEL="${AP_CHANNEL:-6}"
AP_COUNTRY="${AP_COUNTRY:-US}"

log() { echo "[openastro] $*"; }
[ "$(id -u)" -eq 0 ] || { echo "Must run as root." >&2; exit 1; }

# ============================================================
# Packages
# ============================================================
log "Installing packages..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# network-manager and dnsmasq-base are preinstalled on RPi OS, but
# be explicit so this script also converts a stripped-down base.
# python3-rpi-lgpio: RPi.GPIO-compatible API on Trixie, for the buzzer.
apt-get install -y -qq \
    network-manager dnsmasq-base nftables iw wireless-regdb \
    python3-rpi-lgpio \
    avahi-daemon libnss-mdns bluez \
    >/dev/null

# ============================================================
# WiFi access point (NetworkManager)
# ============================================================
# The AP is an NM keyfile connection with mode=ap and ipv4.method=shared -
# NM's internal dnsmasq serves DHCP/DNS and sets up NAT to whatever uplink
# exists. AlpacaBridge's WiFi manager drives this same NM setup over D-Bus
# (polkit rule ships in the AlpacaBridge .deb).
log "Configuring WiFi access point..."

# Remove the virtual AP interface of earlier images (see the header).
systemctl disable openastro-ap-iface.service >/dev/null 2>&1 || true
rm -f /usr/local/sbin/openastro-ap-iface \
    /etc/systemd/system/openastro-ap-iface.service \
    /etc/systemd/system/NetworkManager.service.d/openastro-ap-iface.conf

# autoconnect starts the hotspot at boot unless a saved network connects first,
# so the board can be reached at ${AP_IP} when it isn't on the user's network.
AP_UUID=$(cat /proc/sys/kernel/random/uuid)
mkdir -p /etc/NetworkManager/system-connections
cat > /etc/NetworkManager/system-connections/OpenAstro-AP.nmconnection <<EOF
[connection]
id=OpenAstro-AP
uuid=${AP_UUID}
type=wifi
interface-name=wlan0
autoconnect=true
# Below default (0): saved client networks are tried first; the hotspot is
# the fallback when none of them connects.
autoconnect-priority=-10
# Retry forever: with the default (4 attempts) a slow first boot can
# permanently block the AP until reboot.
autoconnect-retries=0

[wifi]
mode=ap
ssid=${AP_SSID}
band=${AP_BAND}
channel=${AP_CHANNEL}

[wifi-security]
key-mgmt=wpa-psk
# WPA2 with AES only. Without these three the hotspot also accepts WPA1/TKIP.
proto=rsn;
pairwise=ccmp;
group=ccmp;
psk=${AP_PASSPHRASE}

[ipv4]
method=shared
addresses=${AP_IP}/24

[ipv6]
method=disabled
EOF
chmod 600 /etc/NetworkManager/system-connections/OpenAstro-AP.nmconnection

# Keyfile was just (re)written with the generic SSID - let the suffixer run
# again on next boot.
rm -f /var/lib/openastro/ssid-set

# Per-board SSID: suffix with the last 4 hex digits of the wlan0 MAC (unique
# and burned into the SoC/radio). Runs once on first boot, before NM, so
# multiple boards at a star party don't collide on the same SSID.
cat > /usr/local/sbin/openastro-ssid <<'EOF'
#!/bin/bash
set -euo pipefail
for _ in $(seq 1 60); do
    [ -r /sys/class/net/wlan0/address ] && break
    sleep 1
done
mac=$(tr -d ':' < /sys/class/net/wlan0/address)
suffix=$(echo "${mac: -4}" | tr 'a-f' 'A-F')
[ ${#suffix} -eq 4 ] || exit 0   # no/odd MAC: keep the generic SSID
sed -i "s/^ssid=\(.*\)/ssid=\1-${suffix}/" \
    /etc/NetworkManager/system-connections/OpenAstro-AP.nmconnection
EOF
chmod 755 /usr/local/sbin/openastro-ssid

cat > /etc/systemd/system/openastro-ssid.service <<'EOF'
[Unit]
Description=OpenAstro: per-board AP SSID from wlan0 MAC
Before=NetworkManager.service
ConditionPathExists=!/var/lib/openastro/ssid-set

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-ssid
ExecStartPost=/bin/mkdir -p /var/lib/openastro
ExecStartPost=/bin/touch /var/lib/openastro/ssid-set

[Install]
WantedBy=multi-user.target
EOF
mkdir -p /etc/systemd/system/NetworkManager.service.d
cat > /etc/systemd/system/NetworkManager.service.d/openastro-ssid.conf <<'EOF'
[Unit]
After=openastro-ssid.service
Wants=openastro-ssid.service
EOF
systemctl enable openastro-ssid.service >/dev/null 2>&1

# Saved WiFi before the hotspot at boot: both use wlan0, and NetworkManager can
# start the hotspot before it has tried a saved network, so the board doesn't
# rejoin it after a reboot. See the script.
install -m 0755 "$(dirname "$0")/openastro-hotspot-hold" /usr/local/sbin/openastro-hotspot-hold
cat > /etc/systemd/system/openastro-hotspot-hold.service <<'EOF'
[Unit]
Description=OpenAstro: hold the hotspot while a saved WiFi network connects
After=local-fs.target openastro-ssid.service
Before=NetworkManager.service

[Service]
Type=oneshot
ExecStart=-/usr/local/sbin/openastro-hotspot-hold prepare

[Install]
WantedBy=multi-user.target
EOF
cat > /etc/systemd/system/openastro-hotspot-release.service <<'EOF'
[Unit]
Description=OpenAstro: start the hotspot if no saved WiFi network connects
After=NetworkManager.service openastro-hotspot-hold.service
Wants=NetworkManager.service

[Service]
Type=exec
ExecStart=/usr/local/sbin/openastro-hotspot-hold release
ExecStopPost=-/usr/local/sbin/openastro-hotspot-hold unhold
RuntimeMaxSec=180
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
EOF
systemctl enable openastro-hotspot-hold.service openastro-hotspot-release.service >/dev/null 2>&1

# Regdom for the 5 GHz AP. On Raspberry Pi OS WiFi is soft-blocked by rfkill
# until a country is set - set it every way that sticks in a chroot.
iw reg set "${AP_COUNTRY}" 2>/dev/null || true
raspi-config nonint do_wifi_country "${AP_COUNTRY}" >/dev/null 2>&1 || true
cat > /etc/modprobe.d/openastro-regdom.conf <<EOF
options cfg80211 ieee80211_regdom=${AP_COUNTRY}
EOF
# Clear any persisted rfkill soft-block so the AP can start on first boot.
rm -f /var/lib/systemd/rfkill/*wlan* 2>/dev/null || true

# WiFi behavior for an always-on hotspot: no powersave (an AP that naps
# drops clients serving a mount all night) and no scan MAC randomization
# (keeps the radio identity stable/predictable).
cat > /etc/NetworkManager/conf.d/20-openastro-wifi.conf <<'EOF'
[connection]
wifi.powersave=2

[device]
wifi.scan-rand-mac-address=no
EOF

systemctl enable NetworkManager >/dev/null 2>&1
# Bluetooth: install BlueZ and enable bluetoothd explicitly rather than rely
# on the base image's package set and presets.
systemctl enable bluetooth >/dev/null 2>&1 || true

# Raspberry Pi OS kernels register the Bluetooth radio soft-blocked. Pi OS
# clears that by shipping saved rfkill states for known device paths, but the
# Pi 4/CM4 controller moved to platform-soc-amba-fe201000.serial on the 6.18
# kernel and has no saved state, so it stays blocked and bluetoothd cannot
# power it. Unblock Bluetooth whenever a Bluetooth rfkill device appears,
# after systemd-rfkill has restored any saved state.
cat > /etc/systemd/system/openastro-bt-unblock.service <<'UNIT'
[Unit]
Description=OpenAstro: unblock Bluetooth (rfkill)
After=systemd-rfkill.service
Before=bluetooth.service

[Service]
Type=oneshot
ExecStart=/usr/sbin/rfkill unblock bluetooth
UNIT
cat > /etc/udev/rules.d/90-openastro-bt-unblock.rules <<'RULE'
ACTION=="add", SUBSYSTEM=="rfkill", ATTR{type}=="bluetooth", TAG+="systemd", ENV{SYSTEMD_WANTS}+="openastro-bt-unblock.service"
RULE

log "WiFi AP configured (SSID: ${AP_SSID}, band ${AP_BAND} ch${AP_CHANNEL}, ${AP_IP})."

# ============================================================
# First-boot reliability
# ============================================================
# The image build strips SSH host keys (unique per device). Regenerate them
# before sshd starts - otherwise ssh.service fails on first boot
# ("Connection refused" until a reboot). RPi OS ships its own
# regenerate_ssh_host_keys firstboot unit; this one is equivalent, ordered,
# and idempotent, so it wins the race whichever runs first.
cat > /etc/systemd/system/openastro-sshkeys.service <<'EOF'
[Unit]
Description=OpenAstro: generate SSH host keys on first boot
Before=ssh.service
ConditionPathExists=!/etc/ssh/ssh_host_ed25519_key

[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A

[Install]
WantedBy=multi-user.target
EOF
mkdir -p /etc/systemd/system/ssh.service.d
cat > /etc/systemd/system/ssh.service.d/openastro-after-keys.conf <<'EOF'
[Unit]
After=openastro-sshkeys.service
Wants=openastro-sshkeys.service
EOF
systemctl enable openastro-sshkeys.service >/dev/null 2>&1
# SSH is disabled by default on RPi OS Lite - enable it.
systemctl enable ssh >/dev/null 2>&1

# Persistent journal, so first-boot failures survive a power cycle and can
# actually be debugged.
install -d -m 2755 -g systemd-journal /var/log/journal

# ============================================================
# Astro-device permissions (present from first boot, so device
# access never depends on install order of AlpacaBridge)
# ============================================================
# ZWO EAF/EFW/CAA are USB HID devices; without this, /dev/hidraw* is
# root-only until AlpacaBridge's own udev rules land AND the device is
# replugged. Shipping the rule in the image removes that ordering trap.
cat > /etc/udev/rules.d/70-openastro-zwo-hid.rules <<'EOF'
# ZWO HID accessories (EAF focuser, EFW/EFWmini filter wheels, CAA rotator)
SUBSYSTEM=="hidraw", ATTRS{idVendor}=="03c3", GROUP="users", MODE="0666"
KERNEL=="hiddev*", ATTRS{idVendor}=="03c3", GROUP="users", MODE="0666"
EOF

# ============================================================
# Buzzer: OpenAstro jingle on boot (piezo on BCM GPIO 19)
# ============================================================
# The ASIAIR Pro has a piezo buzzer reachable from GPIO 19 (not an ALSA
# device; verified live on stock hardware - GPIO 21 also drives it). Same
# jingle and mechanism as araos-touptek-stellavita-cm4 (which uses GPIO 12).
log "Installing buzzer jingle..."
cat > /usr/local/sbin/openastro-beep <<'EOF'
#!/usr/bin/python3
# OpenAstro jingle on the ASIAIR Pro piezo (BCM GPIO 19)
# usage: openastro-beep [gpio]
import RPi.GPIO as GPIO
import time
import sys

PIN = int(sys.argv[1]) if len(sys.argv) > 1 else 19

# (freq_hz, duration_s) - 0 freq = rest
# "O-pen-As-tro!" rising motif, then a little starlight trill
TUNE = [
    (523, 0.12), (0, 0.03),   # C5  O-
    (659, 0.12), (0, 0.03),   # E5  pen
    (784, 0.12), (0, 0.03),   # G5  As-
    (1047, 0.22), (0, 0.08),  # C6  tro!
    (1319, 0.07), (1568, 0.07), (2093, 0.18),  # E6 G6 C7 sparkle
]

def tone(hz, dur):
    if hz == 0:
        time.sleep(dur)
        return
    half = 1.0 / (2 * hz)
    cycles = int(dur * hz)
    for _ in range(cycles):
        GPIO.output(PIN, GPIO.LOW)
        time.sleep(half)
        GPIO.output(PIN, GPIO.HIGH)
        time.sleep(half)

GPIO.setwarnings(False)
GPIO.setmode(GPIO.BCM)
GPIO.setup(PIN, GPIO.OUT, initial=GPIO.HIGH)
for hz, dur in TUNE:
    tone(hz, dur)
GPIO.cleanup()
EOF
chmod 755 /usr/local/sbin/openastro-beep

cat > /etc/systemd/system/openastro-beep.service <<'EOF'
[Unit]
Description=OpenAstro: boot-ready jingle on the ASIAIR Pro buzzer
After=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-beep

[Install]
WantedBy=multi-user.target
EOF
systemctl enable openastro-beep.service >/dev/null 2>&1

# ============================================================
# ASIAIR Pro 12V power output ports
# ============================================================
# The ASIAIR Pro's four 12V DC outputs are switched by GPIO 12, 13, 26 and
# 18. Drive them high at boot (output, default-high, pull-up) so the ports
# are powered from power-on, per
# https://www.openastro.net/docs/sbc-install/zwo-asiair-pro
log "Enabling ASIAIR Pro 12V power ports in config.txt..."
CONFIG_TXT="${CONFIG_TXT:-/boot/firmware/config.txt}"
if [ -f "$CONFIG_TXT" ]; then
    grep -q '^gpio=12,13,26,18=op,dh,pu' "$CONFIG_TXT" \
        || echo 'gpio=12,13,26,18=op,dh,pu' >> "$CONFIG_TXT"
else
    log "WARNING: $CONFIG_TXT not found - 12V power ports NOT enabled."
fi

# ============================================================
# System identity (turnkey - no first-boot wizard)
# ============================================================
log "Setting system identity..."
OA_HOSTNAME="${OPENASTRO_HOSTNAME:-openastro}"
OA_USER="${OPENASTRO_USER:-astro}"
OA_PASS="${OPENASTRO_PASS:-astro}"
echo "$OA_HOSTNAME" > /etc/hostname
if grep -q '^127.0.1.1' /etc/hosts; then sed -i "s/^127.0.1.1.*/127.0.1.1\t$OA_HOSTNAME/" /etc/hosts
else echo -e "127.0.1.1\t$OA_HOSTNAME" >> /etc/hosts; fi

# mDNS: avahi-daemon answers <hostname>.local on every interface, hotspot
# included. It reads the hostname once, at startup, so follow later renames
# (AlpacaBridge app, hostnamectl): when /etc/hostname changes, point
# 127.0.1.1 at the new name and restart avahi.
systemctl enable avahi-daemon >/dev/null 2>&1
# The board can also look up other machines' .local names (a camera, mount or
# PC by name): libnss-mdns plus mdns4_minimal in the hosts line. Its postinst
# normally adds that line; make sure, since some base images ship their own
# nsswitch.conf.
if ! grep -qE '^hosts:.*mdns4' /etc/nsswitch.conf; then
    sed -i -E 's/^(hosts:.*[[:space:]])dns([[:space:]]|$)/\1mdns4_minimal [NOTFOUND=return] dns\2/' /etc/nsswitch.conf
fi
grep -qE '^hosts:.*mdns4' /etc/nsswitch.conf \
    || echo "WARNING: could not add mdns4_minimal to /etc/nsswitch.conf; .local lookups from the board will fail"
cat > /usr/local/sbin/openastro-hostname-sync << 'EOF'
#!/bin/sh
# Follow a hostname change: 127.0.1.1 in /etc/hosts (sudo resolves the local
# name through it) and avahi's <name>.local. Run by
# openastro-hostname-sync.path when /etc/hostname changes.
set -e
NAME=$(hostname)
[ -n "$NAME" ] || exit 0
if grep -q '^127\.0\.1\.1[[:space:]]' /etc/hosts; then
    sed -i "s/^127\.0\.1\.1[[:space:]].*/127.0.1.1\t$NAME/" /etc/hosts
else
    printf '127.0.1.1\t%s\n' "$NAME" >> /etc/hosts
fi
systemctl try-restart avahi-daemon.service
EOF
chmod 755 /usr/local/sbin/openastro-hostname-sync
cat > /etc/systemd/system/openastro-hostname-sync.path << 'EOF'
[Unit]
Description=OpenAstro: watch /etc/hostname for changes

[Path]
PathChanged=/etc/hostname

[Install]
WantedBy=multi-user.target
EOF
cat > /etc/systemd/system/openastro-hostname-sync.service << 'EOF'
[Unit]
Description=OpenAstro: follow a hostname change (/etc/hosts, mDNS)

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/openastro-hostname-sync
EOF
systemctl enable openastro-hostname-sync.path >/dev/null 2>&1
OA_GROUPS=""
for g in sudo dialout plugdev audio video netdev gpio i2c spi; do
    getent group "$g" >/dev/null && OA_GROUPS="${OA_GROUPS:+$OA_GROUPS,}$g"
done
id "$OA_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash -G "$OA_GROUPS" "$OA_USER"
echo "${OA_USER}:${OA_PASS}" | chpasswd
# Disable RPi OS's interactive first-boot user wizard (credentials are baked
# in); it otherwise blocks boot waiting for console input on Lite.
systemctl disable userconfig.service 2>/dev/null || true
rm -f /etc/ssh/sshd_config.d/rename_user.conf 2>/dev/null || true

# ============================================================
# AlpacaBridge (preinstalled - the whole point of the appliance;
# a dark site has no internet to apt install from)
# ============================================================
# Installs the latest stable release from the repo.
INSTALL_ALPACABRIDGE="${INSTALL_ALPACABRIDGE:-yes}"
if [ "$INSTALL_ALPACABRIDGE" = yes ]; then
log "Installing AlpacaBridge from apt.openastro.net..."
curl -fsSL https://apt.openastro.net/repo/openastro-archive-keyring.gpg \
    | gpg --dearmor --yes -o /usr/share/keyrings/openastro-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/openastro-archive-keyring.gpg] https://apt.openastro.net trixie main" \
    > /etc/apt/sources.list.d/openastro.list
apt-get update -qq
apt-get install -y -qq alpacabridge >/dev/null

# AlpacaBridge refuses a 5 GHz hotspot until its own country setting exists.
# The user can change it in the web UI.
AB_CONFIG=/var/lib/alpacabridge/config
install -d -o alpacabridge -g alpacabridge "$AB_CONFIG"
if [ ! -f "$AB_CONFIG/wifi_country" ]; then
    echo "${AP_COUNTRY}" > "$AB_CONFIG/wifi_country"
    chown alpacabridge:alpacabridge "$AB_CONFIG/wifi_country"
fi
fi

log "OpenAstro OS layer complete (WiFi AP + identity + AlpacaBridge)."

#!/usr/bin/env bash
# Provision the VIM3 as a retro-gaming station with LAN VNC mirror.
# Idempotent: safe to re-run.
#
# Runs from this PC. Requires:
#   - vim3 reachable via `ssh vim3` (see ~/.ssh/config)
#   - paul's sudo password in $SUDO_PW or via SUDO_PW env var
#
# Usage:
#   SUDO_PW='...' ./provision.sh
#   ./provision.sh --skip-apt   # skip package install (use after apt is current)

set -euo pipefail

VIM3_HOST="${VIM3_HOST:-vim3}"
LAN_CIDR="${LAN_CIDR:-<LAN_CIDR>}"
SUDO_PW="${SUDO_PW:?set SUDO_PW=... in env}"

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIGS_DIR="$SCRIPT_DIR/configs"

skip_apt=0
for arg in "$@"; do
  case "$arg" in
    --skip-apt) skip_apt=1 ;;
    *) echo "unknown arg: $arg" >&2; exit 1 ;;
  esac
done

say() { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
warn() { printf '\033[1;33m!! %s\033[0m\n' "$*" >&2; }

# Run a remote shell snippet with sudo password piped to a helper function S.
# Heredoc into ssh stdin so $SUDO_PW expands HERE (in this script), keeping
# password out of remote process args.
remote() {
  ssh -o BatchMode=yes -o ConnectTimeout=10 "$VIM3_HOST" "PW='$SUDO_PW' bash -s" "$@"
}

# Push a local file to remote with sudo install, mode-controlled.
push() {
  local src="$1" dst="$2" mode="${3:-644}" owner="${4:-root:root}"
  scp -q "$src" "$VIM3_HOST:/tmp/$(basename "$src").stage"
  remote <<REMOTE
S() { echo "\$PW" | sudo -S -p "" "\$@"; }
S install -o ${owner%:*} -g ${owner#*:} -m $mode "/tmp/$(basename "$src").stage" "$dst"
rm -f "/tmp/$(basename "$src").stage"
REMOTE
}

# --- preflight ---
say "preflight: ssh + sudo"
remote <<'REMOTE'
set -e
S() { echo "$PW" | sudo -S -p "" "$@"; }
S -v
echo "host: $(hostname); kernel: $(uname -r); user: $(id -un)"
REMOTE

# --- apt installs (idempotent) ---
if (( skip_apt == 0 )); then
  say "apt: install desktop + retroarch + cores + bluez + x11vnc"
  remote <<'REMOTE'
set -e
S() { echo "$PW" | sudo -S -p "" "$@"; }
export DEBIAN_FRONTEND=noninteractive
S apt-get update -qq
S apt-get install -y -qq \
  xserver-xorg-core xinit xserver-xorg-video-modesetting xfce4 xfce4-terminal \
  lightdm lightdm-gtk-greeter \
  x11vnc x11-xserver-utils xdotool \
  bluez bluetooth bluez-tools joystick jstest-gtk \
  pulseaudio pavucontrol pulseaudio-module-bluetooth \
  retroarch libretro-core-info \
  libretro-snes9x libretro-nestopia libretro-gambatte libretro-mgba \
  libretro-genesisplusgx libretro-beetle-psx libretro-beetle-pce-fast \
  curl wget unzip
echo "apt done"
REMOTE
else
  warn "skipping apt (--skip-apt)"
fi

# --- Xorg DRM config (pin to meson-drm card0) ---
# Without this, Xorg auto-picks the wrong DRM device (etnaviv codec or
# panfrost which fails to bind) and crashes.
say "xorg: pin modesetting to meson-drm card0"
remote <<'REMOTE'
S() { echo "$PW" | sudo -S -p "" "$@"; }
S mkdir -p /etc/X11/xorg.conf.d
REMOTE
push "$CONFIGS_DIR/20-meson-drm.conf" /etc/X11/xorg.conf.d/20-meson-drm.conf 644

# --- LightDM autologin ---
say "lightdm: autologin paul to xfce"
push "$CONFIGS_DIR/50-autologin.conf" /etc/lightdm/lightdm.conf.d/50-autologin.conf 644

# Ensure paul is in the autologin/nopasswdlogin groups (Ubuntu uses 'nopasswdlogin' for autologin without prompt)
remote <<'REMOTE'
set -e
S() { echo "$PW" | sudo -S -p "" "$@"; }
S systemctl set-default graphical.target
# Make sure lightdm is enabled
S systemctl enable lightdm
echo "current default target: $(systemctl get-default)"
REMOTE

# --- x11vnc systemd service ---
say "x11vnc: install systemd service"
push "$CONFIGS_DIR/x11vnc.service" /etc/systemd/system/x11vnc.service 644
remote <<'REMOTE'
set -e
S() { echo "$PW" | sudo -S -p "" "$@"; }
S systemctl daemon-reload
S systemctl enable x11vnc.service
echo "x11vnc enabled"
REMOTE

# --- UFW: allow VNC from LAN only ---
say "ufw: allow VNC (5900/tcp) from $LAN_CIDR"
remote <<REMOTE
set -e
S() { echo "\$PW" | sudo -S -p "" "\$@"; }
# remove any previous rule for 5900 to be idempotent
S ufw delete allow 5900/tcp 2>/dev/null || true
S ufw allow from $LAN_CIDR to any port 5900 proto tcp
S ufw status numbered | head -20
REMOTE

# --- Bluetooth ---
say "bluetooth: enable service"
remote <<'REMOTE'
set -e
S() { echo "$PW" | sudo -S -p "" "$@"; }
S systemctl enable --now bluetooth
sleep 1
S bluetoothctl --timeout 2 show | head -10 || true
echo "(to pair PS4: run 'bluetoothctl' interactively over SSH or VNC, then: agent on, default-agent, scan on, pair <MAC>, trust <MAC>, connect <MAC>)"
REMOTE

# --- RetroArch dirs ---
say "retroarch: create ROM dirs"
remote <<'REMOTE'
set -e
mkdir -p ~/RetroArch/roms/{nes,snes,gb,gbc,gba,megadrive,sms,psx,pce,n64}
mkdir -p ~/RetroArch/saves ~/RetroArch/states ~/RetroArch/system ~/RetroArch/screenshots
ls -d ~/RetroArch/roms/*
REMOTE

# --- final state ---
say "summary"
remote <<'REMOTE'
echo "kernel: $(uname -r)"
echo "default target: $(systemctl get-default)"
echo "services:"
for s in lightdm x11vnc bluetooth ssh; do
  printf "  %-10s %s\n" "$s" "$(systemctl is-enabled $s 2>/dev/null) / $(systemctl is-active $s 2>/dev/null)"
done
echo "ufw:"
echo "$PW" | sudo -S -p "" ufw status | head -10
REMOTE

cat <<'NEXT'

== Next steps ==

1. Reboot the VIM3: ssh vim3 'echo PASSWORD | sudo -S reboot'
   (or just `ssh vim3 sudo reboot` if you've added passwordless sudo)
2. VIM3 boots, lightdm autologins paul to xfce on HDMI/TV.
3. From this PC, install a VNC viewer (e.g. `apt install tigervnc-viewer`)
   then: vncviewer <VIM3_IP>:0
4. Pair a PS4 controller (put it in pairing mode: SHARE + PS for ~5s):
   ssh vim3 bluetoothctl
   > agent on
   > default-agent
   > scan on            # find the controller MAC
   > pair <MAC>
   > trust <MAC>
   > connect <MAC>
5. Test RetroArch: launch from Xfce menu, configure controller in Settings > Input.
6. Drop ROMs into ~/RetroArch/roms/<system>/ on the VIM3.

For EmulationStation frontend, see TODO.md.
NEXT

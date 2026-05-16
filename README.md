# vim3 mainline — retrogaming + streaming + audio viz

Khadas VIM3 (Amlogic A311D, big.LITTLE 4×A53 + 2×A73, Mali-G52, 2 GB) running
mainline Linux 7.0.6 — set up as a TV-connected box with:

- Xfce auto-login + x11vnc screen mirror to LAN
- Hardware-accelerated Mali GPU (panfrost) via a DT patch
- DualShock 4 controller over USB **and** Bluetooth
- RetroArch fullscreen
- mpd + cava + projectM (Milkdrop) for audio + visualizer
- Firefox-ESR with uBlock Origin for streaming
- HEVC hardware decode (ported from BayLibre/Christian Hewitt patch series — not
  upstream because of an open G12A/B stability bug; works for one-shot 8-bit
  HEVC, may deadlock under concurrent decode)

This repo collects the configs, scripts, kernel deltas and DT patches that took
a stock mainline 7.0.6 + Khadas `kvims_defconfig` to that working state.

## What's in here

| Path | Purpose |
|---|---|
| `findings.md` | Hard-won notes: bootloader chain, MBR patch, PARTUUID quirk, BSP services to mask, panfrost regulator fix, HEVC port, watchdog setup |
| `provision.sh` | One-shot setup script for a fresh 7.0.6 install |
| `configs/` | Drop-in files: Xorg, lightdm autologin, x11vnc service, mpd, cava, firefox policies, watchdog, CPU tuning |
| `scripts/` | `launch-retroarch-kms.sh`, `launch-cineby.sh`, `ds4-pair.sh`, `wire-projectm.sh`, `vim3-cpu-tune.sh` |
| `kernel/dts/meson-khadas-vim3.dtsi` | DT patched with `vddgpu` fixed 800 mV regulator + `mali-supply` (makes panfrost bind on G12B) |
| `kernel/defconfig-additions.txt` | Config deltas to merge onto `kvims_defconfig` (HID_PLAYSTATION, VIDEO_MESON_VDEC, CEC_MESON_G12A_AO, DEVFREQ_THERMAL, etc.) |
| `kernel/hevc-port/` | Full vdec/ directory ported from fenix 6.11.2 to 7.0.6, with HEVC entry added to `vdec_formats_g12a[]`. Includes Maxime Jourdan / Benjamin Roszak / Christian Hewitt's HEVC work (GPL-2.0+/MIT) |

## Quick install

```bash
export SUDO_PW=...   # set once in env
./provision.sh
```

## Highlights

### Mali GPU binds (panfrost)

Mainline G12B kernels fail to bind panfrost because the `gpu_opp_table`
references a `mali` regulator that isn't declared in the VIM3 dtsi. The fix is
a single fixed-voltage regulator at 800 mV (matches every OPP entry's
`opp-microvolt = 800000`) plus `&mali { mali-supply = <&vddgpu>; }`. See
`kernel/dts/meson-khadas-vim3.dtsi`.

### Headless framebuffer (TV off, VNC still works)

Add `video=HDMI-A-1:1920x1080@60e` to kernel cmdline. The `e` flag forces the
connector enabled even when no display is attached, so modesetting allocates a
real framebuffer and VNC sees actual pixels instead of black.

### Hardware watchdog as a safety net

`configs/10-watchdog.conf` arms systemd's watchdog on `/dev/watchdog0` (30s
fixed hardware timeout). After SoC freezes (e.g. concurrent HEVC decode
deadlocks), the board auto-reboots in ~30 s instead of needing a power-cycle.

### Mpd → snd-aloop → projectM

`scripts/wire-projectm.sh` loads `snd-aloop`, adds a second mpd audio_output
mirroring to `hw:Loopback,0,0`, and points lv-tool-0.4's projectM actor at
`hw:Loopback,1,0`. The result is real-time Milkdrop visualization driven by
whatever mpd is playing, in parallel with real HDMI audio.

### DS4 over Bluetooth

DS4 BR/EDR pairing fails on default Ubuntu Bluetooth setups because no agent is
running when the controller tries to authenticate. `bt-agent` from
`bluez-tools` configured as a systemd service fixes it permanently. The
controller then appears as three input devices (sticks/buttons, motion,
touchpad) and RetroArch picks it up via the autoconfig profile.

## Constraints / what NOT to do

- Don't switch back to BSP 5.15 — breaks the MBR patch + extlinux setup.
- Don't enable stock Ubuntu `linux-image-generic` — invalidates kvims_defconfig
  assumptions.
- Don't run multiple concurrent HEVC decodes — known upstream bug deadlocks
  the SoC silently.
- Don't expect Xorg GLX to use Mali — Xorg renders via llvmpipe; EGL apps
  (Firefox WebRender, RetroArch KMS, mpv) bypass GLX and use panfrost directly.

## Acknowledgements

- HEVC port work: Maxime Jourdan / Benjamin Roszak / Christian Hewitt (BayLibre
  and community), kernel patch series last on
  lore.kernel.org/lkml/20230314114318.4057353-1-christianshewitt@gmail.com
- Khadas Fenix build system for kvims_defconfig and the firmware blobs
- BayLibre for mainline u-boot v2024.10 on VIM3

## License

Shell scripts, configs, docs: MIT.
Kernel sources under `kernel/hevc-port/` retain their upstream `GPL-2.0+` /
`MIT` headers. DT patch under `kernel/dts/` is `GPL-2.0+ OR MIT` matching
upstream Amlogic DT files.

# TODO

## Stability (in progress — 2026-05-15)
- [x] Switch journald to persistent (`Storage=persistent` in journald.conf — was `volatile` despite `/var/log/journal/` existing)
- [x] CPU governor → `schedutil`, cap A53 cluster to 1.608 GHz, A73 cluster to 1.8 GHz (`vim3-cpu-tuning.service`)
- [x] zram-tools installed (~970 MB compressed swap)
- [ ] Soak-test RetroArch for >30 min under sustained 2D + 3D load (SNES → PSX) and check `journalctl -b -1` for any oops on next reboot
- [ ] If still unstable: order a Khadas passive heatsink (~$5) — the A311D realistically needs one
- [ ] Optional: undervolt via DTS regulator tweaks (requires kernel rebuild — batch with GPU+HID work below)

## Streaming (cineby + YouTube) — DONE 2026-05-15
- [x] Firefox-ESR 140 installed from mozillateam PPA (real arm64 .deb, not snap stub)
- [x] Force-installed uBlock Origin via `/usr/lib/firefox-esr/distribution/policies.json`
- [x] `/usr/local/bin/launch-cineby.sh` + Desktop shortcuts for cineby.gd and YouTube
- [ ] Visit cineby.gd on the TV via VNC, confirm uBlock badge appears in toolbar, confirm at least one stream plays
- [ ] If 1080p chokes, set quality to 720p — software decode on A73@1.8 GHz is the bottleneck

## DS4 controller
- [x] USB path works (CONFIG_HID_SONY built into kernel; RetroArch udev autoconfig in place)
- [ ] Bluetooth path needs `CONFIG_HID_PLAYSTATION=y` — defer until next kernel rebuild

## Kernel rebuild — DONE 2026-05-15 (kernel 7.0.6 #3)
- [x] Added `vddgpu` fixed 800 mV regulator + `mali-supply` in `meson-khadas-vim3.dtsi` → panfrost binds, `/dev/dri/renderD129` live, `eglinfo` shows `Mali-G52 (Panfrost)`.
- [x] `CONFIG_HID_PLAYSTATION=y` + `CONFIG_PLAYSTATION_FF=y` + prerequisite `CONFIG_LEDS_CLASS_MULTICOLOR=y` enabled.
- [x] `CONFIG_INPUT_JOYDEV=y` was already in kvims_defconfig (the original brief was out of date).
- [x] Fallback boot entry `vim3-prev-fallback` added to extlinux.conf pointing at `/boot/Image.prev` + `dtb.prev` so a future bad kernel doesn't brick.

Remaining GPU follow-ups:
- [ ] Route Xorg GLX over panfrost (currently desktop GL still uses llvmpipe). Needs DRI3 / Mesa GLX driver config — Xorg uses `modesetting` against meson-drm `card0`, not the panfrost render node. Apps with direct EGL (Firefox WebRender, RetroArch `gl` driver, video players) already use Mali-G52.
- [ ] Wire up GPU thermal cooling-device (the "Failed to register cooling device" warning).
- [ ] Consider undervolt of A73 OPP top entry by 25 mV for additional thermal headroom.

## EmulationStation (ES-DE) frontend
ES-DE aarch64 AppImage (experimental as of v3.4.1, April 2026):
- Download from https://es-de.org → `~/Applications/ES-DE.AppImage`, chmod +x
- Auto-detects RetroArch + cores on first run
- Autostart instead of Xfce: `~/.config/autostart/es-de.desktop`

If unstable, fall back to RetroArch XMB UI (`menu_driver = "xmb"` in retroarch.cfg).

## More emulator cores (RetroArch online updater)
- mupen64plus_next (N64 — needs GPU)
- pcsx_rearmed (lighter PSX)
- fceumm, gpsp, picodrive (lighter NES/GBA/Genesis)

## Audio
- [ ] Verify HDMI audio works on TV (default route via PulseAudio)
- BT audio (controller mic, BT speakers) — `pulseaudio-module-bluetooth` already installed

## Documentation
- [ ] Add screenshots to README once verified on TV

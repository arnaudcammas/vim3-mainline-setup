# VIM3 Hard-Won Findings

Things that bit us during the 7.0.6-mainline-on-VIM3 project. None of this is in any single doc upstream.

## Bootloader / boot chain

- **Vendor u-boot 2015.01 can't boot mainline 7.x kernels** on G12B. Architectural mismatch in image/DTB handling. Mainline u-boot is required.
- **Fenix mainline u-boot v2024.10** for VIM3 works. Built via `make uboot` in `/home/paul/fenix/` after these patches to host-system checks: replace `ntpdate`→removed, `qemu-user-static`→`qemu-user-binfmt`, `liblz4-tool`→`lz4`, add `resolute` to noble case in `/home/paul/fenix/config/functions/common-functions`. Also pass `NO_HOST_CHECK=1` for Ubuntu 26.04 hosts.
- **Khadas eMMC has NO standard GPT.** LBA 0 has an MBR (4 primary entries, p4 is "extended" type 0x05). LBA 1 has Amlogic's `@AML` header (not a partition table — looks like a signing structure). LBA 73728 (= MBR p2 start) is the Amlogic **MPT** ("Master Partition Table") which DOES contain the real partition names + offsets. Mainline u-boot reads the MBR, can't read the MPT.

## The MBR patch (critical)

Mainline u-boot's distroboot (`config_distro_bootcmd.h:545`):
```
part list ${devtype} ${devnum} -bootable devplist;
env exists devplist || setenv devplist 1;
```
**If no MBR partition has the bootable flag, distroboot defaults to scanning only partition 1.** The Khadas factory MBR sets bootable=0 on all partitions, so u-boot only looks at p1 (4MB bootloader region — not a filesystem). Boots forever to the u-boot prompt.

Fix: rewrite the MBR p4 entry to point at the real rootfs (LBA `0x3e000` = 253952, not the MBR's original `0x3a000` which is the env partition), set type=0x83 (Linux), set bootable flag 0x80. After this, `part list -bootable` returns "4", distroboot scans p4, finds `/boot/extlinux/extlinux.conf`, boots.

How to patch via upgrade mode:
```bash
# enter upgrade mode (FUNCTION button held + reset/power)
# boot BL2 burning stage:
./update write DDR.USB 0xfffa0000 0x10000
./update run 0xfffa0000
sleep 8
./update bl2_boot DDR.USB
sleep 8
./update bulkcmd "disk_initial 0"
# read LBA 0 to RAM, dump to file, patch locally, push back:
./update bulkcmd "mmc dev 1; mmc read 0x10000000 0 1"
./update mread mem 0x10000000 normal 0x200 /tmp/mbr.bin
# patch /tmp/mbr.bin: byte 0x1ee=0x80, byte 0x1f2=0x83, byte 0x1f7=0xe0
./update write /tmp/mbr-patched.bin 0x10000000 0x200
./update bulkcmd "mmc dev 1; mmc write 0x10000000 0 1"
```

## Kernel cmdline / extlinux

- **Linux 7.0+ removed `UUID=` from `early_lookup_bdev()`.** Only `PARTUUID=`, `PARTLABEL=`, `/dev/`, and `major:minor` are recognized in early boot. `root=UUID=...` returns `-EINVAL` → "Disabling rootwait: root= is invalid" → panic, even when the FS is sitting right there with that UUID. Verified in `block/early-lookup.c:244-254`.
  - Use `root=PARTUUID=<diskid>-<partnum>` instead. For an MBR disk with signature `0x00000000` and rootfs as partition 4, that's `PARTUUID=00000000-04`.
  - PARTLABEL doesn't work because MBR doesn't support partition labels.
- **`console=ttyAML0`** for mainline kernel. `ttyS0` is BSP/5.15 only (different serial driver alias).
- **`console=tty0` for HDMI text** — kernel writes to the meson-drm framebuffer once that initializes.
- **No initramfs needed** with `kvims_defconfig`. `CONFIG_MMC=y`, `CONFIG_MMC_MESON_GX=y`, `CONFIG_EXT4_FS=y` are built-in, so the kernel mounts root directly. Simpler boot, no initramfs tooling needed on the build side.

## Kernel config

- **Use Khadas's `kvims_defconfig`, not generic ARM64 `defconfig`.** The first attempt with `defconfig` produced a 40MB kernel that didn't boot. kvims is 23MB and works. Source: `/home/paul/fenix/build/linux/arch/arm64/configs/kvims_defconfig` (it's in Khadas's 6.11 kernel tree but applies cleanly to 7.0.6).
- Port to a newer kernel: `cp kvims_defconfig <new>/arch/arm64/configs/; make kvims_defconfig; make olddefconfig`. Then build normally.

## Amlogic update tool

- **`bl2_boot` exits at "BL2 END, waiting TPL plug-in..."** — the tool prints this and returns without pushing TPL. The BL2 stage's burning environment is actually fully functional from this state (bulkcmd, disk_initial, partition writes, mmc read/write). You do NOT need to push TPL for most flashing — the BL2 burning firmware suffices. Don't fight it trying to call `bl2_boot` again; the second call gets `-110` ETIMEDOUT.
- **`bulkcmd` doesn't return command output.** It returns success/fail only. Means you can't `bulkcmd "mmc part"` and read the table back; use `mmc read` + `mread mem` and inspect locally.
- **`update mread mem` syntax**: `update mread mem <addr> normal <size> <outfile>` (size IS required despite the help example omitting it).
- **DDR.USB serves as both BL2 and full u-boot** for the burning stage (it's the `image.cfg` sub_type DDR _and_ UBOOT in Khadas's image).
- **G12B is treated as g12a in flash-tool.** The sequence is `write tpl ddr_load 0x10000; run ddr_load; sleep 8; bl2_boot tpl` then `bulkcmd echo 12345` (dummy/flush). Addresses from `platform.conf`: DDRLoad=`0xfffa0000`.

## USB cable / connection gotchas

- **Cheap or charge-only USB-C cables cause `-110 ETIMEDOUT`** mid-transfer (especially after device re-enumeration into BL2). Symptom: first `bl2_boot` succeeds (1.46MB transfer ok), subsequent commands time out. Fix: swap to a known-good data cable.
- **USB-C hubs may not enumerate at all** on this PC — direct USB-A to USB-C cable straight into the PC. Avoid hubs.

## sudo + heredoc trap

When using a function like `S() { echo "$PW" | sudo -S "$@"; }` and trying to pipe content to a sudo command: `echo content | S tee file` — **the password echo consumes sudo's stdin first, and your content never reaches `tee`** (writes empty file). Use `S bash -c 'cat > file <<EOF ... EOF'` instead, or scp the file separately and `sudo mv` it into place.

## What I masked because it doesn't work on mainline 7.0.6

- `bluetooth-khadas.service` — Khadas BSP-specific BT firmware loader, expects 5.15 driver paths.
- `tee-supplicant.service` — OP-TEE supplicant. Mainline doesn't run OP-TEE on this board.
- `video-firmware-preload-khadas.service` — depends on OP-TEE.

Mask them: `systemctl mask <svc>`. Mainline Bluez handles BT directly using `/lib/firmware/brcm/BCM4359C0.hcd` (which the factory rootfs has). It just works.

## Wifi firmware names

The mainline brcmfmac driver looks for board-specific names like `brcm/brcmfmac4359-sdio.khadas,vim3.bin` and `.clm_blob`. The factory rootfs has the **generic** `brcmfmac4359-sdio.bin`/`.txt` only.

Fix: symlink the board-specific names to generic:
```bash
cd /lib/firmware/brcm
ln -sf brcmfmac4359-sdio.bin "brcmfmac4359-sdio.khadas,vim3.bin"
ln -sf brcmfmac4359-sdio.txt "brcmfmac4359-sdio.khadas,vim3.txt"
```
clm_blob doesn't exist anywhere in the factory rootfs — wifi works without it (driver uses chip defaults; potentially fewer channels/lower max Tx power, but functional).

## Mali GPU / panfrost — FIXED 2026-05-15

Original error: `panfrost ffe40000.gpu: error -ENODEV: _opp_set_regulators: no regulator (mali) found`. The `gpu_opp_table` in `meson-g12-common.dtsi` declares `opp-microvolt = <800000>` on every OPP, so the OPP framework expects a regulator named via `mali-supply`, but none was declared in the VIM3 dtsi.

**Fix:** added two things to `arch/arm64/boot/dts/amlogic/meson-khadas-vim3.dtsi`:
1. A fixed 800 mV regulator `vddgpu` (`regulator-fixed` from `vsys_3v3`). Because every OPP requests exactly 800 mV, a fixed regulator at that voltage makes `regulator_set_voltage(800000, 800000)` always succeed — no real PWM/DVFS hardware needed for the GPU rail.
2. `&mali { mali-supply = <&vddgpu>; };` to wire it up.

Result after rebuild (kernel 7.0.6 #3): `panfrost ffe40000.gpu: mali-g52 id 0x7212 ... [drm] Initialized panfrost 1.6.0 for ffe40000.gpu on minor 2`. `/dev/dri/renderD129` is the panfrost render node. `eglinfo` reports `Mali-G52 (Panfrost)` as the renderer.

Non-fatal warning still present: `Failed to register cooling device` — the GPU thermal cooling-device hookup needs more DT work, but not blocking. The GPU runs at fixed 800 mV; clock DVFS still works via OPP.

**Xorg GLX still uses llvmpipe.** The X server uses `modesetting` against `card0` (the meson-drm scanout), not the panfrost render node (`renderD129`). Apps that go through GLX render on CPU. Apps that use EGL directly (Firefox via WebRender, RetroArch `gl` driver, video players via DMABUF, anything calling `eglInitialize` on the render node) get hardware Mali-G52 acceleration. Routing GLX over panfrost requires extra Mesa/Xorg DRI3 plumbing — separate follow-up.

## HID_PLAYSTATION (DS4/DS5 BT support)

Built into the 2026-05-15 kernel rebuild: `CONFIG_HID_PLAYSTATION=y`, `CONFIG_PLAYSTATION_FF=y`, and enabled prerequisite `CONFIG_LEDS_CLASS_MULTICOLOR=y`. Verified via `/proc/kallsyms` — `dualshock4_*` symbols are present. PS4/PS5 controllers now have the modern HID driver in addition to legacy `hid-sony` (which still handles older Sony devices).

## Headless / TV-off VNC (no HDMI) — FIXED 2026-05-15

Symptom: when the TV was off, `xrandr` showed `HDMI-1 disconnected`, and VNC showed a black screen even though Xfce + x11vnc were running normally. xfdesktop and any window-manager output appeared to map ("xmessage" was at the expected coords) but the framebuffer captured by `xwd -root` was all-black — the modesetting driver doesn't allocate a usable CRTC when the connector is disconnected.

**Fix:** kernel cmdline `video=HDMI-A-1:1920x1080@60e` (the trailing `e` = force connector enabled regardless of hotplug detect). After reboot, `HDMI-1 connected 1920x1080+0+0`, framebuffer renders the wallpaper, VNC mirrors it correctly. Cmdline lives in `/boot/extlinux/extlinux.conf` (TIMEOUT 10, DEFAULT vim3-7.0.6, plus a `vim3-prev-fallback` LABEL pointing at `/boot/Image.prev` + `.dtb.prev` as a safety net for future bad-kernel deploys).

## Other small things

## Stability under RetroArch load (2026-05-15)

Three crashes during sustained RetroArch use on day-1 setup. **Root cause was not directly capturable** — `journalctl --list-boots` only showed the current boot. Surprise: `/var/log/journal/` existed (which we'd taken as proof of persistent storage), but `/etc/systemd/journald.conf` still said `Storage=volatile`. Volatile wins. So the previous boots' logs went to `/run/log/journal` and were wiped on reboot.

**Lesson:** existence of `/var/log/journal/` is *necessary but not sufficient*. Also check `/etc/systemd/journald.conf` for `Storage=persistent` (or `auto` with the directory present). Now fixed.

Without direct logs we treated it as the high-probability failure mode for A311D on this board:

- **No heatsink/fan.** A311D under load hits 95°C+ in seconds — passive trip is 85°C, hot at 95°C, critical at 110°C. Kernel-mode thermal throttling on mainline 7.0.6 panfrost-less kernel is not necessarily wired up correctly for both clusters.
- **`scaling_governor=performance` by default.** Pins all cores at max (1.8 GHz A53, 2.2 GHz A73) regardless of load. Worst-case for thermals.

**Fix applied** (`vim3-cpu-tune.sh` + `vim3-cpu-tuning.service`):
- Switch governor to `schedutil` (demand-based, mainline default).
- Cap A53 little cluster to 1.608 GHz (one notch below 1.8 GHz max).
- Cap A73 big cluster to 1.8 GHz (well below 2.208 GHz max).
- Persistent journal now genuinely enabled (`Storage=persistent`) so any next crash will leave evidence in `journalctl -b -1`.
- `zram-tools` installed (~970 MB compressed swap) for OOM resilience on 2 GB RAM.

If crashes continue after this: pull `journalctl -b -1 -p err` and check `/sys/class/thermal/thermal_zone0/temp` peak via the `temp1_input` history. Next escalation is a passive heatsink (the Khadas one is ~$5) or undervolting via DTS regulator tweaks.

## DS4 controller (decision: USB-only for now)

`CONFIG_HID_SONY=y` is in the running 7.0.6 kernel — DS4 over **USB** uses hid-sony and works (RetroArch autoconfig profile `Sony Interactive Entertainment Wireless Controller.cfg` is in place at `~/.config/retroarch/autoconfig/udev/`). `CONFIG_HID_PLAYSTATION` (newer driver, needed for DS4/DS5 over BT in modern kernels) is not built in. `CONFIG_JOYDEV` legacy `/dev/input/js*` is also missing but RetroArch's `udev` input driver reads `/dev/input/event*` directly via libevdev, which works.

**Verdict:** keep DS4 wired (USB) for now. Kernel rebuild to add `HID_PLAYSTATION` and `JOYDEV` is a one-line `kvims_defconfig` patch + rebuild — deferred to the same future kernel rebuild needed for the panfrost regulator fix (batch the kernel changes).

## Streaming-device mode (cineby + YouTube)

Added Firefox-ESR 140 (from `ppa:mozillateam/ppa`, **not** the Ubuntu snap stub — snapd isn't installed and we don't want it on this 2 GB board). Mozilla Team PPA has real arm64 .deb builds.

`/usr/lib/firefox-esr/distribution/policies.json` force-installs uBlock Origin from AMO on first run, disables telemetry/update prompts, and sets homepage to `https://cineby.gd`.

`/usr/local/bin/launch-cineby.sh [URL]` creates a dedicated profile (`~/.mozilla/firefox-cineby`) on first run with TV-friendly tweaks (smooth-scroll off, cosmeticAnimations off, EME enabled for Widevine where the .so is present), then launches Firefox at the URL (default cineby.gd).

Desktop shortcuts at `~/Desktop/cineby.desktop` and `~/Desktop/youtube.desktop`.

**Software decode reality:** A311D 4×A73@1.8 GHz (capped) — 1080p H.264 software decode is borderline. Expect to set quality manually to 720p–1080p; 4K will buffer/drop. Cineby's HLS streams often allow quality selection in the player.

**Widevine on aarch64 Firefox-ESR:** Mozilla does not ship arm64 Widevine. DRM-only streams (Netflix-tier) will not play. Cineby seems to serve direct progressive / HLS streams that don't need Widevine — confirm in DevTools network tab if a stream fails.

## Other small things

- **`autofs4` module missing** message at boot — kernel renamed it `autofs` in 5.x+. Cosmetic, ignore.
- **`meson8b dwmac: no syscon`** — ethernet driver looking for a syscon for some routing config. Ethernet itself still comes up if a cable's plugged in. Cosmetic on wifi-only setups.
- **`rtc-hym8563: hctosys: unable to read the hardware clock`** at boot — the I2C RTC isn't accessible early (probe ordering or addressing). Time syncs via NTP after network is up. Cosmetic.
- **`leds-gpio: Failed to get GPIO '/leds/led-red'`** — minor DTS issue, the red LED node references a missing GPIO. LED just doesn't work; rest is fine.

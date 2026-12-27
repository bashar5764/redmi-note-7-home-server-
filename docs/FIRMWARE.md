# Proprietary Firmware & Legal Compliance Policy

This repository contains **zero proprietary Qualcomm firmware blobs**.

## How Firmware Works on `xiaomi-lavender`

1. **Untouched Qualcomm Partitions:** The installers **never modify, format, or wipe** `modem`, `bluetooth`, `dsp`, `persist`, `xbl*`, `abl*`, `tz*`, `fsg`, or `modemst*`.
2. **Automatic Read-Only First-Boot Extraction:** On first boot, `lavender-firstboot-firmware.service` uses `droid-juicer` (with a deterministic read-only fallback and `pil-squasher`) to copy only the required files from your own device's partitions into `/usr/lib/firmware/updates/`:
   - `modem` (`mmcblk0p58`, vfat): `mba.mbn`, `modem.mdt`, `modem.b*`, `wlanmdsp.mbn`
   - `bluetooth` (`mmcblk0p38`, vfat): `qca/crnv21.bin`, `qca/crbtfw21.tlv`
   - `vendor` (`mmcblk0p64`): `a512_zap.mdt` -> squashed to `a512_zap.mbn`
   - `dsp` (`mmcblk0p48`, vfat): `adsp` / `cdsp`
3. **WCN3990 PR #188 `firmware-5.bin` Patching:** Debian's official `firmware-atheros` package (installed from Debian `non-free-firmware` during rootfs build) provides `/usr/lib/firmware/ath10k/WCN3990/hw1.0/firmware-5.bin`. Our `/usr/lib/lavender/patch-ath10k-firmware.sh` runs `sdm660-mainline/qca-swiss-army-knife`'s `ath10k-fwencoder` to enable feature bits `23, 24, 25` (`no-chan-stat-event`, `no-quiet-mode`, `passive-scan-5ghz`) required by `sdm660-7.3.y` PR #188, and an APT `DPkg::Post-Invoke` hook (`/etc/apt/apt.conf.d/99-lavender-ath10k-fw`) automatically preserves these bits across future `apt upgrade` runs.
4. **Offline Extraction Option:** You may optionally run `./scripts/extract-firmware.sh` while booted in TWRP to extract blobs into the gitignored `firmware/` folder locally.

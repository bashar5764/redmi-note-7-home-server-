# Xiaomi Redmi Note 7 (`xiaomi-lavender`) — 24/7 Headless Linux Home Server OS

Turn an unlocked **Xiaomi Redmi Note 7 (`xiaomi-lavender`, Snapdragon 660 / `sdm660`)** into a rock-solid, battery-protected, container-ready **24/7 Debian 13 (Trixie) `aarch64` Home Server** — available in **TWO ready-to-flash editions**!

> **New to Linux or Android flashing?** Read the **[Complete Foolproof Noob Guide](docs/NOOB_GUIDE.md)** — zero experience required!

---

## Choose Your Edition (Both Published in GitHub Releases!)

| Edition | Release & Downloads | Keeps Android? | Storage | How to Boot Linux |
|---|---|---|---|---|
| **1. Dual-Boot MicroSD Edition** *(Recommended for Beginners!)* | **[`v1.1.0-dualboot-sd`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-dualboot-sd)** | **YES (100% Untouched!)** | MicroSD card (`16–512 GB`, auto-expands `LABEL=LAVENDER_SD`) | Hold **Volume Up + Power** *(Normal Power = Android!)* |
| **2. Dedicated 24/7 Internal eMMC Edition** | **[`v1.1.0-emmc`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-emmc)** | No (replaces Android `userdata`) | Internal eMMC (`32/64/128 GB` + optional `/mnt/sd`) | Press **Power** button normally |

### What's Included in Each Release

- **Dual-Boot MicroSD Release (`v1.1.0-dualboot-sd`):**
  - `debian-lavender-dualboot-sd-sdcard.img.xz` — Ready for 2-click flashing in **BalenaEtcher / Rufus / Raspberry Pi Imager**
  - `debian-lavender-dualboot-sd-recovery-slot.zip` — Tiny TWRP zip enabling dual-boot in `recovery` (auto-detects Tianma/Shenchao/BOE, backs up TWRP/`dtbo`/`vbmeta`)
  - `debian-lavender-dualboot-sd-full-recovery-installer.zip` — All-in-one on-phone TWRP installer (no PC card reader needed!)
  - `debian-lavender-dualboot-sd-uninstall-restore.zip` — 1-flash rollback restoring original TWRP/`dtbo`/`vbmeta`
  - Standalone `boot-sd-{tianma,shenchao,boe}.img`, `vbmeta.img`, and `SHA256SUMS`
- **Dedicated Internal eMMC Release (`v1.1.0-emmc`):**
  - `debian-lavender-full-recovery-installer.zip` — 1-flash TWRP/OrangeFox all-in-one installer
  - `debian-lavender-boot-only.zip` — Kernel/boot updater (preserves existing Linux data)
  - `debian-lavender-uninstall-restore.zip` — 1-flash rollback restoring backed-up Android partitions
  - `debian-lavender-server-rootfs.img.xz`, standalone `boot-{tianma,shenchao,boe}.img`, `vbmeta.img`, and `SHA256SUMS`

---

## Key Features (Included in BOTH Editions)

- **Mainline Kernel (`sdm660-7.3.y` @ `7a8151b7c7` / `7.3.6-sdm660+`):**
  - Full Docker / OCI / Containerd support (`overlay2`, cgroups, namespaces, nftables/iptables, WireGuard).
  - `CONFIG_CMDLINE_DROP_DANGEROUS_ANDROID_OPTIONS=y` neutralizes Xiaomi ABL's injected `skip_initramfs` / `root=PARTUUID` / `init=/init`.
  - **PR #188 WCN3990 Wi-Fi Stability Fix** (`ath10k` TxBF disconnect-crash fix + automatic `ath10k-fwencoder` PR #188 feature bits `23, 24, 25` preserved across `apt upgrade` via dpkg hook).
  - Builds & auto-detects all 3 display panels: **Tianma**, **Shenchao**, and **BOE**.
- **24/7 Anti-Swelling Battery Cap & Built-In UPS (`lavender-ups-guard`):**
  - Uses mainline `qcom_smbx.c` `charge_behaviour` (`inhibit-charge`) to run the server directly off wall AC power while holding the battery idle between **45% and 60%**.
  - Automatic power-outage UPS failover: switches to `powersave`, pauses non-critical containers (`lavender.ups.pause=true`), sends Telegram / `ntfy.sh` / HTTP Webhook alerts, and executes clean `docker stop` + `sync` + `poweroff` at **15%**.
  - Continuous SoC (`65°C` warn / `82°C` crit) and battery (`43°C` warn / `48°C` crit) thermal protection.
- **Dynamic Hardware Auto-Tuning (`lavender-autotune`):**
  - Adapts automatically to `3/4/6 GB` RAM and `32/64/128 GB` eMMC or `16–512 GB` MicroSD with `zstd` ZRAM (`100% / 75% / 50%`) and flash-wear protection (`noatime,commit=60`, `journald` `64M`, Docker `10m x 3` logs).
- **Always-On Out-of-Band Recovery & Smart Status Screen:**
  - Early-boot **USB-C Gadget SSH (`ssh admin@172.16.42.1`)** works even if Wi-Fi is down.
  - Self-healing **WCN3990 Wi-Fi Watchdog** with rate-limited boot-loop guard (max 3 reboots/hour).
  - Screen backlight turns **OFF after 60s**; press the **Power button** to wake `lavender-status-tui` with live IPs, UPS state, thermals, RAM/ZRAM, Docker count, and an **ASCII QR code**.
  - Built-in `lavender-dualboot` CLI to inspect dual-boot status or restore TWRP recovery directly from Linux.
- **Pre-Installed Web UI & 5 Modular Workload Groups:**
  - **Core Always-On:** Docker Engine + Compose v2, **CasaOS (`v0.4.15`)**, **Dockge (`v1.5.0`)**, Caddy, Samba NAS, Avahi (`lavender.local`), Tailscale, UFW (SSH-safe live init) + fail2ban.
  - **13 Pre-Staged RAM-Capped ARM64 Stacks (`/opt/stacks`):** AdGuard Home, WireGuard (`wg-easy`), Cloudflare Tunnel, Filebrowser, Syncthing, Nextcloud, Jellyfin, Navidrome, Home Assistant, Eclipse Mosquitto, Forgejo, PostgreSQL, and Custom App Starter.
  - **UPS-Aware Automated Backups (`lavender-backup`):** Daily backups to `/mnt/sd/backups` (eMMC) or `/srv/backups` (Dual-Boot SD) + optional remote `restic` / `borg` / `rsync`, automatically paused on UPS battery.
- **Zero Proprietary Qualcomm Firmware in Git:** All modem/Bluetooth/DSP/Adreno blobs are extracted read-only on first boot via `droid-juicer` from untouched Qualcomm partitions.

---

## Reproducible Build & Automated Verification

```bash
make docker-build                      # Build x86_64 -> aarch64 Debian builder container
make all EDITION=emmc                  # Build Dedicated Internal eMMC release (out/release/)
make dualboot-sd                       # Build Dual-Boot MicroSD release (out/release-dualboot-sd/)
make all-both                          # Build BOTH editions end-to-end
make test                              # Run static lint, kconfig, geometry, UPS & both mock-TWRP harnesses
make audit EDITION=emmc                # Deep rootfs audit (eMMC edition)
make audit EDITION=dualboot-sd         # Deep rootfs audit (Dual-Boot MicroSD edition)
make vm-smoke EDITION=emmc             # Live QEMU aarch64 boot verification (eMMC edition)
make vm-smoke EDITION=dualboot-sd      # Live QEMU aarch64 boot verification (partitioned SD disk + auto-grow!)
```

---

## Documentation

- **[Complete Foolproof Step-by-Step Noob Guide (Both Editions)](docs/NOOB_GUIDE.md)**
- [Quick Beginner Install Reference](docs/BEGINNER_INSTALL_GUIDE.md)
- [On-Device Testing & Debug Guide](docs/ON_DEVICE_DEBUG_GUIDE.md)
- [Hardware & Feature Support Matrix](docs/HARDWARE_STATUS.md)
- [Proprietary Firmware & Legal Policy](docs/FIRMWARE.md)

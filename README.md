# Xiaomi Redmi Note 7 (`xiaomi-lavender`) — 24/7 Headless Linux Home Server OS

Turn an unlocked **Xiaomi Redmi Note 7 (`xiaomi-lavender`, Snapdragon 660 / `sdm660`)** into a rock-solid, battery-protected, container-ready **24/7 Debian 13 (Trixie) `aarch64` Home Server**.

---

## Key Features

- **Mainline Kernel (`sdm660-7.3.y` @ `7a8151b7c7`):**
  - Full Docker / OCI / Containerd support (passes Moby `check-config.sh`).
  - `CONFIG_CMDLINE_DROP_DANGEROUS_ANDROID_OPTIONS=y` neutralizes Xiaomi ABL's injected `skip_initramfs` / `root=PARTUUID` / `init=/init`.
  - **PR #188 WCN3990 Wi-Fi Stability Fix** (`ath10k` TxBF disconnect-crash fix + automatic `ath10k-fwencoder` PR #188 feature bits `23, 24, 25` preserved across `apt upgrade` via dpkg hook).
  - Builds & auto-detects all 3 display panels: **Tianma**, **Shenchao**, and **BOE**.
- **24/7 Anti-Swelling Battery Cap & Built-In UPS (`lavender-ups-guard`):**
  - Uses mainline `qcom_smbx.c` `charge_behaviour` (`inhibit-charge`) to run the server directly off wall AC power while holding the battery idle between **45% and 60%** (zero battery trickle cycling).
  - Automatic power-outage UPS failover: switches to `powersave`, pauses non-critical containers (`lavender.ups.pause=true`), sends Telegram / `ntfy.sh` / HTTP Webhook alerts, and executes clean `docker stop` + `sync` + `poweroff` at **15%**.
  - Continuous SoC (`65°C` warn / `82°C` crit) and battery (`43°C` warn / `48°C` crit) thermal protection.
- **Dynamic Hardware Auto-Tuning (`lavender-autotune`):**
  - Adapts automatically to `3/4/6 GB` RAM and `32/64/128 GB` eMMC variants with `zstd` ZRAM (`100% / 75% / 50%`), eMMC flash-wear limits (`noatime,commit=60`, `journald` `64M`, Docker `10m x 3` logs), and automatic microSD `/mnt/sd` mounting.
- **Always-On Out-of-Band Recovery & Smart Status Screen:**
  - Early-boot **USB-C Gadget SSH (`ssh admin@172.16.42.1`)** works even if Wi-Fi is unconfigured or down.
  - Self-healing **WCN3990 Wi-Fi Watchdog** with rate-limited boot-loop guard (max 3 reboots/hour).
  - Screen backlight turns **OFF after 60s**; press the **Power button** to wake `lavender-status-tui` with live IPs, UPS state, thermals, RAM/ZRAM, Docker count, and an **ASCII QR code** for the web dashboard.
- **Pre-Installed Web UI & 5 Modular Workload Groups:**
  - **Core Always-On:** Docker Engine + Compose v2, **CasaOS (`v0.4.15`)**, **Dockge (`v1.5.0`)**, Caddy, Samba NAS (`/srv/data` & `/mnt/sd`), Avahi (`lavender.local`), Tailscale, UFW + fail2ban.
  - **1-Click RAM-Capped ARM64 Stacks (`/opt/stacks`):** AdGuard Home, WireGuard (`wg-easy`), Cloudflare Tunnel, Filebrowser, Syncthing, Nextcloud, Jellyfin, Navidrome, Home Assistant, Eclipse Mosquitto, Forgejo, PostgreSQL, and a Custom App Starter.
  - **UPS-Aware Automated Backups (`lavender-backup`):** Daily backups to microSD and/or `restic` / `borg` / `rsync` that automatically pause during power outages.
- **Zero Proprietary Qualcomm Firmware in Git:** All modem/Bluetooth/DSP/Adreno blobs are extracted read-only on first boot via `droid-juicer` from untouched Qualcomm partitions.

---

## Quick Start (Pre-Built Release)

See [docs/BEGINNER_INSTALL_GUIDE.md](docs/BEGINNER_INSTALL_GUIDE.md) for the step-by-step walkthrough.

1. **TWRP / OrangeFox (Easiest — 1 Flash):**
   - Download `debian-lavender-full-recovery-installer.zip` from GitHub Releases and verify `SHA256SUMS`.
   - Flash it in TWRP/OrangeFox. It automatically verifies `lavender`, backs up `boot`, `dtbo`, `vbmeta`, and `recovery`, detects your panel (**Tianma / Shenchao / BOE**), flashes `boot` + disabled-AVB `vbmeta`, zeroes `dtbo`, and writes the rootfs to `userdata`.
2. **Guided PC Installer:**
   - **Windows:** Double-click `INSTALL-WINDOWS.bat`
   - **Linux / macOS:** Run `./installer/install.sh`
3. **First-Boot Setup:**
   ```bash
   ssh admin@172.16.42.1   # default password: lavender
   sudo lavender-setup
   ```

---

## Reproducible Build & Automated Verification

```bash
make docker-build     # Build x86_64 -> aarch64 Debian builder container
make all              # Cross-compile kernel, build Debian Trixie rootfs, bootimgs, zips & SHA256SUMS
make test             # Run static lint, kconfig, bootimg/vbmeta geometry, UPS unit, & mock-TWRP tests
make audit            # Run deep Debian rootfs audit (systemd, CasaOS, Dockge, PR #188 fw, e2fsck)
make vm-smoke         # Boot built Debian image live in qemu-system-aarch64 and verify services
```

---

## Documentation

- [Beginner Installation Guide](docs/BEGINNER_INSTALL_GUIDE.md)
- [On-Device Testing & Debug Guide](docs/ON_DEVICE_DEBUG_GUIDE.md)
- [Hardware & Feature Support Matrix](docs/HARDWARE_STATUS.md)
- [Proprietary Firmware & Legal Policy](docs/FIRMWARE.md)

# Beginner Installation Guide — Redmi Note 7 (`xiaomi-lavender`) Home Server OS

> **Want the full step-by-step zero-jargon walkthrough for BOTH editions (Dual-Boot MicroSD keeping Android untouched + Dedicated 24/7 Internal eMMC)?** See **[docs/NOOB_GUIDE.md](NOOB_GUIDE.md)**!

This quick reference covers the **Dedicated Internal eMMC Edition (`v1.1.0-emmc`)**. For the **Dual-Boot MicroSD Edition (`v1.1.0-dualboot-sd`)** (BalenaEtcher/Rufus or on-phone TWRP), follow [docs/NOOB_GUIDE.md](NOOB_GUIDE.md).

---

## Before You Start

- **Device:** Xiaomi Redmi Note 7 (`xiaomi-lavender`, any 3/4/6 GB RAM and 32/64/128 GB storage variant; Tianma, Shenchao, or BOE screen).
- **Requirements:** Unlocked bootloader + TWRP or OrangeFox recovery + USB-C data cable.
- **Important:** This turns the phone into a **dedicated 24/7 server**, formatting Android's `userdata` partition for Linux storage. Back up any personal Android photos/files first. Qualcomm firmware partitions (`modem`, `bluetooth`, `dsp`, `persist`, `xbl*`, `abl*`, `tz*`, `fsg`, `modemst*`) are **never modified**.

---

## Option A: 1-Flash TWRP / OrangeFox Install (Recommended)

1. Download from GitHub Releases:
   - `debian-lavender-full-recovery-installer.zip`
   - `debian-lavender-uninstall-restore.zip` (keep on your microSD or PC for 1-flash rollback)
   - `SHA256SUMS`
2. Verify the download checksum (`sha256sum -c SHA256SUMS` on Linux/macOS, or `certutil -hashfile ... SHA256` on Windows).
3. Copy `debian-lavender-full-recovery-installer.zip` onto a microSD card (or sideload via `adb sideload`).
4. Boot into **TWRP / OrangeFox** (hold **Power + Volume Up**).
5. Tap **Install** → select `debian-lavender-full-recovery-installer.zip` → Swipe to confirm.
   - The installer automatically:
     1. Verifies the phone is `lavender`.
     2. Detects your display panel (**Tianma**, **Shenchao**, or **BOE**).
     3. Backs up your original `boot`, `dtbo`, `vbmeta`, and `recovery` to `/sdcard`, `/external_sd`, or `/cache` (whichever is writable/unencrypted).
     4. Flashes the matching `boot-<panel>.img` and disabled-AVB `vbmeta.img` with SHA-256 read-back verification.
     5. Clears `dtbo` so Qualcomm ABL boots mainline Linux cleanly.
     6. Streams the Debian 13 Home Server rootfs onto `userdata`.
6. Tap **Reboot → System**.

---

## Option B: Guided PC Fastboot Installer

1. Extract the release artifacts into `out/release/`.
2. **Windows:** Double-click `INSTALL-WINDOWS.bat`.
3. **Linux / macOS:** Run `./installer/install.sh`.
4. Follow the on-screen prompts (auto-detects your panel via ADB, flashes `vbmeta`, erases `dtbo`, flashes `boot-<panel>.img` + `userdata`, and reboots).

---

## First-Boot Setup (Over USB-C)

1. Keep the USB-C cable plugged into your PC and wait ~45 seconds after reboot.
2. Your PC will detect a USB Ethernet adapter (`172.16.42.x` via DHCP).
3. Connect over SSH:
   ```bash
   ssh admin@172.16.42.1
   ```
   - **Default password:** `lavender`
4. Run the interactive setup wizard:
   ```bash
   sudo lavender-setup
   ```
   It guides you through:
   1. Changing the default `admin` password & adding an SSH key.
   2. Connecting to home Wi-Fi (SSID, password, country regdomain, optional static IP).
   3. Enabling remote access (**Tailscale**).
   4. Configuring **UPS Power-Outage & Thermal Alerts** (Telegram / `ntfy.sh` / Webhook) with a live test alert.
   5. Pulling & starting your chosen Docker stacks (AdGuard Home, Filebrowser, Syncthing, Jellyfin, Navidrome, Home Assistant, Mosquitto, Forgejo, PostgreSQL, etc.).

---

## Accessing Your Home Server

- **CasaOS Web App Store:** `http://lavender.local` (or `http://<LAN-IP>`)
- **Dockge Compose Manager:** `http://lavender.local:5001`
- **Samba Windows/macOS File Shares:** `\\lavender.local\data` and `\\lavender.local\microsd` (user `admin`)
- **Phone Status Screen:** Press the physical **Power button** anytime to wake the screen for 60 seconds and scan the **QR code**!

---

## Rolling Back to Android

Boot into TWRP / OrangeFox (hold **Power + Volume Up**) and flash `debian-lavender-uninstall-restore.zip`. It automatically locates your pre-flash backup (`boot`, `dtbo`, `vbmeta`, `recovery`) and restores all four partitions with SHA-256 verification.

# Complete Foolproof Step-by-Step Guide (Zero Experience Needed!)

Turn your **Xiaomi Redmi Note 7 (`xiaomi-lavender`)** into a **24/7 Debian Linux Home Server** (Docker, CasaOS App Store, Dockge, Tailscale VPN, AdGuard Home, Jellyfin, Home Assistant, Samba NAS, Built-In UPS Battery Protection) — **even if you have never used Linux before!**

---

## Step 0: Pick Which Version You Want

We publish **TWO separate ready-to-download versions** in [GitHub Releases](https://github.com/bashar5764/redmi-note-7-home-server-/releases):

| Feature | Option 1: **Dual-Boot MicroSD Edition** (Safest for Beginners!) | Option 2: **Dedicated 24/7 Internal eMMC Edition** |
|---|---|---|
| **GitHub Release Tag** | **[`v1.1.0-dualboot-sd`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-dualboot-sd)** | **[`v1.1.0-emmc`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-emmc)** |
| **Keeps Android?** | **YES — 100% Untouched!** (LineageOS / crDroid / PixelOS) | **NO** — replaces Android `userdata` with full Linux storage |
| **Where Linux lives** | On a **MicroSD card** (16 GB – 512 GB, Class 10 / A1 / A2) | Inside the phone's fast **internal eMMC** (32 / 64 / 128 GB) |
| **How to boot Android** | Press **Power** button normally | *(Android removed; 1-flash rollback zip restores backup)* |
| **How to boot Linux Server** | Hold **Volume Up + Power** until logo appears | Press **Power** button normally (auto-boots 24/7!) |
| **Best for** | Testing safely, keeping Android, or using a big 128/256 GB SD card | Permanent 24/7 headless home server with fastest eMMC speed |

> **Important Note on Android ROMs (Dual-Boot only):**
> - **LineageOS / crDroid / PixelOS (Custom ROMs):** Works effortlessly out-of-the-box! Normal Power boots Android, Volume Up + Power boots Linux.
> - **Stock MIUI:** Mainline Linux needs an empty `dtbo` partition, which can prevent stock MIUI from booting until `dtbo` is restored. Our installer automatically backs up your original `dtbo` and `recovery` so you can always restore them in 1 click.

### What You Need Before Starting
1. **Xiaomi Redmi Note 7 (`lavender`)** with **Unlocked Bootloader** and **TWRP or OrangeFox Recovery** installed.
2. **A USB-C data cable** (not a charge-only cable!).
3. *(Only for Dual-Boot MicroSD Edition)* A **MicroSD card** (at least **16 GB**; 32–256 GB Class 10 / UHS-I A1 or A2 recommended).

---

## PART 1: Installing the Dual-Boot MicroSD Edition (`v1.1.0-dualboot-sd`)

You have **TWO super-easy ways** to install Dual-Boot MicroSD. Pick whichever is easier for you:
- **Method 1A (Easiest with a PC Card Reader):** Flash SD card with BalenaEtcher/Rufus (2 clicks) + flash 1 small zip in TWRP.
- **Method 1B (No PC Card Reader Needed!):** Flash 1 all-in-one zip right inside TWRP/OrangeFox on your phone.

---

### Method 1A: Dual-Boot MicroSD Using BalenaEtcher / Rufus (Recommended!)

#### Step 1: Download 2 files from [`v1.1.0-dualboot-sd`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-dualboot-sd)
1. `debian-lavender-dualboot-sd-sdcard.img.xz` *(the ready-to-flash MicroSD card image)*
2. `debian-lavender-dualboot-sd-recovery-slot.zip` *(the tiny TWRP dual-boot enabler zip — auto-detects your screen panel!)*
3. *(Recommended to keep safe)* `debian-lavender-dualboot-sd-uninstall-restore.zip` *(1-flash undo zip)*

#### Step 2: Flash the MicroSD Card on Your Computer
1. Put your MicroSD card into your PC's card reader.
2. Open **[BalenaEtcher](https://etcher.balena.io/)** (Windows/macOS/Linux) or **[Rufus](https://rufus.ie/)** (Windows) or **Raspberry Pi Imager**:
   - **BalenaEtcher (easiest):**
     1. Click **"Flash from file"** → select `debian-lavender-dualboot-sd-sdcard.img.xz` *(you do NOT even need to unzip `.xz`!)*.
     2. Click **"Select target"** → select your **MicroSD card** *(double-check it is NOT your PC hard drive!)*.
     3. Click **"Flash!"** and wait 2–5 minutes until it says **"Flash Complete!"**.
   - **Linux / macOS Terminal alternative:**
     ```bash
     xz -dc debian-lavender-dualboot-sd-sdcard.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
     sync
     ```
     *(Replace `/dev/sdX` with your actual MicroSD device from `lsblk`.)*
3. Safely eject the MicroSD card and **insert it into your Redmi Note 7**.
   > *(If Windows pops up "You need to format the disk before you can use it" — click **Cancel**! Windows can't read Linux `ext4`, that's totally normal!)*

#### Step 3: Enable Dual-Boot in TWRP / OrangeFox (Takes 15 Seconds!)
1. Copy `debian-lavender-dualboot-sd-recovery-slot.zip` onto your phone's internal storage (or sideload via `adb sideload`).
2. Power off your phone, then hold **Volume Up + Power** to enter **TWRP / OrangeFox**.
3. Tap **Install** → select `debian-lavender-dualboot-sd-recovery-slot.zip` → **Swipe to Confirm Flash**.
   - Watch the log! It automatically:
     - Verifies your phone is `lavender`
     - Detects your exact screen (**Tianma**, **Shenchao**, or **BOE**)
     - Backs up your original TWRP `recovery`, `dtbo`, and `vbmeta` to `/sdcard/lavender-dualboot-backup/`
     - Flashes the Linux dual-boot kernel to `recovery` with SHA-256 verification
     - Leaves your Android `boot` and `userdata` **100% untouched!**
4. Tap **Reboot → Recovery** (or power off and hold **Volume Up + Power**)!

> **Prefer Fastboot instead of TWRP?** Double-click `INSTALL-WINDOWS.bat` (Windows) or run `./installer/install.sh` (Linux/macOS), press **`1`** for Dual-Boot MicroSD, and follow the prompts!

---

### Method 1B: Dual-Boot MicroSD Completely On-Phone (No Card Reader Needed!)

1. Make sure your MicroSD card is inserted into the phone (with at least 1 normal FAT32/exFAT/ext4 partition of 8 GB+ size — any standard SD card out of the box already has this!).
2. Download `debian-lavender-dualboot-sd-full-recovery-installer.zip` from [`v1.1.0-dualboot-sd`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-dualboot-sd) and copy it to your phone's **internal storage** (`/sdcard/Download/`).
3. Boot into **TWRP / OrangeFox** (hold **Volume Up + Power**).
4. Tap **Install** → select `debian-lavender-dualboot-sd-full-recovery-installer.zip` → **Swipe to Confirm Flash**.
   - It automatically backs up your original TWRP/`dtbo`/`vbmeta` to internal storage, writes the entire Debian Home Server directly onto your MicroSD card, and flashes the dual-boot kernel to `recovery`!
   - *(This takes 2–4 minutes while decompressing onto the MicroSD card — don't interrupt it!)*
5. Tap **Reboot → Recovery** to boot straight into Debian Home Server!

---

### How to Switch Between Android and Linux (Dual-Boot Cheat Sheet)

| What You Want | Buttons to Press (from Powered Off) |
|---|---|
| **Boot Android** (untouched!) | Press **Power** button normally |
| **Boot Debian Linux Home Server** | Hold **Volume Up + Power** until Mi/Redmi logo appears, then release |
| **Enter Fastboot Mode** | Hold **Volume Down + Power** until `FASTBOOT` appears |

> **First boot takes ~60 seconds:** On boot #1, the phone automatically expands the Linux partition to fill **100% of your MicroSD card** (whether 16 GB, 64 GB, or 256 GB!) and extracts your device's Wi-Fi/GPU firmware read-only.

---

## PART 2: Installing the Dedicated 24/7 Internal eMMC Edition (`v1.1.0-emmc`)

> **WARNING:** This edition turns the phone into a **dedicated 24/7 server** and **erases Android `userdata`**. Back up your Android photos/files first! Qualcomm modem/firmware partitions are never touched, and your original `boot`/`dtbo`/`vbmeta`/`recovery` are backed up automatically.

### Method 2A: 1-Flash TWRP / OrangeFox Install (Easiest!)
1. Download `debian-lavender-full-recovery-installer.zip` (and `debian-lavender-uninstall-restore.zip` for rollback) from [`v1.1.0-emmc`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-emmc).
2. Copy the zip to a MicroSD card (or use `adb sideload`).
3. Boot into **TWRP / OrangeFox** (hold **Volume Up + Power**).
4. Tap **Install** → select `debian-lavender-full-recovery-installer.zip` → **Swipe to Confirm Flash**.
5. Wait 2–3 minutes until **"Installation Complete!"**, then tap **Reboot → System**.

### Method 2B: Guided PC Installer (Windows / Linux / macOS)
1. Download the release files from [`v1.1.0-emmc`](https://github.com/bashar5764/redmi-note-7-home-server-/releases/tag/v1.1.0-emmc) into `out/release/`.
2. **Windows:** Double-click `INSTALL-WINDOWS.bat` → press **`2`**.
3. **Linux / macOS:** Run `./installer/install.sh` → press **`2`**.
4. Follow the step-by-step on-screen prompts!

---

## PART 3: First-Boot Setup (Same for BOTH Versions!)

1. Wait ~60 seconds after booting into Debian Linux Home Server.
2. Keep the **USB-C cable plugged into your PC**. Your computer will automatically see a new USB Ethernet network adapter (`172.16.42.x`).
3. Open **Command Prompt / PowerShell** (Windows) or **Terminal** (Linux/macOS) and type:
   ```bash
   ssh admin@172.16.42.1
   ```
   - If asked `Are you sure you want to continue connecting (yes/no)?` → type **`yes`** and press Enter.
   - **Default password:** `lavender` *(you won't see stars when typing a Linux password — just type `lavender` and press Enter!)*.
4. Run the beginner setup wizard:
   ```bash
   sudo lavender-setup
   ```
5. The wizard walks you through 5 simple steps:
   1. **Change your password** (and optionally paste an SSH key).
   2. **Connect to your home Wi-Fi** (scans nearby Wi-Fi networks, asks for SSID & password).
   3. **Enable Tailscale VPN** (lets you reach your server safely from anywhere in the world, even behind carrier-grade NAT!).
   4. **Set up Power-Outage & Overheat Alerts** (Telegram Bot, `ntfy.sh`, or Webhook) with a live test alert!
   5. **Pick which Home Server apps to start** (AdGuard Home, Filebrowser, Syncthing, Jellyfin, Navidrome, Home Assistant, Mosquitto MQTT, Forgejo Git, PostgreSQL, WireGuard, Cloudflare Tunnel, Nextcloud).

---

## PART 4: Using Your Home Server Every Day

- **CasaOS App Store (1-click web dashboard):** Open `http://lavender.local` (or `http://<your-phone-IP>`) in any browser on your Wi-Fi!
- **Dockge (Docker Compose Manager):** Open `http://lavender.local:5001` — all 13 pre-built stacks are already waiting for you!
- **Windows / macOS Shared Folder (NAS):** Open `\\lavender.local\data` (username: `admin`, password: your password).
- **Phone Status Screen + QR Code:** The screen turns **completely OFF** after 60 seconds to stay cool and save power. Press the phone's **Power button** anytime to wake it for 60 seconds, view live IPs / Battery UPS % / Temperatures, and scan the **QR code** with another phone!
- **Battery Anti-Swelling & Built-In UPS:** Leave the phone plugged into a regular 5V/2A USB-C charger 24/7! `lavender-ups-guard` automatically holds the battery safely between **45% and 60%** (running directly off wall power without cycling the battery!). If the power goes out, it alerts you instantly, pauses heavy containers, and cleanly shuts down at **15%** so nothing ever corrupts!

### Handy Everyday Commands
```bash
sudo lavender-doctor --check        # Full health check of all services, Docker, UPS & Wi-Fi
sudo lavender-doctor --ups-status   # Live battery %, AC passthrough state & temperatures
sudo lavender-doctor --test-alert   # Send a test alert to your phone
lavender-status-tui --once          # Print status screen + QR code in SSH
lavender-stacks list                # List all 13 pre-staged Docker stacks
lavender-dualboot status            # Show current edition & dual-boot button combos
```

---

## PART 5: How to Get TWRP Back or Undo Everything Anytime

### Dual-Boot MicroSD Edition — Getting TWRP Back (3 Easy Ways!)
1. **From PC Installer (Easiest — works anytime!):**
   - Boot phone to Fastboot (**Hold Volume Down + Power**).
   - Double-click `INSTALL-WINDOWS.bat` (or run `./installer/install.sh`) → press **`3` (Restore TWRP / Uninstall Dual-Boot)** → give it your TWRP `recovery.img` (or the backed-up `/sdcard/lavender-dualboot-backup/recovery.img`).
2. **From Inside Linux (No PC needed!):**
   ```bash
   sudo lavender-dualboot restore-recovery /path/to/lavender-dualboot-backup
   ```
   *(Add `--all` at the end if you also want to restore `dtbo` and `vbmeta`.)*
3. **Once in TWRP:** Flash `debian-lavender-dualboot-sd-uninstall-restore.zip` to restore `recovery`, `dtbo`, and `vbmeta` cleanly in 1 swipe!

### Dedicated Internal eMMC Edition — Rolling Back to Android
Boot into **TWRP / OrangeFox** (**Hold Volume Up + Power**) and flash `debian-lavender-uninstall-restore.zip`. It automatically restores your backed-up `boot`, `dtbo`, `vbmeta`, and `recovery` with SHA-256 verification.

---

## Troubleshooting FAQ

- **Phone dropped back to `FASTBOOT` screen on first boot?**
  - Make sure `dtbo` was erased (`fastboot erase dtbo`) and disabled-AVB `vbmeta.img` was flashed (`fastboot --disable-verity --disable-verification flash vbmeta vbmeta.img`). Our TWRP zips and PC installers do both automatically!
- **Screen stays black, can I still connect?**
  - YES! Even if you chose the wrong display panel variant, USB-C SSH (`ssh admin@172.16.42.1`) STILL works! Connect over USB-C and check which panel you actually have, then flash the matching `boot-<panel>.img` (or `boot-sd-<panel>.img`).
- **`ssh admin@172.16.42.1` doesn't connect on Windows?**
  - Make sure you're using a **USB data cable** (try another cable/port) and wait 60 seconds on first boot while the MicroSD/eMMC expands. In Windows Device Manager, look for a "Remote NDIS Compatible Device" under Network Adapters.
- **Want to report a bug safely without leaking Wi-Fi passwords or tokens?**
  - Run `sudo lavender-doctor --report /tmp/report.txt` — it automatically redacts all Wi-Fi passwords, Telegram/ntfy tokens, Tailscale keys, and secrets!

# On-Device Testing & Debug Guide — Xiaomi Redmi Note 7 (`xiaomi-lavender`)

Copy-pasteable commands for verifying hardware, battery UPS protection, Wi-Fi stability, and crash logs on your physical Redmi Note 7.

---

## 1. Identify Your Display Panel Variant (In TWRP / ADB)

```bash
adb shell grep -o 'mdss_mdp[^ ]*' /proc/cmdline
```
Expected panel keywords: `tianma`, `shenchao`, or `boe` (`td4320`).

---

## 2. First-Boot Health & Hardware Verification

Connect over USB-C (`ssh admin@172.16.42.1`) or LAN (`ssh admin@lavender.local`):

```bash
# Run comprehensive server health check
sudo lavender-doctor --check

# Verify dynamic RAM/Storage auto-tuning and ZRAM
cat /etc/lavender/hardware.env
swapon --show
free -m

# Verify Docker Engine & Compose v2
docker info | grep -E 'Server Version|Storage Driver|Cgroup'
docker compose version
lavender-stacks list
```

---

## 3. Verify Anti-Swelling Battery Cap & Built-In UPS

```bash
# Check detected PM660 charger sysfs knob and live state
sudo lavender-doctor --ups-status

# Inspect raw qcom_smbx / pmi8998_fg sysfs nodes directly
grep -H . /sys/class/power_supply/*/type /sys/class/power_supply/*/status \
  /sys/class/power_supply/*/capacity /sys/class/power_supply/*/charge_behaviour 2>/dev/null

# Test live alert delivery (Telegram / ntfy.sh / Webhook)
sudo lavender-doctor --test-alert
```

**Live Power-Outage Test:**
1. Unplug the USB-C charger while connected over Wi-Fi SSH.
2. Within 15 seconds, confirm:
   - You receive `"AC Power Lost - UPS Mode Active"` alert.
   - `/run/lavender/on-battery` exists.
   - `cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor` shows `powersave`.
3. Plug wall power back in and confirm `"AC Power Restored"` alert + governor returns to `schedutil`.

---

## 4. Verify WCN3990 Wi-Fi Stability & Watchdog

```bash
# Confirm PR #188 firmware-5.bin feature bits are applied
cat /var/lib/lavender/ath10k-fw-patched.sha256
iw dev wlan0 link
dmesg | grep -iE 'ath10k|remoteproc|qcom-q6v5-mss' | tail -n 30

# Test manual watchdog check
sudo lavender-doctor --recover-net
```

---

## 5. Verify Smart Screen Status Console

```bash
# Preview dashboard + ASCII QR code in SSH
lavender-status-tui --once

# Check backlight sysfs
ls -la /sys/class/backlight/
```
Press the physical **Power button** on the phone: the screen should wake immediately, display live stats + QR code, and turn completely off (`brightness = 0`) after 60 seconds.

---

## 6. Crash Logs (`ramoops` / `pstore`) & Support Report

If the phone ever reboots unexpectedly, `ramoops@a0000000` preserves kernel logs across warm reboots:

```bash
# Collect ramoops logs into /var/log/lavender-pstore/
sudo lavender-doctor --collect-pstore

# Generate a sanitized diagnostic report (Wi-Fi PSKs, tokens, and keys auto-redacted)
sudo lavender-doctor --report /tmp/lavender-report.txt
```

If the kernel fails early before SSH starts:
- Boot into **TWRP / OrangeFox**, run `adb shell ls -la /sys/fs/pstore/` and `adb pull /sys/fs/pstore/console-ramoops-0` to inspect the exact early kernel panic!
- Or in fastboot mode try: `fastboot oem getlog > log.txt 2>&1`.

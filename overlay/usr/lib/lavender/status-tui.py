#!/usr/bin/env python3
"""Lavender Smart Screen Status Console & Power-Key Backlight Daemon.

- Turns backlight OFF (brightness = 0) after 60s of inactivity so the phone stays cool 24/7.
- Listens on evdev for KEY_POWER (pon_pwrkey) or KEY_VOLUMEUP to wake the screen for 60s.
- Renders a crisp TTY status dashboard with LAN/USB/Tailscale IPs, Wi-Fi signal, Battery/UPS
  charge-cap state, SoC/Battery temps, CPU/RAM/ZRAM/eMMC/SD usage, Docker count, CasaOS/Dockge
  URLs, and an ASCII QR code to open the dashboard instantly from another phone.
"""

import argparse
import glob
import json
import os
import select
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path
from typing import List, Optional, Tuple


def cmd_out(args: List[str], timeout: int = 3) -> str:
    try:
        res = subprocess.run(args, capture_output=True, text=True, timeout=timeout, check=False)
        return res.stdout.strip()
    except Exception:
        return ""


def get_iface_ip(iface: str) -> str:
    out = cmd_out(["ip", "-4", "-o", "addr", "show", "dev", iface])
    for part in out.split():
        if "/" in part and part[0].isdigit():
            return part.split("/")[0]
    return "disconnected"


def get_primary_lan_ip() -> Tuple[str, str]:
    for iface in ("wlan0", "eth0", "enp0s1", "ens3"):
        ip = get_iface_ip(iface)
        if ip != "disconnected":
            return iface, ip
    return "wlan0", "disconnected"


def get_tailscale_ip() -> str:
    ip = cmd_out(["tailscale", "ip", "-4"])
    return ip.splitlines()[0] if ip else "not connected"


def get_wifi_signal() -> str:
    out = cmd_out(["iw", "dev", "wlan0", "link"])
    if not out or "Not connected" in out:
        return "not connected"
    ssid = ""
    sig = ""
    for line in out.splitlines():
        s = line.strip()
        if s.startswith("SSID:"):
            ssid = s.split(":", 1)[1].strip()
        elif s.startswith("signal:"):
            sig = s.split(":", 1)[1].strip()
    return f"{ssid} ({sig})" if ssid else (sig or "connected")


def get_ram_zram() -> Tuple[str, str]:
    mem = {}
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                parts = line.split()
                if len(parts) >= 2:
                    mem[parts[0].rstrip(":")] = int(parts[1])
    except OSError:
        return "N/A", "N/A"
    total = mem.get("MemTotal", 1)
    avail = mem.get("MemAvailable", 0)
    used = max(0, total - avail)
    ram_str = f"{used // 1024}/{total // 1024} MiB ({(used * 100) // max(1, total)}%)"

    stotal = mem.get("SwapTotal", 0)
    sfree = mem.get("SwapFree", 0)
    if stotal > 0:
        sused = max(0, stotal - sfree)
        zram_str = f"{sused // 1024}/{stotal // 1024} MiB ({(sused * 100) // stotal}%)"
    else:
        zram_str = "inactive"
    return ram_str, zram_str


def get_disk_free(path: str) -> str:
    if not os.path.exists(path):
        return "not mounted"
    if path == "/mnt/sd" and not os.path.ismount(path):
        return "not inserted"
    try:
        du = shutil.disk_usage(path)
        free_gb = du.free / (1024**3)
        tot_gb = du.total / (1024**3)
        pct = int((du.used * 100) / max(1, du.total))
        return f"{free_gb:.1f}/{tot_gb:.1f} GiB free ({pct}% used)"
    except OSError:
        return "N/A"


def get_docker_counts() -> str:
    all_c = cmd_out(["docker", "ps", "-aq"])
    run_c = cmd_out(["docker", "ps", "-q"])
    if not shutil.which("docker"):
        return "not installed"
    total = len([x for x in all_c.splitlines() if x.strip()])
    running = len([x for x in run_c.splitlines() if x.strip()])
    return f"{running} running / {total} total"


def load_ups_state() -> dict:
    p = Path("/run/lavender/ups-state.json")
    if p.is_file():
        try:
            return json.loads(p.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {}


def make_qr(url: str) -> str:
    if shutil.which("qrencode"):
        qr = cmd_out(["qrencode", "-t", "ANSIUTF8", "-m", "1", url], timeout=3)
        if qr:
            return qr
    return f"  [QR] {url}"


def render_dashboard() -> str:
    host = socket.gethostname()
    iface, lan_ip = get_primary_lan_ip()
    usb_ip = get_iface_ip("usb0")
    ts_ip = get_tailscale_ip()
    wifi = get_wifi_signal()
    load1, load5, load15 = os.getloadavg()
    ram_str, zram_str = get_ram_zram()
    emmc = get_disk_free("/")
    sd = get_disk_free("/mnt/sd")
    docker_str = get_docker_counts()
    ups = load_ups_state()

    cap = ups.get("capacity_pct", "N/A")
    mode = "UPS BATTERY" if ups.get("on_ups_battery") else (
        "AC POWER" if ups.get("ac_online") else "UNKNOWN"
    )
    cap_state = ups.get("charge_mode", "N/A")
    soc_t = ups.get("soc_temp_c", "N/A")
    batt_t = ups.get("batt_temp_c", "N/A")

    dash_host = lan_ip if lan_ip != "disconnected" else (ts_ip if ts_ip != "not connected" else "172.16.42.1")
    casa_url = f"http://{dash_host}"
    dockge_url = f"http://{dash_host}:5001"
    qr_block = make_qr(casa_url)

    lines = [
        "============================================================",
        f"  LAVENDER HOME SERVER  |  Host: {host}.local",
        "============================================================",
        f"  LAN ({iface:<5}) : {lan_ip}",
        f"  Wi-Fi       : {wifi}",
        f"  USB-C SSH   : {usb_ip}  (ssh admin@172.16.42.1)",
        f"  Tailscale   : {ts_ip}",
        "------------------------------------------------------------",
        f"  Power / UPS : {mode}  |  Battery: {cap}%  |  Cap: {cap_state}",
        f"  Thermal     : SoC {soc_t} C  |  Battery {batt_t} C",
        f"  CPU Load    : {load1:.2f}, {load5:.2f}, {load15:.2f}",
        f"  RAM / ZRAM  : {ram_str}  |  ZRAM: {zram_str}",
        f"  eMMC (/)    : {emmc}",
        f"  MicroSD     : {sd}",
        f"  Docker      : {docker_str}",
        "------------------------------------------------------------",
        f"  CasaOS UI   : {casa_url}",
        f"  Dockge UI   : {dockge_url}",
        "------------------------------------------------------------",
        "  Scan QR to open Web Dashboard:",
        qr_block,
        "============================================================",
        "  Press Power button to wake (auto-off after 60s)",
    ]
    return "\n".join(lines) + "\n"


def find_backlight() -> Optional[Path]:
    for d in sorted(glob.glob("/sys/class/backlight/*")):
        p = Path(d)
        if (p / "brightness").exists() and (p / "max_brightness").exists():
            return p
    return None


def set_backlight(bl: Optional[Path], on: bool) -> None:
    if not bl:
        return
    try:
        if on:
            max_b = int((bl / "max_brightness").read_text(encoding="utf-8").strip())
            target = max(1, int(max_b * 0.45))
            (bl / "brightness").write_text(f"{target}\n", encoding="utf-8")
        else:
            (bl / "brightness").write_text("0\n", encoding="utf-8")
    except OSError:
        pass


def draw_tty(tty_path: str, text: str) -> None:
    try:
        with open(tty_path, "w", encoding="utf-8") as tty:
            tty.write("\033[2J\033[H" + text)
            tty.flush()
    except OSError:
        pass


def open_key_devices() -> list:
    try:
        import evdev  # type: ignore
    except ImportError:
        return []
    devs = []
    for path in sorted(glob.glob("/dev/input/event*")):
        try:
            dev = evdev.InputDevice(path)
            caps = dev.capabilities().get(evdev.ecodes.EV_KEY, [])
            if evdev.ecodes.KEY_POWER in caps or evdev.ecodes.KEY_VOLUMEUP in caps:
                devs.append(dev)
            else:
                dev.close()
        except Exception:
            continue
    return devs


def main() -> int:
    parser = argparse.ArgumentParser(description="Lavender Smart Screen Status Console")
    parser.add_argument("--once", action="store_true", help="Render status dashboard once to stdout and exit")
    parser.add_argument("--tty", default="/dev/tty1", help="Target TTY device (default: /dev/tty1)")
    parser.add_argument("--timeout", type=int, default=60, help="Screen auto-off timeout seconds (default: 60)")
    args = parser.parse_args()

    if args.once:
        sys.stdout.write(render_dashboard())
        return 0

    bl = find_backlight()
    devs = open_key_devices()
    screen_on = True
    wake_until = time.monotonic() + args.timeout
    last_draw = 0.0
    set_backlight(bl, True)

    while True:
        now = time.monotonic()
        if screen_on and now >= wake_until:
            screen_on = False
            set_backlight(bl, False)

        if screen_on and (now - last_draw) >= 5.0:
            draw_tty(args.tty, render_dashboard())
            last_draw = now

        if devs:
            r, _, _ = select.select([d.fd for d in devs], [], [], 2.0)
            for fd in r:
                for d in devs:
                    if d.fd == fd:
                        try:
                            for ev in d.read():
                                if ev.type == 1 and ev.value == 1 and ev.code in (116, 115):
                                    # KEY_POWER (116) or KEY_VOLUMEUP (115) pressed
                                    screen_on = True
                                    wake_until = time.monotonic() + args.timeout
                                    set_backlight(bl, True)
                                    draw_tty(args.tty, render_dashboard())
                                    last_draw = time.monotonic()
                        except OSError:
                            pass
        else:
            time.sleep(5.0)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Lavender 24/7 Anti-Swelling Battery Cap, Built-In UPS & Thermal Guard Daemon.

Designed for Xiaomi Redmi Note 7 (xiaomi-lavender, PM660/PM660L on sdm660-7.3.y):
  - Prefers mainline qcom_smbx.c `charge_behaviour` (`inhibit-charge` holds battery idle
    while running directly on wall AC power; `force-discharge` gently drains excess charge
    above MAX_PCT; `auto` charges when <= MIN_PCT).
  - Automatically falls back to `input_suspend`, `charging_enabled`, `charge_control_limit`,
    or `constant_charge_current_max` if `charge_behaviour` is unavailable.
  - Detects AC outage immediately -> powersave governor, alert, pause non-critical Docker
    containers (`lavender.ups.pause=true`), write `/run/lavender/on-battery`, and cleanly
    stop Docker + sync + poweroff at CRITICAL_PCT.
  - Monitors SoC & battery temperatures for thermal throttling and critical shutdown.
"""

import argparse
import glob
import json
import os
import signal
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Dict, Optional, Tuple


class UpsConfig:
    def __init__(self, path: str):
        self.min_pct = 45
        self.max_pct = 60
        self.force_discharge_margin = 3
        self.allow_force_discharge = True
        self.critical_pct = 15
        self.pause_noncritical_on_battery = True
        self.soc_warn_c = 65.0
        self.soc_crit_c = 82.0
        self.batt_warn_c = 43.0
        self.batt_crit_c = 48.0
        self.poll_interval = 15
        self.dry_run = False
        self._load(path)

    def _load(self, path: str) -> None:
        if not os.path.isfile(path):
            return
        with open(path, "r", encoding="utf-8") as f:
            for raw in f:
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k = k.strip()
                v = v.strip().strip('"').strip("'")
                try:
                    if k == "MIN_PCT":
                        self.min_pct = int(v)
                    elif k == "MAX_PCT":
                        self.max_pct = int(v)
                    elif k == "FORCE_DISCHARGE_MARGIN":
                        self.force_discharge_margin = int(v)
                    elif k == "ALLOW_FORCE_DISCHARGE":
                        self.allow_force_discharge = v == "1"
                    elif k == "CRITICAL_PCT":
                        self.critical_pct = int(v)
                    elif k == "PAUSE_NONCRITICAL_ON_BATTERY":
                        self.pause_noncritical_on_battery = v == "1"
                    elif k == "SOC_WARN_C":
                        self.soc_warn_c = float(v)
                    elif k == "SOC_CRIT_C":
                        self.soc_crit_c = float(v)
                    elif k == "BATT_WARN_C":
                        self.batt_warn_c = float(v)
                    elif k == "BATT_CRIT_C":
                        self.batt_crit_c = float(v)
                    elif k == "POLL_INTERVAL":
                        self.poll_interval = max(2, int(v))
                    elif k == "DRY_RUN":
                        self.dry_run = v == "1"
                except ValueError:
                    pass


def read_text(path: Path) -> Optional[str]:
    try:
        return path.read_text(encoding="utf-8").strip()
    except OSError:
        return None


def write_text(path: Path, value: str) -> bool:
    try:
        path.write_text(f"{value}\n", encoding="utf-8")
        return True
    except OSError:
        return False


class UpsGuard:
    def __init__(
        self,
        conf_path: str = "/etc/lavender/ups.conf",
        psy_root: str = "/sys/class/power_supply",
        thermal_root: str = "/sys/class/thermal",
        run_dir: str = "/run/lavender",
        alert_bin: str = "/usr/lib/lavender/alert-send.sh",
    ):
        self.cfg = UpsConfig(conf_path)
        self.psy_root = Path(psy_root)
        self.thermal_root = Path(thermal_root)
        self.run_dir = Path(run_dir)
        self.alert_bin = alert_bin
        self.run_dir.mkdir(parents=True, exist_ok=True)
        self.on_battery_flag = self.run_dir / "on-battery"
        self.state_file = self.run_dir / "ups-state.json"

        self.batt_dir: Optional[Path] = None
        self.chg_dir: Optional[Path] = None
        self.ctrl_knob: Optional[Tuple[str, Path]] = None

        self.in_outage = False
        self.outage_started_ts: Optional[float] = None
        self.last_charge_mode = "unknown"
        self.thermal_warned = False
        self.shutdown_triggered = False

    def discover_hardware(self) -> None:
        self.batt_dir = None
        self.chg_dir = None
        self.ctrl_knob = None

        if not self.psy_root.is_dir():
            return

        for entry in sorted(self.psy_root.iterdir()):
            if not entry.is_dir():
                continue
            ptype = (read_text(entry / "type") or "").lower()
            if ptype == "battery" and self.batt_dir is None:
                self.batt_dir = entry
            elif ptype in ("usb", "mains", "usb_pd", "usb_dcp", "usb_cdp") and self.chg_dir is None:
                self.chg_dir = entry

        # Probe charging control sysfs knob in strict preference order:
        # 1. Mainline qcom_smbx.c charge_behaviour (supports inhibit-charge AC passthrough!)
        candidates = [d for d in (self.chg_dir, self.batt_dir) if d is not None]
        for d in candidates:
            for knob in (
                "charge_behaviour",
                "input_suspend",
                "charging_enabled",
                "charge_control_limit",
                "constant_charge_current_max",
            ):
                p = d / knob
                if p.exists():
                    self.ctrl_knob = (knob, p)
                    return

    def read_telemetry(self) -> Dict[str, object]:
        capacity: Optional[int] = None
        status = "Unknown"
        ac_online: Optional[bool] = None
        batt_temp_c: Optional[float] = None
        soc_temp_c: Optional[float] = None

        if self.batt_dir:
            cap_s = read_text(self.batt_dir / "capacity")
            if cap_s and cap_s.isdigit():
                capacity = int(cap_s)
            status = read_text(self.batt_dir / "status") or "Unknown"
            temp_s = read_text(self.batt_dir / "temp")
            if temp_s:
                try:
                    batt_temp_c = round(int(temp_s) / 10.0, 1)
                except ValueError:
                    pass

        if self.chg_dir:
            online_s = read_text(self.chg_dir / "online")
            if online_s in ("0", "1"):
                ac_online = online_s == "1"
            else:
                chg_status = (read_text(self.chg_dir / "status") or "").lower()
                if chg_status in ("charging", "full", "not charging"):
                    ac_online = True
                elif chg_status == "discharging":
                    ac_online = False

        if ac_online is None and status != "Unknown":
            ac_online = status.lower() in ("charging", "full", "not charging")

        # Read maximum SoC thermal zone temperature
        if self.thermal_root.is_dir():
            max_t = None
            for tz in sorted(self.thermal_root.glob("thermal_zone*")):
                t_raw = read_text(tz / "temp")
                if not t_raw:
                    continue
                try:
                    val = int(t_raw)
                    c = val / 1000.0 if abs(val) > 200 else float(val)
                    if -20.0 < c < 130.0:
                        if max_t is None or c > max_t:
                            max_t = round(c, 1)
                except ValueError:
                    continue
            soc_temp_c = max_t

        return {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "battery_detected": self.batt_dir is not None,
            "battery_path": str(self.batt_dir) if self.batt_dir else None,
            "charger_path": str(self.chg_dir) if self.chg_dir else None,
            "control_knob": self.ctrl_knob[0] if self.ctrl_knob else "none",
            "control_path": str(self.ctrl_knob[1]) if self.ctrl_knob else None,
            "capacity_pct": capacity,
            "battery_status": status,
            "ac_online": ac_online,
            "on_ups_battery": self.in_outage,
            "charge_mode": self.last_charge_mode,
            "batt_temp_c": batt_temp_c,
            "soc_temp_c": soc_temp_c,
            "min_pct": self.cfg.min_pct,
            "max_pct": self.cfg.max_pct,
            "critical_pct": self.cfg.critical_pct,
        }

    def apply_charge_mode(self, desired: str) -> str:
        """Apply desired mode: 'charge' | 'inhibit' | 'discharge'."""
        if not self.ctrl_knob:
            self.last_charge_mode = "unsupported"
            return self.last_charge_mode

        knob, path = self.ctrl_knob
        ok = False
        if knob == "charge_behaviour":
            mapping = {
                "charge": "auto",
                "inhibit": "inhibit-charge",
                "discharge": "force-discharge",
            }
            val = mapping.get(desired, "auto")
            ok = write_text(path, val)
            self.last_charge_mode = val if ok else f"write-failed({val})"
        elif knob == "input_suspend":
            val = "0" if desired == "charge" else "1"
            ok = write_text(path, val)
            self.last_charge_mode = f"input_suspend={val}" if ok else "write-failed"
        elif knob == "charging_enabled":
            val = "1" if desired == "charge" else "0"
            ok = write_text(path, val)
            self.last_charge_mode = f"charging_enabled={val}" if ok else "write-failed"
        elif knob == "charge_control_limit":
            val = "0" if desired == "charge" else "1"
            ok = write_text(path, val)
            self.last_charge_mode = f"charge_control_limit={val}" if ok else "write-failed"
        elif knob == "constant_charge_current_max":
            val = "2000000" if desired == "charge" else "0"
            ok = write_text(path, val)
            self.last_charge_mode = f"current_max={val}" if ok else "write-failed"
        return self.last_charge_mode

    def set_cpu_governor(self, governor: str) -> None:
        for gov_file in glob.glob("/sys/devices/system/cpu/cpu*/cpufreq/scaling_governor"):
            write_text(Path(gov_file), governor)

    def send_alert(self, severity: str, title: str, message: str) -> None:
        if os.path.isfile(self.alert_bin) and os.access(self.alert_bin, os.X_OK):
            try:
                subprocess.run(
                    [self.alert_bin, severity, title, message],
                    check=False,
                    timeout=15,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            except Exception:
                pass

    def toggle_noncritical_containers(self, pause: bool) -> None:
        if not self.cfg.pause_noncritical_on_battery or self.cfg.dry_run:
            return
        try:
            res = subprocess.run(
                ["docker", "ps", "-q", "--filter", "label=lavender.ups.pause=true"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
            cids = [c.strip() for c in res.stdout.splitlines() if c.strip()]
            if not cids:
                return
            cmd = ["docker", "pause" if pause else "unpause", *cids]
            subprocess.run(cmd, check=False, timeout=20, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass

    def trigger_clean_shutdown(self, reason: str) -> None:
        if self.shutdown_triggered:
            return
        self.shutdown_triggered = True
        self.send_alert("critical", "Clean UPS Shutdown", reason)
        if self.cfg.dry_run:
            return
        try:
            res = subprocess.run(
                ["docker", "ps", "-q"],
                capture_output=True,
                text=True,
                timeout=10,
                check=False,
            )
            cids = [c.strip() for c in res.stdout.splitlines() if c.strip()]
            if cids:
                subprocess.run(["docker", "stop", "-t", "20", *cids], check=False, timeout=45)
        except Exception:
            pass
        subprocess.run(["sync"], check=False, timeout=10)
        subprocess.run(["systemctl", "poweroff"], check=False, timeout=15)

    def step(self) -> Dict[str, object]:
        if self.batt_dir is None and self.chg_dir is None:
            self.discover_hardware()

        data = self.read_telemetry()
        cap = data["capacity_pct"]
        ac = data["ac_online"]
        soc_t = data["soc_temp_c"]
        batt_t = data["batt_temp_c"]

        # 1. Handle AC / UPS power outage transitions
        # Note: if we intentionally triggered force-discharge while plugged in, ac_online may report False
        # on some PMICs — distinguish true AC disconnect vs intentional force-discharge via last_charge_mode.
        intentional_drain = (
            self.last_charge_mode == "force-discharge"
            and isinstance(cap, int)
            and cap > self.cfg.max_pct
        )

        if ac is False and not intentional_drain:
            if not self.in_outage:
                self.in_outage = True
                self.outage_started_ts = time.time()
                self.on_battery_flag.write_text(f"{int(self.outage_started_ts)}\n", encoding="utf-8")
                self.set_cpu_governor("powersave")
                self.toggle_noncritical_containers(pause=True)
                self.send_alert(
                    "warning",
                    "AC Power Lost - UPS Mode Active",
                    f"Wall power disconnected. Running on internal battery ({cap}%). Non-critical containers paused.",
                )
            if isinstance(cap, int) and cap <= self.cfg.critical_pct:
                self.trigger_clean_shutdown(
                    f"Battery dropped to critical threshold ({cap}% <= {self.cfg.critical_pct}%). Stopping Docker & powering off."
                )
        elif ac is True:
            if self.in_outage:
                dur = int(time.time() - (self.outage_started_ts or time.time()))
                self.in_outage = False
                self.outage_started_ts = None
                try:
                    self.on_battery_flag.unlink()
                except OSError:
                    pass
                self.set_cpu_governor("schedutil")
                self.toggle_noncritical_containers(pause=False)
                self.send_alert(
                    "info",
                    "AC Power Restored",
                    f"Wall power returned after {dur}s outage. Battery at {cap}%.",
                )

            # 2. Anti-swelling charge hysteresis (45% - 60%) while on AC
            if isinstance(cap, int):
                if cap <= self.cfg.min_pct:
                    self.apply_charge_mode("charge")
                elif cap > self.cfg.max_pct + self.cfg.force_discharge_margin and self.cfg.allow_force_discharge:
                    self.apply_charge_mode("discharge")
                elif cap >= self.cfg.max_pct:
                    self.apply_charge_mode("inhibit")
                elif self.last_charge_mode in ("unknown", "force-discharge"):
                    self.apply_charge_mode("inhibit")
        elif intentional_drain and isinstance(cap, int) and cap <= self.cfg.max_pct:
            # Finished draining excess charge back into the 45-60% safe window -> switch to AC passthrough
            self.apply_charge_mode("inhibit")

        # 3. Thermal safety monitoring
        crit_thermal = (
            (isinstance(soc_t, float) and soc_t >= self.cfg.soc_crit_c)
            or (isinstance(batt_t, float) and batt_t >= self.cfg.batt_crit_c)
        )
        warn_thermal = (
            (isinstance(soc_t, float) and soc_t >= self.cfg.soc_warn_c)
            or (isinstance(batt_t, float) and batt_t >= self.cfg.batt_warn_c)
        )
        if crit_thermal:
            self.trigger_clean_shutdown(
                f"Critical thermal limit exceeded (SoC={soc_t}C, Battery={batt_t}C). Cleanly powering off."
            )
        elif warn_thermal:
            self.set_cpu_governor("powersave")
            if not self.thermal_warned:
                self.thermal_warned = True
                self.send_alert(
                    "warning",
                    "High Temperature Warning",
                    f"Throttling CPU to powersave (SoC={soc_t}C, Battery={batt_t}C).",
                )
        elif self.thermal_warned and not self.in_outage:
            self.thermal_warned = False
            self.set_cpu_governor("schedutil")

        data["on_ups_battery"] = self.in_outage
        data["charge_mode"] = self.last_charge_mode
        data["shutdown_triggered"] = self.shutdown_triggered

        tmp = self.state_file.with_suffix(".tmp")
        tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        tmp.replace(self.state_file)
        return data


def main() -> int:
    parser = argparse.ArgumentParser(description="Lavender 24/7 Battery Anti-Swelling & UPS Guard")
    parser.add_argument("--config", default="/etc/lavender/ups.conf")
    parser.add_argument("--psy-root", default="/sys/class/power_supply")
    parser.add_argument("--thermal-root", default="/sys/class/thermal")
    parser.add_argument("--run-dir", default="/run/lavender")
    parser.add_argument("--once", action="store_true", help="Run a single poll cycle and print JSON state")
    parser.add_argument("--dry-run", action="store_true", help="Disable destructive actions (poweroff/docker stop)")
    args = parser.parse_args()

    guard = UpsGuard(
        conf_path=args.config,
        psy_root=args.psy_root,
        thermal_root=args.thermal_root,
        run_dir=args.run_dir,
    )
    if args.dry_run:
        guard.cfg.dry_run = True

    guard.discover_hardware()

    if args.once:
        state = guard.step()
        print(json.dumps(state, indent=2))
        return 0

    running = True

    def handle_sig(_signum: int, _frame: object) -> None:
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, handle_sig)
    signal.signal(signal.SIGINT, handle_sig)

    while running:
        guard.step()
        time.sleep(guard.cfg.poll_interval)
    return 0


if __name__ == "__main__":
    sys.exit(main())

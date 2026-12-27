#!/usr/bin/env python3
"""Unit tests for lavender-ups-guard state machine and lavender-doctor secret redaction."""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
UPS_SCRIPT = ROOT_DIR / "overlay" / "usr" / "lib" / "lavender" / "ups-guard.py"
DOCTOR_BIN = ROOT_DIR / "overlay" / "usr" / "bin" / "lavender-doctor"

spec = importlib.util.spec_from_file_location("ups_guard", UPS_SCRIPT)
ups_mod = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(ups_mod)


def make_mock_hw(tmp: Path, cap: int, online: int, soc_mc: int = 42000, batt_dt: int = 310, knob: str = "charge_behaviour"):
    psy = tmp / "psy"
    therm = tmp / "thermal"
    run = tmp / "run"
    batt = psy / "pm660_fg"
    chg = psy / "pm660_charger"
    tz0 = therm / "thermal_zone0"
    for d in (batt, chg, tz0, run):
        d.mkdir(parents=True, exist_ok=True)
    (batt / "type").write_text("Battery\n")
    (batt / "capacity").write_text(f"{cap}\n")
    (batt / "status").write_text("Charging\n" if online else "Discharging\n")
    (batt / "temp").write_text(f"{batt_dt}\n")
    (chg / "type").write_text("USB\n")
    (chg / "online").write_text(f"{online}\n")
    if knob:
        (chg / knob).write_text("auto\n" if knob == "charge_behaviour" else "0\n")
    (tz0 / "temp").write_text(f"{soc_mc}\n")
    return psy, therm, run, batt, chg, tz0


def test_charge_hysteresis_and_ups_failover() -> None:
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td)
        psy, therm, run, batt, chg, tz0 = make_mock_hw(tmp, cap=80, online=1)
        conf = tmp / "ups.conf"
        conf.write_text("MIN_PCT=45\nMAX_PCT=60\nCRITICAL_PCT=15\nDRY_RUN=1\n")

        g = ups_mod.UpsGuard(
            conf_path=str(conf),
            psy_root=str(psy),
            thermal_root=str(therm),
            run_dir=str(run),
            alert_bin="/bin/true",
        )
        g.discover_hardware()
        assert g.ctrl_knob is not None and g.ctrl_knob[0] == "charge_behaviour"

        # 1. Plugged in at 80% (> 60 + 3) -> force-discharge
        st = g.step()
        assert st["charge_mode"] == "force-discharge", st
        assert (chg / "charge_behaviour").read_text().strip() == "force-discharge"

        # 2. Drains down to 58% -> switches to inhibit-charge (AC passthrough!)
        (batt / "capacity").write_text("58\n")
        st = g.step()
        assert st["charge_mode"] == "inhibit-charge", st
        assert (chg / "charge_behaviour").read_text().strip() == "inhibit-charge"

        # 3. Drops to 44% on AC -> re-enables charging (auto)
        (batt / "capacity").write_text("44\n")
        st = g.step()
        assert st["charge_mode"] == "auto", st
        assert (chg / "charge_behaviour").read_text().strip() == "auto"

        # 4. Charges back to 60% -> inhibits charging again
        (batt / "capacity").write_text("60\n")
        st = g.step()
        assert st["charge_mode"] == "inhibit-charge", st

        # 5. Wall power outage -> on_ups_battery=True + /run/lavender/on-battery created
        (chg / "online").write_text("0\n")
        (batt / "status").write_text("Discharging\n")
        (batt / "capacity").write_text("50\n")
        st = g.step()
        assert st["on_ups_battery"] is True
        assert (run / "on-battery").is_file()
        assert st["shutdown_triggered"] is False

        # 6. Battery hits critical 15% -> clean shutdown triggered
        (batt / "capacity").write_text("15\n")
        st = g.step()
        assert st["shutdown_triggered"] is True

        # 7. State file written as valid JSON
        saved = json.loads((run / "ups-state.json").read_text())
        assert saved["capacity_pct"] == 15
        assert saved["control_knob"] == "charge_behaviour"


def test_thermal_critical_shutdown() -> None:
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td)
        psy, therm, run, _batt, _chg, tz0 = make_mock_hw(tmp, cap=55, online=1, soc_mc=85000)
        conf = tmp / "ups.conf"
        conf.write_text("SOC_WARN_C=65\nSOC_CRIT_C=82\nDRY_RUN=1\n")
        g = ups_mod.UpsGuard(
            conf_path=str(conf),
            psy_root=str(psy),
            thermal_root=str(therm),
            run_dir=str(run),
            alert_bin="/bin/true",
        )
        g.discover_hardware()
        st = g.step()
        assert st["shutdown_triggered"] is True, f"Expected thermal shutdown at 85C: {st}"


def test_doctor_secret_redaction() -> None:
    sample = "\n".join([
        'TELEGRAM_BOT_TOKEN="123456:ABC-SUPER-SECRET"',
        'TELEGRAM_CHAT_ID="99887766"',
        'NTFY_TOKEN="tk_secret_ntfy_value"',
        'psk=MySuperSecretWifiPassword',
        'tailscale up --authkey=tskey-auth-k1234567890ABCDEF',
        'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.secret',
    ])
    cmd = f'source <(sed -n "/^sanitize_stream()/,/^}}/p" "{DOCTOR_BIN}"); sanitize_stream'
    res = subprocess.run(["bash", "-c", cmd], input=sample, text=True, capture_output=True, check=True)
    out = res.stdout
    for leaked in ("ABC-SUPER-SECRET", "99887766", "tk_secret_ntfy_value", "MySuperSecretWifiPassword", "tskey-auth-k1234567890ABCDEF", "eyJhbGciOiJIUzI1NiJ9.secret"):
        assert leaked not in out, f"Secret leaked in sanitized report: {leaked}\n{out}"


if __name__ == "__main__":
    test_charge_hysteresis_and_ups_failover()
    test_thermal_critical_shutdown()
    test_doctor_secret_redaction()
    print("  [PASS] UPS guard hysteresis/UPS/thermal state machine & doctor redaction verified.")

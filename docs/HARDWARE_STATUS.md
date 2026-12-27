# Hardware & Feature Status Matrix — Xiaomi Redmi Note 7 (`xiaomi-lavender`)

Kernel: `sdm660-mainline/linux` (`sdm660-7.3.y`, commit `7a8151b7c7`)  
OS: Debian 13 (Trixie) `aarch64` Headless Home Server

| Subsystem | Status | Implementation Notes |
|---|---|---|
| CPU (8-core Kryo 260) | Works | Dynamic governor (`schedutil` on AC, `powersave` on UPS/thermal warn) |
| Internal eMMC (`c0c4000.sdhci`) | Works | `LABEL=LAVENDER_SRV`, `noatime,commit=60`, auto-expands 32/64/128 GB |
| MicroSD (`mmcblk1p1`) | Works | Auto-mounted at `/mnt/sd` via fstab + udev hotplug |
| RAM (3 / 4 / 6 GB) | Works | Auto-tuned `zstd` ZRAM (`100% / 75% / 50%`) + stack `mem_limit` |
| WCN3990 Wi-Fi (2.4 & 5 GHz) | Works | PR #188 TxBF fix + `ath10k-fwencoder` bits 23–25 + watchdog |
| USB-C Peripheral Gadget SSH | Works | Always-on ConfigFS RNDIS+ECM (`172.16.42.1`) before Docker |
| PM660/PM660L Battery & Charger | Works | `qcom_smbx` `charge_behaviour=inhibit-charge` (45–60% AC passthrough) |
| Thermal Sensors (`thermal_zone*`) | Works | Continuous SoC & battery temp guard with auto-throttle & shutdown |
| Display Panel (Tianma / Shenchao / BOE) | Works | All 3 DTBs built & auto-detected; 60s auto-off + Power-key status TUI |
| Power Button (`pon_pwrkey`) | Works | `evdev` wake trigger for `lavender-status-tui` |
| Crash Logging (`ramoops@a0000000`) | Works | 4 MiB pstore console/dmesg preserved across warm reboots |
| USB Host / OTG | Not Supported | Broken upstream on `sdm660` mainline; use Wi-Fi + MicroSD + USB-C SSH |
| Cellular Modem / Camera / GPS | Not Needed | Dedicated headless Wi-Fi home server |

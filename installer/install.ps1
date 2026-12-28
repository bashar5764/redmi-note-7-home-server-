<#
.SYNOPSIS
  Zero-Knowledge Guided Windows Installer for Xiaomi Redmi Note 7 (xiaomi-lavender) Home Server OS.
  Supports BOTH editions:
    [1] Dual-Boot MicroSD Edition (Keeps Android 100% Untouched! Power=Android, Vol-Up+Power=Linux)
    [2] Dedicated 24/7 Internal eMMC Edition (Wipes Android userdata for full internal storage)
    [3] Restore TWRP / Uninstall Dual-Boot (Flashes backed-up TWRP recovery.img via fastboot)
#>
param(
  [string]$Mode = "",
  [string]$ReleaseDir = "",
  [string]$Panel = ""
)

$ErrorActionPreference = "Stop"

Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "  Xiaomi Redmi Note 7 (xiaomi-lavender) 24/7 Home Server Installer" -ForegroundColor Cyan
Write-Host "======================================================================" -ForegroundColor Cyan

foreach ($tool in @("adb", "fastboot")) {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] '$tool' not found in PATH. Install Android Platform-Tools first:" -ForegroundColor Red
    Write-Host "        winget install Google.PlatformTools" -ForegroundColor Yellow
    exit 1
  }
}

if (-not $Mode) {
  Write-Host "`nChoose installation mode:" -ForegroundColor White
  Write-Host "  [1] Dual-Boot MicroSD Edition (RECOMMENDED FOR BEGINNERS — Keeps Android untouched!)" -ForegroundColor Green
  Write-Host "  [2] Dedicated 24/7 Internal eMMC Edition (Wipes Android userdata for full eMMC storage)" -ForegroundColor Yellow
  Write-Host "  [3] Restore TWRP / Uninstall Dual-Boot (Flash original TWRP recovery.img back)" -ForegroundColor Cyan
  $choice = Read-Host "`nEnter 1, 2, or 3 [1]"
  if (-not $choice) { $choice = "1" }
  switch ($choice.Trim()) {
    "1" { $Mode = "dualboot-sd" }
    "2" { $Mode = "emmc" }
    "3" { $Mode = "restore-twrp" }
    default { throw "Invalid choice '$choice'. Please enter 1, 2, or 3." }
  }
}

if ($Mode -eq "restore-twrp") {
  Write-Host "`n=== Restore TWRP / Uninstall Dual-Boot ===" -ForegroundColor Cyan
  $recImg = Read-Host "Drag & drop (or type full path to) your TWRP recovery.img"
  $recImg = $recImg.Trim('"').Trim()
  if (-not (Test-Path $recImg)) { throw "File not found: $recImg" }

  $dtboImg = Read-Host "Optional: path to backed-up dtbo.img (leave empty to skip)"
  $dtboImg = $dtboImg.Trim('"').Trim()

  Write-Host "`nPut phone into FASTBOOT mode (Hold Power + Volume Down) and press Enter..."
  Read-Host | Out-Null

  $product = (& fastboot getvar product 2>&1) -join "`n"
  if ($product -notmatch "lavender") { throw "Connected fastboot device is not 'lavender'! Output: $product" }

  Write-Host "Flashing original recovery image..." -ForegroundColor Green
  & fastboot flash recovery $recImg
  if ($dtboImg -and (Test-Path $dtboImg)) {
    Write-Host "Restoring original dtbo image..." -ForegroundColor Green
    & fastboot flash dtbo $dtboImg
  }
  Write-Host "`nDone! Hold Volume Up + Power while rebooting to enter TWRP, or run 'fastboot reboot' for Android." -ForegroundColor Cyan
  exit 0
}

if (-not $ReleaseDir) {
  if ($Mode -eq "dualboot-sd") {
    $ReleaseDir = Join-Path $PSScriptRoot "..\out\release-dualboot-sd"
  } else {
    $ReleaseDir = Join-Path $PSScriptRoot "..\out\release"
  }
}

if (-not $Panel) {
  Write-Host "`nStep 1: Detecting display panel via ADB (connect phone in TWRP/OrangeFox or Android USB Debug)..." -ForegroundColor Green
  $cmdOut = (& adb shell "grep -o 'mdss_mdp[^ ]*' /proc/cmdline" 2>$null) -join " "
  if ($cmdOut -match "tianma") { $Panel = "tianma" }
  elseif ($cmdOut -match "shenchao") { $Panel = "shenchao" }
  elseif ($cmdOut -match "boe|td4320") { $Panel = "boe" }
  else {
    Write-Host "Could not auto-detect panel via ADB." -ForegroundColor Yellow
    $Panel = Read-Host "Enter panel variant manually (tianma / shenchao / boe)"
  }
}

$Panel = $Panel.ToLower().Trim()
if ($Panel -notin @("tianma", "shenchao", "boe")) {
  throw "Invalid panel '$Panel'. Must be tianma, shenchao, or boe."
}
Write-Host "Using panel variant: $Panel" -ForegroundColor Green

$VbmetaImg = Join-Path $ReleaseDir "vbmeta.img"
if ($Mode -eq "dualboot-sd") {
  $BootImg = Join-Path $ReleaseDir "boot-sd-$Panel.img"
  foreach ($req in @($BootImg, $VbmetaImg)) {
    if (-not (Test-Path $req)) {
      throw "Missing required Dual-Boot file: $req (download v1.1.0-dualboot-sd assets into out\release-dualboot-sd\)"
    }
  }
  Write-Host "`n=== Dual-Boot MicroSD Edition ===" -ForegroundColor Green
  Write-Host "  - Android boot & internal userdata will NOT be touched!" -ForegroundColor Cyan
  Write-Host "  - Linux kernel will be flashed to the 'recovery' slot." -ForegroundColor Cyan
  Write-Host "  - Make sure you already flashed 'debian-lavender-dualboot-sd-sdcard.img.xz' onto your MicroSD card with BalenaEtcher or Rufus!" -ForegroundColor Yellow
  $confirm = Read-Host "Type YES to flash the Dual-Boot recovery slot via fastboot"
  if ($confirm -ne "YES") { Write-Host "Cancelled."; exit 0 }

  Write-Host "`nPut phone into FASTBOOT mode (Hold Power + Volume Down) and press Enter..."
  Read-Host | Out-Null

  $product = (& fastboot getvar product 2>&1) -join "`n"
  if ($product -notmatch "lavender") { throw "Connected fastboot device is not 'lavender'! Output: $product" }

  Write-Host "Flashing vbmeta (AVB disabled)..." -ForegroundColor Green
  & fastboot --disable-verity --disable-verification flash vbmeta $VbmetaImg
  Write-Host "Erasing dtbo (required for mainline Linux; LineageOS/crDroid keep working)..." -ForegroundColor Green
  & fastboot erase dtbo
  Write-Host "Flashing boot-sd-$Panel.img to RECOVERY slot..." -ForegroundColor Green
  & fastboot flash recovery $BootImg

  Write-Host "`nDual-Boot Setup Complete!" -ForegroundColor Cyan
  Write-Host "  1. Insert your flashed MicroSD card into the Redmi Note 7." -ForegroundColor White
  Write-Host "  2. Hold VOLUME UP + POWER to boot Debian Home Server (release Power at splash)." -ForegroundColor Green
  Write-Host "  3. Normal POWER button alone boots your Android ROM untouched!" -ForegroundColor White
  Write-Host "  4. Connect USB-C and run: ssh admin@172.16.42.1  (password: lavender) -> sudo lavender-setup" -ForegroundColor Yellow
  exit 0
}

# Dedicated 24/7 Internal eMMC mode
$BootImg   = Join-Path $ReleaseDir "boot-$Panel.img"
$RootfsRaw = Join-Path $ReleaseDir "..\debian-lavender-server.img"
if (-not (Test-Path $RootfsRaw)) {
  $RootfsRaw = Join-Path $ReleaseDir "debian-lavender-server.img"
}

foreach ($req in @($BootImg, $VbmetaImg)) {
  if (-not (Test-Path $req)) {
    throw "Missing required image: $req (download v1.1.0-emmc assets into out\release\)"
  }
}

Write-Host "`nWARNING: Dedicated eMMC mode will ERASE Android userdata on your Redmi Note 7." -ForegroundColor Yellow
Write-Host "Qualcomm modem/bluetooth/dsp/persist partitions will NOT be modified." -ForegroundColor Cyan
$confirm = Read-Host "Type YES to continue flashing via fastboot"
if ($confirm -ne "YES") { Write-Host "Cancelled."; exit 0 }

Write-Host "`nPut phone into FASTBOOT mode (Power + Volume Down) and press Enter..."
Read-Host | Out-Null

$product = (& fastboot getvar product 2>&1) -join "`n"
if ($product -notmatch "lavender") { throw "Connected fastboot device is not 'lavender'! Output: $product" }

Write-Host "Flashing vbmeta (AVB disabled)..." -ForegroundColor Green
& fastboot --disable-verity --disable-verification flash vbmeta $VbmetaImg
Write-Host "Erasing dtbo..." -ForegroundColor Green
& fastboot erase dtbo
Write-Host "Flashing boot-$Panel.img..." -ForegroundColor Green
& fastboot flash boot $BootImg

if (Test-Path $RootfsRaw) {
  Write-Host "Flashing Debian Home Server rootfs to userdata..." -ForegroundColor Green
  & fastboot flash userdata $RootfsRaw
} else {
  Write-Host "[NOTE] Uncompressed debian-lavender-server.img not found; flash debian-lavender-full-recovery-installer.zip in TWRP or decompress .img.xz first." -ForegroundColor Yellow
}

Write-Host "Rebooting into Lavender Home Server OS..." -ForegroundColor Green
& fastboot reboot

Write-Host "`nDone! Wait ~45 seconds, keep USB-C plugged in, and run:" -ForegroundColor Cyan
Write-Host "  ssh admin@172.16.42.1   (default password: lavender)" -ForegroundColor White
Write-Host "  sudo lavender-setup" -ForegroundColor White

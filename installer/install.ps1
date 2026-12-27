<#
.SYNOPSIS
  Zero-Knowledge Guided Windows Installer for Xiaomi Redmi Note 7 (xiaomi-lavender) Home Server OS.
#>
param(
  [string]$ReleaseDir = (Join-Path $PSScriptRoot "..\out\release"),
  [string]$Panel = ""
)

$ErrorActionPreference = "Stop"

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Redmi Note 7 (lavender) 24/7 Linux Home Server Installer" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

foreach ($tool in @("adb", "fastboot")) {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
    Write-Host "[ERROR] '$tool' not found in PATH. Install Android Platform-Tools first:" -ForegroundColor Red
    Write-Host "        winget install Google.PlatformTools" -ForegroundColor Yellow
    exit 1
  }
}

if (-not $Panel) {
  Write-Host "`nStep 1: Detecting display panel via ADB (boot phone into TWRP/OrangeFox)..." -ForegroundColor Green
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

$BootImg   = Join-Path $ReleaseDir "boot-$Panel.img"
$VbmetaImg = Join-Path $ReleaseDir "vbmeta.img"
$RootfsRaw = Join-Path $ReleaseDir "..\debian-lavender-server.img"
if (-not (Test-Path $RootfsRaw)) {
  $RootfsRaw = Join-Path $ReleaseDir "debian-lavender-server.img"
}

foreach ($req in @($BootImg, $VbmetaImg)) {
  if (-not (Test-Path $req)) {
    throw "Missing required image: $req (download release artifacts into out\release\)"
  }
}

Write-Host "`nWARNING: Flashing will ERASE Android userdata on your Redmi Note 7." -ForegroundColor Yellow
Write-Host "Qualcomm modem/bluetooth/dsp/persist partitions will NOT be modified." -ForegroundColor Cyan
$confirm = Read-Host "Type YES to continue flashing via fastboot"
if ($confirm -ne "YES") {
  Write-Host "Cancelled."
  exit 0
}

Write-Host "`nPut phone into FASTBOOT mode (Power + Volume Down) and press Enter..."
Read-Host | Out-Null

Write-Host "Verifying fastboot device == lavender..." -ForegroundColor Green
$product = (& fastboot getvar product 2>&1) -join "`n"
if ($product -notmatch "lavender") {
  throw "Connected fastboot device is not 'lavender'! Output: $product"
}

Write-Host "Flashing vbmeta (AVB disabled)..." -ForegroundColor Green
& fastboot --disable-verity --disable-verification flash vbmeta $VbmetaImg

Write-Host "Erasing dtbo (prevents Qualcomm ABL overlay mismatch)..." -ForegroundColor Green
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

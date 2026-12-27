@echo off
setlocal
title Xiaomi Redmi Note 7 (lavender) — 24/7 Linux Home Server Installer
echo ======================================================================
echo   Xiaomi Redmi Note 7 (xiaomi-lavender) Headless Home Server OS
echo   Guided Windows Installer
echo ======================================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0installer\install.ps1" %*
echo.
pause

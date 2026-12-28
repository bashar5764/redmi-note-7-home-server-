#!/usr/bin/env python3
"""Validates AOSP v0 boot.img geometry and AVB-disabled vbmeta.img for xiaomi-lavender."""

import argparse
import os
import struct
import sys

EXPECTED_MAGIC = b"ANDROID!"
EXPECTED_BASE = 0x00000000
EXPECTED_KERNEL_ADDR = EXPECTED_BASE + 0x00008000
EXPECTED_RAMDISK_ADDR = EXPECTED_BASE + 0x01000000
EXPECTED_SECOND_ADDR = EXPECTED_BASE + 0x00F00000
EXPECTED_TAGS_ADDR = EXPECTED_BASE + 0x00000100
EXPECTED_PAGESIZE = 4096
MAX_BOOT_BYTES = 64 * 1024 * 1024
FDT_MAGIC = b"\xd0\x0d\xfe\xed"


def check_bootimg(path: str, expected_label: str = "LAVENDER_SRV") -> None:
    size = os.path.getsize(path)
    assert size <= MAX_BOOT_BYTES, f"{path}: exceeds 64 MiB limit ({size} > {MAX_BOOT_BYTES})"
    assert size % EXPECTED_PAGESIZE == 0, f"{path}: size {size} not aligned to {EXPECTED_PAGESIZE}"

    with open(path, "rb") as f:
        hdr = f.read(1632)
        f.seek(EXPECTED_PAGESIZE)
        kernel_blob = f.read()

    (
        magic,
        kernel_size,
        kernel_addr,
        ramdisk_size,
        ramdisk_addr,
        second_size,
        second_addr,
        tags_addr,
        page_size,
        header_version,
        _os_version,
        board_raw,
        cmdline_raw,
        _digest,
        _extra_cmdline,
    ) = struct.unpack("<8s10I16s512s32s1024s", hdr)

    assert magic == EXPECTED_MAGIC, f"{path}: bad magic {magic!r}"
    assert header_version == 0, f"{path}: expected header_version=0, got {header_version}"
    assert page_size == EXPECTED_PAGESIZE, f"{path}: expected pagesize=4096, got {page_size}"
    assert kernel_addr == EXPECTED_KERNEL_ADDR, f"{path}: bad kernel_addr {hex(kernel_addr)}"
    assert ramdisk_addr == EXPECTED_RAMDISK_ADDR, f"{path}: bad ramdisk_addr {hex(ramdisk_addr)}"
    assert second_addr == EXPECTED_SECOND_ADDR, f"{path}: bad second_addr {hex(second_addr)}"
    assert tags_addr == EXPECTED_TAGS_ADDR, f"{path}: bad tags_addr {hex(tags_addr)}"
    assert kernel_size > 0, f"{path}: empty kernel"
    assert ramdisk_size > 0, f"{path}: empty ramdisk"

    cmdline = cmdline_raw.split(b"\x00", 1)[0].decode("ascii")
    expected_root = f"root=LABEL={expected_label}"
    assert expected_root in cmdline, f"{path}: missing {expected_root} in cmdline: {cmdline}"
    assert "panic=10" in cmdline, f"{path}: missing panic=10 in cmdline: {cmdline}"

    # Verify gzipped kernel + appended FDT DTB magic inside kernel payload
    payload = kernel_blob[:kernel_size]
    assert payload.startswith(b"\x1f\x8b"), f"{path}: kernel payload does not start with gzip magic"
    assert FDT_MAGIC in payload, f"{path}: appended DTB FDT magic (0xd00dfeed) not found in kernel payload"

    board = board_raw.split(b"\x00", 1)[0].decode("ascii")
    print(f"  [PASS] {os.path.basename(path)}: v0 ok, board={board}, label={expected_label}, size={size} bytes, appended DTB verified")


def check_vbmeta(path: str) -> None:
    size = os.path.getsize(path)
    assert size == 65536, f"{path}: expected 65536 bytes, got {size}"
    with open(path, "rb") as f:
        hdr = f.read(256)
    fields = struct.unpack(">4sIIQQIQQQQQQQQQQQII48s80s", hdr)
    magic, maj, minor = fields[0], fields[1], fields[2]
    flags = fields[17]
    assert magic == b"AVB0", f"{path}: bad AVB magic {magic!r}"
    assert maj == 1 and minor == 0, f"{path}: unexpected AVB version {maj}.{minor}"
    assert flags == 3, f"{path}: expected flags=3 (verity+verification disabled), got {flags}"
    print(f"  [PASS] {os.path.basename(path)}: AVB0 1.0 ok, flags=3 (disabled), size={size} bytes")


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate xiaomi-lavender boot.img & vbmeta.img geometry")
    parser.add_argument("--vbmeta", required=True, help="Path to vbmeta.img")
    parser.add_argument("--expected-label", default="LAVENDER_SRV", help="Expected root=LABEL=... in cmdline")
    parser.add_argument("bootimgs", nargs="+", help="Paths to boot-*.img")
    args = parser.parse_args()

    check_vbmeta(args.vbmeta)
    for b in args.bootimgs:
        check_bootimg(b, args.expected_label)
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Self-contained AOSP Android Boot Image Header v0 packer for Xiaomi Redmi Note 7 (lavender).

Produces byte-exact AOSP header v0 boot images compatible with Qualcomm ABL on sdm660
without relying on Ubuntu's broken mkbootimg package.
"""

import argparse
import hashlib
import struct
import sys

BOOT_MAGIC = b"ANDROID!"
BOOT_NAME_SIZE = 16
BOOT_ARGS_SIZE = 512
BOOT_EXTRA_ARGS_SIZE = 1024


def parse_int(val: str) -> int:
    return int(val, 0)


def encode_os_version(version_str: str) -> int:
    if not version_str:
        return 0
    parts = [int(p) for p in version_str.split(".")]
    while len(parts) < 3:
        parts.append(0)
    a, b, c = parts[0], parts[1], parts[2]
    if not (0 <= a < 128 and 0 <= b < 128 and 0 <= c < 128):
        raise ValueError(f"Invalid os_version: {version_str}")
    return (a << 14) | (b << 7) | c


def encode_os_patch_level(patch_str: str) -> int:
    if not patch_str:
        return 0
    parts = patch_str.split("-")
    if len(parts) < 2:
        raise ValueError(f"Invalid os_patch_level (expected YYYY-MM): {patch_str}")
    year = int(parts[0]) - 2000
    month = int(parts[1])
    if not (0 <= year < 128 and 1 <= month <= 12):
        raise ValueError(f"Invalid os_patch_level: {patch_str}")
    return (year << 4) | month


def pad_to_page(data: bytes, page_size: int) -> bytes:
    rem = len(data) % page_size
    return data if rem == 0 else data + (b"\x00" * (page_size - rem))


def main() -> int:
    parser = argparse.ArgumentParser(description="Pack an AOSP header v0 Android boot image")
    parser.add_argument("--kernel", required=True)
    parser.add_argument("--ramdisk", required=True)
    parser.add_argument("--second", default=None)
    parser.add_argument("--base", type=parse_int, default=0x00000000)
    parser.add_argument("--kernel_offset", type=parse_int, default=0x00008000)
    parser.add_argument("--ramdisk_offset", type=parse_int, default=0x01000000)
    parser.add_argument("--second_offset", type=parse_int, default=0x00F00000)
    parser.add_argument("--tags_offset", type=parse_int, default=0x00000100)
    parser.add_argument("--pagesize", type=parse_int, default=4096)
    parser.add_argument("--cmdline", default="")
    parser.add_argument("--board", default="")
    parser.add_argument("--os_version", default="")
    parser.add_argument("--os_patch_level", default="")
    parser.add_argument("-o", "--output", required=True)
    args = parser.parse_args()

    with open(args.kernel, "rb") as f:
        kernel = f.read()
    with open(args.ramdisk, "rb") as f:
        ramdisk = f.read()
    second = b""
    if args.second:
        with open(args.second, "rb") as f:
            second = f.read()

    kernel_addr = args.base + args.kernel_offset
    ramdisk_addr = args.base + args.ramdisk_offset
    second_addr = args.base + args.second_offset
    tags_addr = args.base + args.tags_offset

    os_val = 0
    if args.os_version or args.os_patch_level:
        os_val = (encode_os_version(args.os_version) << 11) | encode_os_patch_level(
            args.os_patch_level
        )

    board_bytes = args.board.encode("ascii")
    if len(board_bytes) >= BOOT_NAME_SIZE:
        raise ValueError("Board name exceeds 15 bytes")
    board_field = board_bytes.ljust(BOOT_NAME_SIZE, b"\x00")

    cmdline_bytes = args.cmdline.encode("ascii")
    if len(cmdline_bytes) >= BOOT_ARGS_SIZE + BOOT_EXTRA_ARGS_SIZE:
        raise ValueError("Kernel cmdline exceeds maximum AOSP v0 length")
    cmdline_main = cmdline_bytes[: BOOT_ARGS_SIZE - 1].ljust(BOOT_ARGS_SIZE, b"\x00")
    cmdline_extra = cmdline_bytes[BOOT_ARGS_SIZE - 1 :].ljust(BOOT_EXTRA_ARGS_SIZE, b"\x00")

    sha = hashlib.sha1()
    sha.update(kernel)
    sha.update(struct.pack("<I", len(kernel)))
    sha.update(ramdisk)
    sha.update(struct.pack("<I", len(ramdisk)))
    sha.update(second)
    sha.update(struct.pack("<I", len(second)))
    digest = sha.digest().ljust(32, b"\x00")

    header = struct.pack(
        "<8s10I16s512s32s1024s",
        BOOT_MAGIC,
        len(kernel),
        kernel_addr,
        len(ramdisk),
        ramdisk_addr,
        len(second),
        second_addr,
        tags_addr,
        args.pagesize,
        0,  # header_version = 0 (appended DTB)
        os_val,
        board_field,
        cmdline_main,
        digest,
        cmdline_extra,
    )

    out_bytes = (
        pad_to_page(header, args.pagesize)
        + pad_to_page(kernel, args.pagesize)
        + pad_to_page(ramdisk, args.pagesize)
        + (pad_to_page(second, args.pagesize) if second else b"")
    )

    with open(args.output, "wb") as f:
        f.write(out_bytes)
    return 0


if __name__ == "__main__":
    sys.exit(main())

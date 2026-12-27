#!/usr/bin/env python3
"""Self-contained Android Verified Boot (AVB 1.0) disabled-verification vbmeta.img generator.

Generates a valid 64 KiB AVB 1.0 vbmeta image with flags = 3
(AVB_VBMETA_IMAGE_FLAGS_HASHTREE_DISABLED | AVB_VBMETA_IMAGE_FLAGS_VERIFICATION_DISABLED),
matching `avbtool make_vbmeta_image --flags 3` for Xiaomi Redmi Note 7 (xiaomi-lavender).
"""

import argparse
import struct
import sys

AVB_MAGIC = b"AVB0"
AVB_HEADER_SIZE = 256
VBMETA_PARTITION_SIZE = 65536
FLAGS_VERIFICATION_AND_HASHTREE_DISABLED = 3


def build_vbmeta(flags: int = FLAGS_VERIFICATION_AND_HASHTREE_DISABLED, pad_size: int = VBMETA_PARTITION_SIZE) -> bytes:
    release_string = b"lavender-home-server avb-disabled".ljust(48, b"\x00")[:48]
    # AvbVBMetaImageHeader (big-endian, 256 bytes total):
    #   4s   magic ("AVB0")
    #   I    required_libavb_version_major (1)
    #   I    required_libavb_version_minor (0)
    #   Q    authentication_data_block_size (0)
    #   Q    auxiliary_data_block_size (0)
    #   I    algorithm_type (0 = NONE)
    #   Q    hash_offset (0)
    #   Q    hash_size (0)
    #   Q    signature_offset (0)
    #   Q    signature_size (0)
    #   Q    public_key_offset (0)
    #   Q    public_key_size (0)
    #   Q    public_key_metadata_offset (0)
    #   Q    public_key_metadata_size (0)
    #   Q    descriptors_offset (0)
    #   Q    descriptors_size (0)
    #   Q    rollback_index (0)
    #   I    flags (3 = HASHTREE_DISABLED | VERIFICATION_DISABLED)
    #   I    rollback_index_location (0)
    #   48s  release_string
    #   80s  reserved (zeroed)
    header = struct.pack(
        ">4sIIQQIQQQQQQQQQQQII48s80s",
        AVB_MAGIC,
        1,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        flags,
        0,
        release_string,
        b"\x00" * 80,
    )
    assert len(header) == AVB_HEADER_SIZE, f"Unexpected AVB header size: {len(header)}"
    if pad_size < len(header):
        raise ValueError("pad_size must be >= 256")
    return header.ljust(pad_size, b"\x00")


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate AVB-disabled vbmeta.img for xiaomi-lavender")
    parser.add_argument("-o", "--output", required=True, help="Output vbmeta.img path")
    parser.add_argument("--size", type=int, default=VBMETA_PARTITION_SIZE, help="Padded size in bytes (default: 65536)")
    args = parser.parse_args()

    data = build_vbmeta(pad_size=args.size)
    with open(args.output, "wb") as f:
        f.write(data)
    return 0


if __name__ == "__main__":
    sys.exit(main())

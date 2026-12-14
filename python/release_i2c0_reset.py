#!/usr/bin/env python3
"""
Releases I2C0 from reset (CRL_APB.RST_LPD_IOU2 bit 9). The boot firmware
holds it in reset and refuses Linux's power-domain request for it, so the
overlay borrows I2C1's power domain and this script does the reset release.
Must run before the overlay is applied, and again after every reboot.
"""
import mmap
import struct
import sys

CRL_APB_BASE = 0xFF5E0000
RST_LPD_IOU2 = 0x238
I2C0_RESET = 1 << 9


def main():
    with open("/dev/mem", "r+b") as f:
        m = mmap.mmap(f.fileno(), 0x1000, offset=CRL_APB_BASE)
        before = struct.unpack_from("<I", m, RST_LPD_IOU2)[0]
        struct.pack_into("<I", m, RST_LPD_IOU2, before & ~I2C0_RESET)
        after = struct.unpack_from("<I", m, RST_LPD_IOU2)[0]
        m.close()

    print(f"RST_LPD_IOU2 before: 0x{before:08x}")
    print(f"RST_LPD_IOU2 after:  0x{after:08x}")
    if after & I2C0_RESET:
        print("WARNING: I2C0 is still in reset", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

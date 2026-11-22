#!/usr/bin/env python3
"""
Fixes SPI1's MISO input routing on the KR260 at runtime.

Root cause (found via live register inspection, see project history):
the board's flashed FSBL/PMUFW boot image (fixed at provisioning time,
completely separate from the per-app XSA/bitstream swapped by
`xmutil loadapp`) muxes the PS's SPI1 MISO input from physical pin
MIO10 instead of from the EMIO net that actually connects to our custom
PL IP. MIO10 is unconnected/floating on this carrier, so the PS was
reading a frozen, TX-independent constant no matter what the PL did.

MIO6 (sclk), MIO9 (ss0), and MIO11 (mosi) are also pinned to SPI1 in
this same pinmux register block, but those are *outputs* -- PS output
signals fan out to both the MIO ball and the EMIO/PL net regardless of
which one is "selected", which is why CLK/MOSI/CS were always seen
correctly on the ILA even though MISO (an input, true single-source
mux) was not. Only MIO10 needs to be released; clearing all four
(tried once) produces a different-but-still-wrong value.

This only touches the pinmux function-select field (IOU_SLCR.MIO_PIN_10,
L3_SEL bits [7:5]) -- it does not touch reset or clock-enable bits, and
it's a plain write with no lock/unlock sequence required on this SoC
(confirmed against the ZU+ register database: MIO_PIN_x registers are
type="rw" with no write-protect bit).

NOTE: this register is set fresh by FSBL at every cold boot/power cycle
(it is NOT part of the per-app devicetree/bitstream flow), so this
script must be re-run after every reboot. It does *not* need to be
re-run after a plain `xmutil loadapp`/`unloadapp` cycle, since that
never touches PS-level pinmux state.
"""
import mmap
import struct
import sys

IOU_SLCR_BASE = 0xFF180000
MIO_PIN_10_OFFSET = 10 * 4  # SPI1 MISO function select


def main():
    with open("/dev/mem", "r+b") as f:
        m = mmap.mmap(f.fileno(), 0x1000, offset=IOU_SLCR_BASE)
        before = struct.unpack_from("<I", m, MIO_PIN_10_OFFSET)[0]
        struct.pack_into("<I", m, MIO_PIN_10_OFFSET, 0)
        after = struct.unpack_from("<I", m, MIO_PIN_10_OFFSET)[0]
        m.close()

    print(f"MIO_PIN_10 before: 0x{before:08x}")
    print(f"MIO_PIN_10 after:  0x{after:08x}")
    if after != 0:
        print("WARNING: write did not stick as expected", file=sys.stderr)
        sys.exit(1)
    print("SPI1 MISO released from MIO10 -- EMIO path is now live.")


if __name__ == "__main__":
    main()

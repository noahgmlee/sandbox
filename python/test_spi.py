#!/usr/bin/env python3
"""
Quick smoke test for the custom PL SPI slave (spi.sv), driven by the
Zynq UltraScale+ PS SPI1 controller (EMIO) acting as master.
Appears on Linux as /dev/spidev2.1 (bus numbering assigned by the kernel,
not the devicetree &spi1 label). Lives on CS1 (SS1) -- NOT CS0, which is
physically hardwired to the onboard TPM. Devicetree disables tpm@0 as
well (overlay/spi_test.dtsi) so there's no ambiguity about which device
is being addressed.

Talks directly to the spidev kernel ABI via ioctl (no 'spidev' pip package
needed -- avoids native-build headaches on boards without python3-dev/pip
wheel support).

Run on the KR260 board after loading the app:
    sudo xmutil loadapp spi_test
    python3 test_spi.py
"""
import fcntl
import os
import struct

DEV = "/dev/spidev2.1"  # CS1 (SS1) -- the only CS this project should ever use
SPI_SPEED_HZ = 10_000_000
BITS_PER_WORD = 8

# --- spidev ioctl ABI (linux/spi/spidev.h) ---
SPI_IOC_MAGIC = ord('k')


def _IOC(direction, io_type, nr, size):
    return (direction << 30) | (size << 16) | (io_type << 8) | nr


def _IOW(io_type, nr, size):
    return _IOC(1, io_type, nr, size)  # _IOC_WRITE = 1


# struct spi_ioc_transfer layout:
#   u64 tx_buf; u64 rx_buf; u32 len; u32 speed_hz;
#   u16 delay_usecs; u8 bits_per_word; u8 cs_change;
#   u8 tx_nbits; u8 rx_nbits; u8 word_delay_usecs; u8 pad;
_XFER_FMT = "=QQIIHBBBBBB"
_XFER_SIZE = struct.calcsize(_XFER_FMT)
SPI_IOC_MESSAGE_1 = _IOW(SPI_IOC_MAGIC, 0, _XFER_SIZE)
SPI_IOC_WR_MODE = _IOW(SPI_IOC_MAGIC, 1, 1)  # u8 mode (bits 0-1 = CPHA/CPOL)


def set_mode(fd, mode):
    """Explicitly force SPI mode (CPOL/CPHA) on the fd -- the Cadence SPI
    controller has ONE shared mode/config register for the whole bus, not
    per-chip-select, so if the TPM driver (still bound on CS0) configures
    it differently and the kernel's cached 'last mode' state causes our
    request to be silently skipped, transfers could run in the wrong mode
    without us knowing. Setting this explicitly before every transfer
    rules that out."""
    fcntl.ioctl(fd, SPI_IOC_WR_MODE, struct.pack("=B", mode))


def spi_xfer(fd, tx_bytes):
    tx_buf = bytearray(tx_bytes)
    rx_buf = bytearray(len(tx_bytes))
    tx_addr, _ = ctypes_addr(tx_buf)
    rx_addr, _ = ctypes_addr(rx_buf)

    xfer = struct.pack(
        _XFER_FMT,
        tx_addr,
        rx_addr,
        len(tx_bytes),
        SPI_SPEED_HZ,
        0,                # delay_usecs
        BITS_PER_WORD,
        0,                # cs_change
        0, 0,             # tx_nbits, rx_nbits
        0,                # word_delay_usecs
        0,                # pad
    )
    fcntl.ioctl(fd, SPI_IOC_MESSAGE_1, xfer)
    return bytes(rx_buf)


def ctypes_addr(buf):
    import ctypes
    c_buf = (ctypes.c_ubyte * len(buf)).from_buffer(buf)
    return ctypes.addressof(c_buf), c_buf


def dump_spi1_regs(label):
    """Read the live Cadence SPI1 controller registers directly via
    /dev/mem, immediately around a transfer -- bypasses any timing
    ambiguity from a separate manual devmem2 invocation seconds later."""
    import mmap
    SPI1_BASE = 0xFF050000
    PAGE = 0x1000
    with open("/dev/mem", "r+b") as f:
        m = mmap.mmap(f.fileno(), PAGE, offset=SPI1_BASE)
        cr = struct.unpack_from("<I", m, 0x00)[0]
        isr = struct.unpack_from("<I", m, 0x04)[0]
        er = struct.unpack_from("<I", m, 0x14)[0]
        rxd = struct.unpack_from("<I", m, 0x20)[0]
        m.close()
    ssctrl = (cr & 0x3C00) >> 10
    print(f"[{label}] CR=0x{cr:08x} (SSCTRL field=0x{ssctrl:x}) ISR=0x{isr:08x} "
          f"ER=0x{er:08x} RXD=0x{rxd:08x}")


def main():
    fd = os.open(DEV, os.O_RDWR)
    try:
        tx = [0xDE, 0xAD]
        mode = 0  # CPOL=0, CPHA=0 -- clock idles low, data sampled on the rising (positive) edge
        set_mode(fd, mode)
        dump_spi1_regs("BEFORE")
        rx = spi_xfer(fd, tx)
        dump_spi1_regs("AFTER ")
        print(f"--- mode {mode} (CPOL={mode >> 1}, CPHA={mode & 1}) ---")
        print(f"TX: {[hex(b) for b in tx]}")
        print(f"RX: {[hex(b) for b in rx]}")
        print(f"RX (binary): {' '.join(f'{b:08b}' for b in rx)}")
    finally:
        os.close(fd)


if __name__ == "__main__":
    main()

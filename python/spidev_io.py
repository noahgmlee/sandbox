#!/usr/bin/env python3
"""
Minimal spidev kernel ABI wrapper used by all test scripts in this folder.

Talks directly to /dev/spidevB.C via ioctl (no 'spidev' pip package needed --
avoids native-build headaches on boards without python3-dev/pip wheel
support).

All scripts in this project target /dev/spidev2.1 == CS1 (SS1) on the PS
SPI1 controller (EMIO). CS0 (SS0) is physically hardwired to the onboard
TPM chip -- do NOT point any test at CS0 unless you specifically intend
to talk to the TPM. The devicetree overlay (overlay/spi_test.dtsi)
disables tpm@0 to avoid any ambiguity about which device is being
addressed.
"""
import ctypes
import fcntl
import os
import struct

DEV_CS1 = "/dev/spidev2.1"

SPI_IOC_MAGIC = ord('k')


def _IOC(direction, io_type, nr, size):
    return (direction << 30) | (size << 16) | (io_type << 8) | nr


def _IOW(io_type, nr, size):
    return _IOC(1, io_type, nr, size)  # _IOC_WRITE = 1


# struct spi_ioc_transfer layout (linux/spi/spidev.h):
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
    per-chip-select, so setting this explicitly before every transfer
    rules out any stale cached mode state."""
    fcntl.ioctl(fd, SPI_IOC_WR_MODE, struct.pack("=B", mode))


def _ctypes_addr(buf):
    c_buf = (ctypes.c_ubyte * len(buf)).from_buffer(buf)
    return ctypes.addressof(c_buf), c_buf


def spi_xfer(fd, tx_bytes, speed_hz=500_000, bits_per_word=8):
    tx_buf = bytearray(tx_bytes)
    rx_buf = bytearray(len(tx_bytes))
    tx_addr, _tx_keepalive = _ctypes_addr(tx_buf)
    rx_addr, _rx_keepalive = _ctypes_addr(rx_buf)

    xfer = struct.pack(
        _XFER_FMT,
        tx_addr,
        rx_addr,
        len(tx_bytes),
        speed_hz,
        0,                # delay_usecs
        bits_per_word,
        0,                # cs_change
        0, 0,             # tx_nbits, rx_nbits
        0,                # word_delay_usecs
        0,                # pad
    )
    fcntl.ioctl(fd, SPI_IOC_MESSAGE_1, xfer)
    return bytes(rx_buf)


def open_spi(dev=DEV_CS1, mode=0):
    """Open dev and force the given SPI mode (default mode 0: CPOL=0,
    CPHA=0 -- clock idles low, data sampled on the rising edge)."""
    fd = os.open(dev, os.O_RDWR)
    set_mode(fd, mode)
    return fd


def dump_spi1_regs(label):
    """Read the live Cadence SPI1 controller registers directly via
    /dev/mem, immediately around a transfer -- bypasses any timing
    ambiguity from a separate manual devmem2 invocation seconds later.
    Requires root."""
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

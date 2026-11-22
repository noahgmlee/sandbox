#!/usr/bin/env bash
set -euo pipefail

TOOL="${BRAM_TOOL:-/usr/local/bin/axi_bram_rw}"
BASE_OFFSET="${1:-0x100}"
BRAM_SIZE=0x4000

if [[ $EUID -ne 0 ]]; then
    echo "Run this script with sudo; it needs /dev/mem and spidev access." >&2
    exit 1
fi

if [[ ! $BASE_OFFSET =~ ^(0[xX])?[[:xdigit:]]+$ ]]; then
    echo "Base offset must be hexadecimal (for example 0x100)." >&2
    exit 2
fi

digits="${BASE_OFFSET#0x}"
digits="${digits#0X}"
base=$((16#$digits))
if (( base % 4 != 0 || base + 0x10 > BRAM_SIZE )); then
    echo "Base offset must be 4-byte aligned and leave 16 bytes within BRAM." >&2
    exit 2
fi

if [[ ! -x $TOOL ]]; then
    echo "BRAM tool is not executable: $TOOL" >&2
    exit 1
fi

hex_offset() {
    printf '0x%X' "$1"
}

read_value() {
    local output
    output=$("$TOOL" "$@")
    printf '%s\n' "$output" |
        sed -nE 's/.*= 0x([[:xdigit:]]+).*/\1/p' |
        tail -n 1
}

check_equal() {
    local label="$1"
    local expected="${2^^}"
    local actual="${3^^}"
    if [[ $actual != "$expected" ]]; then
        echo "FAIL: $label: expected 0x$expected, got 0x${actual:-<no output>}" >&2
        exit 1
    fi
    echo "PASS: $label = 0x$actual"
}

echo "Testing BRAM bytes at offsets $(hex_offset "$base") through $(hex_offset "$((base + 15))")."
echo "These 16 bytes will be overwritten."

# devmem write/read, then verify every byte through SPI (little-endian lanes).
"$TOOL" devmem write "$(hex_offset "$base")" 0x11223344
check_equal "devmem read32" 11223344 "$(read_value devmem read "$(hex_offset "$base")")"
check_equal "SPI read byte 0" 44 "$(read_value spi read "$(hex_offset "$base")")"
check_equal "SPI read byte 1" 33 "$(read_value spi read "$(hex_offset "$((base + 1))")")"
check_equal "SPI read byte 2" 22 "$(read_value spi read "$(hex_offset "$((base + 2))")")"
check_equal "SPI read byte 3" 11 "$(read_value spi read "$(hex_offset "$((base + 3))")")"

# devmem write, then SPI reads the second word.
"$TOOL" devmem write "$(hex_offset "$((base + 4))")" 0xA1B2C3D4
check_equal "SPI read byte 4" D4 "$(read_value spi read "$(hex_offset "$((base + 4))")")"
check_equal "SPI read byte 7" A1 "$(read_value spi read "$(hex_offset "$((base + 7))")")"

# SPI changes one byte in a word initialized/read through devmem.
"$TOOL" devmem write "$(hex_offset "$((base + 8))")" 0x10203040
"$TOOL" spi write "$(hex_offset "$((base + 10))")" 0xEE
check_equal "devmem read after SPI byte write" 10EE3040 \
    "$(read_value devmem read "$(hex_offset "$((base + 8))")")"
check_equal "SPI read after SPI byte write" EE \
    "$(read_value spi read "$(hex_offset "$((base + 10))")")"

# SPI writes all byte lanes; devmem reads the resulting 32-bit word.
"$TOOL" spi write "$(hex_offset "$((base + 12))")" 0x91
"$TOOL" spi write "$(hex_offset "$((base + 13))")" 0xA2
"$TOOL" spi write "$(hex_offset "$((base + 14))")" 0xB3
"$TOOL" spi write "$(hex_offset "$((base + 15))")" 0xC4
check_equal "devmem read after SPI word write" C4B3A291 \
    "$(read_value devmem read "$(hex_offset "$((base + 12))")")"
check_equal "SPI read after SPI word write, lane 0" 91 \
    "$(read_value spi read "$(hex_offset "$((base + 12))")")"
check_equal "SPI read after SPI word write, lane 3" C4 \
    "$(read_value spi read "$(hex_offset "$((base + 15))")")"

echo "All BRAM transport smoke tests passed."

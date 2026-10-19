#!/usr/bin/env bash
# Generates a System Device Tree (SDT) from the exported Vivado XSA.
# Run this after re-exporting hardware (File > Export > Export Hardware)
# whenever the block design changes.
set -euo pipefail

VIVADO_INSTALL="/opt/Xilinx/2026.1/Vivado"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVICETREE_DIR="$(dirname "$SCRIPT_DIR")"
SANDBOX_DIR="$(dirname "$DEVICETREE_DIR")"

XSA_FILE="${1:-$SANDBOX_DIR/fpga/io_fun.xsa}"
OUT_DIR="${2:-$DEVICETREE_DIR/sdt_out}"
BOARD_DTSI="${3:-zynqmp-sck-kr-g-reva.dtsi}"  # KR260 carrier, rev A03

source "$VIVADO_INSTALL/settings64.sh"

echo "Generating SDT from: $XSA_FILE"
echo "Output directory:    $OUT_DIR"
echo "Board DTSI:          $BOARD_DTSI"

sdtgen -xsa "$XSA_FILE" -dir "$OUT_DIR" -user_dts "$BOARD_DTSI"

echo "Done. Key outputs:"
echo "  $OUT_DIR/system-top.dts  (top-level SoC + memory + aliases)"
echo "  $OUT_DIR/pl.dtsi         (PL fabric clocks/reset)"
echo "  $OUT_DIR/pcw.dtsi        (PS peripheral config, incl. &spi0)"
echo "  $OUT_DIR/io_fun.bit      (bitstream)"

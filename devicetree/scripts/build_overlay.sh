#!/usr/bin/env bash
# Compiles a device tree overlay (.dtsi/.dts) into a loadable .dtbo
# using the device-tree-compiler (dtc). Install with:
#   sudo apt-get install -y device-tree-compiler
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVICETREE_DIR="$(dirname "$SCRIPT_DIR")"

SRC="${1:-$DEVICETREE_DIR/overlay/spi_test.dtsi}"
OUT="${2:-${SRC%.dtsi}.dtbo}"

echo "Compiling overlay: $SRC"
echo "Output:            $OUT"

dtc -@ -O dtb -o "$OUT" "$SRC"

echo "Done. Verifying fixups (unresolved label references):"
dtc -I dtb -O dts "$OUT" | grep -A 5 "__fixups__"

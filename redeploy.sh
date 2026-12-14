#!/usr/bin/env bash
# Rebuild the app bundle from fpga/io_fun.xsa and deploy it.
# Usage: ./redeploy.sh user@host
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "Usage: $0 <user@host>" >&2
    exit 1
fi

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"$DIR/devicetree/scripts/gen_sdt.sh"
"$DIR/devicetree/scripts/build_overlay.sh"
cp "$DIR/devicetree/sdt_out/io_fun.bit" "$DIR/devicetree/app/spi_test/spi_test.bit"
cp "$DIR/devicetree/overlay/spi_test.dtbo" "$DIR/devicetree/app/spi_test/spi_test.dtbo"
"$DIR/deploy.sh" "$1"

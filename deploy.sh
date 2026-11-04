#!/usr/bin/env bash
# Deploys the spi_test PL app bundle + python test/fix scripts to a KR260
# board and reloads the app. Takes the SSH target as an argument so no
# board hostname/IP is ever hardcoded into this repo.
#
# Usage:
#   ./deploy.sh user@host
#
# What it does:
#   1. Copies the app bundle (bitstream, devicetree overlay, shell.json)
#      from devicetree/app/spi_test/ to the board's /lib/firmware/xilinx/spi_test/
#   2. Copies python/*.py to the board (for ad-hoc testing over ssh)
#   3. unloadapp's any current app, installs the new bundle, loadapp's it
#   4. Re-applies the live SPI1 MISO MIO-mux fix (python/fix_spi1_miso_mux.py)
#      -- this is reset by FSBL on every cold boot, so it always needs to
#      run again after a power cycle. loadapp/unloadapp cycles alone do NOT
#      reset it, but running it here is harmless (idempotent) either way.
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "Usage: $0 <user@host>" >&2
    exit 1
fi

TARGET="$1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$SCRIPT_DIR/devicetree/app/spi_test"
PYTHON_DIR="$SCRIPT_DIR/python"
REMOTE_STAGING="/tmp/spi_test_deploy"
REMOTE_APP_DIR="/lib/firmware/xilinx/spi_test"
REMOTE_PYTHON_DIR="/tmp"

echo "==> Staging files to $TARGET:$REMOTE_STAGING"
ssh "$TARGET" "mkdir -p $REMOTE_STAGING"
scp "$APP_DIR/spi_test.bit" "$APP_DIR/spi_test.dtbo" "$APP_DIR/shell.json" \
    "$TARGET:$REMOTE_STAGING/"
scp "$PYTHON_DIR"/*.py "$TARGET:$REMOTE_PYTHON_DIR/"

echo "==> Installing app bundle and reloading"
# cdns-spi reads the SPI1 master's num-cs (chip-select count) from the
# devicetree only once, at driver probe time -- it does NOT re-read it when
# our spi_test overlay later widens num-cs (e.g. 1 -> 3 to allow cs1). So an
# overlay-only num-cs change silently has no effect on an already-bound
# master and spidev@1 registration fails with "cs1 >= max 1". Unbinding the
# driver before loadapp and rebinding it after forces a fresh probe that
# picks up the overlay's updated num-cs, so the new chip-select actually
# becomes available.
ssh "$TARGET" "
    set -e
    sudo sh -c 'echo ff050000.spi > /sys/bus/platform/drivers/cdns-spi/unbind' 2>&1 || true
    sudo xmutil unloadapp 2>&1 || true
    sudo mkdir -p $REMOTE_APP_DIR
    sudo cp $REMOTE_STAGING/spi_test.bit $REMOTE_STAGING/spi_test.dtbo $REMOTE_STAGING/shell.json $REMOTE_APP_DIR/
    sudo xmutil loadapp spi_test
    sudo sh -c 'echo ff050000.spi > /sys/bus/platform/drivers/cdns-spi/bind'
"

echo "==> Re-applying SPI1 MISO MIO-mux fix"
ssh "$TARGET" "sudo python3 $REMOTE_PYTHON_DIR/fix_spi1_miso_mux.py"

echo "==> Verifying device nodes"
ssh "$TARGET" "ls /sys/bus/spi/devices/ /dev/spidev* 2>&1"

echo "==> Done. Run the test with:"
echo "    ssh $TARGET \"cd $REMOTE_PYTHON_DIR && sudo python3 test_spi.py\""

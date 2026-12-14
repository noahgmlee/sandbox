#!/usr/bin/env bash
# Deploys the spi_test PL app bundle + Rust tool + MIO fix script to a KR260
# board and reloads the app. Takes the SSH target as an argument so no
# board hostname/IP is ever hardcoded into this repo.
#
# Usage:
#   ./deploy.sh user@host
#
# What it does:
#   1. Copies the app bundle (bitstream, devicetree overlay, shell.json)
#      from devicetree/app/spi_test/ to the board's /lib/firmware/xilinx/spi_test/
#   2. Builds and installs the Rust BRAM tool; copies the SPI MIO fix script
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
RUST_MANIFEST="$SCRIPT_DIR/axi_bram_rw/Cargo.toml"
RUST_TARGET="aarch64-unknown-linux-gnu"
RUST_BINARY="$SCRIPT_DIR/axi_bram_rw/target/$RUST_TARGET/release/axi_bram_rw"
SMOKE_TEST="$SCRIPT_DIR/axi_bram_rw/smoke_test.sh"
REMOTE_STAGING="/tmp/spi_test_deploy"
REMOTE_APP_DIR="/lib/firmware/xilinx/spi_test"
REMOTE_TOOL="/usr/local/bin/axi_bram_rw"
REMOTE_SMOKE_TEST="/usr/local/bin/axi_bram_smoke"
REMOTE_MIO_FIX="/tmp/fix_spi1_miso_mux.py"

echo "==> Staging files to $TARGET:$REMOTE_STAGING"
echo "==> Building axi_bram_rw for $RUST_TARGET"
cargo build --release --target "$RUST_TARGET" --manifest-path "$RUST_MANIFEST"

ssh "$TARGET" "mkdir -p $REMOTE_STAGING"
scp "$APP_DIR/spi_test.bit" "$APP_DIR/spi_test.dtbo" "$APP_DIR/shell.json" \
    "$TARGET:$REMOTE_STAGING/"
scp "$RUST_BINARY" "$TARGET:$REMOTE_STAGING/axi_bram_rw"
scp "$SMOKE_TEST" "$TARGET:$REMOTE_STAGING/axi_bram_smoke"
scp "$PYTHON_DIR/fix_spi1_miso_mux.py" "$PYTHON_DIR/release_i2c0_reset.py" "$TARGET:$REMOTE_STAGING/"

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
    sudo install -m 0755 $REMOTE_STAGING/axi_bram_rw $REMOTE_TOOL
    sudo install -m 0755 $REMOTE_STAGING/axi_bram_smoke $REMOTE_SMOKE_TEST
    sudo install -m 0644 $REMOTE_STAGING/fix_spi1_miso_mux.py $REMOTE_MIO_FIX
    sudo python3 $REMOTE_STAGING/release_i2c0_reset.py
    sudo xmutil loadapp spi_test
    sudo sh -c 'echo ff050000.spi > /sys/bus/platform/drivers/cdns-spi/bind'
"

echo "==> Re-applying SPI1 MISO MIO-mux fix"
ssh "$TARGET" "sudo python3 $REMOTE_MIO_FIX"

echo "==> Verifying device nodes"
ssh "$TARGET" "ls /sys/bus/spi/devices/ /dev/spidev* 2>&1; ls -d /sys/bus/platform/devices/ff020000.i2c/i2c-* 2>&1"

echo "==> Done. Run the test with:"
echo "    ssh $TARGET \"sudo $REMOTE_SMOKE_TEST\""
echo "    ssh $TARGET \"sudo $REMOTE_TOOL devmem read 0x0\""
echo "    ssh $TARGET \"sudo $REMOTE_TOOL spi read 0x0\""
echo "    ssh $TARGET \"sudo $REMOTE_TOOL i2c read 0x0\""

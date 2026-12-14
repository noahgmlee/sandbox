# Rebuild & Deploy Pipeline

Steps to go from a rebuilt `io_fun.xsa` (after changing the Vivado block
design) to a running app on the KR260. `./redeploy.sh user@host` runs steps 1-4.

1. **Regenerate the System Device Tree** from the new XSA:
   ```
   devicetree/scripts/gen_sdt.sh [xsa_path] [out_dir] [board_dtsi]
   ```
   Defaults to `fpga/io_fun.xsa` -> `devicetree/sdt_out/`. Produces fresh
   `system-top.dts`, `pl.dtsi`, `pcw.dtsi`, and `io_fun.bit`.

2. **Compile the device tree overlay** into a loadable `.dtbo`:
   ```
   devicetree/scripts/build_overlay.sh [src.dtsi] [out.dtbo]
   ```
   Defaults to `devicetree/overlay/spi_test.dtsi` ->
   `devicetree/overlay/spi_test.dtbo`. Requires `device-tree-compiler` (`dtc`).

3. **Refresh the app bundle** in `devicetree/app/spi_test/`:
   - Copy the new bitstream: `sdt_out/io_fun.bit` -> `app/spi_test/spi_test.bit`
   - Copy the new overlay: `overlay/spi_test.dtbo` -> `app/spi_test/spi_test.dtbo`
   - Verify `shell.json` still matches.

4. **Deploy to the board**:
   ```
   ./deploy.sh user@host
   ```
   Cross-builds `axi_bram_rw` for `aarch64-unknown-linux-gnu`, pushes the app
   bundle and binary, installs the tool at `/usr/local/bin/axi_bram_rw`,
   installs the smoke test at `/usr/local/bin/axi_bram_smoke`,
   reloads the app via `xmutil`, reapplies the SPI1 MISO MIO-mux fix, and
   verifies device nodes. The Rust target and cross-linker must be installed
   on the build machine.

5. **Use the Rust BRAM tool** (run with `sudo` for `/dev/mem` or SPI access):
   ```
   sudo axi_bram_rw devmem read 0x0
   sudo axi_bram_rw devmem read8 0x1
   sudo axi_bram_rw devmem write 0x0 0x12345678
   sudo axi_bram_rw spi read 0x0002
   sudo axi_bram_rw spi write 0x0005 0xD6
   sudo axi_bram_rw i2c read 0x0002
   sudo axi_bram_rw i2c write 0x0005 0xD6
   ```
   I2C uses the PS I2C0 controller (`ff020000.i2c`, enabled by the overlay)
   at slave address 0x50 and 100 kHz. A write sends `{1, addr[14:8]}`,
   `addr[7:0]`, data; a read sends `{0, addr[14:8]}`, `addr[7:0]`, then reads
   one byte in a second transaction.
   SPI reads use a 16-clock read command followed by a separate one-byte
   response frame after a 1 ms turnaround delay. SPI addresses are 15-bit byte
   addresses; `devmem` offsets are byte offsets from the BRAM base address.
   Run `sudo axi_bram_smoke` to test devmem-to-devmem, devmem-to-SPI,
   SPI-to-devmem, and SPI-to-SPI transfers, then the same through I2C. By
   default it overwrites the 32-byte region at offset `0x100`; pass a different aligned hexadecimal
   offset to select another scratch region (for example,
   `sudo axi_bram_smoke 0x200`).

6. **Run the HDL testbench** from `custom_ip/` with `make`. It uses
   `mock_bram.sv`, which returns a fixed 32-bit word for every read and records
   write address/data/byte-enable for the testbench assertions. The waveform is
   written to `custom_ip/obj_dir/tb_spi.vcd`.

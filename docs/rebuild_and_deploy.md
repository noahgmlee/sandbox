# Rebuild & Deploy Pipeline

Steps to go from a rebuilt `io_fun.xsa` (after changing the Vivado block
design) to a running app on the KR260.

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
   Pushes the app bundle + python test/fix scripts, reloads the app via
   `xmutil`, re-applies the SPI1 MISO MIO-mux fix, and verifies device nodes.

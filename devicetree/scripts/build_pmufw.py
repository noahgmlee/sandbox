#!/usr/bin/env python3
"""
Generates and builds a PMU Firmware (PMUFW) boot domain from the exported
Vivado XSA, using the Vitis Unified Python API (vitis.create_client()).

Needed because the stock KR260 PMUFW's static permission table doesn't
grant Linux (APU) access to peripherals the base reference design never
used (e.g. PD_SPI_0) -- enabling a new PS peripheral requires regenerating
PMUFW from the actual hardware design and reflashing boot firmware.

Must be run via: vitis -s build_pmufw.py
(not plain python3 -- the vitis module is only importable inside the
Vitis-provided interpreter after sourcing Vitis/settings64.sh)
"""
import argparse
import os
import vitis

DEFAULT_XSA = os.path.expanduser("~/dev/sandbox/fpga/io_fun.xsa")
DEFAULT_WORKSPACE = os.path.expanduser("~/dev/sandbox/devicetree/pmufw_build")
DEFAULT_PLATFORM_NAME = "io_fun_platform"

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--xsa", default=DEFAULT_XSA, help="Path to exported XSA")
parser.add_argument("--workspace", default=DEFAULT_WORKSPACE, help="Vitis workspace dir")
parser.add_argument("--name", default=DEFAULT_PLATFORM_NAME, help="Platform component name")
args = parser.parse_args()

client = vitis.create_client()
client.set_workspace(path=args.workspace)

print(f"Creating platform '{args.name}' from {args.xsa}")
platform = client.create_platform_component(
    name=args.name,
    hw_design=args.xsa,
    os="standalone",
    cpu="psu_cortexa53_0",
    domain_name="standalone_a53",
    is_pmufw_req=True,
    generate_dtb=False,
)

print("Platform created, building (this runs the MicroBlaze toolchain for PMUFW)...")
platform.build()
print("Build complete.")
print(f"Look for pmufw.elf under: {args.workspace}/{args.name}/")

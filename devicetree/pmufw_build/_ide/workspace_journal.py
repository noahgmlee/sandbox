# 2026-10-18T19:19:51.895819460
import vitis

client = vitis.create_client()
client.set_workspace(path="pmufw_build")

platform = client.create_platform_component(name = "io_fun_platform",hw_design = "$COMPONENT_LOCATION/../../../fpga/io_fun.xsa",os = "standalone",cpu = "psu_pmu_0",domain_name = "pmufw")

vitis.dispose()


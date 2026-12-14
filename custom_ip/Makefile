TOP        := tb_spi
SOURCES    := spi.sv ram_arbiter.sv mock_bram.sv tb_spi.sv
OBJ_DIR    := obj_dir
SIM        := $(OBJ_DIR)/V$(TOP)
VCD        := $(OBJ_DIR)/$(TOP).vcd
ARB_TOP    := tb_ram_arbiter
ARB_OBJ_DIR := obj_dir_ram_arbiter
ARB_SIM    := $(ARB_OBJ_DIR)/V$(ARB_TOP)
I2C_TOP    := tb_i2c
I2C_OBJ_DIR := obj_dir_i2c
I2C_SIM    := $(I2C_OBJ_DIR)/V$(I2C_TOP)

.PHONY: all sim sim-ram-arbiter sim-i2c gui clean

all: sim

# Build + run the simulation (produces the .vcd via $dumpfile/$dumpvars in tb_spi.sv)
sim: $(SIM)
	./$(SIM)

sim-ram-arbiter: $(ARB_SIM)
	./$(ARB_SIM)

sim-i2c: $(I2C_SIM)
	./$(I2C_SIM)

$(SIM): $(SOURCES)
	verilator --binary --trace $(SOURCES) --top-module $(TOP) -Wno-fatal -Mdir $(OBJ_DIR)

$(ARB_SIM): ram_arbiter.sv tb_ram_arbiter.sv
	verilator --binary --trace $^ --top-module $(ARB_TOP) -Wno-fatal -Mdir $(ARB_OBJ_DIR)

$(I2C_SIM): i2c.sv ram_arbiter.sv mock_bram.sv tb_i2c.sv
	verilator --binary --trace $^ --top-module $(I2C_TOP) -Wno-fatal -Mdir $(I2C_OBJ_DIR)

# Run the sim (if needed) then open the waveform in GTKWave
gui: sim
	gtkwave $(VCD) &

clean:
	rm -rf $(OBJ_DIR) $(ARB_OBJ_DIR) $(I2C_OBJ_DIR)

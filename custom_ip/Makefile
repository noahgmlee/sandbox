TOP        := tb_spi
SOURCES    := spi.sv tb_spi.sv
OBJ_DIR    := obj_dir
SIM        := $(OBJ_DIR)/V$(TOP)
VCD        := $(TOP).vcd

.PHONY: all sim gui clean

all: sim

# Build + run the simulation (produces the .vcd via $dumpfile/$dumpvars in tb_spi.sv)
sim: $(SIM)
	./$(SIM)

$(SIM): $(SOURCES)
	verilator --binary --trace $(SOURCES) --top-module $(TOP) -Wno-fatal -Mdir $(OBJ_DIR)

# Run the sim (if needed) then open the waveform in GTKWave
gui: sim
	gtkwave $(VCD) &

clean:
	rm -rf $(OBJ_DIR) $(VCD)

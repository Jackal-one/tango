BOARD := boards/tang-nano-20k
BITSTREAM := impl/pnr/tango.fs
RTL := $(sort $(shell find rtl -name '*.v' -o -name '*.sv'))

GOWIN_ENV := QT_QPA_PLATFORM_PLUGIN_PATH=/usr/lib/x86_64-linux-gnu/qt5/plugins QT_QPA_PLATFORM=xcb QT_XCB_GL_INTEGRATION=none

.PHONY: test lint format build load flash ide clean

test:
	uv run pytest -n auto tb

lint:
	verilator --lint-only -Wall -Wno-MULTITOP -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY $(RTL) tb/stubs/gowin_stub.sv

format:
	verible-verilog-format --flagfile=.verible-format --inplace $(RTL) $(BOARD)/top.sv tb/stubs/gowin_stub.sv

build:
	$(GOWIN_ENV) gw_sh $(BOARD)/build.tcl

load:
	openFPGALoader -b tangnano20k $(BITSTREAM)

flash:
	openFPGALoader -b tangnano20k -f $(BITSTREAM)

ide:
	$(GOWIN_ENV) gw_ide

clean:
	rm -rf build impl

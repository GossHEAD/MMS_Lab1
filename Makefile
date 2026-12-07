# An RTL assignment contains one DUT; keep an explicit MODULE override available.
.DEFAULT_GOAL := smoke
MODULE ?= $(if $(wildcard rtl/Codec.sv),Codec,TableBuilder)
LOCAL_VERILATOR := $(CURDIR)/.tools/sources/verilator-5.052/bin/verilator
VERILATOR ?= $(if $(wildcard $(LOCAL_VERILATOR)_bin),$(LOCAL_VERILATOR),verilator)
PYTHON ?= python3
JOBS ?= 2
SEED ?= 2026
UVM_TEST ?= lab_test
UVM_FILES ?= rtl/$(MODULE).sv smoke.sv uvm_tb.sv
.PHONY: bootstrap smoke uvm clean
bootstrap:
	$(PYTHON) scripts/bootstrap.py --jobs $(JOBS)
smoke:
	mkdir -p build/smoke
	$(VERILATOR) --binary --timing --trace -Wno-fatal --top-module smoke --Mdir build/smoke rtl/$(MODULE).sv smoke.sv
	./build/smoke/Vsmoke
# Compile the official Accellera UVM library with the local free toolchain.
uvm:
	$(PYTHON) scripts/run_uvm.py --test $(UVM_TEST) --seed $(SEED) --jobs $(JOBS) --sources $(UVM_FILES)
clean:
	rm -rf build work transcript vsim.wlf *.vcd

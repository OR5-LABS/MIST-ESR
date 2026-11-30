# Makefile -- top-level entry point for MIST-ESR workflows

.PHONY: all sim coremark dhrystone bench isa test clean help arch formal cocotb rand-cosim coverage

all: sim

sim:
	./build.sh sim

coremark:
	$(MAKE) -C bench run-mist_esr-coremark

dhrystone:
	$(MAKE) -C bench run-mist_esr-dhrystone

bench:
	$(MAKE) -C bench all

isa:
	./run_isa.sh

arch:
	$(MAKE) -C arch-test test

test:
	./run_tests.sh

clean:
	./build.sh clean
	$(MAKE) -C arch-test clean
	$(MAKE) -C bench clean
	rm -rf sim/ build/isa/ obj_dir/

help:
	@echo "MIST-ESR Build & Test Targets:"
	@echo "  make              compile RTL & run Lockstep + TMR simulations via Verilator"
	@echo "  make sim          run Lockstep and TMR clean and fault-injected runs"
	@echo "  make dhrystone    run Dhrystone 2.1 benchmark (via Verilator)"
	@echo "  make coremark     run CoreMark 1.0 benchmark (via Verilator)"
	@echo "  make bench        run full Verilator benchmark suite & generate report"
	@echo "  make isa          run official Berkeley riscv-tests ISA suites (RV32IMC)"
	@echo "  make arch         run the official riscv-arch-test suites (clones the suite on first use)"
	@echo "  make test         run full regression check (expected.txt)"
	@echo "  make clean        clean simulation & benchmark artifacts"

formal:
	chmod +x formal/run_formal.sh && ./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh


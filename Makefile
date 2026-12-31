# Makefile -- top-level entry point for MIST-ESR workflows

.PHONY: all sim test clean help

all: sim

sim:
	./build.sh sim

test:
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim/ obj_dir/

help:
	@echo "MIST-ESR Build & Test Targets:"
	@echo "  make              compile RTL & run Lockstep + TMR simulations via Verilator"
	@echo "  make sim          run Lockstep and TMR clean and fault-injected runs"
	@echo "  make test         run all test scripts, compare with tests/expected.txt"
	@echo "  make clean        clean simulation artifacts"

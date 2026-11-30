# dv/cocotb/Makefile — cocotb + Verilator verification for MIST-ESR
TOPLEVEL_LANG = verilog
SIM ?= verilator
TOPLEVEL = mist_esr_soc
MODULE = test_mist_esr_cocotb
override VLT_VERSION := 5.049

ROOT := $(abspath ../..)
R := $(ROOT)/rtl
G := $(ROOT)/shared/three_sipp_esr/rtl
M := $(ROOT)/shared/mist_es/rtl

VERILOG_SOURCES = \
	$(G)/three_sipp_esr_pkg.sv \
	$(G)/three_sipp_esr_alu.sv \
	$(G)/three_sipp_esr_regfile.sv \
	$(G)/three_sipp_esr_regfile_ecc.sv \
	$(G)/three_sipp_esr_muldiv.sv \
	$(G)/three_sipp_esr_csr.sv \
	$(G)/three_sipp_esr_rvc.sv \
	$(G)/three_sipp_esr_immgen.sv \
	$(G)/three_sipp_esr_branch.sv \
	$(G)/three_sipp_esr_decode.sv \
	$(G)/three_sipp_esr_pmp.sv \
	$(M)/mist_es_core.sv \
	$(R)/mist_esr_soc.sv

EXTRA_ARGS += -I$(G) -I$(M) -I$(R) \
	--timing --coverage-line \
	-Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINMISSING -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD

PLUSARGS += +verilator+coverage+file+$(ROOT)/sim/cov_cocotb.dat

include $(shell cocotb-config --makefiles)/Makefile.sim

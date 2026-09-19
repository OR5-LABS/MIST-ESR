// Minimal bare-metal (machine-mode) environment that lets the official
// riscv-tests ISA suite run on the Kavacha-FT lockstep SoC.
//
//   PASS               writes 1 to tohost (0x2000_0000)
//   FAIL               writes (TESTNUM<<1)|1
//   any unexpected trap writes 0x1337
//
// tb/tb_kavacha_ft_isa.sv watches tohost and the lockstep comparator. Code and
// data link contiguously at 0x8000_0000 into one unified read/write RAM (see
// link.ld and rtl/kavacha_ft_isa_soc.sv).
//
// Written for this repository (MIT, see ../../../LICENSE). The riscv-tests
// sources under ../riscv-tests are upstream and carry their own LICENSE.
#ifndef _ENV_KAVACHA_FT_TEST_H
#define _ENV_KAVACHA_FT_TEST_H

#define TESTNUM gp

// ISA selectors used as bare leading tokens in the test bodies — all no-ops
// here (we always execute in machine mode, which can run the U/M test code).
#define RVTEST_RV32U
#define RVTEST_RV64U
#define RVTEST_RV32M
#define RVTEST_RV64M
#define RVTEST_RV32S
#define RVTEST_RV64S
#define RVTEST_RV32UF
#define RVTEST_RV64UF

#define RVTEST_CODE_BEGIN          \
        .section .text.init;       \
        .align 6;                  \
        .globl _start;             \
_start:                            \
        la   t0, _kavacha_trap;    \
        csrw mtvec, t0;            \
        j    _kavacha_test;        \
        .align 2;                  \
_kavacha_trap:                     \
        li   t1, 0x20000000;       \
        li   t2, 0x1337;           \
        sw   t2, 0(t1);            \
1:      j    1b;                   \
        .align 2;                  \
_kavacha_test:

#define RVTEST_CODE_END

#define RVTEST_PASS                \
        li   t1, 0x20000000;       \
        li   t2, 1;                \
        sw   t2, 0(t1);            \
1:      j    1b;

#define RVTEST_FAIL                \
        li   t1, 0x20000000;       \
        slli t2, TESTNUM, 1;       \
        ori  t2, t2, 1;            \
        sw   t2, 0(t1);            \
1:      j    1b;

#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature;   end_signature:

#endif

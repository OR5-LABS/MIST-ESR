# Work load for the upset test: 40 rounds that use all registers, loads and stores of every size
# (also misaligned), multiply, divide, atomics, LR/SC, compressed code, traps and the trap registers.
# It does not read the counters: every run must retire the same instructions with the same results.
  .option norelax
  .globl _start
_start:
  la   t0, trap
  csrw mtvec, t0
  li   sp, 0x80000400
  li   gp, 0x12345678
  li   s0, 0
  li   s1, 40
  li   s2, 0x9E3779B9
  li   s3, 1
  li   s4, 2
  li   s5, 3
  li   s6, 4
  li   s7, 5
  li   s8, 6
  li   s9, 7
  li   s10, 8
  li   s11, 9
  li   tp, 11
round:
  add  gp, gp, s2
  mul  a0, gp, s2
  mulhu a1, gp, s2
  mulh a2, gp, a0
  ori  a3, a1, 1
  divu a4, a0, a3
  remu a5, a0, a3
  div  a6, a2, a3
  rem  a7, a2, a3
  sw   a0, 0(sp)
  sh   a1, 6(sp)
  sb   a2, 9(sp)
  sw   a4, 13(sp)
  lw   t1, 0(sp)
  lh   t2, 6(sp)
  lbu  t3, 9(sp)
  lw   t4, 13(sp)
  lhu  t5, 3(sp)
  add  s3, s3, t1
  xor  s4, s4, t2
  add  s5, s5, t3
  xor  s6, s6, t4
  add  s7, s7, t5
  sub  s8, s8, a5
  xor  s9, s9, a6
  add  s10, s10, a7
  addi a0, sp, 32
1: lr.w a1, (a0)
  add  a1, a1, gp
  sc.w a2, a1, (a0)
  bnez a2, 1b
  amoadd.w a3, s3, (a0)
  amoxor.w a4, s4, (a0)
  amomaxu.w a5, s5, (a0)
  add  s11, s11, a3
  xor  tp, tp, a4
  csrrw t0, mscratch, tp
  xor  s3, s3, t0
  ecall
  .word 0xffffffff
  add  s0, s0, t6
  li   t0, 0x88
  csrw mie, t0
  csrr t0, mie
  add  s4, s4, t0
  csrr t0, mcause
  add  s4, s4, t0
  andi t0, s0, 1
  beqz t0, 2f
  jal  ra, sub
2:
  .option push
  .option rvc
  .align 2
  c.addi s0, 1
  addi t6, s0, 5
  c.nop
  .option pop
  addi s1, s1, -1
  bnez s1, round
  xor  a0, s3, s4
  xor  a0, a0, s5
  xor  a0, a0, s6
  xor  a0, a0, s7
  xor  a0, a0, s8
  xor  a0, a0, s9
  xor  a0, a0, s10
  xor  a0, a0, s11
  xor  a0, a0, tp
  xor  a0, a0, s0
  li   t0, 0x20000000
  sw   a0, 0(t0)
3: j    3b
sub:
  addi s5, s5, 77
  ret
  .align 2
trap:
  csrr t6, mepc
  addi t6, t6, 4
  csrw mepc, t6
  csrr t5, mcause
  csrr t4, mtval
  add  t6, t5, t4
  mret

/* SPDX-License-Identifier: MIT
 * Simulation-only architectural checks, linked at address zero.
 */
.option norvc
.option norelax
.section .text
.global _start
_start:
    la t0, trap
    csrw mtvec, t0
    li s0, 0x3000
    li t0, 0x7000
    csrw mscratch, t0
    li sp, 0x6000
    wfi
    li t0, 1
    sw t0, 0(s0)
    la s1, target
    jalr ra, s1, 0
    li t0, 0x00200513  /* addi a0, zero, 2 */
    sw t0, 0(s1)
    /* Dirty enough conflicting lines to exercise write-buffer pressure. */
    li t1, 0x4000
    li t2, 10
1:  sw t2, 0(t1)
    addi t1, t1, 1024
    addi t2, t2, -1
    bnez t2, 1b
    fence.i
    jalr ra, s1, 0
    sw a0, 4(s0)
    li t0, 0x00300513
    sw t0, 0(s1)
    fence.i
    jalr ra, s1, 0
    sw a0, 8(s0)
    li t0, 0x1005
    csrw mcounteren, t0
    li t0, 0x80
    csrw mstatus, t0
    la t0, user
    csrw mepc, t0
    mret
user:
    csrr t0, 0xc0c
    snez t0, t0
    sw t0, 44(s0)
    csrr t0, 0xc8c
    sw t0, 48(s0)
    csrw 0xc0c, zero
    csrr t0, 0xb0c
    csrr t0, 0xfc0
    rdcycle t0
    rdinstret t1
    li t0, 1
    sw t0, 40(s0)
    csrr t0, mstatus      /* U must trap, no rd update */
    csrw mstatus, zero   /* U must not change machine status */
    mret                 /* U must trap rather than redirect */
    wfi                  /* permitted implementation: illegal from U */
    li a7, 1
    ecall                /* disable user counters */
    rdcycle t0           /* now must trap */
    csrr t0, 0xc0c
    li a7, 2
    ecall                /* arm MTIP, return to U with MIE=0 */
2:  lw t0, 20(s0)
    beqz t0, 2b
    li a7, 3
    ecall
    li t0, 0x600d
    sw t0, 28(s0)
3:  j 3b
.balign 4
trap:
    csrrw sp, mscratch, sp
    addi sp, sp, -32
    sw t0, 0(sp)
    sw t1, 4(sp)
    sw t2, 8(sp)
    sw t3, 12(sp)
    sw t4, 16(sp)
    sw t5, 20(sp)
    sw t6, 24(sp)
    csrr t0, mcause
    bltz t0, irq
    li t1, 2
    beq t0, t1, illegal
    li t1, 8
    bne t0, t1, bad
    lw t1, 12(s0)
    addi t1, t1, 1
    sw t1, 12(s0)
    li t1, 1
    beq a7, t1, counters_off
    li t1, 2
    beq a7, t1, arm_timer
    j advance
counters_off:
    csrw mcounteren, zero
    j advance
arm_timer:
    li t2, 0x04002000
    li t3, -1
    sw t3, 12(t2)
    sw zero, 16(t2)
    lw t3, 0(t2)
    li t4, 5000
    add t3, t3, t4
    sw t3, 12(t2)
    li t3, 11
    sw t3, 8(t2)
    li t3, 0x80
    csrs mie, t3
    csrc mstatus, t3  /* clear MPIE: MRET leaves MIE=0, U still receives MTIP */
    j advance
illegal:
    lw t1, 16(s0)
    addi t1, t1, 1
    sw t1, 16(s0)
advance:
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    j restore
irq:
    li t1, 0x80000007
    bne t0, t1, bad
    csrr t1, mstatus
    li t2, 0x1808
    and t1, t1, t2
    sw t1, 32(s0)
    li t1, 0x04002008
    sw zero, 0(t1)
    csrw mie, zero
    li t1, 1
    sw t1, 20(s0)
    j restore
bad:
    sw t0, 24(s0)
4:  j 4b
restore:
    lw t0, 0(sp)
    lw t1, 4(sp)
    lw t2, 8(sp)
    lw t3, 12(sp)
    lw t4, 16(sp)
    lw t5, 20(sp)
    lw t6, 24(sp)
    addi sp, sp, 32
    csrrw sp, mscratch, sp
    mret
.org 0x1000
target:
    addi a0, zero, 1
    ret
.org 0x3000
.space 64

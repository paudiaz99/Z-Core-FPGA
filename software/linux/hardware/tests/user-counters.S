.option norvc
.option norelax
.section .text
.global _start
_start:
    la t0, trap
    csrw mtvec, t0
    li t5, 0
    csrr s0, 0xfc0
    csrr s1, 0xfc2
    csrr s2, 0xfcc
    li t0, 0x2000
    lw a0, 0(t0)
    csrr s3, 0xfcc
    csrw mstatus, zero
    la t0, user
    csrw mepc, t0
    mret
user:
    li t0, 0x2400
    lw a0, 0(t0)
    lw a0, 0(t0)
    ecall
    li t0, 0x2c00
    sw a0, 0(t0)
    sw a0, 0(t0)
    ecall
1:  j 1b
trap:
    bnez t5, finish
    csrr s4, 0xfcc
    csrr s5, 0xfc0
    csrr s6, 0xfc2
    li t0, 0x2800
    lw a0, 0(t0)
    csrr s7, 0xfcc
    csrr s8, 0xb0c
    li t5, 1
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
finish:
    csrr s9, 0xfcc
    csrr s10, 0xb0c
    li t6, 0x6dc
2:  j 2b

.option norvc
.option norelax
.section .text
.global _start
_start:
    csrw 0xb0c, zero
    csrw 0xb8c, zero
    li t0, 0x1000
    lw a0, 0(t0)
    lw a1, 0(t0)
    csrr s0, 0xb0c
    sw a0, 4(t0)
    sw a0, 4(t0)
    csrr s1, 0xb0c
    sw a0, 0(t0)
    li t1, 0x1400
    sw a0, 0(t1)
    li t1, 0x1800
    sw a0, 0(t1)
    lw a0, 0(t0)
    csrr s2, 0xb0c
    li t1, 0x04000008
    lw a0, 0(t1)
    li t1, 0x04001008
    sw zero, 0(t1)
    lw a0, 0(t1)
    csrr s3, 0xb0c
    li t1, 0x7fffffff
    li t2, 7
    lw a0, 0(t0)
    div a1, t1, t2
    csrr s4, 0xb0c
    li t1, -1
    csrw 0xb0c, t1
    li t1, 0x12345678
    csrw 0xb8c, t1
    li t0, 0x2000
    lw a0, 0(t0)
    csrr s5, 0xb0c
    csrr s6, 0xb8c
    csrr s7, 0xc0c
    csrr s8, 0xc8c
    li t6, 0x6dc
1:  j 1b

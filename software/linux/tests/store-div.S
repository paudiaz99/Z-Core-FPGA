/* Cold byte stores interleaved with division reproduce the game HUD path. */
.section .text
.globl _start
_start:
    li sp, 0x13f00000
    li s0, 4
    li s1, 0x13ee682f
loop:
    li t0, 0x12000000
    li t1, 0x12004000
fill:
    sw zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, fill
    li a6, -1
    li a3, 10
    divu t1, a6, a3
    sb zero, 0(s1)
    remu a6, a6, a3
    li t0, 5
    bne a6, t0, fail
    li t0, 0x04000000
    li t1, '.'
    sw t1, 0(t0)
    addi s0, s0, -1
    bnez s0, loop
    la s0, success
    j print
fail:
    la s0, failure
print:
    li t0, 0x04000000
next:
    lbu t1, 0(s0)
    beqz t1, done
wait:
    lw t2, 8(t0)
    andi t2, t2, 1
    beqz t2, wait
    sw t1, 0(t0)
    addi s0, s0, 1
    j next
done:
    j done
success: .asciz "STORE_DIV_OK\n"
failure: .asciz "STORE_DIV_FAIL\n"

.section .text
.global _start
_start:
    li sp, 0x4000
    li t0, 0x3ffc
    li t1, 0x12345678
    sw t1, 0(t0)
    lw t2, 0(t0)
    bne t1, t2, fail
    li t0, 0x10001000
    sw t1, 0(t0)
    lw t2, 0(t0)
    bne t1, t2, fail
    la a0, message
    j print
fail:
    la a0, failure
print:
    li t0, 0x04000000
next:
    lbu t1, 0(a0)
    beqz t1, done
ready:
    lw t2, 8(t0)
    andi t2, t2, 1
    beqz t2, ready
    sw t1, 0(t0)
    addi a0, a0, 1
    j next
done:
    j done
.section .rodata
message:
    .asciz "Z_CORE_BAREMETAL_OK\n"
failure:
    .asciz "Z_CORE_BAREMETAL_FAIL\n"

OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
    . = DEFINED(LOAD_ADDRESS) ? LOAD_ADDRESS : 0x1000;
    .text : { *(.text*) *(.rodata*) }
    /DISCARD/ : { *(.comment) *(.riscv.attributes) }
}

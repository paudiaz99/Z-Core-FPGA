# Port design

The board port is intentionally single-hart and no-MMU. The version-checked,
idempotent `scripts/prepare-kernel.py` installs two drivers and Kconfig/Makefile
entries into an extracted Linux 6.12.10 tree. `SOC_ZCORE` selects the local
RISC-V CPU interrupt controller and fixes PAGE_OFFSET to `0x10000000`.
Setting PHYS_RAM_BASE alone is insufficient: upstream's no-MMU PAGE_OFFSET
otherwise defaults to `0x80000000`.

`drivers/timer-zcore.c` supplies a 64-bit clocksource and oneshot clockevent.
Counter reads use high/low/high retry. Comparator writes use low=all-ones,
high, final-low ordering to avoid transient early interrupts. The control
register is 0x0b (enabled, count up, internal clock, MTIP enabled).
The handler masks MTIE and clears the comparator before dispatching the event.
Only hart 0 is supported; there is no CPU hotplug or SMP path.

Linux M-mode `get_cycles()` uses the historical `clint_time_val` pointer.
Upstream selects/builds CLINT_TIMER for this configuration, so its definition
is retained and initialized to the board counter by this driver. The DT has
no CLINT node: the stock CLINT driver must not probe the custom timer, whose
register layout is incompatible. Timer base frequency comes from `/cpus`.

`drivers/zcore-uart.c` supplies an OF earlycon and `ttyZC0` through serial_core.
TX is at +0, RX +4, STATUS +8, divisor +16; all are 32-bit MMIO accesses.
STATUS bit 0 means transmitter empty; bit 2 means RX valid. Reading RX clears
valid. The divisor is fixed to 27 for 50 MHz/115200, matching the ROM. Format
is fixed to 8N1 without modem flow control.

TTY RX and queued TX are polled with a 5 millisecond hrtimer. The original
50 microsecond interval consumed too much CPU time during bring-up; even a
1 millisecond interval was shorter than an observed hardware timer interrupt.
Use the paced `scripts/console.py` helper for input. Console output
is synchronous and serialized; its timeout is an iteration bound so it also
works before jiffies. This first driver is intended for low-volume bring-up.
With a single receive holding register, interrupt latency and synchronous
console output can lose characters even with short polling intervals. A FIFO
and receive interrupt are the proper hardware solution for sustained input.

Buildroot selects uClibc and bFLT (elf2flt) userspace, with I/M/A only and
soft-float ILP32. BusyBox's no-MMU configuration avoids reliance on fork.
The embedded initramfs mounts devtmpfs and hands off to BusyBox init, which
mounts the normal pseudo-filesystems and starts a serial getty.
The DT does not expose VGA/GPIO; no drivers are promised for them in this port.

Boot image layout follows the pinned [RISC-V boot requirements](https://github.com/gregkh/linux/blob/v6.12.10/Documentation/arch/riscv/boot.rst)
and [kernel entry](https://github.com/gregkh/linux/blob/v6.12.10/arch/riscv/kernel/head.S).
The userspace setup follows Buildroot's [RV32 no-MMU reference configuration](https://github.com/buildroot/buildroot/blob/2025.02.1/configs/qemu_riscv32_nommu_virt_defconfig),
with custom ISA, memory map and peripheral drivers replacing the virtual board.

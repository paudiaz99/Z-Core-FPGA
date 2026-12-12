# Hardware requirements before Linux boot

The current local RTL supports RV32IMAC, halfword instruction alignment, M/U
privilege, coherent FENCE.I, and the Linux performance counters. The compressed
fetch/decode and branch predictor were integrated from
`../Z-Core/rtl` (`main`, commit `6f0bbc5`) on 2026-10-31, preserving the Linux
cache/PMA and SoC wiring. Use the newly built matching bitstream with C images.

Historical inspection: 2026-10-04. Both repositories were read without modification.
Current Linux-capable RTL and twelve-counter/User-mode validation are recorded
in [HANDOFF.md](../HANDOFF.md); the table below describes the earlier baseline.
This is a source audit; it does not establish what bitstream is currently on
the board, timing closure, or hardware behavior.

| Requirement | `../Z-Core` evidence | FPGA tree evidence | Required action |
|---|---|---|---|
| RV32IMA | `rtl/z_core_control_u.v` decodes LR/SC/AMO; CSR advertises A | No atomic decoder; `misa` advertises IM | Integrate the newer CPU and its dependencies, preserving the FPGA SoC map |
| U-mode return and traps | `rtl/z_core_csr_file.v` hardwires MPP=3; ECALL cause is always 11 | Same M-only behavior | Implement M/U privilege tracking, writable MPP, correct MRET, and ECALL causes 8/11 |
| Instruction visibility | FENCE opcode drains write buffer; I-cache has no invalidation input | Bootloader documents missing FENCE.I | Implement complete local FENCE.I semantics, including dirty D-cache clean, write-buffer drain, I-cache invalidation and fetch/pipeline synchronization |
| WFI | SYSTEM decode accepts MRET/ECALL/EBREAK and CSRs, but not WFI | Same decode restriction | Accept WFI legally; a NOP implementation is valid for first bring-up |
| Timer | CPU accepts MTIP | Custom 64-bit counter/comparator at `0x04002000`, wired to MTIP | Preserve 50 MHz counter clock and interrupt level semantics |
| UART | Custom AXI UART | `0x04000000`, no receive IRQ, one-byte receive holding register | Existing interface supports limited polling console; FIFO + IRQ recommended |
| Memory | CPU source default SoC differs from board | SDRAM `0x10000000..0x13ffffff`; 16 KiB BRAM at zero | Preserve board PMA, SDRAM and MMIO wiring during CPU integration |

## Why U-mode matters even without an MMU

No-MMU removes page translation. It does not remove the upstream kernel's
userspace privilege convention. Linux's `arch/riscv/kernel/process.c` initializes
user registers with MPP cleared. `entry.S` distinguishes userspace using the saved
MPP bits and `mscratch`; `traps.c` dispatches user syscalls through cause 8.
With the existing hardwired MPP, the first user trap would be classified as a
kernel trap, and ECALL reaches the M-mode error handler.

For the recommended hardware route:

1. Track current privilege M/U and latch prior privilege into MPP on trap.
2. Honor MPP on MRET, restore MIE/MPIE correctly, and set MPP to the least
   supported privilege. Advertise U in `misa`.
3. Raise ECALL cause 8 from U and 11 from M. Trap entry always enters M.
4. Gate machine CSR access and MRET by privilege. Implement required user
   counter access semantics or trap accurately so software can handle it.
5. Deliver enabled machine interrupts while running U-mode irrespective of
   MSTATUS.MIE: higher-privilege interrupts are globally enabled in U-mode.
6. With no PMP, permit memory access as appropriate for a no-MMU platform.
   If PMP is introduced, allow the boot-time all-memory PMP setup used by Linux.

Merely changing the ECALL cause to 8 is insufficient. Running all userspace in
M-mode would require a separate, carefully audited Linux entry/return port,
not just a device tree or kernel configuration change.

## Cache and upload hazards

The ROM's eviction sweep reads `0x10100000..0x1010ffff`. A Linux image is large
enough to occupy that region, so the ROM sweep is not proof that all kernel
text reached SDRAM. The small entry shim is outside that sweep and starts with
FENCE.I before jumping into Linux. This is useful **only with correct hardware
FENCE.I**. The old RTL accepts the opcode but merely drains its write buffer.

A real FENCE.I must also synchronize executable code loaded at runtime:
initramfs decompression, flat executable loading, and signal trampolines.
Disabling one early fence or doing a one-time ROM eviction does not fix this.
An uncached-memory hardware bring-up configuration can be an alternative only
if both fetch and data/write-buffer ordering satisfy the same architectural
contract. The supplied port assumes coherent FENCE.I.

## Verification gates for the hardware follow-up

Before re-synthesis, add/run RTL tests for:

- Every RV32 A operation used by Linux, LR/SC reservation clearing across
  traps/context switches, forward progress, cache hits/misses and buffered stores.
- MRET to U, U ECALL to M, saved MPP=0, and return to the exact user PC/stack.
- Timer interrupt arriving while in U with MIE=0; nested kernel interrupts and
  preserved `mscratch`, `mepc`, and MPIE behavior.
- WFI with pending/future timer interrupts and the legal NOP implementation.
- Store code through D-cache, execute after FENCE.I, change the same cached code,
  execute after another FENCE.I, including pending write-buffer transactions.
- Counter rollover, split comparator writes, MTIP assertion/deassertion.
- PMA mappings matching `board/zcore/zcore.dts`, especially SDRAM execute/write
  permissions and uncached MMIO.

After those pass, synthesize/program only in a separately authorized hardware
session. Passing a generic QEMU Linux boot would not validate these custom RTL
properties or peripherals.

Upstream references: [Linux 6.12.10 entry.S](https://github.com/gregkh/linux/blob/v6.12.10/arch/riscv/kernel/entry.S),
[process.c](https://github.com/gregkh/linux/blob/v6.12.10/arch/riscv/kernel/process.c),
[traps.c](https://github.com/gregkh/linux/blob/v6.12.10/arch/riscv/kernel/traps.c).

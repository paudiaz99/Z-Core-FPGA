# CPU

The board runs RV32IMAC with Zicsr and Zifencei. There is no MMU. Linux uses Machine mode for the kernel and User mode for programs.

Both caches are 32 KiB and two-way, with 16-byte lines. A miss fills the line with one burst. Dirty lines sit in an 8-entry write buffer and drain as bursts. A normal load or store miss does not stop the pipeline. It joins a four-entry miss buffer. Several loads to the same line share one entry. A scoreboard holds instructions that still need a register from a load that has not finished. Set `MSHR_EN` to 0 to block on every miss instead.

How the caches, write buffer and miss buffer work is described in the core repository, in `doc/CACHE.md`.

## What is specific to this board

The SDRAM path turns line bursts into the burst engine. That engine is shared with LCD DMA. Single transfers still use the AXI4-Lite clock crossing. The adapter keeps up to two line reads in flight. A write collects its four data beats and then crosses clocks. Write responses come back in order.

A demand instruction fetch goes out before a data line fill. A prefetch goes last. A write-buffer drain can start the next burst before the previous write response arrives. An uncached store waits for its own response. Reads and writes do not overlap, so a read sees the writes that were issued before it.

`FENCE.I` waits until the miss buffer and the write buffer are empty. It then writes dirty data lines back and invalidates the instruction cache.

## Compressed instructions and returns

The fetch buffer accepts mixed 16-bit and 32-bit instructions, including a 32-bit instruction that crosses a word. The decompressor expands compressed instructions before decode. `mepc` keeps bit 1, because instructions may start on a halfword. `misa` reports C and U.

The branch predictor has a 16-entry return stack. A call through `x1` or `x5` pushes the return address. A return pops it. The stack changes only when the jump leaves the execute stage. A wrong prediction is still corrected there.

## Linux

- `LR`, `SC` and the AMO instructions are implemented.
- `MRET` restores Machine or User mode. A User `ECALL` reports cause 8. A Machine `ECALL` reports cause 11.
- `WFI` is a no-op in Machine mode. In User mode it traps.
- `FENCE` waits for older memory operations. `FENCE.I` is what the kernel uses after it loads new code.
- A stalled branch still lets older write-buffer entries drain. Holding that drain used to deadlock Linux at boot.

## Counters

There are 31 fixed 64-bit counters. On RV32 each one is a low CSR and a high CSR. Machine counters start at `0xb00`. The high halves start at `0xb80`. User-mode read-only aliases start at `0xc00` and `0xc80`.

| Index | Event |
|---|---|
| 0 | Cycles |
| 2 | Retired instructions |
| 3 | Instruction-cache hits |
| 4 | Data-cache hits |
| 5 | Load requests |
| 6 | Store requests |
| 7 | Branch mispredictions |
| 8 | Pipeline flushes |
| 9 | Instruction-cache misses |
| 10 | Memory fetches |
| 11 | Uncached accesses |
| 12 | Data-cache misses |
| 13–31 | Memory system. Names are in the core `doc/CACHE.md` |

An instruction-cache hit or miss is counted when the instruction retires. Their sum is the retired-instruction count. A data-cache miss is counted once per load or store that misses, including a miss filled from the write buffer.

`perf stat -u` uses a second copy of counters 0 and 2–12 that counts only User mode. Counters 13–31 have no User copy, so `-u` is refused for them. There is no overflow interrupt, so `perf record` is not available.

`make test-rtl` runs the RTL suites. `make sim-linux` boots the Linux image in simulation.

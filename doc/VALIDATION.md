# October 10, 2026 release check

This page records the twelve-counter release that was bundled then. It is not the current bitstream. Current fit and board results are in the [README](../README.md).

The Image, vmlinux, entry shim, DTB and bitstream of that release are named in `prebuilt/manifest.json` and `prebuilt/SHA256SUMS`. A later compile does not replace those files.

| Check | Result |
|---|---|
| Quartus 25.1 compile | Passed, 0 errors |
| Python image and project checks | 16 passed |
| CPU and cache control suite | 548 passed |
| Trap and privilege | 28 passed |
| Linux architecture | 24 passed |
| Write-buffer drain while a branch is stalled | 4 passed |
| Data-cache counters | 10 passed |
| User and kernel counters | 12 passed |
| Bootloader examples and Pong | Passed |
| Bare-metal benchmarks, including CoreMark | Passed |
| Linux image on the CPU RTL | Reached a root shell, `perf list` and `perf stat` |

The Linux simulation printed `DCACHE_USER_PERF_SIM_OK`. A short `/bin/true` under `perf stat` is a counter check, not a benchmark.

That simulation uses an ideal AXI memory. It does not check the SDRAM or the clock crossing.

On the board, with the previous eleven-counter bitstream, Linux reached a root shell. DOOM drew to VGA. The 6 MiB zone started after other programs had split the free memory.

```sh
make test
make test-rtl
(cd prebuilt && sha256sum -c SHA256SUMS)
./scripts/reboot.py --dry-run
```

These simulation-only models come from Harness R9's retained board-repair
fixture, also used to validate the R13 shared SDRAM transport:
`Z-Core-Agentic-Harness/runs/emerald-direct332-20261018-v1/hardware-bundle-20261023-v1/sol-board-repair-r9/engineering-r9/sim/`.

The FIFO and PLL models replace vendor simulation primitives. The SDRAM model
covers the low 8 MiB and models actual command/data timing, refresh and page
bursts. These files are never included in the Quartus source list.

`../lcd-dma-cdc.v` is the retained R3 independent reset-boundary matrix fixture.
The new LCD fixtures exercise the shipped Linux reader, queue and transport.

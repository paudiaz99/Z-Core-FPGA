//=============================================================================
// Behavioral replacement for the Altera sdram_pll0 (altpll) megafunction —
// SIMULATION ONLY (never synthesized, never copied into a canonical repo).
//=============================================================================
// Configuration being modeled (from sdram_pll0.v retrieval info):
//   inclk0 = 50 MHz, c0 = 100 MHz multiply-by-2 phase 0 deg,
//   c1 = 100 MHz phase -3 ns (leads c0 by 3 ns), locked = 1.
// The real PLL locks c0 rising edges near inclk0 rising edges; here c0 is
// aligned to inclk0 rising edges (testbench drives inclk0 rising at
// 10,30,50… ns; c0 rising at 10,20,30… ns) which keeps the 2:1 relationship,
// avoids delta-cycle coincidence in the 50<->100 MHz CDC bridge, and is inside
// the synchronizer tolerance the real design already tolerates.
//=============================================================================
`timescale 1ns/1ps

module sdram_pll0 (
    input  wire areset,
    input  wire inclk0,
    output wire c0,
    output wire c1,
    output wire locked
);
    reg c0r = 1'b0;
    initial begin
        #5;                     // after initial #5 + loop #5, first rise t=10ns
        forever #5 c0r = ~c0r;
    end
    assign c0 = c0r;

    // c1: 100 MHz, leads c0 by 3 ns, matching clk1_phase_shift=-3000 ps.
    reg c1r = 1'b0;
    initial begin
        #7; c1r = 1;
        forever #5 c1r = ~c1r;
    end
    assign c1 = c1r;

    assign locked = 1'b1;
    // areset unconnected in sdram_axi_top (tri0 in the blackbox) — ignored.
endmodule

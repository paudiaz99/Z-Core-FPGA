`ifndef Z_CORE_PMA_MAP_VH
`define Z_CORE_PMA_MAP_VH

localparam integer PMA_NUM_REGIONS = 6;

localparam [31:0] PMA_REGION0_BASE  = 32'h0000_0000;
localparam [31:0] PMA_REGION0_MASK  = 32'h03FF_FFFF;
localparam [4:0]  PMA_REGION0_PERMS = 5'b0_1_1_1_1;

localparam [31:0] PMA_REGION1_BASE  = 32'h0400_0000;
localparam [31:0] PMA_REGION1_MASK  = 32'h0000_0FFF;
localparam [4:0]  PMA_REGION1_PERMS = 5'b1_0_1_1_0;

localparam [31:0] PMA_REGION2_BASE  = 32'h0400_1000;
localparam [31:0] PMA_REGION2_MASK  = 32'h0000_0FFF;
localparam [4:0]  PMA_REGION2_PERMS = 5'b1_0_1_1_0;

localparam [31:0] PMA_REGION3_BASE  = 32'h0400_2000;
localparam [31:0] PMA_REGION3_MASK  = 32'h0000_0FFF;
localparam [4:0]  PMA_REGION3_PERMS = 5'b1_0_1_1_0;

localparam [31:0] PMA_REGION4_BASE  = 32'h0400_3000;
localparam [31:0] PMA_REGION4_MASK  = 32'h0000_0FFF;
localparam [4:0]  PMA_REGION4_PERMS = 5'b1_0_1_1_0;

localparam [31:0] PMA_REGION5_BASE  = 32'h1000_0000;
localparam [31:0] PMA_REGION5_MASK  = 32'h03FF_FFFF;
localparam [4:0]  PMA_REGION5_PERMS = 5'b0_1_1_1_1;

`endif

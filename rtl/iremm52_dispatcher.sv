//  Copyright (C) 2026 Rodimus
// Based on MAME m52.cpp, m57.cpp, m58.cpp, travrusa.cpp (Nicola Salmoria, Phil Stroffolino, Lee Taylor, BSD-3-Clause)
// Based on MAME m62.cpp, m62_v.cpp (smf, David Haywood, BSD-3-Clause)
// Based on MAME spartanxtec.cpp (David Haywood, BSD-3-Clause)
// Based on MAME m63.cpp, olibochu.cpp (Nicola Salmoria, BSD-3-Clause)

module iremm52_dispatcher
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic  [3:0] rom_dec,
    input  logic  [7:0] game_flags2,
    input  logic [47:0][7:0] rom_rgn,
    output logic        ce_pix,

    input  logic  [7:0] in0,
    input  logic  [7:0] in1,
    input  logic  [7:0] in2,
    input  logic  [7:0] dsw1,
    input  logic  [7:0] dsw2,
    input  logic  [7:0] in5,

    input  logic [24:0] ioctl_addr,
    input  logic  [7:0] ioctl_dout,
    input  logic        ioctl_wr0,

    // ddr_rom row port (graphics ROM rows from the DDR3 copy of index 0)
    output logic        rom_row_req,
    output logic [24:0] rom_row_addr,
    input  logic [63:0] rom_row_q,
    input  logic        rom_row_rdy,

    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic  [7:0] video_r,
    output logic  [7:0] video_g,
    output logic  [7:0] video_b,
    output logic        video_hs,
    output logic        video_vs,
    output logic        video_hblank,
    output logic        video_vblank,

    output logic signed [15:0] audio,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write
);

/////////////////////////////  Shared CPU / sound chip pool  /////////////////////////////

chip_pool_pkg::z80pa_i_t z80pa_0_i;
chip_pool_pkg::z80pa_o_t z80pa_0_o;

wire [15:0] z80pa_0_a;
wire  [7:0] z80pa_0_do;
wire        z80pa_0_m1_n, z80pa_0_mreq_n, z80pa_0_iorq_n, z80pa_0_rd_n, z80pa_0_wr_n, z80pa_0_rfsh_n;

t80sv_T80pa #(.Mode(0)) z80pa_0
(
    .RESET_n (~reset & z80pa_0_i.reset_n), .CLK(clk), .CEN_p(z80pa_0_i.cen_p), .CEN_n(z80pa_0_i.cen_n),
    .WAIT_n  (z80pa_0_i.wait_n), .INT_n(z80pa_0_i.int_n), .NMI_n(z80pa_0_i.nmi_n), .BUSRQ_n(1'b1),
    .M1_n(z80pa_0_m1_n), .MREQ_n(z80pa_0_mreq_n), .IORQ_n(z80pa_0_iorq_n), .RD_n(z80pa_0_rd_n), .WR_n(z80pa_0_wr_n),
    .RFSH_n(z80pa_0_rfsh_n), .HALT_n(), .BUSAK_n(), .OUT0(1'b0), .A(z80pa_0_a), .DI(z80pa_0_i.di), .DO(z80pa_0_do),
    .R800_mode(1'b0), .REG(), .DIRSet(1'b0), .DIR(212'd0)
);

assign z80pa_0_o.a = z80pa_0_a;           assign z80pa_0_o.dout = z80pa_0_do;
assign z80pa_0_o.m1_n = z80pa_0_m1_n;     assign z80pa_0_o.mreq_n = z80pa_0_mreq_n; assign z80pa_0_o.iorq_n = z80pa_0_iorq_n;
assign z80pa_0_o.rd_n = z80pa_0_rd_n;     assign z80pa_0_o.wr_n = z80pa_0_wr_n;     assign z80pa_0_o.rfsh_n = z80pa_0_rfsh_n;

// z80pa_1: Spartan X (Tecfri) sound CPU; held in reset while another board runs
chip_pool_pkg::z80pa_i_t z80pa_1_i;
chip_pool_pkg::z80pa_o_t z80pa_1_o;

wire [15:0] z80pa_1_a;
wire  [7:0] z80pa_1_do;
wire        z80pa_1_m1_n, z80pa_1_mreq_n, z80pa_1_iorq_n, z80pa_1_rd_n, z80pa_1_wr_n, z80pa_1_rfsh_n;

t80sv_T80pa #(.Mode(0)) z80pa_1
(
    .RESET_n (~reset & z80pa_1_i.reset_n), .CLK(clk), .CEN_p(z80pa_1_i.cen_p), .CEN_n(z80pa_1_i.cen_n),
    .WAIT_n  (z80pa_1_i.wait_n), .INT_n(z80pa_1_i.int_n), .NMI_n(z80pa_1_i.nmi_n), .BUSRQ_n(1'b1),
    .M1_n(z80pa_1_m1_n), .MREQ_n(z80pa_1_mreq_n), .IORQ_n(z80pa_1_iorq_n), .RD_n(z80pa_1_rd_n), .WR_n(z80pa_1_wr_n),
    .RFSH_n(z80pa_1_rfsh_n), .HALT_n(), .BUSAK_n(), .OUT0(1'b0), .A(z80pa_1_a), .DI(z80pa_1_i.di), .DO(z80pa_1_do),
    .R800_mode(1'b0), .REG(), .DIRSet(1'b0), .DIR(212'd0)
);

assign z80pa_1_o.a = z80pa_1_a;           assign z80pa_1_o.dout = z80pa_1_do;
assign z80pa_1_o.m1_n = z80pa_1_m1_n;     assign z80pa_1_o.mreq_n = z80pa_1_mreq_n; assign z80pa_1_o.iorq_n = z80pa_1_iorq_n;
assign z80pa_1_o.rd_n = z80pa_1_rd_n;     assign z80pa_1_o.wr_n = z80pa_1_wr_n;     assign z80pa_1_o.rfsh_n = z80pa_1_rfsh_n;

// m6803_0: sound CPU, MC6803 (chips-repo m6800sv, MODEL "MC6803")
chip_pool_pkg::m680x_i_t m6803_0_i;
chip_pool_pkg::m680x_o_t m6803_0_o;
logic [10:0] m6803_0_rom_a;
m6800sv #(.MODEL("MC6803")) m6803_0
(
    .clk(clk), .cen4(m6803_0_i.cen4), .reset_n(m6803_0_i.reset_n), .halt_n(m6803_0_i.halt_n),
    .mr(m6803_0_i.mr), .re(m6803_0_i.re), .irq_n(m6803_0_i.irq_n), .nmi_n(m6803_0_i.nmi_n), .d(m6803_0_i.d),
    .a(m6803_0_o.a), .dout(m6803_0_o.dout), .rw(m6803_0_o.rw), .vma(m6803_0_o.vma), .ba(m6803_0_o.ba),
    .e(m6803_0_o.e), .q(m6803_0_o.q), .x_cs(m6803_0_o.x_cs), .rom_a(m6803_0_rom_a), .rom_d(m6803_0_i.rom_d),
    .p1_in(m6803_0_i.p1_in), .p2_in(m6803_0_i.p2_in[4:0]), .p3_in(m6803_0_i.p3_in), .p4_in(m6803_0_i.p4_in),
    .is3_n(m6803_0_i.is3_n), .p1_out(m6803_0_o.p1_out), .p1_ddr(m6803_0_o.p1_ddr),
    .p2_out(m6803_0_o.p2_out[4:0]), .p2_ddr(m6803_0_o.p2_ddr[4:0]), .p3_out(m6803_0_o.p3_out),
    .p3_ddr(m6803_0_o.p3_ddr), .p4_out(m6803_0_o.p4_out), .p4_ddr(m6803_0_o.p4_ddr), .os3_n(m6803_0_o.os3_n),
    .mode()
);
assign m6803_0_o.rom_a = {3'b000, m6803_0_rom_a};
assign m6803_0_o.p2_out[7:5] = 3'b000;  assign m6803_0_o.p2_ddr[7:5] = 3'b000;
assign m6803_0_o.p5_out = 8'h00;  assign m6803_0_o.p6_out = 8'h00;  assign m6803_0_o.p7_out = 8'h00;
assign m6803_0_o.p5_ddr = 8'h00;  assign m6803_0_o.p6_ddr = 8'h00;  assign m6803_0_o.p7_ddr = 8'h00;

chip_pool_pkg::ay8910_i_t [2:0] ay_i;
chip_pool_pkg::ay8910_o_t [2:0] ay_o;

// ay_0 = 45M AY-3-8910 (port A read = sound latch, port B write = MSM5205 control), ay_1 = 45L (port A write = drum triggers).
// Default tables (legacy output, 1K loads): the board applies its own 470 ohm load curve to ch_idx
ay8910sv_fleet #(.PORTA_PINS(1'b1)) ay_0 (.clk(clk), .i(ay_i[0]), .o(ay_o[0]));
ay8910sv_fleet                      ay_1 (.clk(clk), .i(ay_i[1]), .o(ay_o[1]));
// ay_2: Spartan X (Tecfri) third PSG, AY-3-8912 (ay_0 / ay_1 are its other two there)
ay8910sv_fleet #(.TYPE(1))          ay_2 (.clk(clk), .i(ay_i[2]), .o(ay_o[2]));

chip_pool_pkg::msm5205_i_t [1:0] msm5205_i;
chip_pool_pkg::msm5205_o_t [1:0] msm5205_o;
genvar mi;
generate
    for (mi = 0; mi < 2; mi = mi + 1) begin : g_msm5205
        wire signed [11:0] signal;
        msm5205 msm
        (
            .clk(clk), .step(msm5205_i[mi].step), .rst(msm5205_i[mi].rst), .data(msm5205_i[mi].data), .signal(signal)
        );
        assign msm5205_o[mi].signal = signal;
    end
endgenerate

// mcs48_0: M63 sound CPU, 8039 (chips-repo t48sv); held in reset while another board runs
chip_pool_pkg::mcs48_i_t mcs48_0_i;
chip_pool_pkg::mcs48_o_t mcs48_0_o;
t48sv_mcs48_pool #(.RAM_AW(7)) mcs48_0 (.clk(clk), .i(mcs48_0_i), .o(mcs48_0_o));

// hc55516_0: Oli-Boo-Chu CVSD decoder (HC-55536 on the board)
chip_pool_pkg::hc55516_i_t hc55516_0_i;
chip_pool_pkg::hc55516_o_t hc55516_0_o;
hc55516 hc55516_0
(
    .clk(clk), .rst(hc55516_0_i.rst), .cvsd_clk(hc55516_0_i.cvsd_clk), .digit(hc55516_0_i.digit), .out(hc55516_0_o.out)
);

/////////////////////////////  Shared ROM blocks  /////////////////////////////

logic [16:0] rom0_aa, rom0_ab;
logic  [7:0] rom0_qa, rom0_qb;
logic [11:0] rom1_aa, rom1_ab;
logic  [7:0] rom1_qa, rom1_qb;
logic [17:0] main_rom_a, snd_rom_a;
logic [15:0] rom2_aa;
logic  [7:0] rom2_qa;
logic        rom2_sel_d = 1'b0;
logic  [7:0] main_rom_q, snd_rom_q;
logic        rom_tog = 1'b0, rom_tog_d = 1'b0;
always_ff @(posedge clk) begin
    rom_tog   <= ~rom_tog;
    rom_tog_d <= rom_tog;
    rom2_sel_d <= rom_tog ? snd_rom_a[17] : main_rom_a[17];
    if (rom_tog_d) snd_rom_q <= rom2_sel_d ? rom2_qa : rom0_qa;
    else           main_rom_q <= rom2_sel_d ? rom2_qa : rom0_qa;
end
assign rom0_aa = rom_tog ? snd_rom_a[16:0] : main_rom_a[16:0];
assign rom2_aa = rom_tog ? snd_rom_a[15:0] : main_rom_a[15:0];

wire ld_rom0 = ioctl_wr0 && ioctl_addr[24:17] == 8'd0;
wire ld_rom1 = ioctl_wr0 && ioctl_addr[24:12] == 13'h20;
wire ld_rom2 = ioctl_wr0 && ioctl_addr[24:16] == 9'h003;

dpram_dc #(.widthad_a(17)) rom0
(
    .clock_a(clk), .address_a(ld_rom0 ? ioctl_addr[16:0] : rom0_aa), .data_a(ioctl_dout), .wren_a(ld_rom0), .q_a(rom0_qa),
    .clock_b(clk), .address_b(rom0_ab), .data_b(8'd0), .wren_b(1'b0), .q_b(rom0_qb)
);

// rom2: code past 128K (M62 Kid Niki / Spelunker II sound CPU), store addresses 0x30000-0x3FFFF
dpram_dc #(.widthad_a(16)) rom2
(
    .clock_a(clk), .address_a(ld_rom2 ? ioctl_addr[15:0] : rom2_aa), .data_a(ioctl_dout), .wren_a(ld_rom2), .q_a(rom2_qa),
    .clock_b(clk), .address_b(16'd0), .data_b(8'd0), .wren_b(1'b0), .q_b()
);

dpram_dc #(.widthad_a(12)) rom1
(
    .clock_a(clk), .address_a(ld_rom1 ? ioctl_addr[11:0] : rom1_aa), .data_a(ioctl_dout), .wren_a(ld_rom1), .q_a(rom1_qa),
    .clock_b(clk), .address_b(rom1_ab), .data_b(8'd0), .wren_b(1'b0), .q_b(rom1_qb)
);

// graphics ROM rows from DDR3: board clients round robin onto ddr_rom's row port (0 = tiles, 1 = sprites,
// 2 = Beyond Kung-Fu MCU stand-in data ROM, 3 unused)
logic  [1:0]       gr_req, gr_gnt, gr_rdy;
logic [1:0][24:0]  gr_addr;
logic [63:0]       gr_q;
logic  [3:0]       rr_req, rr_gnt, rr_rdy;
logic [3:0][24:0]  rr_addr;
logic              mcu_req;
logic [24:0]       mcu_addr;
assign rr_req  = {1'b0, mcu_req, gr_req};            // mcu_req only from a running Beyond Kung-Fu
assign rr_addr = {25'd0, mcu_addr, gr_addr};
assign gr_gnt  = rr_gnt[1:0];
assign gr_rdy  = rr_rdy[1:0];
rom_rows #(.N(4), .INFL(8)) rom_rows
(
    .clk(clk), .reset(reset), .req(rr_req), .addr(rr_addr), .gnt(rr_gnt), .rdy(rr_rdy), .q(gr_q),
    .row_req(rom_row_req), .row_addr(rom_row_addr), .row_q(rom_row_q), .row_rdy(rom_row_rdy)
);

/////////////////////////////  Shared RAM pool  /////////////////////////////

logic [11:0] wram_aa, wram_ab, xram_aa, xram_ab;
logic [13:0] vram_aa, vram_ab;
logic  [7:0] xram_db;
logic        xram_wb;
logic  [9:0] sram_aa, sram_ab;
logic  [8:0] lb0_aa, lb0_ab, lb1_aa, lb1_ab, tb_aa, tb_ab;
logic  [7:0] wram_da, vram_da, xram_da, sram_da, lb0_da, lb1_da;
logic        wram_wa, vram_wa, xram_wa, sram_wa, lb0_wa, lb1_wa;
logic  [7:0] wram_qa, wram_qb, vram_qa, vram_qb, xram_qa, xram_qb, sram_qa, sram_qb, lb0_qa, lb0_qb, lb1_qa, lb1_qb;
logic  [7:0] tb_da, tb0_qb, tb1_qb, tx_da, tx0_qb, tx1_qb;
logic  [1:0] tb_wa;
logic        lb0_wb, lb1_wb;
assign wram_ab = '0;

// board selects (used by the pool wiring below)
wire m58_sel  = variant == 8'd3;
wire trav_sel = variant >= 8'd4 && variant <= 8'd6;
wire m57_sel  = variant == 8'd2;
wire m62_sel  = (variant >= 8'd7 && variant <= 8'd18) || variant == 8'd20;   // 20 = Beyond Kung-Fu
wire sxt_sel  = variant == 8'd19;
wire m63_sel  = variant >= 8'd21 && variant <= 8'd23;
wire olb_sel  = variant == 8'd24 || variant == 8'd25;
wire m52_sel  = ~m58_sel & ~trav_sel & ~m57_sel & ~m62_sel & ~sxt_sel & ~m63_sel & ~olb_sel;

localparam RAM_BLOCKS = 10;
ram_pool_pkg::pram_i_t [RAM_BLOCKS-1:0] pool_i;
ram_pool_pkg::pram_o_t [RAM_BLOCKS-1:0] pool_o;

assign pool_i[0].a_addr = {4'd0, wram_aa}; assign pool_i[0].a_d = wram_da; assign pool_i[0].a_we = wram_wa;
assign pool_i[0].b_addr = {4'd0, wram_ab}; assign pool_i[0].b_d = 8'd0;    assign pool_i[0].b_we = 1'b0;
assign pool_i[1].a_addr = {2'd0, vram_aa}; assign pool_i[1].a_d = vram_da; assign pool_i[1].a_we = vram_wa;
assign pool_i[1].b_addr = {2'd0, vram_ab}; assign pool_i[1].b_d = 8'd0;    assign pool_i[1].b_we = 1'b0;
assign pool_i[2].a_addr = {4'd0, xram_aa}; assign pool_i[2].a_d = xram_da; assign pool_i[2].a_we = xram_wa;
assign pool_i[2].b_addr = {4'd0, xram_ab}; assign pool_i[2].b_d = xram_db; assign pool_i[2].b_we = xram_wb;
assign pool_i[3].a_addr = {6'd0, sram_aa}; assign pool_i[3].a_d = sram_da; assign pool_i[3].a_we = sram_wa;
assign pool_i[3].b_addr = {6'd0, sram_ab}; assign pool_i[3].b_d = 8'd0;    assign pool_i[3].b_we = 1'b0;
assign pool_i[4].a_addr = {7'd0, lb0_aa};  assign pool_i[4].a_d = lb0_da;  assign pool_i[4].a_we = lb0_wa;
assign pool_i[4].b_addr = {7'd0, lb0_ab};  assign pool_i[4].b_d = 8'd0;    assign pool_i[4].b_we = lb0_wb;
assign pool_i[5].a_addr = {7'd0, lb1_aa};  assign pool_i[5].a_d = lb1_da;  assign pool_i[5].a_we = lb1_wa;
assign pool_i[5].b_addr = {7'd0, lb1_ab};  assign pool_i[5].b_d = 8'd0;    assign pool_i[5].b_we = lb1_wb;
assign {wram_qa, wram_qb} = {pool_o[0].a_q, pool_o[0].b_q};
assign {vram_qa, vram_qb} = {pool_o[1].a_q, pool_o[1].b_q};
assign {xram_qa, xram_qb} = {pool_o[2].a_q, pool_o[2].b_q};
assign {sram_qa, sram_qb} = {pool_o[3].a_q, pool_o[3].b_q};
assign {lb0_qa, lb0_qb}   = {pool_o[4].a_q, pool_o[4].b_q};
assign {lb1_qa, lb1_qb}   = {pool_o[5].a_q, pool_o[5].b_q};
// blocks 6 / 7: tile line buffers (M62), A = renderer write, B = display read
assign pool_i[6].a_addr = {7'd0, tb_aa};  assign pool_i[6].a_d = tb_da;   assign pool_i[6].a_we = tb_wa[0];
assign pool_i[6].b_addr = {7'd0, tb_ab};  assign pool_i[6].b_d = 8'd0;    assign pool_i[6].b_we = 1'b0;
assign pool_i[7].a_addr = {7'd0, tb_aa};  assign pool_i[7].a_d = tb_da;   assign pool_i[7].a_we = tb_wa[1];
assign pool_i[7].b_addr = {7'd0, tb_ab};  assign pool_i[7].b_d = 8'd0;    assign pool_i[7].b_we = 1'b0;
assign tb0_qb = pool_o[6].b_q;
assign tb1_qb = pool_o[7].b_q;
// blocks 8 / 9: tile line buffer extra bits (M62: text / front / colour bit 5), same ports as 6 / 7
// Oli-Boo-Chu: blocks 8 / 9 are its tile row cache banks instead (cc_*)
logic  [8:0] cc_aa, cc_ab;
logic  [7:0] cc_da;
logic  [1:0] cc_wa;
assign pool_i[8].a_addr = {7'd0, olb_sel ? cc_aa : tb_aa};  assign pool_i[8].a_d = olb_sel ? cc_da : tx_da;
assign pool_i[8].a_we   = olb_sel ? cc_wa[0] : tb_wa[0];
assign pool_i[8].b_addr = {7'd0, olb_sel ? cc_ab : tb_ab};  assign pool_i[8].b_d = 8'd0;    assign pool_i[8].b_we = 1'b0;
assign pool_i[9].a_addr = {7'd0, olb_sel ? cc_aa : tb_aa};  assign pool_i[9].a_d = olb_sel ? cc_da : tx_da;
assign pool_i[9].a_we   = olb_sel ? cc_wa[1] : tb_wa[1];
assign pool_i[9].b_addr = {7'd0, olb_sel ? cc_ab : tb_ab};  assign pool_i[9].b_d = 8'd0;    assign pool_i[9].b_we = 1'b0;
assign tx0_qb = pool_o[8].b_q;
assign tx1_qb = pool_o[9].b_q;

genvar rp;
generate
    for (rp = 0; rp < RAM_BLOCKS; rp++) begin : rpool
        localparam AW = (rp == 1) ? 14 : (rp < 3) ? 12 : (rp == 3) ? 10 : 9;
        dpram_dc #(.widthad_a(AW)) ram
        (
            .clock_a(clk), .address_a(pool_i[rp].a_addr[AW-1:0]), .data_a(pool_i[rp].a_d), .wren_a(pool_i[rp].a_we),
            .q_a(pool_o[rp].a_q),
            .clock_b(clk), .address_b(pool_i[rp].b_addr[AW-1:0]), .data_b(pool_i[rp].b_d), .wren_b(pool_i[rp].b_we),
            .q_b(pool_o[rp].b_q)
        );
    end
endgenerate

/////////////////////////////  Boards  /////////////////////////////


chip_pool_pkg::z80pa_i_t bd_cpu_i[8];
logic [16:0] bd_main_rom_a[8];
logic [11:0] bd_pal_a[8], bd_clut_a[8];
logic [11:0] bd_wram_a[8], bd_vram_aa[8], bd_vram_ab[8], bd_xram_aa[8], bd_xram_ab[8];
logic  [8:0] bd_sram_aa[8], bd_sram_ab[8], bd_lb_aa[8], bd_lb_ab[8];
logic  [7:0] bd_wram_d[8], bd_vram_da[8], bd_sram_da[8], bd_xram_da[8], bd_lb_da[8], bd_snd_cmd[8], bd_hs_q[8];
logic        bd_wram_we[8], bd_vram_wa[8], bd_sram_wa[8], bd_xram_wa[8], bd_snd_wr[8], bd_ce_pix[8];
logic  [1:0] bd_lb_wa[8], bd_lb_wb[8];
logic  [7:0] bd_r[8], bd_g[8], bd_b[8];
logic        bd_hs[8], bd_vs[8], bd_hbl[8], bd_vbl[8];
assign {bd_xram_aa[2], bd_xram_ab[2], bd_xram_da[2], bd_xram_wa[2]} = '0;
assign bd_main_rom_a[4] = '0;
assign {bd_vram_aa[4], bd_vram_ab[4]} = '0;
logic [17:0] m62_rom_a;
logic [13:0] m62_vram_aa, m62_vram_ab;
logic  [7:0] m62_xram_db;
logic        m62_xram_wb;
assign {bd_main_rom_a[5], bd_clut_a[5]} = '0;
assign {bd_sram_aa[5], bd_sram_ab[5], bd_xram_ab[5]} = '0;
logic [17:0] sxt_rom_a, sxt_snd_rom_a;
logic  [9:0] sxt_sram_aa, sxt_sram_ab;
// DDR3 row clients and tile line buffers (pool 6-9), per board
logic  [1:0]      bd_gr_req[8];
logic [1:0][24:0] bd_gr_addr[8];
logic  [8:0]      bd_tb_aa[8], bd_tb_ab[8];
logic  [7:0]      bd_tb_da[8], bd_tx_da[8];
logic  [1:0]      bd_tb_wa[8];
assign {bd_tx_da[1], bd_tx_da[2], bd_tx_da[3]} = '0;
chip_pool_pkg::z80pa_i_t sxt_snd_cpu_i;
chip_pool_pkg::ay8910_i_t [1:0] irem_ay_i;
chip_pool_pkg::ay8910_i_t [2:0] sxt_ay_i;
logic signed [15:0] irem_audio, sxt_audio, m63_audio, olb_audio;
logic [17:0] irem_snd_rom_a;
// M63 (slot 6) / Oli-Boo-Chu (slot 7): sound chips, code store port B, 10-bit sprite RAM ports
chip_pool_pkg::mcs48_i_t m63_snd_i;
chip_pool_pkg::ay8910_i_t [1:0] m63_ay_i;
chip_pool_pkg::z80pa_i_t olb_snd_cpu_i;
chip_pool_pkg::ay8910_i_t olb_ay_i;
chip_pool_pkg::hc55516_i_t olb_cvsd_i;
logic [17:0] m63_rom_a, m63_snd_rom_a, olb_rom_a, olb_snd_rom_a;
logic [16:0] m63_rb_a, olb_rb_a;
logic  [9:0] m63_sram_aa, m63_sram_ab, olb_sram_aa, olb_sram_ab;
assign bd_main_rom_a[6] = m63_rom_a[16:0];
assign bd_main_rom_a[7] = olb_rom_a[16:0];
assign {bd_sram_aa[6], bd_sram_ab[6]} = {m63_sram_aa[8:0], m63_sram_ab[8:0]};
assign {bd_sram_aa[7], bd_sram_ab[7]} = {olb_sram_aa[8:0], olb_sram_ab[8:0]};
assign {bd_clut_a[6], bd_xram_aa[6], bd_xram_ab[6], bd_xram_da[6], bd_xram_wa[6]} = '0;
assign {bd_xram_ab[7], bd_tx_da[7]} = '0;
assign {bd_snd_wr[6], bd_snd_cmd[6], bd_snd_wr[7], bd_snd_cmd[7]} = '0;

m52_board m52
(
    .clk(clk), .reset(reset), .pause(pause & m52_sel), .alpha1v(variant == 8'd1), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[0]), .video_r(bd_r[0]), .video_g(bd_g[0]), .video_b(bd_b[0]),
    .video_hs(bd_hs[0]), .video_vs(bd_vs[0]), .video_hblank(bd_hbl[0]), .video_vblank(bd_vbl[0]),
    .cpu_i(bd_cpu_i[0]), .cpu_o(z80pa_0_o),
    .cpu_rom_a(bd_main_rom_a[0]), .cpu_rom_q(main_rom_q),
    .gr_req(bd_gr_req[0]), .gr_addr(bd_gr_addr[0]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .tb_aa(bd_tb_aa[0]), .tb_da(bd_tb_da[0]), .tx_da(bd_tx_da[0]), .tb_wa(bd_tb_wa[0]), .tb_ab(bd_tb_ab[0]),
    .tb_qb0(tb0_qb), .tb_qb1(tb1_qb), .tx_qb0(tx0_qb), .tx_qb1(tx1_qb),
    .pal_a(bd_pal_a[0]), .pal_q(rom1_qb), .clut_a(bd_clut_a[0]), .clut_q(rom1_qa),
    .wram_a(bd_wram_a[0]), .wram_d(bd_wram_d[0]), .wram_we(bd_wram_we[0]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[0]), .vram_da(bd_vram_da[0]), .vram_wa(bd_vram_wa[0]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[0]), .vram_qb(vram_qb),
    .sram_aa(bd_sram_aa[0]), .sram_da(bd_sram_da[0]), .sram_wa(bd_sram_wa[0]), .sram_ab(bd_sram_ab[0]), .sram_qb(sram_qb),
    .xram_aa(bd_xram_aa[0]), .xram_da(bd_xram_da[0]), .xram_wa(bd_xram_wa[0]), .xram_qa(xram_qa),
    .xram_ab(bd_xram_ab[0]), .xram_qb(xram_qb),
    .lb_aa(bd_lb_aa[0]), .lb_da(bd_lb_da[0]), .lb_wa(bd_lb_wa[0]), .lb_ab(bd_lb_ab[0]), .lb_wb(bd_lb_wb[0]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .snd_wr(bd_snd_wr[0]), .snd_cmd(bd_snd_cmd[0]),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[0]), .hs_write(hs_write & m52_sel)
);

m58_board m58
(
    .clk(clk), .reset(reset), .pause(pause & m58_sel), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[1]), .video_r(bd_r[1]), .video_g(bd_g[1]), .video_b(bd_b[1]),
    .video_hs(bd_hs[1]), .video_vs(bd_vs[1]), .video_hblank(bd_hbl[1]), .video_vblank(bd_vbl[1]),
    .cpu_i(bd_cpu_i[1]), .cpu_o(z80pa_0_o),
    .cpu_rom_a(bd_main_rom_a[1]), .cpu_rom_q(main_rom_q),
    .gr_req(bd_gr_req[1]), .gr_addr(bd_gr_addr[1]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .tb_aa(bd_tb_aa[1]), .tb_da(bd_tb_da[1]), .tb_wa(bd_tb_wa[1]), .tb_ab(bd_tb_ab[1]), .tb_qb0(tb0_qb), .tb_qb1(tb1_qb),
    .pal_a(bd_pal_a[1]), .pal_q(rom1_qb), .clut_a(bd_clut_a[1]), .clut_q(rom1_qa),
    .wram_a(bd_wram_a[1]), .wram_d(bd_wram_d[1]), .wram_we(bd_wram_we[1]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[1]), .vram_da(bd_vram_da[1]), .vram_wa(bd_vram_wa[1]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[1]), .vram_qb(vram_qb),
    .sram_aa(bd_sram_aa[1]), .sram_da(bd_sram_da[1]), .sram_wa(bd_sram_wa[1]), .sram_qa(sram_qa),
    .sram_ab(bd_sram_ab[1]), .sram_qb(sram_qb),
    .xram_aa(bd_xram_aa[1]), .xram_da(bd_xram_da[1]), .xram_wa(bd_xram_wa[1]), .xram_ab(bd_xram_ab[1]), .xram_qb(xram_qb),
    .lb_aa(bd_lb_aa[1]), .lb_da(bd_lb_da[1]), .lb_wa(bd_lb_wa[1]), .lb_ab(bd_lb_ab[1]), .lb_wb(bd_lb_wb[1]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .snd_wr(bd_snd_wr[1]), .snd_cmd(bd_snd_cmd[1]),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[1]), .hs_write(hs_write & m58_sel)
);

trav_board trav
(
    .clk(clk), .reset(reset), .pause(pause & trav_sel), .variant(variant), .rom_dec(rom_dec), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[2]), .video_r(bd_r[2]), .video_g(bd_g[2]), .video_b(bd_b[2]),
    .video_hs(bd_hs[2]), .video_vs(bd_vs[2]), .video_hblank(bd_hbl[2]), .video_vblank(bd_vbl[2]),
    .cpu_i(bd_cpu_i[2]), .cpu_o(z80pa_0_o),
    .cpu_rom_a(bd_main_rom_a[2]), .cpu_rom_q(main_rom_q),
    .gr_req(bd_gr_req[2]), .gr_addr(bd_gr_addr[2]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .tb_aa(bd_tb_aa[2]), .tb_da(bd_tb_da[2]), .tb_wa(bd_tb_wa[2]), .tb_ab(bd_tb_ab[2]), .tb_qb0(tb0_qb), .tb_qb1(tb1_qb),
    .pal_a(bd_pal_a[2]), .pal_q(rom1_qb), .clut_a(bd_clut_a[2]), .clut_q(rom1_qa),
    .wram_a(bd_wram_a[2]), .wram_d(bd_wram_d[2]), .wram_we(bd_wram_we[2]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[2]), .vram_da(bd_vram_da[2]), .vram_wa(bd_vram_wa[2]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[2]), .vram_qb(vram_qb),
    .sram_aa(bd_sram_aa[2]), .sram_da(bd_sram_da[2]), .sram_wa(bd_sram_wa[2]), .sram_ab(bd_sram_ab[2]), .sram_qb(sram_qb),
    .lb_aa(bd_lb_aa[2]), .lb_da(bd_lb_da[2]), .lb_wa(bd_lb_wa[2]), .lb_ab(bd_lb_ab[2]), .lb_wb(bd_lb_wb[2]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .snd_wr(bd_snd_wr[2]), .snd_cmd(bd_snd_cmd[2]),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[2]), .hs_write(hs_write & trav_sel)
);

m57_board m57
(
    .clk(clk), .reset(reset), .pause(pause & m57_sel), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[3]), .video_r(bd_r[3]), .video_g(bd_g[3]), .video_b(bd_b[3]),
    .video_hs(bd_hs[3]), .video_vs(bd_vs[3]), .video_hblank(bd_hbl[3]), .video_vblank(bd_vbl[3]),
    .cpu_i(bd_cpu_i[3]), .cpu_o(z80pa_0_o),
    .cpu_rom_a(bd_main_rom_a[3]), .cpu_rom_q(main_rom_q),
    .gr_req(bd_gr_req[3]), .gr_addr(bd_gr_addr[3]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .tb_aa(bd_tb_aa[3]), .tb_da(bd_tb_da[3]), .tb_wa(bd_tb_wa[3]), .tb_ab(bd_tb_ab[3]), .tb_qb0(tb0_qb), .tb_qb1(tb1_qb),
    .pal_a(bd_pal_a[3]), .pal_q(rom1_qb), .clut_a(bd_clut_a[3]), .clut_q(rom1_qa),
    .wram_a(bd_wram_a[3]), .wram_d(bd_wram_d[3]), .wram_we(bd_wram_we[3]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[3]), .vram_da(bd_vram_da[3]), .vram_wa(bd_vram_wa[3]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[3]), .vram_qb(vram_qb),
    .sram_aa(bd_sram_aa[3]), .sram_da(bd_sram_da[3]), .sram_wa(bd_sram_wa[3]), .sram_ab(bd_sram_ab[3]), .sram_qb(sram_qb),
    .xram_aa(bd_xram_aa[3]), .xram_da(bd_xram_da[3]), .xram_wa(bd_xram_wa[3]), .xram_qa(xram_qa),
    .xram_ab(bd_xram_ab[3]), .xram_qb(xram_qb),
    .lb_aa(bd_lb_aa[3]), .lb_da(bd_lb_da[3]), .lb_wa(bd_lb_wa[3]), .lb_ab(bd_lb_ab[3]), .lb_wb(bd_lb_wb[3]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .snd_wr(bd_snd_wr[3]), .snd_cmd(bd_snd_cmd[3]),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[3]), .hs_write(hs_write & m57_sel)
);

m62_board m62
(
    .clk(clk), .reset(reset), .pause(pause & m62_sel), .variant(variant), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[4]), .video_r(bd_r[4]), .video_g(bd_g[4]), .video_b(bd_b[4]),
    .video_hs(bd_hs[4]), .video_vs(bd_vs[4]), .video_hblank(bd_hbl[4]), .video_vblank(bd_vbl[4]),
    .cpu_i(bd_cpu_i[4]), .cpu_o(z80pa_0_o),
    .cpu_rom_a(m62_rom_a), .cpu_rom_q(main_rom_q),
    .pal_a(bd_pal_a[4]), .pal_q(rom1_qb), .clut_a(bd_clut_a[4]), .clut_q(rom1_qa),
    .gr_req(bd_gr_req[4]), .gr_addr(bd_gr_addr[4]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .wram_a(bd_wram_a[4]), .wram_d(bd_wram_d[4]), .wram_we(bd_wram_we[4]), .wram_q(wram_qa),
    .vram_aa(m62_vram_aa), .vram_da(bd_vram_da[4]), .vram_wa(bd_vram_wa[4]), .vram_qa(vram_qa),
    .vram_ab(m62_vram_ab), .vram_qb(vram_qb),
    .xram_aa(bd_xram_aa[4]), .xram_da(bd_xram_da[4]), .xram_wa(bd_xram_wa[4]), .xram_qa(xram_qa),
    .xram_ab(bd_xram_ab[4]), .xram_db(m62_xram_db), .xram_wb(m62_xram_wb), .xram_qb(xram_qb),
    .mcu_req(mcu_req), .mcu_addr(mcu_addr), .mcu_gnt(rr_gnt[2]), .mcu_rdy(rr_rdy[2]),
    .sram_aa(bd_sram_aa[4]), .sram_da(bd_sram_da[4]), .sram_wa(bd_sram_wa[4]), .sram_qa(sram_qa),
    .sram_ab(bd_sram_ab[4]), .sram_qb(sram_qb),
    .lb_aa(bd_lb_aa[4]), .lb_da(bd_lb_da[4]), .lb_wa(bd_lb_wa[4]), .lb_ab(bd_lb_ab[4]), .lb_wb(bd_lb_wb[4]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .tb_aa(bd_tb_aa[4]), .tb_da(bd_tb_da[4]), .tx_da(bd_tx_da[4]), .tb_wa(bd_tb_wa[4]), .tb_ab(bd_tb_ab[4]), .tb_qb0(tb0_qb),
    .tb_qb1(tb1_qb),
    .tx_qb0(tx0_qb), .tx_qb1(tx1_qb),
    .snd_wr(bd_snd_wr[4]), .snd_cmd(bd_snd_cmd[4]),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[4]), .hs_write(hs_write & m62_sel)
);

spartanxtec_board sxt
(
    .clk(clk), .reset(reset), .pause(pause & sxt_sel), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[5]), .video_r(bd_r[5]), .video_g(bd_g[5]), .video_b(bd_b[5]),
    .video_hs(bd_hs[5]), .video_vs(bd_vs[5]), .video_hblank(bd_hbl[5]), .video_vblank(bd_vbl[5]),
    .cpu_i(bd_cpu_i[5]), .cpu_o(z80pa_0_o), .snd_cpu_i(sxt_snd_cpu_i), .snd_cpu_o(z80pa_1_o),
    .ay_i(sxt_ay_i), .ay_o(ay_o), .audio(sxt_audio),
    .cpu_rom_a(sxt_rom_a), .cpu_rom_q(main_rom_q), .snd_rom_a(sxt_snd_rom_a), .snd_rom_q(snd_rom_q),
    .pal_a(bd_pal_a[5]), .pal_q(rom1_qb),
    .gr_req(bd_gr_req[5]), .gr_addr(bd_gr_addr[5]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .wram_a(bd_wram_a[5]), .wram_d(bd_wram_d[5]), .wram_we(bd_wram_we[5]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[5]), .vram_da(bd_vram_da[5]), .vram_wa(bd_vram_wa[5]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[5]), .vram_qb(vram_qb),
    .xram_aa(bd_xram_aa[5]), .xram_da(bd_xram_da[5]), .xram_wa(bd_xram_wa[5]), .xram_qa(xram_qa),
    .sram_aa(sxt_sram_aa), .sram_da(bd_sram_da[5]), .sram_wa(bd_sram_wa[5]), .sram_qa(sram_qa),
    .sram_ab(sxt_sram_ab), .sram_qb(sram_qb),
    .lb_aa(bd_lb_aa[5]), .lb_da(bd_lb_da[5]), .lb_wa(bd_lb_wa[5]), .lb_ab(bd_lb_ab[5]), .lb_wb(bd_lb_wb[5]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .tb_aa(bd_tb_aa[5]), .tb_da(bd_tb_da[5]), .tx_da(bd_tx_da[5]), .tb_wa(bd_tb_wa[5]), .tb_ab(bd_tb_ab[5]), .tb_qb0(tb0_qb),
    .tb_qb1(tb1_qb), .tx_qb0(tx0_qb), .tx_qb1(tx1_qb),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[5]), .hs_write(hs_write & sxt_sel)
);
assign {bd_snd_wr[5], bd_snd_cmd[5]} = '0;

m63_board m63
(
    .clk(clk), .reset(reset), .pause(pause & m63_sel), .variant(variant), .rom_rgn(rom_rgn),
    .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[6]), .video_r(bd_r[6]), .video_g(bd_g[6]), .video_b(bd_b[6]),
    .video_hs(bd_hs[6]), .video_vs(bd_vs[6]), .video_hblank(bd_hbl[6]), .video_vblank(bd_vbl[6]),
    .cpu_i(bd_cpu_i[6]), .cpu_o(z80pa_0_o), .snd_i(m63_snd_i), .snd_o(mcs48_0_o),
    .ay_i(m63_ay_i), .ay_o(ay_o[1:0]), .audio(m63_audio),
    .cpu_rom_a(m63_rom_a), .cpu_rom_q(main_rom_q), .snd_rom_a(m63_snd_rom_a), .snd_rom_q(snd_rom_q),
    .rb_a(m63_rb_a), .rb_q(rom0_qb), .pal_a(bd_pal_a[6]), .pal_q(rom1_qb),
    .gr_req(bd_gr_req[6]), .gr_addr(bd_gr_addr[6]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .wram_a(bd_wram_a[6]), .wram_d(bd_wram_d[6]), .wram_we(bd_wram_we[6]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[6]), .vram_da(bd_vram_da[6]), .vram_wa(bd_vram_wa[6]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[6]), .vram_qb(vram_qb),
    .sram_aa(m63_sram_aa), .sram_da(bd_sram_da[6]), .sram_wa(bd_sram_wa[6]), .sram_ab(m63_sram_ab), .sram_qb(sram_qb),
    .lb_aa(bd_lb_aa[6]), .lb_da(bd_lb_da[6]), .lb_wa(bd_lb_wa[6]), .lb_ab(bd_lb_ab[6]), .lb_wb(bd_lb_wb[6]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .tb_aa(bd_tb_aa[6]), .tb_da(bd_tb_da[6]), .tx_da(bd_tx_da[6]), .tb_wa(bd_tb_wa[6]), .tb_ab(bd_tb_ab[6]),
    .tb_qb0(tb0_qb), .tb_qb1(tb1_qb), .tx_qb0(tx0_qb), .tx_qb1(tx1_qb),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[6]), .hs_write(hs_write & m63_sel)
);

olibochu_board olb
(
    .clk(clk), .reset(reset), .pause(pause & olb_sel), .variant(variant), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2), .in5(in5),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[7]), .video_r(bd_r[7]), .video_g(bd_g[7]), .video_b(bd_b[7]),
    .video_hs(bd_hs[7]), .video_vs(bd_vs[7]), .video_hblank(bd_hbl[7]), .video_vblank(bd_vbl[7]),
    .cpu_i(bd_cpu_i[7]), .cpu_o(z80pa_0_o), .snd_cpu_i(olb_snd_cpu_i), .snd_cpu_o(z80pa_1_o),
    .ay_i(olb_ay_i), .ay_o(ay_o[0]), .cvsd_i(olb_cvsd_i), .cvsd_o(hc55516_0_o), .audio(olb_audio),
    .cpu_rom_a(olb_rom_a), .cpu_rom_q(main_rom_q), .snd_rom_a(olb_snd_rom_a), .snd_rom_q(snd_rom_q),
    .rb_a(olb_rb_a), .rb_q(rom0_qb), .pal_a(bd_pal_a[7]), .pal_q(rom1_qb), .clut_a(bd_clut_a[7]), .clut_q(rom1_qa),
    .gr_req(bd_gr_req[7]), .gr_addr(bd_gr_addr[7]), .gr_gnt(gr_gnt), .gr_rdy(gr_rdy), .gr_q(gr_q),
    .wram_a(bd_wram_a[7]), .wram_d(bd_wram_d[7]), .wram_we(bd_wram_we[7]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[7]), .vram_da(bd_vram_da[7]), .vram_wa(bd_vram_wa[7]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[7]), .vram_qb(vram_qb),
    .xram_aa(bd_xram_aa[7]), .xram_da(bd_xram_da[7]), .xram_wa(bd_xram_wa[7]), .xram_qa(xram_qa),
    .sram_aa(olb_sram_aa), .sram_da(bd_sram_da[7]), .sram_wa(bd_sram_wa[7]), .sram_ab(olb_sram_ab), .sram_qb(sram_qb),
    .lb_aa(bd_lb_aa[7]), .lb_da(bd_lb_da[7]), .lb_wa(bd_lb_wa[7]), .lb_ab(bd_lb_ab[7]), .lb_wb(bd_lb_wb[7]),
    .lb_qb0(lb0_qb), .lb_qb1(lb1_qb),
    .tb_aa(bd_tb_aa[7]), .tb_da(bd_tb_da[7]), .tb_wa(bd_tb_wa[7]), .tb_ab(bd_tb_ab[7]), .tb_qb0(tb0_qb), .tb_qb1(tb1_qb),
    .cc_aa(cc_aa), .cc_da(cc_da), .cc_wa(cc_wa), .cc_ab(cc_ab), .cc_qb0(tx0_qb), .cc_qb1(tx1_qb),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bd_hs_q[7]), .hs_write(hs_write & olb_sel)
);

chip_pool_pkg::mcs48_i_t mcs48_idle;
assign mcs48_idle.reset_n = 1'b0;  assign mcs48_idle.xtal_en = 1'b0;  assign mcs48_idle.int_n = 1'b1;
assign mcs48_idle.t0 = 1'b0;       assign mcs48_idle.t1 = 1'b0;       assign mcs48_idle.p1_in = 8'hFF;
assign mcs48_idle.p2_in = 8'hFF;   assign mcs48_idle.db = 8'hFF;      assign mcs48_idle.pmem_d = 8'h00;
chip_pool_pkg::hc55516_i_t hc55516_idle;
assign hc55516_idle.rst = 1'b1;    assign hc55516_idle.cvsd_clk = 1'b0;  assign hc55516_idle.digit = 1'b0;
assign mcs48_0_i   = m63_sel ? m63_snd_i : mcs48_idle;
assign hc55516_0_i = olb_sel ? olb_cvsd_i : hc55516_idle;

chip_pool_pkg::z80pa_i_t z80_idle;
assign z80_idle.reset_n = 1'b0;  assign z80_idle.cen_p = 1'b0;  assign z80_idle.cen_n = 1'b0;  assign z80_idle.wait_n = 1'b1;
assign z80_idle.int_n = 1'b1;    assign z80_idle.nmi_n = 1'b1;  assign z80_idle.busrq_n = 1'b1; assign z80_idle.di = 8'hFF;
assign z80pa_1_i = sxt_sel ? sxt_snd_cpu_i : olb_sel ? olb_snd_cpu_i : z80_idle;
assign ay_i[1:0] = sxt_sel ? sxt_ay_i[1:0] : m63_sel ? m63_ay_i : olb_sel ? {irem_ay_i[1], olb_ay_i} : irem_ay_i;
assign ay_i[2]   = sxt_ay_i[2];
assign audio     = sxt_sel ? sxt_audio : m63_sel ? m63_audio : olb_sel ? olb_audio : irem_audio;
assign snd_rom_a = sxt_sel ? sxt_snd_rom_a : m63_sel ? m63_snd_rom_a : olb_sel ? olb_snd_rom_a : irem_snd_rom_a;

wire [2:0] bs = olb_sel ? 3'd7 : m63_sel ? 3'd6 : sxt_sel ? 3'd5 : m62_sel ? 3'd4 : m57_sel ? 3'd3 : trav_sel ? 3'd2 : m58_sel ? 3'd1 : 3'd0;
assign z80pa_0_i  = bd_cpu_i[bs];
assign main_rom_a = m62_sel ? m62_rom_a : sxt_sel ? sxt_rom_a : m63_sel ? m63_rom_a : olb_sel ? olb_rom_a :
                    {1'b0, bd_main_rom_a[bs]};
assign rom0_ab    = m63_sel ? m63_rb_a : olb_sel ? olb_rb_a : 17'd0;   // M63 data ROM / samples, Oli-Boo-Chu CVSD
assign gr_req     = bd_gr_req[bs];               // only the running board reaches DDR3
assign gr_addr    = bd_gr_addr[bs];
assign {tb_aa, tb_ab, tb_da, tx_da, tb_wa} = {bd_tb_aa[bs], bd_tb_ab[bs], bd_tb_da[bs], bd_tx_da[bs], bd_tb_wa[bs]};
assign rom1_ab    = bd_pal_a[bs];
assign rom1_aa    = bd_clut_a[bs];
assign {wram_aa, wram_da, wram_wa}          = {bd_wram_a[bs], bd_wram_d[bs], bd_wram_we[bs]};
assign {vram_da, vram_wa} = {bd_vram_da[bs], bd_vram_wa[bs]};
assign vram_aa = m62_sel ? m62_vram_aa : {2'b00, bd_vram_aa[bs]};
assign {xram_db, xram_wb} = m62_sel ? {m62_xram_db, m62_xram_wb} : 9'd0;
assign vram_ab = m62_sel ? m62_vram_ab : {2'b00, bd_vram_ab[bs]};
assign {sram_da, sram_wa} = {bd_sram_da[bs], bd_sram_wa[bs]};
assign sram_aa = sxt_sel ? sxt_sram_aa : m63_sel ? m63_sram_aa : olb_sel ? olb_sram_aa : {1'b0, bd_sram_aa[bs]};
assign sram_ab = sxt_sel ? sxt_sram_ab : m63_sel ? m63_sram_ab : olb_sel ? olb_sram_ab : {1'b0, bd_sram_ab[bs]};
assign {xram_aa, xram_da, xram_wa, xram_ab} = {bd_xram_aa[bs], bd_xram_da[bs], bd_xram_wa[bs], bd_xram_ab[bs]};
assign {lb0_aa, lb1_aa} = {bd_lb_aa[bs], bd_lb_aa[bs]};
assign {lb0_da, lb1_da} = {bd_lb_da[bs], bd_lb_da[bs]};
assign {lb1_wa, lb0_wa} = bd_lb_wa[bs];
assign {lb0_ab, lb1_ab} = {bd_lb_ab[bs], bd_lb_ab[bs]};
assign {lb1_wb, lb0_wb} = bd_lb_wb[bs];
wire       snd_wr  = bd_snd_wr[bs];
wire [7:0] snd_cmd = bd_snd_cmd[bs];
assign hs_data_out = bd_hs_q[bs];
assign ce_pix = bd_ce_pix[bs];
assign {video_r, video_g, video_b} = {bd_r[bs], bd_g[bs], bd_b[bs]};
assign {video_hs, video_vs, video_hblank, video_vblank} = {bd_hs[bs], bd_vs[bs], bd_hbl[bs], bd_vbl[bs]};

// MSM5205 VCK / NMI at 4 kHz, not the drawing's 8 kHz: do not change
irem_sound sound
(
    .clk(clk), .reset(reset | sxt_sel | m63_sel | olb_sel), .pause(pause), .large_map(variant == 8'd3), .m62_map(m62_sel), .msm_mame_map(1'b1),
    .rom_rgn(rom_rgn),
    .cmd_wr(snd_wr), .cmd(snd_cmd),
    .cpu_i(m6803_0_i), .cpu_o(m6803_0_o), .rom_a(irem_snd_rom_a), .rom_q(snd_rom_q),
    .ay_i(irem_ay_i), .ay_o(ay_o[1:0]), .msm_i(msm5205_i), .msm_o(msm5205_o),
    .audio(irem_audio)
);

endmodule

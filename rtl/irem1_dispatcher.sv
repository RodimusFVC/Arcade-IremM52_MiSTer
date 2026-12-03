//  Copyright (C) 2026 Rodimus
// Based on MAME m52.cpp, m57.cpp, m58.cpp, travrusa.cpp (Nicola Salmoria, Phil Stroffolino, Lee Taylor, BSD-3-Clause)

module irem1_dispatcher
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

chip_pool_pkg::ay8910_i_t [1:0] ay_i;
chip_pool_pkg::ay8910_o_t [1:0] ay_o;

// ay_0 = 45M AY-3-8910 (port A read = sound latch, port B write = MSM5205 control), ay_1 = 45L (port A write = drum triggers).
// Default tables (legacy output, 1K loads): the board applies its own 470 ohm load curve to ch_idx
ay8910sv_fleet #(.PORTA_PINS(1'b1)) ay_0 (.clk(clk), .i(ay_i[0]), .o(ay_o[0]));
ay8910sv_fleet                      ay_1 (.clk(clk), .i(ay_i[1]), .o(ay_o[1]));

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

/////////////////////////////  Shared ROM blocks  /////////////////////////////

logic [16:0] rom0_aa, rom0_ab;
logic  [7:0] rom0_qa, rom0_qb;
logic [11:0] rom1_aa, rom1_ab;
logic  [7:0] rom1_qa, rom1_qb;
logic [16:0] main_rom_a, snd_rom_a;
logic  [7:0] main_rom_q, snd_rom_q;
logic        rom_tog = 1'b0, rom_tog_d = 1'b0;
always_ff @(posedge clk) begin
    rom_tog   <= ~rom_tog;
    rom_tog_d <= rom_tog;
    if (rom_tog_d) snd_rom_q <= rom0_qa;
    else           main_rom_q <= rom0_qa;
end
assign rom0_aa = rom_tog ? snd_rom_a : main_rom_a;

wire ld_rom0 = ioctl_wr0 && ioctl_addr[24:17] == 8'd0;
wire ld_rom1 = ioctl_wr0 && ioctl_addr[24:12] == 13'h20;

dpram_dc #(.widthad_a(17)) rom0
(
    .clock_a(clk), .address_a(ld_rom0 ? ioctl_addr[16:0] : rom0_aa), .data_a(ioctl_dout), .wren_a(ld_rom0), .q_a(rom0_qa),
    .clock_b(clk), .address_b(rom0_ab), .data_b(8'd0), .wren_b(1'b0), .q_b(rom0_qb)
);

dpram_dc #(.widthad_a(12)) rom1
(
    .clock_a(clk), .address_a(ld_rom1 ? ioctl_addr[11:0] : rom1_aa), .data_a(ioctl_dout), .wren_a(ld_rom1), .q_a(rom1_qa),
    .clock_b(clk), .address_b(rom1_ab), .data_b(8'd0), .wren_b(1'b0), .q_b(rom1_qb)
);

/////////////////////////////  Shared RAM pool  /////////////////////////////

logic [11:0] wram_aa, wram_ab, vram_aa, vram_ab, xram_aa, xram_ab;
logic  [8:0] sram_aa, sram_ab, lb0_aa, lb0_ab, lb1_aa, lb1_ab;
logic  [7:0] wram_da, vram_da, xram_da, sram_da, lb0_da, lb1_da;
logic        wram_wa, vram_wa, xram_wa, sram_wa, lb0_wa, lb1_wa;
logic  [7:0] wram_qa, wram_qb, vram_qa, vram_qb, xram_qa, xram_qb, sram_qa, sram_qb, lb0_qa, lb0_qb, lb1_qa, lb1_qb;
logic        lb0_wb, lb1_wb;
assign wram_ab = '0;

localparam RAM_BLOCKS = 6;
ram_pool_pkg::pram_i_t [RAM_BLOCKS-1:0] pool_i;
ram_pool_pkg::pram_o_t [RAM_BLOCKS-1:0] pool_o;

assign pool_i[0].a_addr = {4'd0, wram_aa}; assign pool_i[0].a_d = wram_da; assign pool_i[0].a_we = wram_wa;
assign pool_i[0].b_addr = {4'd0, wram_ab}; assign pool_i[0].b_d = 8'd0;    assign pool_i[0].b_we = 1'b0;
assign pool_i[1].a_addr = {4'd0, vram_aa}; assign pool_i[1].a_d = vram_da; assign pool_i[1].a_we = vram_wa;
assign pool_i[1].b_addr = {4'd0, vram_ab}; assign pool_i[1].b_d = 8'd0;    assign pool_i[1].b_we = 1'b0;
assign pool_i[2].a_addr = {4'd0, xram_aa}; assign pool_i[2].a_d = xram_da; assign pool_i[2].a_we = xram_wa;
assign pool_i[2].b_addr = {4'd0, xram_ab}; assign pool_i[2].b_d = 8'd0;    assign pool_i[2].b_we = 1'b0;
assign pool_i[3].a_addr = {7'd0, sram_aa}; assign pool_i[3].a_d = sram_da; assign pool_i[3].a_we = sram_wa;
assign pool_i[3].b_addr = {7'd0, sram_ab}; assign pool_i[3].b_d = 8'd0;    assign pool_i[3].b_we = 1'b0;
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

genvar rp;
generate
    for (rp = 0; rp < RAM_BLOCKS; rp++) begin : rpool
        localparam AW = (rp < 3) ? 12 : 9;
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

wire m58_sel  = variant == 8'd3;
wire trav_sel = variant >= 8'd4 && variant <= 8'd6;
wire m57_sel  = variant == 8'd2;
wire m52_sel  = ~m58_sel & ~trav_sel & ~m57_sel;

chip_pool_pkg::z80pa_i_t bd_cpu_i[4];
logic [16:0] bd_main_rom_a[4], bd_vid_rom_a[4];
logic [11:0] bd_pal_a[4], bd_clut_a[4];
logic [11:0] bd_wram_a[4], bd_vram_aa[4], bd_vram_ab[4], bd_xram_aa[4], bd_xram_ab[4];
logic  [8:0] bd_sram_aa[4], bd_sram_ab[4], bd_lb_aa[4], bd_lb_ab[4];
logic  [7:0] bd_wram_d[4], bd_vram_da[4], bd_sram_da[4], bd_xram_da[4], bd_lb_da[4], bd_snd_cmd[4], bd_hs_q[4];
logic        bd_wram_we[4], bd_vram_wa[4], bd_sram_wa[4], bd_xram_wa[4], bd_snd_wr[4], bd_ce_pix[4];
logic  [1:0] bd_lb_wa[4], bd_lb_wb[4];
logic  [7:0] bd_r[4], bd_g[4], bd_b[4];
logic        bd_hs[4], bd_vs[4], bd_hbl[4], bd_vbl[4];
assign {bd_xram_aa[0], bd_xram_ab[0], bd_xram_da[0], bd_xram_wa[0]} = '0;
assign {bd_xram_aa[2], bd_xram_ab[2], bd_xram_da[2], bd_xram_wa[2]} = '0;

m52_board m52
(
    .clk(clk), .reset(reset), .pause(pause & m52_sel), .alpha1v(variant == 8'd1), .rom_rgn(rom_rgn),
    .in0(in0), .in1(in1), .in2(in2), .dsw1(dsw1), .dsw2(dsw2),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .ce_pix(bd_ce_pix[0]), .video_r(bd_r[0]), .video_g(bd_g[0]), .video_b(bd_b[0]),
    .video_hs(bd_hs[0]), .video_vs(bd_vs[0]), .video_hblank(bd_hbl[0]), .video_vblank(bd_vbl[0]),
    .cpu_i(bd_cpu_i[0]), .cpu_o(z80pa_0_o),
    .cpu_rom_a(bd_main_rom_a[0]), .cpu_rom_q(main_rom_q), .vid_rom_a(bd_vid_rom_a[0]), .vid_rom_q(rom0_qb),
    .pal_a(bd_pal_a[0]), .pal_q(rom1_qb), .clut_a(bd_clut_a[0]), .clut_q(rom1_qa),
    .wram_a(bd_wram_a[0]), .wram_d(bd_wram_d[0]), .wram_we(bd_wram_we[0]), .wram_q(wram_qa),
    .vram_aa(bd_vram_aa[0]), .vram_da(bd_vram_da[0]), .vram_wa(bd_vram_wa[0]), .vram_qa(vram_qa),
    .vram_ab(bd_vram_ab[0]), .vram_qb(vram_qb),
    .sram_aa(bd_sram_aa[0]), .sram_da(bd_sram_da[0]), .sram_wa(bd_sram_wa[0]), .sram_ab(bd_sram_ab[0]), .sram_qb(sram_qb),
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
    .cpu_rom_a(bd_main_rom_a[1]), .cpu_rom_q(main_rom_q), .vid_rom_a(bd_vid_rom_a[1]), .vid_rom_q(rom0_qb),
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
    .cpu_rom_a(bd_main_rom_a[2]), .cpu_rom_q(main_rom_q), .vid_rom_a(bd_vid_rom_a[2]), .vid_rom_q(rom0_qb),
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
    .cpu_rom_a(bd_main_rom_a[3]), .cpu_rom_q(main_rom_q), .vid_rom_a(bd_vid_rom_a[3]), .vid_rom_q(rom0_qb),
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

wire [1:0] bs = m57_sel ? 2'd3 : trav_sel ? 2'd2 : m58_sel ? 2'd1 : 2'd0;
assign z80pa_0_i  = bd_cpu_i[bs];
assign main_rom_a = bd_main_rom_a[bs];
assign rom0_ab    = bd_vid_rom_a[bs];
assign rom1_ab    = bd_pal_a[bs];
assign rom1_aa    = bd_clut_a[bs];
assign {wram_aa, wram_da, wram_wa}          = {bd_wram_a[bs], bd_wram_d[bs], bd_wram_we[bs]};
assign {vram_aa, vram_da, vram_wa, vram_ab} = {bd_vram_aa[bs], bd_vram_da[bs], bd_vram_wa[bs], bd_vram_ab[bs]};
assign {sram_aa, sram_da, sram_wa, sram_ab} = {bd_sram_aa[bs], bd_sram_da[bs], bd_sram_wa[bs], bd_sram_ab[bs]};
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
    .clk(clk), .reset(reset), .pause(pause), .large_map(variant == 8'd3), .msm_mame_map(1'b1), .rom_rgn(rom_rgn),
    .cmd_wr(snd_wr), .cmd(snd_cmd),
    .cpu_i(m6803_0_i), .cpu_o(m6803_0_o), .rom_a(snd_rom_a), .rom_q(snd_rom_q),
    .ay_i(ay_i), .ay_o(ay_o), .msm_i(msm5205_i), .msm_o(msm5205_o),
    .audio(audio)
);

endmodule

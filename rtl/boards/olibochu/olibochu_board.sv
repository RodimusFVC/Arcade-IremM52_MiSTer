//  Copyright (C) 2026 Rodimus
// Based on MAME olibochu.cpp (Nicola Salmoria, BSD-3-Clause)
// Irem M47 (variants 24 olibochu, 25 punchkid: palette half 0x10 / 0x00): Z80, sound Z80 + AY-3-8910 + HC55536 CVSD
// reading the sample ROM at 16 kHz. Video 384 x 256 at 6.144 MHz (256 x 240 shown, 62.5 Hz): one 32 x 32 layer of
// 8 x 8 tiles, 2 planes, per-tile flips, two priorities (bank bit = over sprites); 16 sprites 8 x 8 + 8 sprites
// 16 x 16, 2 planes; colours through the character / sprite lookup PROMs into a 32-entry palette PROM.
// Region slots: 0 main, 1 sound, 2 8 x 8 graphics, 3 16 x 16 graphics (DDR3), 6 CVSD samples (BRAM, code store port B),
// 7 PROMs (palette 0x000, character lookup 0x020, sprite lookup 0x120).

module olibochu_board
(
    input  logic        clk,                // 49.152 MHz
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic [47:0][7:0] rom_rgn,

    input  logic  [7:0] in0, in1, in2, dsw1, dsw2, in5,   // ports IN0 IN1 IN2 DSW0 DSW1 DSW2 (a000-a005)
    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic        ce_pix,
    output logic  [7:0] video_r, video_g, video_b,
    output logic        video_hs, video_vs, video_hblank, video_vblank,

    output chip_pool_pkg::z80pa_i_t   cpu_i,
    input  chip_pool_pkg::z80pa_o_t   cpu_o,
    output chip_pool_pkg::z80pa_i_t   snd_cpu_i,
    input  chip_pool_pkg::z80pa_o_t   snd_cpu_o,
    output chip_pool_pkg::ay8910_i_t  ay_i,
    input  chip_pool_pkg::ay8910_o_t  ay_o,
    output chip_pool_pkg::hc55516_i_t cvsd_i,
    input  chip_pool_pkg::hc55516_o_t cvsd_o,
    output logic signed [15:0] audio,

    output logic [17:0] cpu_rom_a,
    input  logic  [7:0] cpu_rom_q,
    output logic [17:0] snd_rom_a,
    input  logic  [7:0] snd_rom_q,
    output logic [16:0] rb_a,               // code store port B: CVSD samples
    input  logic  [7:0] rb_q,
    output logic [11:0] pal_a,
    input  logic  [7:0] pal_q,
    output logic [11:0] clut_a,
    input  logic  [7:0] clut_q,

    output logic  [1:0] gr_req,             // DDR3 rows: 0 tiles, 1 sprites
    output logic [1:0][24:0] gr_addr,
    input  logic  [1:0] gr_gnt,
    input  logic  [1:0] gr_rdy,
    input  logic [63:0] gr_q,

    output logic [11:0] wram_a,   output logic [7:0] wram_d,  output logic wram_we,  input logic [7:0] wram_q,
    output logic [11:0] vram_aa,  output logic [7:0] vram_da, output logic vram_wa,  input logic [7:0] vram_qa,
    output logic [11:0] vram_ab,                                                     input logic [7:0] vram_qb,
    output logic [11:0] xram_aa,  output logic [7:0] xram_da, output logic xram_wa,  input logic [7:0] xram_qa,
    output logic  [9:0] sram_aa,  output logic [7:0] sram_da, output logic sram_wa,
    output logic  [9:0] sram_ab,                                                     input logic [7:0] sram_qb,
    output logic  [8:0] lb_aa,    output logic [7:0] lb_da,   output logic [1:0] lb_wa,
    output logic  [8:0] lb_ab,                                output logic [1:0] lb_wb,
    input  logic  [7:0] lb_qb0,   input  logic [7:0] lb_qb1,
    output logic  [8:0] tb_aa,    output logic [7:0] tb_da,   output logic [1:0] tb_wa,
    output logic  [8:0] tb_ab,
    input  logic  [7:0] tb_qb0,   input  logic [7:0] tb_qb1,
    output logic  [8:0] cc_aa,    output logic [7:0] cc_da,   output logic [1:0] cc_wa,   // tile row cache (pool 8 / 9)
    output logic  [8:0] cc_ab,
    input  logic  [7:0] cc_qb0,   input  logic [7:0] cc_qb1,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write
);

wire [4:0] pal_half = (variant == 8'd25) ? 5'h00 : 5'h10;   // Punching Kid / Oli-Boo-Chu palette

function automatic [23:0] r16(input [7:0] lo, input [7:0] hi); r16 = {hi, lo, 8'h00}; endfunction
wire [23:0] main_base = r16(rom_rgn[0],  rom_rgn[1]),  main_start = r16(rom_rgn[2],  rom_rgn[3]);
wire [23:0] main_len  = r16(rom_rgn[4],  rom_rgn[5]);
wire [23:0] snd_base  = r16(rom_rgn[6],  rom_rgn[7]),  snd_len = r16(rom_rgn[10], rom_rgn[11]);
wire [24:0] g1_base   = {1'b0, r16(rom_rgn[12], rom_rgn[13])};       // 8 x 8: planes 0x1000 apart
wire [24:0] g2_base   = {1'b0, r16(rom_rgn[18], rom_rgn[19])};       // 16 x 16: planes 0x2000 apart
wire [23:0] sm_base   = r16(rom_rgn[36], rom_rgn[37]);
wire [11:0] prom      = {rom_rgn[42][3:0], 8'h00};

// ---- clocks ----
logic [2:0] ph = 3'd0;
logic [3:0] c16 = 4'd0;
logic [4:0] c32 = 5'd0;
always_ff @(posedge clk) begin ph <= ph + 3'd1; c16 <= c16 + 4'd1; c32 <= c32 + 5'd1; end
assign ce_pix = ph == 3'd7;
wire cen_p = c16 == 4'd0 && !pause;
wire cen_n = c16 == 4'd8 && !pause;
wire ay_ce = c32 == 5'd0 && !pause;

// ---- raster: 384 x 256, shown x 0-255, y 8-247 ----
localparam [8:0] H_LAST = 9'd383;
logic [8:0] hcnt = 9'd0;
logic [7:0] vcnt = 8'd0;
wire        eol = ce_pix && hcnt == H_LAST;
wire  [7:0] vn  = vcnt + 8'd1;
always_ff @(posedge clk) if (ce_pix) begin
    if (hcnt == H_LAST) begin hcnt <= 9'd0; vcnt <= vn; end
    else hcnt <= hcnt + 9'd1;
end
wire       hblank_raw = hcnt >= 9'd256;
wire       vblank_raw = vcnt < 8'd8 || vcnt >= 8'd248;
wire [8:0] hs_start   = 9'd288 + {{4{h_adj[3]}}, h_adj, 1'b0};
wire [3:0] vadj_c     = ($signed(v_adj) > 4'sd3) ? 4'd3 : ($signed(v_adj) < -4'sd3) ? 4'b1101 : v_adj;
wire [7:0] vs_start   = 8'd250 + {{4{vadj_c[3]}}, vadj_c};
wire       hsync_raw  = hcnt >= hs_start && hcnt < hs_start + 9'd32;
wire       vsync_raw  = vcnt >= vs_start && vcnt < vs_start + 8'd3;

// ---- main CPU: 0000-7fff ROM, 8000-87ff tile RAM, 9000-901f / 9800-983f sprites, a000-a005 inputs, a800-a802, f000 RAM ----
wire [15:0] a    = cpu_o.a;
wire [7:0]  dout = cpu_o.dout;
wire mem_wr  = ~cpu_o.mreq_n & ~cpu_o.wr_n & cpu_o.rfsh_n;
wire int_ack = ~cpu_o.iorq_n & ~cpu_o.m1_n & cpu_o.mreq_n;
logic mem_wr_d = 1'b0;
always_ff @(posedge clk) mem_wr_d <= mem_wr;
wire mem_wstb = mem_wr & ~mem_wr_d;

wire [15:0] ra = pause ? hs_address : a;
wire sel_rom  = ~a[15];
wire sel_vram = ra[15:11] == 5'b10000;
wire sel_spr1 = a[15:5] == 11'b1001_0000_000;     // 9000-901f: 16 x 16 sprites
wire sel_spr0 = a[15:6] == 10'b1001_1000_00;      // 9800-983f: 8 x 8 sprites
wire sel_in   = a[15:3] == 13'b1010_0000_0000_0;
wire sel_wram = ra[15:12] == 4'hF;

assign cpu_rom_a = 18'(main_base + ({8'd0, a} - main_start));
wire   rom_in    = {8'd0, a} >= main_start && ({8'd0, a} - main_start) < main_len;
assign wram_a  = ra[11:0];
assign wram_d  = pause ? hs_data_in : dout;
assign wram_we = pause ? hs_write & sel_wram : mem_wr & sel_wram;
assign vram_aa = {1'b0, ra[10:0]};
assign vram_da = wram_d;
assign vram_wa = pause ? hs_write & sel_vram : mem_wr & sel_vram;
assign hs_data_out = sel_vram ? vram_qa : wram_q;
assign sram_aa = sel_spr1 ? {3'b001, 2'b00, a[4:0]} : {4'b0000, a[5:0]};   // 8 x 8 at 0x00, 16 x 16 at 0x80
assign sram_da = dout;
assign sram_wa = mem_wr & (sel_spr0 | sel_spr1);

logic [7:0] in_q;
always_comb case (a[2:0])
    3'd0: in_q = in0;  3'd1: in_q = in1;  3'd2: in_q = in2;  3'd3: in_q = dsw1;  3'd4: in_q = dsw2;  default: in_q = in5;
endcase

// sound command: high byte -> latch 0 = 16 - (lowest set bit of bits 15-6); low bits 5-0 (on a change) -> latch 1
logic [15:0] scmd = 16'd0;
logic [3:0]  sl0 = 4'd0, sl1 = 4'd0;
logic        flip_q = 1'b0;
logic        sl1_clr;
function automatic [3:0] lo_code(input [5:0] lo);   // countl_zero(16-bit lo) - 10
    lo_code = lo[5] ? 4'd0 : lo[4] ? 4'd1 : lo[3] ? 4'd2 : lo[2] ? 4'd3 : lo[1] ? 4'd4 : 4'd5;
endfunction
function automatic [3:0] hi_code(input [9:0] hi);   // 16 - countr_zero (bits 15-6), 0 when none
    hi_code = 4'd0;
    for (int k = 9; k >= 0; k--) if (hi[k]) hi_code = 4'(5'd10 - 5'(k));
endfunction
wire [15:0] nc = a[0] ? {scmd[15:8], dout} : {dout, scmd[7:0]};   // sound command after this write
always_ff @(posedge clk) begin
    if (reset) begin scmd <= 16'd0; sl0 <= 4'd0; sl1 <= 4'd0; flip_q <= 1'b0; end
    else begin
        if (mem_wstb && a[15:11] == 5'b10101) begin
            if (a[1:0] == 2'd2) flip_q <= dout[7];
            else begin
                scmd <= nc;
                if (nc[5:0] != 6'd0 && nc[5:0] != scmd[5:0]) sl1 <= lo_code(nc[5:0]);
                sl0 <= hi_code(nc[15:6]);
            end
        end
        if (sl1_clr) sl1 <= 4'd0;
    end
end

logic [7:0] cpu_di;
logic [7:0] vec;
always_comb begin
    if (int_ack)       cpu_di = vec;
    else if (sel_rom)  cpu_di = rom_in ? cpu_rom_q : 8'h00;
    else if (sel_vram) cpu_di = vram_qa;
    else if (sel_in)   cpu_di = in_q;
    else if (sel_wram) cpu_di = wram_q;
    else               cpu_di = 8'h00;
end

// IRQs held until acknowledged: line 248 (vector d7 = RST 10h) and line 128 (cf = RST 08h), both CPUs
logic irq = 1'b0, sirq = 1'b0;
wire  s_ack = ~snd_cpu_o.iorq_n & ~snd_cpu_o.m1_n & snd_cpu_o.mreq_n;
always_ff @(posedge clk) begin
    if (reset) begin irq <= 1'b0; sirq <= 1'b0; vec <= 8'hFF; end
    else begin
        if (eol && (vn == 8'd248 || vn == 8'd128) && !pause) begin
            irq <= 1'b1;  sirq <= 1'b1;  vec <= (vn == 8'd248) ? 8'hD7 : 8'hCF;
        end
        if (int_ack) irq <= 1'b0;
        if (s_ack) sirq <= 1'b0;
    end
end
assign cpu_i.reset_n = 1'b1;
assign cpu_i.cen_p   = cen_p;
assign cpu_i.cen_n   = cen_n;
assign cpu_i.wait_n  = 1'b1;
assign cpu_i.int_n   = ~irq;
assign cpu_i.nmi_n   = 1'b1;
assign cpu_i.busrq_n = 1'b1;
assign cpu_i.di      = cpu_di;

// ---- sound CPU: 0000-1fff ROM, 6000-63ff RAM (pool xram), 7000 latch / AY, 7004 sample start byte, 7006 CVSD control ----
wire [15:0] sa     = snd_cpu_o.a;
wire        s_mwr  = ~snd_cpu_o.mreq_n & ~snd_cpu_o.wr_n & snd_cpu_o.rfsh_n;
wire        s_rom  = sa[15:13] == 3'b000;
wire        s_ram  = sa[15:10] == 6'b0110_00;
wire        s_io   = sa[15:12] == 4'h7;
logic s_mwr_d = 1'b0;
always_ff @(posedge clk) s_mwr_d <= s_mwr;
wire s_wstb = s_mwr & ~s_mwr_d;
assign snd_rom_a = 18'(snd_base + {8'd0, sa});
wire   s_rom_in  = {8'd0, sa} < snd_len;
assign xram_aa = {2'b00, sa[9:0]};
assign xram_da = snd_cpu_o.dout;
assign xram_wa = s_mwr & s_ram;

logic [7:0]  smp_latch = 8'd0;
logic        fzq = 1'b0;
logic [15:0] smp_bit = 16'd0;               // bit address in the sample ROM
logic        cvsd_start;
always_ff @(posedge clk) begin
    cvsd_start <= 1'b0;
    if (reset) begin smp_latch <= 8'd0; fzq <= 1'b0; end
    else if (s_wstb && s_io) begin
        if (sa[2:0] == 3'd4) smp_latch <= snd_cpu_o.dout;
        if (sa[2:0] == 3'd6) begin fzq <= snd_cpu_o.dout[7]; cvsd_start <= snd_cpu_o.dout[7]; end
    end
end
assign sl1_clr = cvsd_start;

always_comb begin
    ay_i.rst    = reset;
    ay_i.ce     = ay_ce;
    ay_i.sel    = 1'b1;
    ay_i.bc2    = 1'b1;
    ay_i.din    = snd_cpu_o.dout;
    ay_i.ioa_in = 8'hFF;
    ay_i.iob_in = 8'hFF;
    ay_i.ym     = 1'b0;
    if (s_mwr && s_io && sa[2:0] == 3'd0)      {ay_i.bdir, ay_i.bc1} = 2'b11;
    else if (s_mwr && s_io && sa[2:0] == 3'd1) {ay_i.bdir, ay_i.bc1} = 2'b10;
    else                                       {ay_i.bdir, ay_i.bc1} = 2'b00;
end

logic [7:0] snd_di;
always_comb begin
    if (s_ack)       snd_di = 8'hFF;
    else if (s_rom)  snd_di = s_rom_in ? snd_rom_q : 8'h00;
    else if (s_ram)  snd_di = xram_qa;
    else if (s_io)   snd_di = {sl1, sl0};
    else             snd_di = 8'h00;
end
assign snd_cpu_i.reset_n = 1'b1;
assign snd_cpu_i.cen_p   = cen_p;
assign snd_cpu_i.cen_n   = cen_n;
assign snd_cpu_i.wait_n  = 1'b1;
assign snd_cpu_i.int_n   = ~sirq;
assign snd_cpu_i.nmi_n   = 1'b1;
assign snd_cpu_i.busrq_n = 1'b1;
assign snd_cpu_i.di      = snd_di;

// CVSD: a bit every 1 / 16 kHz, MSB first, from byte (bit address / 8); the decoder clock rises with each bit
logic [11:0] cv_cnt = 12'd0;
logic        cv_clk = 1'b0, cv_dig = 1'b0, cv_rd = 1'b0;
always_ff @(posedge clk) begin
    cv_rd <= 1'b0;
    if (cvsd_start) smp_bit <= {smp_latch, 8'd0};               // latch x 0x20 bytes = latch x 0x100 bits
    if (!pause) cv_cnt <= (cv_cnt == 12'd3071) ? 12'd0 : cv_cnt + 12'd1;
    if (cv_cnt == 12'd1500) cv_clk <= 1'b0;
    if (cv_cnt == 12'd3069) cv_rd <= 1'b1;                      // byte read (rb_a = this bit's byte)
    if (cv_rd) cv_dig <= rb_q[~smp_bit[2:0]];
    if (cv_cnt == 12'd3071 && !pause) begin cv_clk <= 1'b1; smp_bit <= smp_bit + 16'd1; end
end
assign rb_a = 17'(sm_base + {11'd0, smp_bit[15:3]});
assign cvsd_i.rst      = ~fzq;
assign cvsd_i.cvsd_clk = cv_clk;
assign cvsd_i.digit    = cv_dig;

// Levels: AY x 0.5 + CVSD x 0.5; DC blocker (one pole, ~7 Hz at the 48 kHz tick) for the AY's idle offset
wire signed [19:0] a0 = {{2{ay_o.mix[17]}}, ay_o.mix};
wire signed [19:0] cv = {{4{cvsd_o.out[15]}}, cvsd_o.out};
logic signed [19:0] mix;
logic signed [29:0] dc_acc = 30'sd0;
logic        [9:0]  dc_tick = 10'd0;
wire  signed [19:0] dc = 20'(dc_acc >>> 10);
wire  signed [20:0] hp = {mix[19], mix} - {dc[19], dc};
always_ff @(posedge clk) begin
    mix     <= (a0 >>> 1) + (cv >>> 1);
    dc_tick <= dc_tick + 10'd1;
    if (dc_tick == 10'd0) dc_acc <= dc_acc + {{10{hp[19]}}, hp[19:0]};
    audio   <= hp > 21'sd32767 ? 16'h7FFF : hp < -21'sd32768 ? 16'h8000 : 16'(hp);
end

// ---- line renderer: line L drawn during L - 1 (latched one clock after the line step) ----
wire        flip   = flip_q ^ crt_flip;
wire        r_go   = eol;
logic       r_go_d = 1'b0, r_par = 1'b0;
logic [7:0] r_y = 8'd0;
wire  [7:0] r_y_n = flip ? 8'd255 - vn : vn;
always_ff @(posedge clk) begin
    r_go_d <= r_go;
    if (r_go_d) begin r_par <= vn[0]; r_y <= r_y_n; end
end

// tiles: a two-bank row cache (pool 8 / 9 = tile rows of parity 0 / 1; address {plane, column, row}). While the 8 lines
// of tile row T are shown from bank T[0], the 4 columns k * 4 .. k * 4 + 3 of the next tile row are fetched on line k
// (8 row reads a line instead of 64): each 8-byte DDR row is a whole tile plane. Per column {priority, flip x, flip y,
// colour 5} in cm0 / cm1. Buffer written to the tile line buffer: {priority (over sprites), colour 5, pen 2}.
wire [4:0] t_tr  = r_y[7:3];                                  // tile row of the line being drawn
wire [2:0] t_k   = flip ? ~r_y[2:0] : r_y[2:0];               // its line number in display order
wire [4:0] t_tn  = flip ? t_tr - 5'd1 : t_tr + 5'd1;          // next tile row (bank = ~t_tr[0])
(* ramstyle = "logic" *) logic [7:0] cm0 [32];
(* ramstyle = "logic" *) logic [7:0] cm1 [32];

// prefetch: vram code / attribute of 4 columns, then 2 row reads each
typedef enum logic [2:0] {P_IDLE, P_C, P_A, P_M, P_REQ} pstate_t;
pstate_t    ps = P_IDLE;
logic       p_go = 1'b0;
logic [4:0] p_row, p_c, pend_row, pend_c;
logic       pend_bank;
logic [1:0] p_n;
logic       p_bank, p_pl, p_wait_g = 1'b0;
logic [7:0] p_code;
logic [8:0] p_tile;
assign vram_ab = {1'b0, ps == P_A, p_row, p_c};
logic [3:0] pr_n = 4'd0;                                      // requests issued, rows not yet written
wire        p_issue = ps == P_REQ && !p_wait_g && !gr_req[0] && pr_n < 4'd8;
logic [7:0][6:0] prq;                                         // {bank, plane, column} per request, in order
logic [2:0] prq_wp = 3'd0, prq_rp = 3'd0;
logic [7:0][63:0] rows;                                       // answered rows waiting to be written
logic [7:0][6:0]  rows_t;
logic [2:0] rw_wp = 3'd0, rw_rp = 3'd0;
logic [3:0] rw_n = 4'd0;
logic [2:0] w_b = 3'd0;                                       // byte being written
wire        w_on = rw_n != 4'd0;
wire        w_done = w_on && w_b == 3'd7;
always_ff @(posedge clk) begin
    gr_req[0] <= 1'b0;
    if (gr_gnt[0]) p_wait_g <= 1'b0;
    if (gr_rdy[0]) begin
        for (int e = 0; e < 8; e++) if (rw_wp == 3'(e)) begin rows[e] <= gr_q; rows_t[e] <= prq[prq_rp]; end
        rw_wp <= rw_wp + 3'd1;  prq_rp <= prq_rp + 3'd1;
    end
    if (w_on) w_b <= w_b + 3'd1;
    if (w_done) rw_rp <= rw_rp + 3'd1;
    rw_n <= rw_n + {3'd0, gr_rdy[0]} - {3'd0, w_done};
    pr_n <= pr_n + {3'd0, p_issue} - {3'd0, w_done};
    if (r_go) begin p_go <= 1'b1; pend_row <= t_tn; pend_bank <= ~t_tr[0]; pend_c <= {t_k, 2'b00}; end   // this line's chunk
    if (reset) begin
        ps <= P_IDLE;  p_go <= 1'b0;  p_wait_g <= 1'b0;  prq_wp <= 3'd0;  prq_rp <= 3'd0;  pr_n <= 4'd0;
        rw_wp <= 3'd0;  rw_rp <= 3'd0;  rw_n <= 4'd0;  w_b <= 3'd0;
    end else case (ps)
        P_IDLE: if (p_go && !r_go) begin
            p_go <= 1'b0;  p_row <= pend_row;  p_bank <= pend_bank;  p_c <= pend_c;  p_n <= 2'd0;  ps <= P_C;
        end
        P_C:    ps <= P_A;
        P_A:    begin p_code <= vram_qb; ps <= P_M; end
        P_M:    begin
            p_tile <= {vram_qb[5], p_code};
            for (int e = 0; e < 32; e++) if (p_c == 5'(e)) begin
                if (p_bank) cm1[e] <= {vram_qb[5], vram_qb[6], vram_qb[7], vram_qb[4:0]};
                else        cm0[e] <= {vram_qb[5], vram_qb[6], vram_qb[7], vram_qb[4:0]};
            end
            p_pl <= 1'b1;  ps <= P_REQ;
        end
        P_REQ: if (p_issue) begin
            gr_req[0] <= 1'b1;  gr_addr[0] <= g1_base + (p_pl ? 25'h1000 : 25'd0) + {13'd0, p_tile, 3'b000};
            p_wait_g <= 1'b1;
            for (int e = 0; e < 8; e++) if (prq_wp == 3'(e)) prq[e] <= {p_bank, p_pl, p_c};
            prq_wp <= prq_wp + 3'd1;
            p_pl <= 1'b0;
            if (!p_pl) begin
                p_c <= p_c + 5'd1;  p_n <= p_n + 2'd1;
                ps <= (p_n == 2'd3) ? P_IDLE : P_C;
            end
        end
        default: ps <= P_IDLE;
    endcase
end
wire [6:0] w_t = rows_t[rw_rp];
assign cc_aa = {w_t[5], w_t[4:0], w_b};                       // {plane, column, row}
assign cc_da = rows[rw_rp][{w_b, 3'b000} +: 8];
assign cc_wa = w_on ? (w_t[6] ? 2'b10 : 2'b01) : 2'b00;

// display side: per column read plane 1 / plane 0 rows from the current bank, then 8 pixels
typedef enum logic [2:0] {D_IDLE, D_R1, D_R0, D_G0, D_PX} dstate_t;
dstate_t    ds = D_IDLE;
logic [4:0] d_c;
logic       d_bank;
logic [7:0] d_m, d_b1, d_b0;
logic [2:0] d_px;
wire  [7:0] d_mc   = d_bank ? cm1[d_c] : cm0[d_c];
wire  [2:0] d_fy   = d_mc[5] ? 3'd7 - r_y[2:0] : r_y[2:0];
assign cc_ab = {ds != D_R0, d_c, d_fy};                       // D_R1: plane 1, D_R0: plane 0
wire  [7:0] d_q    = d_bank ? cc_qb1 : cc_qb0;
always_ff @(posedge clk) begin
    if (reset) ds <= D_IDLE;
    else if (r_go_d) begin ds <= D_R1; d_c <= 5'd0; d_bank <= r_y_n[3]; end
    else case (ds)
        D_IDLE: ;
        D_R1:   ds <= D_R0;                                       // address plane 1
        D_R0:   begin d_b1 <= d_q; d_m <= d_mc; ds <= D_G0; end    // address plane 0, data plane 1
        D_G0:   begin d_b0 <= d_q; d_px <= 3'd0; ds <= D_PX; end   // data plane 0
        D_PX:   begin
            d_px <= d_px + 3'd1;
            if (d_px == 3'd7) begin if (d_c == 5'd31) ds <= D_IDLE; else begin d_c <= d_c + 5'd1; ds <= D_R1; end end
        end
        default: ds <= D_IDLE;
    endcase
end
wire [2:0] tc_bit = d_m[6] ? 3'd7 - d_px : d_px;              // pixel x = bit x (flip x: bit 7 - x)
assign tb_aa = {1'b0, d_c, d_px};
assign tb_da = {d_m[7], d_m[4:0], d_b1[tc_bit], d_b0[tc_bit]};
assign tb_wa = ds == D_PX ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- sprites: 8 x 8 entries 15..0, then 16 x 16 entries 7..0 (later on top); {code, attribute, y, x} ----
// buffer = {opaque, palette entry 5}: the lookup PROM is read while drawing
typedef enum logic [3:0] {S_IDLE, S_Y, S_YW, S_B0, S_B1, S_B1W, S_XW, S_FETCH, S_WAIT, S_DRAW, S_NEXT} sstate_t;
sstate_t     ss = S_IDLE;
logic        s_big;                         // 16 x 16 bank
logic [3:0]  s_k;
logic [7:0]  s_code, s_attr, s_x;
logic [3:0]  s_r;
logic [1:0]  s_f;
logic [2:0]  s_got;
(* ramstyle = "logic" *) logic [7:0]  s_pl [4];
logic [4:0]  s_d;
logic        s_wait_g = 1'b0;
logic [3:0]  s_out = 4'd0, s_drop = 4'd0;
wire  [5:0]  s_ent  = s_big ? {3'b100, s_k[2:0]} : {2'b00, s_k};
always_comb case (ss)
    S_B0:    sram_ab = {2'b00, s_ent, 2'd0};
    S_B1:    sram_ab = {2'b00, s_ent, 2'd1};
    S_B1W:   sram_ab = {2'b00, s_ent, 2'd3};
    default: sram_ab = {2'b00, s_ent, 2'd2};
endcase
wire  [7:0]  s_yb   = sram_qb;
wire signed [9:0] s_sy = s_big ? $signed({2'b00, 8'(s_yb + 8'd8)}) - 10'sd8 : $signed({2'b00, s_yb});
wire signed [9:0] s_dy = $signed({2'b00, r_y}) - s_sy;
wire  [3:0]  s_h1   = s_big ? 4'd15 : 4'd7;
wire         s_issue = ss == S_FETCH && !s_wait_g && !gr_req[1];
// rows: 8 x 8 = gfx 8 x 8 region (planes 0x1000 apart, code x 8); 16 x 16 = its region (planes 0x2000, code x 32, half x 16)
wire [24:0]  s_req_a = s_big ? g2_base + (s_f[0] ? 25'd0 : 25'h2000) + (s_f[1] ? 25'h10 : 25'd0) + {12'd0, s_code, 1'b0, s_r}
                             : g1_base + (s_f[0] ? 25'd0 : 25'h1000) + {14'd0, s_code, s_r[2:0]};
wire [1:0]   s_last_f = s_big ? 2'd3 : 2'd1;
always_ff @(posedge clk) begin
    gr_req[1] <= 1'b0;
    if (gr_gnt[1]) s_wait_g <= 1'b0;
    s_out <= s_out + {3'd0, s_issue} - {3'd0, gr_rdy[1]};
    if (gr_rdy[1] && s_drop != 4'd0) s_drop <= s_drop - 4'd1;
    if (gr_rdy[1] && s_drop == 4'd0) begin
        for (int e = 0; e < 4; e++) if (s_got[1:0] == 2'(e)) s_pl[e] <= gr_q[{s_r[2:0], 3'b000} +: 8];   // per-entry enable
        s_got <= s_got + 3'd1;
    end
    if (reset) begin ss <= S_IDLE; s_wait_g <= 1'b0; s_out <= 4'd0; s_drop <= 4'd0; end
    else if (r_go) begin
        ss <= S_Y;  s_big <= 1'b0;  s_k <= 4'd15;
        s_drop <= s_out + {3'd0, s_issue} - {3'd0, gr_rdy[1]};
    end else case (ss)
        S_IDLE: ;
        S_Y:    ss <= S_YW;
        S_YW:   if (s_dy >= 10'sd0 && s_dy <= $signed({6'd0, s_h1})) begin s_r <= s_dy[3:0]; ss <= S_B0; end else ss <= S_NEXT;
        S_B0:   ss <= S_B1;
        S_B1:   begin s_code <= sram_qb; ss <= S_B1W; end
        S_B1W:  begin s_attr <= sram_qb; ss <= S_XW; if (sram_qb[7]) s_r <= s_h1 - s_r; end   // flip y
        S_XW:   begin s_x <= sram_qb; s_f <= 2'd0; s_got <= 3'd0; ss <= S_FETCH; end
        S_FETCH: if (s_issue) begin
            gr_req[1] <= 1'b1;  gr_addr[1] <= s_req_a;  s_wait_g <= 1'b1;
            if (s_f == s_last_f) ss <= S_WAIT; else s_f <= s_f + 2'd1;
        end
        S_WAIT: if (s_got == {1'b0, s_last_f} + 3'd1) begin s_d <= 5'd0; ss <= S_DRAW; end
        S_DRAW: begin if (s_d == {1'b0, s_h1} + 5'd1) ss <= S_NEXT; s_d <= s_d + 5'd1; end
        S_NEXT: begin
            if (s_k == 4'd0) begin
                if (!s_big) begin s_big <= 1'b1; s_k <= 4'd7; ss <= S_Y; end
                else ss <= S_IDLE;
            end else begin s_k <= s_k - 4'd1; ss <= S_Y; end
        end
        default: ss <= S_IDLE;
    endcase
end
// pixel d of the sprite (d = 0 .. width - 1), one clock behind its lookup read
wire [3:0] sd_c   = s_attr[6] ? s_h1 - s_d[3:0] : s_d[3:0];
wire [2:0] sd_bit = sd_c[2:0];                                 // pixel x = bit x
wire       sd_r   = s_big && sd_c[3];
wire [1:0] sd_pen = {s_pl[sd_r ? 2 : 0][sd_bit], s_pl[sd_r ? 3 : 1][sd_bit]};
assign clut_a = prom + (s_big ? 12'h120 : 12'h020) + {4'd0, s_attr[5:0], sd_pen};
logic [1:0] sd_pen_d;
logic [8:0] sd_x_d;
logic       sd_ok_d = 1'b0;
always_ff @(posedge clk) begin
    sd_pen_d <= sd_pen;
    sd_x_d   <= {1'b0, s_x} + {5'd0, s_d[3:0]};
    sd_ok_d  <= ss == S_DRAW && s_d <= {1'b0, s_h1};
end
assign lb_aa = sd_x_d;
assign lb_da = {2'b00, 1'b1, pal_half[4], clut_q[3:0]};        // {opaque, palette entry}
assign lb_wa = (sd_ok_d && sd_pen_d != 2'd0 && !sd_x_d[8]) ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- display ----
logic [2:0] pp = 3'd7;
always_ff @(posedge clk) pp <= ce_pix ? 3'd0 : (pp == 3'd7 ? 3'd7 : pp + 3'd1);
wire [8:0] xr = {1'b0, flip ? 8'd255 - hcnt[7:0] : hcnt[7:0]};
assign tb_ab = xr;
assign lb_ab = xr;
assign lb_wb = (pp == 3'd3 && !vblank_raw && !hblank_raw) ? (vcnt[0] ? 2'b10 : 2'b01) : 2'b00;
wire [7:0] d_t  = vcnt[0] ? tb_qb1 : tb_qb0;                    // {bank, colour 5, pen 2}
wire [7:0] d_s  = vcnt[0] ? lb_qb1 : lb_qb0;                    // {.., opaque, entry 5}
wire       d_sp = d_s[5];
// tile lookup index = colour x 4 + pen with colour = {1, attribute 4-0} (0x80-0xff); background fill = index 0
wire       d_hi = d_t[7] && d_t[1:0] != 2'd0;
wire [7:0] d_li = (d_hi || (!d_sp && !d_t[7])) ? {1'b1, d_t[6:0]} : 8'h00;
logic       d_use_s;
logic [4:0] d_ent;
always_comb begin
    pal_a = prom + {7'd0, d_ent};
    if (pp == 3'd1) pal_a = prom + 12'h020 + {4'd0, d_li};
end
logic [7:0] c_v;
always_ff @(posedge clk) begin
    if (pp == 3'd1) d_use_s <= !d_hi && d_sp;
    if (pp == 3'd2) d_ent <= d_use_s ? d_s[4:0] : {pal_half[4], pal_q[3:0]};
    if (pp == 3'd4) c_v <= pal_q;
    if (ce_pix) begin
        video_hblank <= hblank_raw;  video_vblank <= vblank_raw;  video_hs <= hsync_raw;  video_vs <= vsync_raw;
        video_r <= 8'(9'(c_v[0] ? 9'd33 : 9'd0) + 9'(c_v[1] ? 9'd71 : 9'd0) + 9'(c_v[2] ? 9'd151 : 9'd0));
        video_g <= 8'(9'(c_v[3] ? 9'd33 : 9'd0) + 9'(c_v[4] ? 9'd71 : 9'd0) + 9'(c_v[5] ? 9'd151 : 9'd0));
        video_b <= 8'(9'(c_v[6] ? 9'd71 : 9'd0) + 9'(c_v[7] ? 9'd151 : 9'd0));
    end
end

endmodule

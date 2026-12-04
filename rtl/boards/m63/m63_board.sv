//  Copyright (C) 2026 Rodimus
// Based on MAME m63.cpp (Nicola Salmoria, BSD-3-Clause)
// Irem M63 (variants 21 wilytowr, 22 atomboy, 23 fghtbskt): Z80, 8039 sound CPU with two AY-3-8910 (fghtbskt: one AY
// + 8-bit PCM from its sample ROM at 8 kHz). Video 256 x 256 (rows 16-239 shown): background 32 x 32 tiles of 8 x 8,
// 3 planes, each column scrolled vertically; text layer 2 planes on top; 64 sprites 16 x 16, 3 planes, x wraps.
// Region slots: 0 main, 1 8039 program, 2 gfx1 text, 3 gfx2 background, 4 gfx3 sprites (DDR3), 5 8039 data ROM,
// 6 PCM samples (BRAM, read on the code store's port B), 7 PROMs (R / G / B 0x100 each, text colours at 0x300).
// Raster 384 x 264 at 6.144 MHz, CPUs 3.072 MHz, AY 1.536 MHz, sound timer pulse on T1 (60 Hz; atomboy / fghtbskt
// 30 Hz). The board's own timing is undocumented. #unverified

module m63_board
(
    input  logic        clk,                // 49.152 MHz
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic [47:0][7:0] rom_rgn,

    input  logic  [7:0] in1, in2, dsw1, dsw2,
    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic        ce_pix,
    output logic  [7:0] video_r, video_g, video_b,
    output logic        video_hs, video_vs, video_hblank, video_vblank,

    output chip_pool_pkg::z80pa_i_t   cpu_i,
    input  chip_pool_pkg::z80pa_o_t   cpu_o,
    output chip_pool_pkg::mcs48_i_t   snd_i,
    input  chip_pool_pkg::mcs48_o_t   snd_o,
    output chip_pool_pkg::ay8910_i_t [1:0] ay_i,
    input  chip_pool_pkg::ay8910_o_t [1:0] ay_o,
    output logic signed [15:0] audio,

    output logic [17:0] cpu_rom_a,
    input  logic  [7:0] cpu_rom_q,
    output logic [17:0] snd_rom_a,
    input  logic  [7:0] snd_rom_q,
    output logic [16:0] rb_a,               // code store port B: 8039 data ROM / PCM samples
    input  logic  [7:0] rb_q,
    output logic [11:0] pal_a,
    input  logic  [7:0] pal_q,

    output logic  [1:0] gr_req,             // DDR3 rows: 0 tiles, 1 sprites
    output logic [1:0][24:0] gr_addr,
    input  logic  [1:0] gr_gnt,
    input  logic  [1:0] gr_rdy,
    input  logic [63:0] gr_q,

    output logic [11:0] wram_a,   output logic [7:0] wram_d,  output logic wram_we,  input logic [7:0] wram_q,
    output logic [11:0] vram_aa,  output logic [7:0] vram_da, output logic vram_wa,  input logic [7:0] vram_qa,
    output logic [11:0] vram_ab,                                                     input logic [7:0] vram_qb,
    output logic  [9:0] sram_aa,  output logic [7:0] sram_da, output logic sram_wa,
    output logic  [9:0] sram_ab,                                                     input logic [7:0] sram_qb,
    output logic  [8:0] lb_aa,    output logic [7:0] lb_da,   output logic [1:0] lb_wa,
    output logic  [8:0] lb_ab,                                output logic [1:0] lb_wb,
    input  logic  [7:0] lb_qb0,   input  logic [7:0] lb_qb1,
    output logic  [8:0] tb_aa,    output logic [7:0] tb_da,   output logic [7:0] tx_da,  output logic [1:0] tb_wa,
    output logic  [8:0] tb_ab,
    input  logic  [7:0] tb_qb0,   input  logic [7:0] tb_qb1,
    input  logic  [7:0] tx_qb0,   input  logic [7:0] tx_qb1,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write
);

wire v_fb  = variant == 8'd23;              // Fighting Basketball
wire v_t30 = variant == 8'd22 || v_fb;      // 30 Hz sound timer
wire rot180 = !v_fb;                        // wilytowr / atomboy are ROT180: the board shows them turned

function automatic [23:0] r16(input [7:0] lo, input [7:0] hi); r16 = {hi, lo, 8'h00}; endfunction
wire [23:0] main_base = r16(rom_rgn[0],  rom_rgn[1]),  main_start = r16(rom_rgn[2],  rom_rgn[3]);
wire [23:0] main_len  = r16(rom_rgn[4],  rom_rgn[5]);
wire [23:0] snd_base  = r16(rom_rgn[6],  rom_rgn[7]);
wire [24:0] g1_base   = {1'b0, r16(rom_rgn[12], rom_rgn[13])};
wire [24:0] g2_base   = {1'b0, r16(rom_rgn[18], rom_rgn[19])};
wire [24:0] g3_base   = {1'b0, r16(rom_rgn[24], rom_rgn[25])};
wire [23:0] g3_len    = r16(rom_rgn[28], rom_rgn[29]);
wire [23:0] u1_base   = r16(rom_rgn[30], rom_rgn[31]), u1_len = r16(rom_rgn[34], rom_rgn[35]);
wire [23:0] sm_base   = r16(rom_rgn[36], rom_rgn[37]), sm_len = r16(rom_rgn[40], rom_rgn[41]);
wire [11:0] prom      = {rom_rgn[42][3:0], 8'h00};
wire [24:0] g3_plane  = (g3_len == 24'h00C000) ? 25'h4000 : 25'h2000;  // region / 3
wire [24:0] g3_half   = (g3_len == 24'h00C000) ? 25'h2000 : 25'h1000;  // region / 6 (sprite right half)

// ---- clocks ----
logic [2:0] ph = 3'd0;
logic [3:0] c16 = 4'd0;
logic [4:0] c32 = 5'd0;
always_ff @(posedge clk) begin ph <= ph + 3'd1; c16 <= c16 + 4'd1; c32 <= c32 + 5'd1; end
assign ce_pix = ph == 3'd7;
wire cen_p   = c16 == 4'd0 && !pause;
wire cen_n   = c16 == 4'd8 && !pause;
wire ay_ce   = c32 == 5'd0 && !pause;

// ---- raster ----
localparam [8:0] H_LAST = 9'd383, V_LAST = 9'd263, V_TOP = 9'd16, V_BOT = 9'd240;
logic [8:0] hcnt = 9'd0, vcnt = 9'd0;
wire        eol = ce_pix && hcnt == H_LAST;
wire  [8:0] vn  = (vcnt == V_LAST) ? 9'd0 : vcnt + 9'd1;
always_ff @(posedge clk) if (ce_pix) begin
    if (hcnt == H_LAST) begin hcnt <= 9'd0; vcnt <= vn; end
    else hcnt <= hcnt + 9'd1;
end
wire       hblank_raw = hcnt >= 9'd256;
wire       vblank_raw = vcnt < V_TOP || vcnt >= V_BOT;
wire [8:0] hs_start   = 9'd288 + {{4{h_adj[3]}}, h_adj, 1'b0};
wire [3:0] vadj_c     = ($signed(v_adj) > 4'sd3) ? 4'd3 : ($signed(v_adj) < -4'sd3) ? 4'b1101 : v_adj;
wire [8:0] vs_start   = 9'd248 + {{5{vadj_c[3]}}, vadj_c};
wire       hsync_raw  = hcnt >= hs_start && hcnt < hs_start + 9'd32;
wire       vsync_raw  = vcnt >= vs_start && vcnt < vs_start + 9'd3;

// ---- main CPU ----
wire [15:0] a    = cpu_o.a;
wire [7:0]  dout = cpu_o.dout;
wire mem_wr = ~cpu_o.mreq_n & ~cpu_o.wr_n & cpu_o.rfsh_n;
logic mem_wr_d = 1'b0;
always_ff @(posedge clk) mem_wr_d <= mem_wr;
wire mem_wstb = mem_wr & ~mem_wr_d;

wire [15:0] ra = pause ? hs_address : a;
wire [3:0]  vb = v_fb ? 4'hD : 4'hE;                                 // video block d000 / e000
wire sel_rom   = v_fb ? (a < 16'h6000 || a[15:14] == 2'b10) : a < 16'hC000;
wire sel_wram  = v_fb ? ra[15:11] == 5'b11000 : ra[15:12] == 4'hD;   // c000-c7ff / d000-dfff
wire sel_vram  = ra[15:12] == vb;
wire sel_spr   = a[15:12] == vb && a[11:8] == 4'h2;                  // sprites (also kept in the sprite RAM)
wire sel_io    = a[15:12] == 4'hF;
logic [7:0] latch = 8'd0, snd_status = 8'd0;
logic [3:0] p2h_d = 4'h0;
logic       nmi_mask, flip_q, pal_bank, snd_int;
logic [7:0] pcm_ctl;
logic       pcm_go;

assign cpu_rom_a = 18'(main_base + ({8'd0, a} - main_start));
wire   rom_in    = {8'd0, a} >= main_start && ({8'd0, a} - main_start) < main_len;
assign wram_a  = ra[11:0];
assign wram_d  = pause ? hs_data_in : dout;
assign wram_we = pause ? hs_write & sel_wram : mem_wr & sel_wram;
assign vram_aa = ra[11:0];
assign vram_da = wram_d;
assign vram_wa = pause ? hs_write & sel_vram : mem_wr & sel_vram;
assign hs_data_out = sel_vram ? vram_qa : wram_q;
assign sram_aa = {2'b00, a[7:0]};
assign sram_da = dout;
assign sram_wa = mem_wr & sel_spr;

wire wr_io = mem_wstb && sel_io;
always_ff @(posedge clk) begin
    pcm_go <= 1'b0;
    if (reset) begin
        nmi_mask <= 1'b0;  flip_q <= !v_fb;  pal_bank <= 1'b0;  snd_int <= 1'b0;  latch <= 8'd0;   // latch Q2 low = flipped (m63)
    end else begin
        if (wr_io) begin
            if (!v_fb) begin
                if (a[11] == 1'b0) case (a[2:0])                      // f000-f007 latch Q0-Q7 = d0
                    3'd0: nmi_mask <= dout[0];  3'd2: flip_q <= ~dout[0];  3'd3: pal_bank <= dout[0];
                    default: ;
                endcase
                else case (a[2:0])
                    3'd0: latch <= dout;                              // f800 sound latch
                    3'd3: snd_int <= 1'b1;                            // f803 sound CPU interrupt
                    default: ;
                endcase
            end else begin
                if (a[11] == 1'b0) case (a[1:0])
                    2'd0: snd_int <= 1'b1;                            // f000
                    2'd2: latch <= dout;                              // f002
                    default: ;
                endcase
                else begin
                    case (a[2:0])                                     // f800-f807 latch
                        3'd1: nmi_mask <= dout[0];  3'd2: flip_q <= dout[0];
                        default: ;
                    endcase
                    if (a[2:0] == 3'd7) begin pcm_ctl <= dout; pcm_go <= dout[0]; end
                end
            end
        end
        if (snd_o.p2[7:4] == 4'h5 && p2h_d != 4'h5) snd_int <= 1'b0;  // the 8039 acknowledges by writing P2 = 5x
    end
end

logic [7:0] io_q;
always_comb begin
    io_q = 8'h00;
    if (!v_fb) case (a[2:0])
        3'd0: io_q = in1;  3'd1: io_q = in2;  3'd2: io_q = dsw1;  3'd6: io_q = dsw2;  default: ;
    endcase
    else if (!a[11]) case (a[1:0])
        2'd0: io_q = snd_status;  2'd1: io_q = in1;  2'd2: io_q = in2;  default: io_q = dsw1;
    endcase
end
logic [7:0] cpu_di;
always_comb begin
    if (sel_rom)       cpu_di = rom_in ? cpu_rom_q : 8'h00;
    else if (sel_wram) cpu_di = wram_q;
    else if (sel_vram) cpu_di = vram_qa;
    else if (sel_io)   cpu_di = io_q;
    else               cpu_di = 8'h00;
end

// NMI at the start of vblank while enabled (a pulse)
logic nmi_n = 1'b1;
logic [5:0] nmi_cnt = 6'd0;
always_ff @(posedge clk) begin
    if (eol && vn == V_BOT && nmi_mask) begin nmi_n <= 1'b0; nmi_cnt <= 6'd63; end
    else if (nmi_cnt != 6'd0) nmi_cnt <= nmi_cnt - 6'd1;
    else nmi_n <= 1'b1;
end
assign cpu_i.reset_n = 1'b1;
assign cpu_i.cen_p   = cen_p;
assign cpu_i.cen_n   = cen_n;
assign cpu_i.wait_n  = 1'b1;
assign cpu_i.int_n   = 1'b1;
assign cpu_i.nmi_n   = nmi_n;
assign cpu_i.busrq_n = 1'b1;
assign cpu_i.di      = cpu_di;

// ---- 8039 sound CPU: MOVX writes put the address byte on an AY (P2 / P1 select), reads give the latch / data ROM ----
logic       ale_d = 1'b0, rd_d = 1'b1;
logic [7:0] mx_a;
always_ff @(posedge clk) begin
    ale_d <= snd_o.ale;
    p2h_d <= snd_o.p2[7:4];
    rd_d  <= snd_o.rd_n;
    if (ale_d && !snd_o.ale) mx_a <= snd_o.db;                      // address byte latched at ALE's falling edge
end
wire       mx_wr  = ~snd_o.wr_n;
wire       mx_rd  = ~snd_o.rd_n;
wire [3:0] p2h    = snd_o.p2[7:4];
wire [2:0] p1h    = snd_o.p1[7:5];
wire       a1_adr = p2h == 4'hE;
wire       a1_dat = !a1_adr && p2h == 4'hA;
wire       a2_adr = !v_fb && !a1_adr && !a1_dat && p1h == 3'd3;
wire       a2_dat = !v_fb && !a1_adr && !a1_dat && !a2_adr && p1h == 3'd2;
wire       st_wr  = !a1_adr && !a1_dat && !a2_adr && !a2_dat && p2h == 4'h7;
always_ff @(posedge clk) if (mx_wr && st_wr) snd_status <= mx_a;

wire [12:0] u1_off = {snd_o.p1[4:0], mx_a};
wire        u1_in  = {11'd0, u1_off} < u1_len;
assign snd_i.db = (p2h == 4'h6) ? latch : (p2h == 4'h7) ? (u1_in ? rb_q : 8'h00) : 8'hFF;

// sound timer: a pulse on T1 at 60 Hz (30 Hz on atomboy / fghtbskt), 2 machine cycles long (480 clocks): one falling
// edge for the timer in counter mode (STRT CNT), seen once by a JT1 / JNT1 poll
logic       t1_tog = 1'b0;
logic [8:0] t1_cnt = 9'd0;
wire        t1_flag = t1_cnt != 9'd0;
always_ff @(posedge clk) begin
    if (reset) t1_cnt <= 9'd0;
    else if (eol && vn == V_BOT && !pause) begin
        t1_tog <= ~t1_tog;
        if (!v_t30 || t1_tog) t1_cnt <= 9'd480;
    end else if (t1_cnt != 9'd0 && !pause) t1_cnt <= t1_cnt - 9'd1;
end

assign snd_i.reset_n = ~reset;
assign snd_i.xtal_en = c16 == 4'd4 && !pause;
assign snd_i.int_n   = ~snd_int;
assign snd_i.t0      = 1'b0;
assign snd_i.t1      = t1_flag;
assign snd_i.p1_in   = 8'hFF;
assign snd_i.p2_in   = 8'hFF;
assign snd_i.pmem_d  = snd_rom_q;
assign snd_rom_a     = 18'(snd_base + {12'd0, snd_o.pmem_a});

always_comb begin
    for (int n = 0; n < 2; n++) begin
        ay_i[n].rst    = reset;
        ay_i[n].ce     = ay_ce;
        ay_i[n].sel    = 1'b1;
        ay_i[n].bc2    = 1'b1;
        ay_i[n].din    = mx_a;
        ay_i[n].ioa_in = 8'hFF;
        ay_i[n].iob_in = 8'hFF;
        ay_i[n].ym     = 1'b0;
        {ay_i[n].bdir, ay_i[n].bc1} = 2'b00;
    end
    if (mx_wr && a1_adr) {ay_i[0].bdir, ay_i[0].bc1} = 2'b11;
    if (mx_wr && a1_dat) {ay_i[0].bdir, ay_i[0].bc1} = 2'b10;
    if (mx_wr && a2_adr) {ay_i[1].bdir, ay_i[1].bc1} = 2'b11;
    if (mx_wr && a2_dat) {ay_i[1].bdir, ay_i[1].bc1} = 2'b10;
end

// ---- fghtbskt PCM: 8K of signed bytes (stored ^ 0x80) at 8 kHz from 4K-step offsets ----
logic [12:0] pcm_tick = 13'd0;
logic [15:0] pcm_a;
logic [13:0] pcm_n = 14'd0;
logic        pcm_want = 1'b0, pcm_rd = 1'b0;
logic signed [7:0] pcm_v = 8'sd0;
always_ff @(posedge clk) begin
    pcm_rd <= 1'b0;
    if (reset) begin pcm_n <= 14'd0; pcm_v <= 8'sd0; pcm_want <= 1'b0; end
    else begin
        if (pcm_go) begin pcm_a <= {pcm_ctl[7:4], 12'd0}; pcm_n <= 14'h2000; end
        pcm_tick <= (pcm_tick == 13'd6143) ? 13'd0 : pcm_tick + 13'd1;
        if (pcm_tick == 13'd6143 && pcm_n != 14'd0 && !pause) pcm_want <= 1'b1;
        if (pcm_want && !mx_rd) begin pcm_want <= 1'b0; pcm_rd <= 1'b1; end
        if (pcm_rd) begin                                           // data of the address presented last clock
            pcm_v <= ({8'd0, pcm_a} < sm_len) ? $signed(rb_q ^ 8'h80) : 8'sd0;
            pcm_a <= pcm_a + 16'd1;  pcm_n <= pcm_n - 14'd1;
        end
        if (pcm_n == 14'd0) pcm_v <= 8'sd0;
    end
end
assign rb_a = mx_rd ? 17'(u1_base + {11'd0, u1_off}) : 17'(sm_base + {8'd0, pcm_a});

// mix: wilytowr / atomboy AY1 0.25 + AY2 1.0; fghtbskt AY1 1.0 + PCM 0.5
// Levels (AY mix = speaker units x 32768): wilytowr / atomboy AY1 x 0.25 + AY2; fghtbskt AY1 + PCM x 0.5.
// The AYs' legacy output idles at -12288 each: a DC blocker (one pole, ~7 Hz at the 48 kHz tick) takes the offset off
wire signed [19:0] a0 = {{2{ay_o[0].mix[17]}}, ay_o[0].mix};
wire signed [19:0] a1 = {{2{ay_o[1].mix[17]}}, ay_o[1].mix};
wire signed [19:0] pv = {{5{pcm_v[7]}}, pcm_v, 7'd0};         // PCM x 128 = 0.5 of full scale (signed: keeps >>> arithmetic)
logic signed [19:0] mix;
logic signed [29:0] dc_acc = 30'sd0;
logic        [9:0]  dc_tick = 10'd0;
wire  signed [19:0] dc = 20'(dc_acc >>> 10);
wire  signed [20:0] hp = {mix[19], mix} - {dc[19], dc};
always_ff @(posedge clk) begin
    mix     <= v_fb ? a0 + pv : (a0 >>> 2) + a1;
    dc_tick <= dc_tick + 10'd1;
    if (dc_tick == 10'd0) dc_acc <= dc_acc + {{10{hp[19]}}, hp[19:0]};
    audio   <= hp > 21'sd32767 ? 16'h7FFF : hp < -21'sd32768 ? 16'h8000 : 16'(hp);
end

// ---- line renderer: line L drawn during L - 1 (latched one clock after the line step) ----
wire        flip   = flip_q ^ crt_flip ^ rot180;
wire        r_go   = eol;
logic       r_go_d = 1'b0, r_par = 1'b0;
logic [7:0] r_y = 8'd0;
always_ff @(posedge clk) begin
    r_go_d <= r_go;
    if (r_go_d) begin r_par <= vn[0]; r_y <= flip ? 8'd255 - vn[7:0] : vn[7:0]; end
end

// tiles: per column c, background (scroll, code, attribute: 3 rows) then text (code: 2 rows); 5 requests a column
typedef enum logic [3:0] {T_IDLE, T_PRE, T_SC, T_SCW, T_BC, T_BA, T_FC, T_META, T_REQ} tstate_t;
tstate_t    ts = T_IDLE;
logic [4:0] t_c;
logic [7:0] t_row;                          // background map row of this column
logic [7:0] t_code;
logic [9:0] t_btile;
logic [3:0] t_bcol;
logic [7:0] t_fcode;
logic [2:0] t_p;
logic       t_wait_g = 1'b0;
logic [3:0] t_cols = 4'd0;                  // columns requested, not yet drawn
always_comb case (ts)
    T_SC:    vram_ab = {4'h3, t_c, 3'b000};                     // scroll of column c (video block +0x300)
    T_BC:    vram_ab = {2'b10, t_row[7:3], t_c};                // background code
    T_BA:    vram_ab = {2'b11, t_row[7:3], t_c};                // background attribute
    default: vram_ab = {2'b01, r_y[7:3], t_c};                  // text code
endcase

logic [31:0][7:0] tq;                       // row bytes in request order (packed: read at 5 places per clock, no RAM)
logic [4:0] tq_wp = 5'd0, tq_rp = 5'd0;
logic [5:0] tq_n = 6'd0;
(* ramstyle = "logic" *) logic [2:0] rq [16];                        // row select per request
logic [3:0] rq_wp = 4'd0, rq_rp = 4'd0;
(* ramstyle = "logic" *) logic [9:0] tm [8];                         // per column {pal bank, colour, x tile}
logic [2:0] tm_wp = 3'd0, tm_rp = 3'd0;
logic [3:0] tm_n = 4'd0;
wire        t_issue = ts == T_REQ && !t_wait_g && !gr_req[0];
logic [24:0] t_req_a;
always_comb case (t_p)
    3'd0: t_req_a = g2_base + 25'h4000 + {12'd0, t_btile, t_row[2:0]};      // background pen bit 2
    3'd1: t_req_a = g2_base + 25'h2000 + {12'd0, t_btile, t_row[2:0]};
    3'd2: t_req_a = g2_base + {12'd0, t_btile, t_row[2:0]};
    3'd3: t_req_a = g1_base + 25'h1000 + {14'd0, t_fcode, r_y[2:0]};        // text pen bit 1
    default: t_req_a = g1_base + {14'd0, t_fcode, r_y[2:0]};
endcase

always_ff @(posedge clk) begin
    gr_req[0] <= 1'b0;
    if (gr_gnt[0]) t_wait_g <= 1'b0;
    if (gr_rdy[0]) begin
        for (int e = 0; e < 32; e++) if (tq_wp == 5'(e)) tq[e] <= gr_q[{rq[rq_rp], 3'b000} +: 8];   // per-entry enable: no RAM
        tq_wp <= tq_wp + 5'd1;  rq_rp <= rq_rp + 4'd1;
    end
    if (reset) begin
        ts <= T_IDLE;  t_wait_g <= 1'b0;
    end else if (r_go) begin
        ts <= T_PRE;  tq_wp <= 5'd0;  rq_wp <= 4'd0;  rq_rp <= 4'd0;  tm_wp <= 3'd0;
    end else case (ts)
        T_IDLE: ;
        T_PRE:  begin t_c <= 5'd0; ts <= T_SC; end
        T_SC:   if (t_cols < 4'd5 && tm_n < 4'd7) ts <= T_SCW;
        T_SCW:  begin t_row <= r_y + vram_qb; ts <= T_BC; end
        T_BC:   ts <= T_BA;
        T_BA:   begin t_code <= vram_qb; ts <= T_FC; end
        T_FC:   begin t_btile <= {vram_qb[5:4], t_code}; t_bcol <= vram_qb[3:0]; ts <= T_META; end
        T_META: begin
            t_fcode <= vram_qb;
            tm[tm_wp] <= {pal_bank, t_bcol, t_c};  tm_wp <= tm_wp + 3'd1;
            t_p <= 3'd0;  ts <= T_REQ;
        end
        T_REQ: if (t_issue) begin
            gr_req[0] <= 1'b1;  gr_addr[0] <= t_req_a;  t_wait_g <= 1'b1;
            rq[rq_wp] <= t_p < 3'd3 ? t_row[2:0] : r_y[2:0];  rq_wp <= rq_wp + 4'd1;
            t_p <= t_p + 3'd1;
            if (t_p == 3'd4) begin
                if (t_c == 5'd31) ts <= T_IDLE;
                else begin t_c <= t_c + 5'd1; ts <= T_SC; end
            end
        end
        default: ts <= T_IDLE;
    endcase
end

// consumer: a column's 5 bytes + meta -> 8 pixels {background index} / {text pen}
logic       tc_busy = 1'b0;
logic [7:0] tc_b [5];
logic [9:0] tc_m;
logic [2:0] tc_px;
logic [2:0] tc_pop = 3'd0;
wire        tc_take = !tc_busy && tc_pop == 3'd0 && tm_n != 4'd0 && tq_n >= 6'd5;
always_ff @(posedge clk) begin
    if (tc_pop != 3'd0) begin tc_pop <= tc_pop - 3'd1; tq_rp <= tq_rp + 5'd1; end
    if (r_go) begin tc_busy <= 1'b0; tc_pop <= 3'd0; tq_rp <= 5'd0; tm_rp <= 3'd0; end
    else begin
        if (tc_take) begin
            for (int k = 0; k < 5; k++) tc_b[k] <= tq[5'(tq_rp + 5'(k))];
            tc_m <= tm[tm_rp];  tm_rp <= tm_rp + 3'd1;
            tc_px <= 3'd0;  tc_busy <= 1'b1;  tc_pop <= 3'd5;
        end
        if (tc_busy) begin tc_px <= tc_px + 3'd1; if (tc_px == 3'd7) tc_busy <= 1'b0; end
    end
end
always_ff @(posedge clk) begin
    if (r_go) begin tq_n <= 6'd0; tm_n <= 4'd0; t_cols <= 4'd0; end
    else begin
        tq_n   <= tq_n + {5'd0, gr_rdy[0]} - {5'd0, tc_pop != 3'd0};
        tm_n   <= tm_n + {3'd0, ts == T_META} - {3'd0, tc_take};
        t_cols <= t_cols + {3'd0, ts == T_META} - {3'd0, tc_take};
    end
end
wire [2:0] tc_bit = 3'd7 - tc_px;
wire [2:0] tc_bg  = {tc_b[0][tc_bit], tc_b[1][tc_bit], tc_b[2][tc_bit]};
wire [1:0] tc_fg  = {v_fb ? 1'b0 : tc_b[3][tc_bit], tc_b[4][tc_bit]};   // fghtbskt: upper text plane is a 0 fill
assign tb_aa = {1'b0, tc_m[4:0], tc_px};
assign tb_da = {tc_m[9:5], tc_bg};
assign tx_da = {6'd0, tc_fg};
assign tb_wa = tc_busy ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- sprites: 64 entries {y, code, attribute, x}; drawn in order (later on top); 6 rows each from DDR3 ----
typedef enum logic [3:0] {S_IDLE, S_Y, S_YW, S_B1, S_B2, S_B3, S_B3W, S_FETCH, S_WAIT, S_DRAW, S_NEXT} sstate_t;
sstate_t     ss = S_IDLE;
logic [5:0]  s_k;
logic [7:0]  s_code8, s_attr, s_x;
logic [3:0]  s_r;
logic [2:0]  s_f, s_got;
(* ramstyle = "logic" *) logic [7:0]  s_pl [6];
logic [4:0]  s_d;
logic        s_wait_g = 1'b0;
logic [12:0] s_lkey;
logic        s_lok = 1'b0;
logic [3:0]  s_out = 4'd0, s_drop = 4'd0;
wire  [7:0]  s_off  = (v_fb || flip) ? 8'd240 : 8'd238;                // flipped: sprites at 240 - y
wire signed [9:0] s_sy = $signed({2'b00, s_off}) - $signed({2'b00, sram_qb});
wire signed [9:0] s_dy = $signed({2'b00, r_y}) - s_sy;
wire  [8:0]  s_tile = {s_attr[4] & (g3_len == 24'h00C000), s_code8};   // 256 sprites on the 0x6000 sets
wire  [12:0] s_key  = {s_tile, s_r};
wire         s_issue = ss == S_FETCH && !s_wait_g && !gr_req[1];
wire  [1:0]  s_pi   = s_f >= 3'd3 ? 2'(s_f - 3'd3) : s_f[1:0];
wire  [24:0] s_req_a = g3_base + (s_pi == 2'd0 ? {g3_plane[23:0], 1'b0} : s_pi == 2'd1 ? g3_plane : 25'd0) +
                       (s_f >= 3'd3 ? g3_half : 25'd0) + {12'd0, s_tile, s_r};
always_comb case (ss)
    S_B1:    sram_ab = {2'b00, s_k, 2'd1};
    S_B2:    sram_ab = {2'b00, s_k, 2'd2};
    S_B3:    sram_ab = {2'b00, s_k, 2'd3};
    default: sram_ab = {2'b00, s_k, 2'd0};
endcase

always_ff @(posedge clk) begin
    gr_req[1] <= 1'b0;
    if (gr_gnt[1]) s_wait_g <= 1'b0;
    s_out <= s_out + {3'd0, s_issue} - {3'd0, gr_rdy[1]};
    if (gr_rdy[1] && s_drop != 4'd0) s_drop <= s_drop - 4'd1;
    if (gr_rdy[1] && s_drop == 4'd0) begin s_pl[s_got] <= gr_q[{s_r[2:0], 3'b000} +: 8]; s_got <= s_got + 3'd1; end
    if (reset) begin
        ss <= S_IDLE;  s_wait_g <= 1'b0;  s_out <= 4'd0;  s_drop <= 4'd0;  s_lok <= 1'b0;
    end else if (r_go) begin
        ss <= S_Y;  s_k <= 6'd0;  s_lok <= 1'b0;
        s_drop <= s_out + {3'd0, s_issue} - {3'd0, gr_rdy[1]};
    end else case (ss)
        S_IDLE: ;
        S_Y:    ss <= S_YW;
        S_YW:   if (s_dy >= 10'sd0 && s_dy < 10'sd16) begin s_r <= s_dy[3:0]; ss <= S_B1; end else ss <= S_NEXT;
        S_B1:   ss <= S_B2;
        S_B2:   begin s_code8 <= sram_qb; ss <= S_B3; end
        S_B3:   begin s_attr <= sram_qb; ss <= S_B3W; end
        S_B3W:  begin
            s_x <= sram_qb;
            if (s_lok && s_lkey == s_key) begin s_d <= 5'd0; ss <= S_DRAW; end           // same rows as the last fetch
            else begin s_f <= 3'd0; s_got <= 3'd0; s_lkey <= s_key; s_lok <= 1'b1; ss <= S_FETCH; end
        end
        S_FETCH: if (s_issue) begin
            gr_req[1] <= 1'b1;  gr_addr[1] <= s_req_a;  s_wait_g <= 1'b1;
            if (s_f == 3'd5) ss <= S_WAIT; else s_f <= s_f + 3'd1;
        end
        S_WAIT: if (s_got == 3'd6) begin s_d <= 5'd0; ss <= S_DRAW; end
        S_DRAW: begin if (s_d == 5'd15) ss <= S_NEXT; s_d <= s_d + 5'd1; end
        S_NEXT: begin if (s_k == 6'd63) ss <= S_IDLE; else begin s_k <= s_k + 6'd1; ss <= S_Y; end end
        default: ss <= S_IDLE;
    endcase
end
wire [3:0] sd_c   = s_attr[5] ? 4'd15 - s_d[3:0] : s_d[3:0];
wire [2:0] sd_bit = 3'd7 - sd_c[2:0];
wire [2:0] sd_pen = sd_c[3] ? {s_pl[3][sd_bit], s_pl[4][sd_bit], s_pl[5][sd_bit]}
                            : {s_pl[0][sd_bit], s_pl[1][sd_bit], s_pl[2][sd_bit]};
assign lb_aa = {1'b0, 8'(s_x + {4'd0, s_d[3:0]})};                         // x wraps at 256
assign lb_da = {pal_bank, s_attr[3:0], sd_pen};
assign lb_wa = (ss == S_DRAW && sd_pen != 3'd0) ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- display: text over sprites over background ----
logic [2:0] pp = 3'd7;
always_ff @(posedge clk) pp <= ce_pix ? 3'd0 : (pp == 3'd7 ? 3'd7 : pp + 3'd1);
wire [8:0] xr = {1'b0, flip ? 8'd255 - hcnt[7:0] : hcnt[7:0]};
assign tb_ab = xr;
assign lb_ab = xr;
assign lb_wb = (pp == 3'd3 && !vblank_raw && !hblank_raw) ? (vcnt[0] ? 2'b10 : 2'b01) : 2'b00;

wire [7:0] d_bg = vcnt[0] ? tb_qb1 : tb_qb0;
wire [1:0] d_fg = vcnt[0] ? tx_qb1[1:0] : tx_qb0[1:0];
wire [7:0] d_sp = vcnt[0] ? lb_qb1 : lb_qb0;
wire       d_txt = d_fg != 2'd0;
wire [7:0] d_idx = (d_txt && v_fb) ? {6'd4, d_fg} : (d_sp[2:0] != 3'd0) ? d_sp : d_bg;   // fghtbskt text: colour 16 + pen
logic [11:0] d_ag, d_ab;
logic        d_c4;                          // wilytowr / atomboy text: one byte from the text colour PROM
always_comb begin
    pal_a = d_ab;
    case (pp)
        3'd1: pal_a = (d_txt && !v_fb) ? prom + 12'h300 + {10'd0, d_fg} : prom + {4'd0, d_idx};
        3'd2: pal_a = d_ag;
        default: ;
    endcase
end
function automatic [7:0] w4(input [3:0] v);   // 0x0e / 0x1f / 0x43 / 0x8f
    w4 = 8'(9'(v[0] ? 9'h0E : 9'h0) + 9'(v[1] ? 9'h1F : 9'h0) + 9'(v[2] ? 9'h43 : 9'h0) + 9'(v[3] ? 9'h8F : 9'h0));
endfunction
function automatic [7:0] w3(input [2:0] v);   // 0x21 / 0x47 / 0x97
    w3 = 8'(9'(v[0] ? 9'h21 : 9'h0) + 9'(v[1] ? 9'h47 : 9'h0) + 9'(v[2] ? 9'h97 : 9'h0));
endfunction
function automatic [7:0] w2(input [1:0] v);   // 0x52 / 0xad
    w2 = 8'(9'(v[0] ? 9'h52 : 9'h0) + 9'(v[1] ? 9'hAD : 9'h0));
endfunction
logic [7:0] c_r, c_g, c_b;
always_ff @(posedge clk) begin
    if (pp == 3'd1) begin d_ag <= prom + 12'h100 + {4'd0, d_idx}; d_ab <= prom + 12'h200 + {4'd0, d_idx}; d_c4 <= d_txt && !v_fb; end
    if (pp == 3'd2) c_r <= pal_q;
    if (pp == 3'd3) c_g <= pal_q;
    if (pp == 3'd4) c_b <= pal_q;
    if (ce_pix) begin
        video_hblank <= hblank_raw;  video_vblank <= vblank_raw;  video_hs <= hsync_raw;  video_vs <= vsync_raw;
        if (d_c4) begin video_r <= w3(c_r[2:0]); video_g <= w3(c_r[5:3]); video_b <= w2(c_r[7:6]); end
        else if (v_fb) begin video_r <= {c_r[3:0], c_r[3:0]}; video_g <= {c_g[3:0], c_g[3:0]}; video_b <= {c_b[3:0], c_b[3:0]}; end
        else begin video_r <= w4(c_r[3:0]); video_g <= w4(c_g[3:0]); video_b <= w4(c_b[3:0]); end
    end
end

endmodule

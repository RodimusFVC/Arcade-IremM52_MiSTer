//  Copyright (C) 2026 Rodimus
// Based on MAME m52.cpp (Nicola Salmoria, BSD-3-Clause)

module m52_board
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic        alpha1v,
    input  logic [47:0][7:0] rom_rgn,

    input  logic  [7:0] in0, in1, in2, dsw1, dsw2,
    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic        ce_pix,
    output logic  [7:0] video_r, video_g, video_b,
    output logic        video_hs, video_vs, video_hblank, video_vblank,

    output chip_pool_pkg::z80pa_i_t cpu_i,
    input  chip_pool_pkg::z80pa_o_t cpu_o,

    output logic [16:0] cpu_rom_a,
    input  logic  [7:0] cpu_rom_q,
    output logic  [1:0] gr_req,             // DDR3 rows (index-0 image): 0 layers, 1 sprites
    output logic [1:0][24:0] gr_addr,
    input  logic  [1:0] gr_gnt,
    input  logic  [1:0] gr_rdy,
    input  logic [63:0] gr_q,
    output logic  [8:0] tb_aa,              // layer line buffers, drawn a line ahead: tb {text colour 5-0, text pen},
    output logic  [7:0] tb_da,              // tx {city, text colour 6, bg 1/2 pen, bg 0 pen}
    output logic  [7:0] tx_da,
    output logic  [1:0] tb_wa,
    output logic  [8:0] tb_ab,
    input  logic  [7:0] tb_qb0,
    input  logic  [7:0] tb_qb1,
    input  logic  [7:0] tx_qb0,
    input  logic  [7:0] tx_qb1,
    output logic [11:0] pal_a,
    input  logic  [7:0] pal_q,
    output logic [11:0] clut_a,
    input  logic  [7:0] clut_q,

    output logic [11:0] wram_a,   output logic [7:0] wram_d,  output logic wram_we,  input logic [7:0] wram_q,
    output logic [11:0] vram_aa,  output logic [7:0] vram_da, output logic vram_wa,  input logic [7:0] vram_qa,
    output logic [11:0] vram_ab,                                                     input logic [7:0] vram_qb,
    output logic  [8:0] sram_aa,  output logic [7:0] sram_da, output logic sram_wa,
    output logic  [8:0] sram_ab,                                                     input logic [7:0] sram_qb,
    output logic [11:0] xram_aa,  output logic [7:0] xram_da, output logic xram_wa,  input logic [7:0] xram_qa,
    output logic [11:0] xram_ab,                                                     input logic [7:0] xram_qb,
    output logic  [8:0] lb_aa,    output logic [7:0] lb_da,   output logic [1:0] lb_wa,
    output logic  [8:0] lb_ab,                                output logic [1:0] lb_wb,
    input  logic  [7:0] lb_qb0,   input  logic [7:0] lb_qb1,

    output logic        snd_wr,
    output logic  [7:0] snd_cmd,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write
);

wire [16:0] rom_base  = {rom_rgn[1][0],  rom_rgn[0],  8'h00};
wire [16:0] rom_start = {rom_rgn[3][0],  rom_rgn[2],  8'h00};
wire [16:0] rom_len   = {rom_rgn[5][0],  rom_rgn[4],  8'h00};
wire [16:0] tx_base   = {rom_rgn[13][0], rom_rgn[12], 8'h00};
wire [16:0] sp_base   = {rom_rgn[19][0], rom_rgn[18], 8'h00};
wire [16:0] sp_len    = {rom_rgn[23][0], rom_rgn[22], 8'h00};
wire [16:0] bg0_base  = {rom_rgn[25][0], rom_rgn[24], 8'h00};
wire [16:0] bg0_len   = {rom_rgn[29][0], rom_rgn[28], 8'h00};
wire [16:0] bg1_base  = {rom_rgn[31][0], rom_rgn[30], 8'h00};
wire [16:0] bg1_len   = {rom_rgn[35][0], rom_rgn[34], 8'h00};
wire [16:0] bg2_base  = {rom_rgn[37][0], rom_rgn[36], 8'h00};
wire [16:0] bg2_len   = {rom_rgn[41][0], rom_rgn[40], 8'h00};
wire [11:0] prom      = {rom_rgn[42][3:0], 8'h00};
wire [11:0] TX_PAL = prom, BG_PAL = prom + 12'h200, SP_PAL = prom + 12'h220, SP_CLUT = prom + 12'h240;

logic [2:0] ph = 3'd0;
logic [8:0] hcnt = 9'd0, vcnt = 9'd0;
assign ce_pix = ph == 3'd7;
always_ff @(posedge clk) begin
    ph <= ph + 3'd1;
    if (ce_pix) begin
        if (hcnt == 9'd383) begin
            hcnt <= 9'd0;
            vcnt <= (vcnt == 9'd281) ? 9'd0 : vcnt + 9'd1;
        end else hcnt <= hcnt + 9'd1;
    end
end

wire [8:0] vtop = alpha1v ? 9'd16  : 9'd18;
wire [8:0] vbot = alpha1v ? 9'd271 : 9'd273;
wire hblank_raw = hcnt < 9'd136 || hcnt >= 9'd376;
wire vblank_raw = vcnt < vtop   || vcnt > vbot;
wire [8:0] hs_start = 9'd24 + {{4{h_adj[3]}}, h_adj, 1'b0};
wire [3:0] vadj_c   = ($signed(v_adj) > 4'sd3) ? 4'd3 : ($signed(v_adj) < -4'sd3) ? 4'b1101 : v_adj;
wire [8:0] vs_start = 9'd277 + {{5{vadj_c[3]}}, vadj_c};
wire [8:0] vs_rel   = (vcnt >= vs_start) ? vcnt - vs_start : vcnt + 9'd282 - vs_start;
wire hsync_raw = hcnt >= hs_start && hcnt < hs_start + 9'd32;
wire vsync_raw = vs_rel < 9'd3;

wire [15:0] a = cpu_o.a;
wire mem_rd = ~cpu_o.mreq_n & ~cpu_o.rd_n & cpu_o.rfsh_n;
wire mem_wr = ~cpu_o.mreq_n & ~cpu_o.wr_n & cpu_o.rfsh_n;
wire io_wr  = ~cpu_o.iorq_n & ~cpu_o.wr_n & cpu_o.m1_n;
wire int_ack = ~cpu_o.iorq_n & ~cpu_o.m1_n & cpu_o.mreq_n;
logic mem_wr_d = 1'b0, io_wr_d = 1'b0;
always_ff @(posedge clk) begin mem_wr_d <= mem_wr; io_wr_d <= io_wr; end
wire mem_wstb = mem_wr & ~mem_wr_d;
wire io_wstb  = io_wr & ~io_wr_d;

wire [3:0] c16 = {hcnt[0], ph};
logic int_n = 1'b1;
always_ff @(posedge clk) begin
    if (reset)                                           int_n <= 1'b1;
    else if (int_ack)                                    int_n <= 1'b1;
    else if (ce_pix && hcnt == 9'd383 && vcnt == vbot)   int_n <= 1'b0;
end

wire sel_rom  = alpha1v ? a < 16'h7000 : a[15:14] == 2'b00;
wire sel_vram = a[15:11] == 5'b10000;
wire sel_prot = a[15:11] == 5'b10001;
wire sel_sprt = a[15:11] == 5'b11001;
wire sel_io   = a[15:11] == 5'b11010;
wire sel_wram = alpha1v ? a[15:12] == 4'hE : a[15:11] == 5'b11100;

wire [16:0] rom_off = {1'b0, a} - rom_start;
assign cpu_rom_a = rom_base + rom_off;
wire rom_in = !rom_off[16] && rom_off < rom_len;

logic [7:0] scroll, bgxpos0, bgypos0, bgxpos1, bgypos1, bgctrl;
logic       flip_reg;
always_ff @(posedge clk) begin
    if (reset) begin
        scroll <= 8'd0;  bgxpos0 <= 8'd0;  bgypos0 <= 8'd0;  bgxpos1 <= 8'd0;  bgypos1 <= 8'd0;  bgctrl <= 8'd0;
        flip_reg <= 1'b0;
    end else begin
        if (io_wstb) case (a[7:5])
            3'd0: scroll  <= cpu_o.dout;
            3'd2: bgxpos0 <= cpu_o.dout;
            3'd3: bgypos0 <= cpu_o.dout;
            3'd4: bgxpos1 <= cpu_o.dout;
            3'd5: bgypos1 <= cpu_o.dout;
            3'd6: bgctrl  <= cpu_o.dout;
            default: ;
        endcase
        if (mem_wstb && sel_io && a[1:0] == 2'd1) flip_reg <= cpu_o.dout[0];
    end
end
assign snd_wr  = mem_wstb && sel_io && a[1:0] == 2'd0;
assign snd_cmd = cpu_o.dout;
wire [2:0] pop7 = 3'(bgxpos0[0]) + 3'(bgxpos0[1]) + 3'(bgxpos0[2]) + 3'(bgxpos0[3]) + 3'(bgxpos0[4]) +
                  3'(bgxpos0[5]) + 3'(bgxpos0[6]);
wire [7:0] prot = {5'd0, pop7 ^ {2'b00, bgxpos0[7]}};

wire [15:0] ra = pause ? hs_address : a;
wire        ra_wram = alpha1v ? ra[15:12] == 4'hE : ra[15:11] == 5'b11100;
wire        ra_vram = ra[15:11] == 5'b10000;
assign wram_a  = ra[11:0];
assign wram_d  = pause ? hs_data_in : cpu_o.dout;
assign wram_we = pause ? hs_write & ra_wram : mem_wr & sel_wram;
assign vram_aa = {1'b0, ra[10:0]};
assign vram_da = wram_d;
assign vram_wa = pause ? hs_write & ra_vram : mem_wr & sel_vram;
assign hs_data_out = ra_vram ? vram_qa : wram_q;
assign sram_aa = a[8:0];
assign sram_da = cpu_o.dout;
assign sram_wa = mem_wr & sel_sprt & ~a[9];

logic [7:0] io_q;
always_comb case (a[2:0])
    3'd0: io_q = in0;   3'd1: io_q = in1;   3'd2: io_q = in2;   3'd3: io_q = dsw1;   3'd4: io_q = dsw2;
    default: io_q = 8'hFF;
endcase

logic [7:0] cpu_di;
always_comb begin
    if (int_ack)       cpu_di = 8'hFF;
    else if (sel_rom)  cpu_di = rom_in ? cpu_rom_q : 8'hFF;
    else if (sel_vram) cpu_di = vram_qa;
    else if (sel_prot) cpu_di = prot;
    else if (sel_io)   cpu_di = io_q;
    else if (sel_wram) cpu_di = wram_q;
    else               cpu_di = alpha1v ? 8'h00 : 8'hFF;
end

// per-field assigns: Quartus 17 rejects this assignment pattern (error 10734)
assign cpu_i.reset_n = 1'b1;
assign cpu_i.cen_p   = c16 == 4'd0 && !pause;
assign cpu_i.cen_n   = c16 == 4'd8 && !pause;
assign cpu_i.wait_n  = 1'b1;
assign cpu_i.int_n   = int_n;
assign cpu_i.nmi_n   = 1'b1;
assign cpu_i.di      = cpu_di;

wire       game_flip = alpha1v ? flip_reg : flip_reg ^ ~dsw2[0];
wire       flip = game_flip ^ crt_flip;
wire [8:0] gx = flip ? 9'd511 - hcnt : hcnt;
wire [8:0] gy = flip ? vtop + vbot - vcnt : vcnt;
wire [8:0] vn = (vcnt == 9'd281) ? 9'd0 : vcnt + 9'd1;
wire [8:0] gyn = flip ? vtop + vbot - vn : vn;

wire [7:0] ty = 8'(gy - 9'd16);

// ---- layers, one line ahead: 16 DDR3 rows of background bytes (64 per layer, kept in pool xram 0-127), then a walker steps the next line's
// pixels (screen x 136-375) fetching each new text tile's two plane bytes; the consumer writes text pen / colour and
// both background pens per screen x into the line buffers of that line ----
wire       r_go = ce_pix && hcnt == 9'd383;
logic      r_par = 1'b0;
logic [8:0] r_gy = 9'd0;
logic      r_go_d = 1'b0;                   // one clock after r_go vcnt has stepped: vn / gyn = the line after the next
always_ff @(posedge clk) begin r_go_d <= r_go; if (r_go_d) begin r_par <= vn[0]; r_gy <= gyn; end end

function automatic [1:0] bg_pen(input [7:0] byte_, input [1:0] x, input [9:0] y, input [16:0] len, input fill);
    if (y[9])                 bg_pen = 2'd0;
    else if (y < 10'd128)     bg_pen = ({4'd0, y[6:0], 6'd0} < len) ? {byte_[3'd3 - {1'b0, x}], byte_[3'd7 - {1'b0, x}]}
                                                                    : 2'd3;
    else if (y < 10'd256)     bg_pen = fill ? 2'd3 : 2'd0;
    else                      bg_pen = 2'd0;
endfunction

typedef enum logic [3:0] {W_IDLE, W_PRE, W_INIT, W_BG, W_PIX, W_CODE, W_ATTR, W_META, W_REQ} wstate_t;
wstate_t    ws = W_IDLE;
logic [8:0] w_hx;
logic [7:0] w_ty, w_scroll, w_bgx0, w_bgx1, w_bgctrl;
logic [9:0] w_b0y, w_b1y;
logic [9:0] w_last;
logic       w_first;
logic [7:0] w_vid;
logic [8:0] w_code;
logic [1:0] w_p;
logic [4:0] w_bk;                           // background row requests issued
logic [4:0] w_got = 5'd0;                   // background rows stored (16 = all)
logic [63:0] w_row;                         // background row being written out to xram
logic [3:0] w_wn = 4'd0;                    // bytes of w_row left to write
logic       w_wait_g = 1'b0;
logic [3:0] w_tiles = 4'd0;
wire  [8:0] w_gx   = flip ? 9'd511 - w_hx : w_hx;
wire        w_band = alpha1v ? w_ty[7:6] != 2'd0 : w_ty[7:6] == 2'd3;
wire  [7:0] w_tx   = 8'(w_gx + 9'd128) - (w_band ? w_scroll : 8'd0);
wire  [9:0] w_idx  = {w_ty[7:3], w_tx[7:3]};
wire  [2:0] w_txb  = 3'd7 - w_tx[2:0];
wire        w_city = w_bgctrl[1];
assign vram_ab = {1'b0, ws == W_ATTR, w_idx};

logic [3:0] pf [32];                        // pixel FIFO {new tile, bit}
logic [4:0] pf_wp = 5'd0, pf_rp = 5'd0;
logic [5:0] pf_n = 6'd0;
logic [7:0] bq [32];                        // text plane bytes, lsb then msb
logic [4:0] bq_wp = 5'd0, bq_rp = 5'd0;
logic [5:0] bq_n = 6'd0;
logic [6:0] mq [16];                        // text colours
logic [3:0] mq_wp = 4'd0, mq_rp = 4'd0;
logic [4:0] mq_n = 5'd0;

wire        pf_room = pf_n < 6'd30;
wire        w_push  = (ws == W_PIX && pf_room && !w_first && w_idx == w_last) || (ws == W_REQ && w_p == 2'd2 && !w_wait_g && !gr_req[0]);
wire        w_new   = ws == W_REQ;
wire [16:0] w_bga   = w_bk[3] ? (w_city ? bg2_base : bg1_base) + {4'd0, w_b1y[6:0], w_bk[2:0], 3'd0}
                              : bg0_base + {4'd0, w_b0y[6:0], w_bk[2:0], 3'd0};
wire [16:0] w_txa   = tx_base + (w_p[0] ? 17'h1000 : 17'h0000) + {5'd0, w_code, w_ty[2:0]};

logic [8:0] c_hx;
logic [7:0] c_lsb, c_msb;
logic [6:0] c_col;
wire  [3:0] c_e    = pf[pf_rp];
wire        c_go   = w_got == 5'd16 && pf_n != 6'd0 && c_hx <= 9'd375 &&
                     (!c_e[3] || (bq_n >= 6'd2 && mq_n != 5'd0));
wire  [7:0] c_l    = c_e[3] ? bq[bq_rp] : c_lsb;
wire  [7:0] c_m    = c_e[3] ? bq[5'(bq_rp + 5'd1)] : c_msb;
wire  [6:0] c_cc   = c_e[3] ? mq[mq_rp] : c_col;
wire        c_pop2 = c_go && c_e[3];
wire  [8:0] c_gx   = flip ? 9'd511 - c_hx : c_hx;
wire  [7:0] c_b0x  = 8'(c_gx - 9'd124 - {1'b0, w_bgx1});
wire  [7:0] c_b1x  = 8'(c_gx - 9'd124 - {1'b0, w_bgx0});
assign xram_aa = w_wn != 4'd0 ? {5'd0, w_got[3], w_got[2:0], 3'(4'd8 - w_wn)} : {5'd0, 1'b0, c_b0x[7:2]};
assign xram_da = w_row[{3'(4'd8 - w_wn), 3'b000} +: 8];
assign xram_wa = w_wn != 4'd0;
assign xram_ab = {5'd0, 1'b1, c_b1x[7:2]};
logic       s1_go;
logic [8:0] s1_hx;
logic [1:0] s1_tpen, s1_b0x, s1_b1x;
logic [6:0] s1_col;
wire  [1:0] c_b0p  = w_bgctrl[5] || w_bgctrl[4] ? 2'd0 : bg_pen(xram_qa, s1_b0x, w_b0y, bg0_len, ~alpha1v);
wire        c_b12on = !w_bgctrl[5] && (!w_bgctrl[1] || !w_bgctrl[2]);
wire  [1:0] c_b12p = c_b12on ? bg_pen(xram_qb, s1_b1x, w_b1y, w_city ? bg2_len : bg1_len, ~alpha1v) : 2'd0;
always_ff @(posedge clk) begin
    s1_go   <= c_go && !r_go;
    s1_hx   <= c_hx;
    s1_tpen <= {c_m[c_e[2:0]], c_l[c_e[2:0]]};
    s1_col  <= c_cc;
    s1_b0x  <= c_b0x[1:0];
    s1_b1x  <= c_b1x[1:0];
end
assign tb_aa = s1_hx;
assign tb_da = {s1_col[5:0], s1_tpen};
assign tx_da = {2'b00, w_city, s1_col[6], c_b12p, c_b0p};
assign tb_wa = s1_go ? (r_par ? 2'b10 : 2'b01) : 2'b00;

always_ff @(posedge clk) begin
    gr_req[0] <= 1'b0;
    if (gr_gnt[0]) w_wait_g <= 1'b0;
    if (w_wn != 4'd0) begin                     // background row: one byte a clock into xram
        w_wn <= w_wn - 4'd1;
        if (w_wn == 4'd1) w_got <= w_got + 5'd1;
    end
    if (gr_rdy[0]) begin
        if (w_got < 5'd16) begin w_row <= gr_q; w_wn <= 4'd8; end
        else begin bq[bq_wp] <= gr_q[{w_ty[2:0], 3'b000} +: 8];  bq_wp <= bq_wp + 5'd1; end
    end
    bq_n <= bq_n + {5'd0, gr_rdy[0] && w_got == 5'd16} - (c_pop2 ? 6'd2 : 6'd0);
    if (c_pop2) begin bq_rp <= bq_rp + 5'd2; mq_rp <= mq_rp + 4'd1; end
    if (w_push) begin pf[pf_wp] <= {w_new, w_txb}; pf_wp <= pf_wp + 5'd1; end
    if (c_go) pf_rp <= pf_rp + 5'd1;
    pf_n <= pf_n + {5'd0, w_push} - {5'd0, c_go};
    if (c_go) begin
        c_hx <= c_hx + 9'd1;
        if (c_e[3]) begin c_lsb <= c_l; c_msb <= c_m; c_col <= c_cc; end
    end
    w_tiles <= w_tiles + {3'd0, ws == W_META} - {3'd0, c_pop2};
    if (!r_go) mq_n <= mq_n + {4'd0, ws == W_META} - {4'd0, c_pop2};
    if (reset) begin
        ws <= W_IDLE;  w_wait_g <= 1'b0;
    end else if (r_go) begin
        ws <= W_PRE;
        pf_wp <= 5'd0;  pf_rp <= 5'd0;  pf_n <= 6'd0;  bq_wp <= 5'd0;  bq_rp <= 5'd0;  bq_n <= 6'd0;
        mq_wp <= 4'd0;  mq_rp <= 4'd0;  mq_n <= 5'd0;  w_tiles <= 4'd0;  w_got <= 5'd0;  w_wn <= 4'd0;  c_hx <= 9'd136;
    end else case (ws)
        W_IDLE: ;
        W_PRE:  ws <= W_INIT;                   // r_par / r_gy latch this clock
        W_INIT: begin
            w_hx <= 9'd136;  w_first <= 1'b1;  w_bk <= 5'd0;
            w_ty <= 8'(r_gy - 9'd16);
            w_scroll <= scroll;  w_bgx0 <= bgxpos0;  w_bgx1 <= bgxpos1;  w_bgctrl <= bgctrl;
            w_b0y <= 10'({1'b0, r_gy} - 10'd16 - {2'b00, bgypos1});
            w_b1y <= 10'({1'b0, r_gy} - 10'd16 - {2'b00, bgypos0});
            ws <= W_BG;
        end
        W_BG: if (!w_wait_g && !gr_req[0] && w_got == w_bk) begin   // one row at a time: the previous one is stored
            if (w_bk == 5'd16) ws <= W_PIX;
            else begin
                gr_req[0]  <= 1'b1;
                gr_addr[0] <= {8'd0, w_bga};
                w_wait_g   <= 1'b1;
                w_bk <= w_bk + 5'd1;
            end
        end
        W_PIX: if (pf_room) begin
            if (w_first || w_idx != w_last) begin
                if (w_tiles < 4'd8 && mq_n < 5'd15) ws <= W_CODE;
            end else begin
                if (w_hx == 9'd375) ws <= W_IDLE;
                w_hx <= w_hx + 9'd1;
            end
        end
        W_CODE: ws <= W_ATTR;
        W_ATTR: begin w_vid <= vram_qb; ws <= W_META; end
        W_META: begin
            w_code <= {vram_qb[7], w_vid};
            mq[mq_wp] <= vram_qb[6:0];  mq_wp <= mq_wp + 4'd1;
            w_last <= w_idx;  w_first <= 1'b0;  w_p <= 2'd0;
            ws <= W_REQ;
        end
        W_REQ: if (!w_wait_g && !gr_req[0]) begin
            if (w_p == 2'd2) begin                  // both planes requested: the tile's first pixel goes in
                if (w_hx == 9'd375) ws <= W_IDLE;
                else ws <= W_PIX;
                w_hx <= w_hx + 9'd1;
            end else begin
                gr_req[0]  <= 1'b1;
                gr_addr[0] <= {8'd0, w_txa};
                w_wait_g   <= 1'b1;
                w_p <= w_p + 2'd1;
            end
        end
        default: ws <= W_IDLE;
    endcase
end

// display: layer pixels from the line buffers, sprite pixel from the sprite buffer
assign tb_ab = hcnt;
wire [7:0] d_tb = vcnt[0] ? tb_qb1 : tb_qb0;
wire [7:0] d_tx = vcnt[0] ? tx_qb1 : tx_qb0;
wire [1:0] t_pen   = d_tb[1:0];
wire [6:0] t_col   = {d_tx[4], d_tb[7:2]};
wire [1:0] b0_pen  = d_tx[1:0];
wire [1:0] b12_pen = d_tx[3:2];
wire       city    = d_tx[5];
wire       t_opq   = t_pen != 2'd0 || ty < 8'd56;
logic [7:0] spr_px;
assign lb_ab = gx;
assign lb_wb = (ph == 3'd6) ? (gy[0] ? 2'b10 : 2'b01) : 2'b00;
always_ff @(posedge clk) if (ph == 3'd6) spr_px <= gy[0] ? lb_qb1 : lb_qb0;

logic [3:0] clut0;
logic       pal_spr, pal_spr_d;
always_comb begin
    pal_spr = 1'b0;
    if (spr_px[3:0] != 4'd0)  begin pal_a = SP_PAL + {8'd0, spr_px[3:0]};                    pal_spr = 1'b1; end
    else if (t_opq)           pal_a = TX_PAL + {3'd0, t_col, t_pen};
    else if (b12_pen != 2'd0) pal_a = BG_PAL + (city ? {7'd0, 3'b100, b12_pen} : {10'd0, b12_pen});
    else if (b0_pen != 2'd0)  pal_a = BG_PAL + {8'd0, b0_pen, 2'b00};
    else                      begin pal_a = SP_PAL + {8'd0, clut0};                          pal_spr = 1'b1; end
end

function automatic [7:0] w3(input [2:0] v);
    case (v) 3'd0: w3 = 8'd0; 3'd1: w3 = 8'd33; 3'd2: w3 = 8'd71; 3'd3: w3 = 8'd104;
             3'd4: w3 = 8'd151; 3'd5: w3 = 8'd184; 3'd6: w3 = 8'd222; default: w3 = 8'd255; endcase
endfunction
function automatic [7:0] w2(input [1:0] v);
    case (v) 2'd0: w2 = 8'd0; 2'd1: w2 = 8'd81; 2'd2: w2 = 8'd174; default: w2 = 8'd255; endcase
endfunction
function automatic [7:0] s3(input [2:0] v);
    case (v) 3'd0: s3 = 8'd0; 3'd1: s3 = 8'd26; 3'd2: s3 = 8'd55; 3'd3: s3 = 8'd81;
             3'd4: s3 = 8'd118; 3'd5: s3 = 8'd144; 3'd6: s3 = 8'd174; default: s3 = 8'd200; endcase
endfunction
function automatic [7:0] s2(input [1:0] v);
    case (v) 2'd0: s2 = 8'd0; 2'd1: s2 = 8'd62; 2'd2: s2 = 8'd132; default: s2 = 8'd193; endcase
endfunction

logic [7:0] rgb_r, rgb_g, rgb_b;
logic       hbl_d, vbl_d, hs_d, vs_d;
always_ff @(posedge clk) begin
    if (ph == 3'd7) pal_spr_d <= pal_spr;
    if (ph == 3'd0) begin
        if (pal_spr_d) begin rgb_r <= s2(pal_q[7:6]); rgb_g <= s3(pal_q[5:3]); rgb_b <= s3(pal_q[2:0]); end
        else           begin rgb_r <= w3(pal_q[2:0]); rgb_g <= w3(pal_q[5:3]); rgb_b <= w2(pal_q[7:6]); end
    end
    if (ce_pix) begin
        hbl_d <= hblank_raw;  vbl_d <= vblank_raw;  hs_d <= hsync_raw;  vs_d <= vsync_raw;
        video_hblank <= hbl_d;  video_vblank <= vbl_d;  video_hs <= hs_d;  video_vs <= vs_d;
        video_r <= rgb_r;  video_g <= rgb_g;  video_b <= rgb_b;
    end
end

// ---- sprites, one line ahead: the scanner issues each visible sprite's six row reads and moves on (up to 4 sprites
// ahead); the drawer draws them in scan order as their rows arrive. Reads still in flight at a line restart are dropped.
// A sprite needing the same rows as the previous fetched one reuses them (unused entries are all alike).
typedef enum logic [2:0] {S_IDLE, S_CLUT0, S_ATTR, S_CHECK, S_ISSUE, S_NEXT} sstate_t;
typedef enum logic [1:0] {D_IDLE, D_PEN0, D_DRAW} dstate_t;
sstate_t     ss = S_IDLE;
dstate_t     ds = D_IDLE;
logic  [6:0] sk;
logic  [2:0] sa;
logic  [7:0] s_y, s_at, s_code, s_x;
logic  [3:0] s_row;
logic  [2:0] sf;
logic        s_wait_g = 1'b0;
logic [25:0] sm [4];                        // per sprite {reuse, zero rows 6, row 3, x 8, attribute 8}
logic  [1:0] sm_wp = 2'd0, sm_rp = 2'd0, rs_rp = 2'd0, rq_wp = 2'd0;
logic  [2:0] rq [4];                        // row select of each fetched sprite, for its replies
logic [10:0] s_lkey;                        // {code, row} of the last fetched sprite
logic        s_lok = 1'b0;
logic  [2:0] sm_n = 3'd0;
logic  [7:0] sb [24];                       // row bytes, 6 per sprite in request order
logic  [4:0] sb_wp = 5'd0, sb_rp = 5'd0;
logic  [5:0] sb_n = 6'd0;
logic  [2:0] r_cnt = 3'd0;                  // rows of the oldest sprite received
logic  [4:0] s_out = 5'd0, s_drop = 5'd0;   // rows requested and not received / to drop after a restart
logic  [7:0] d_pl [6];
logic  [7:0] d_at, d_x;
logic  [4:0] sd;

wire [6:0] s_last = alpha1v ? 7'd127 : 7'd63;
wire [8:0] s_offs = {sk[6:4], 4'd15 - sk[3:0], 2'b00};
assign sram_ab = s_offs + {6'd0, sa};

wire [9:0] s_sy  = 10'd257 - {2'b00, s_y};
wire [9:0] s_rr  = {1'b0, gyn} - s_sy;
wire [3:0] s_rw  = s_at[7] ? 4'd15 - s_rr[3:0] : s_rr[3:0];
function automatic [16:0] soff(input [2:0] f, input [6:0] code, input [3:0] row);
    logic [1:0] pl;
    pl   = f >= 3'd3 ? 2'(f - 3'd3) : f[1:0];
    soff = (pl == 2'd0 ? 17'h2000 : pl == 2'd1 ? 17'h0000 : 17'h1000) + {5'd0, code, f >= 3'd3, row};
endfunction
logic [5:0] s_zr;                           // rows of this sprite past the sprite ROM (read 0)
always_comb for (int k = 0; k < 6; k++) s_zr[k] = soff(3'(k), s_code[6:0], s_rw) >= sp_len;

wire        s_issue = ss == S_ISSUE && !s_wait_g && !gr_req[1];
wire [25:0] d_m     = sm[sm_rp];
wire        d_take  = ds == D_IDLE && sm_n != 3'd0 && (d_m[25] || sb_n >= 6'd6);
wire        s_reuse = s_lok && s_lkey == {s_code[6:0], s_rw};
wire        s_keep  = gr_rdy[1] && s_drop == 5'd0;
wire        restart = ce_pix && hcnt == 9'd383;

wire [3:0] sd_x  = d_at[6] ? 4'd15 - sd[3:0] : sd[3:0];
wire [2:0] sd_b  = 3'd7 - sd_x[2:0];
wire [2:0] sd_pen = sd_x[3] ? {d_pl[3][sd_b], d_pl[4][sd_b], d_pl[5][sd_b]}
                            : {d_pl[0][sd_b], d_pl[1][sd_b], d_pl[2][sd_b]};
wire  d_blank = clut_q[3:0] == 4'd0 && d_pl[0] == 8'd0 && d_pl[1] == 8'd0 && d_pl[2] == 8'd0 &&
                d_pl[3] == 8'd0 && d_pl[4] == 8'd0 && d_pl[5] == 8'd0;     // pen 0 clear and no other pen

always_comb begin
    clut_a = SP_CLUT + {5'd0, d_at[3:0], sd_pen};
    if (ss == S_CLUT0) clut_a = SP_CLUT;
    if (ds == D_PEN0)  clut_a = SP_CLUT + {5'd0, d_at[3:0], 3'd0};
end

wire   lb_we = ds == D_DRAW && sd != 5'd0 && clut_q[3:0] != 4'd0;
assign lb_aa = 9'({1'b0, d_x} + 9'd129 + {5'd0, 4'(sd - 5'd1)});
assign lb_da = {4'd0, clut_q[3:0]};
assign lb_wa = lb_we ? (gyn[0] ? 2'b10 : 2'b01) : 2'b00;
logic  clut0_cap = 1'b0;

always_ff @(posedge clk) begin
    clut0_cap <= ss == S_CLUT0;
    if (clut0_cap) clut0 <= clut_q[3:0];
    gr_req[1] <= 1'b0;
    if (gr_gnt[1]) s_wait_g <= 1'b0;
    s_out <= s_out + {4'd0, s_issue} - {4'd0, gr_rdy[1]};
    if (gr_rdy[1] && s_drop != 5'd0) s_drop <= s_drop - 5'd1;
    if (s_keep) begin
        sb[sb_wp] <= gr_q[{rq[rs_rp], 3'b000} +: 8];
        sb_wp <= (sb_wp == 5'd23) ? 5'd0 : sb_wp + 5'd1;
        r_cnt <= (r_cnt == 3'd5) ? 3'd0 : r_cnt + 3'd1;
        if (r_cnt == 3'd5) rs_rp <= rs_rp + 2'd1;
    end
    sb_n <= sb_n + {5'd0, s_keep} - ((d_take && !d_m[25]) ? 6'd6 : 6'd0);
    if (d_take && !d_m[25]) sb_rp <= (sb_rp >= 5'd18) ? sb_rp - 5'd18 : sb_rp + 5'd6;
    sm_n <= sm_n + {2'd0, ss == S_CHECK && s_rr[9:4] == 6'd0 && sm_n < 3'd4} - {2'd0, d_take};
    if (d_take) sm_rp <= sm_rp + 2'd1;

    // drawer
    case (ds)
        D_IDLE: if (d_take) begin
            if (!d_m[25]) for (int k = 0; k < 6; k++)                // reuse: keep the rows already held
                d_pl[k] <= d_m[19 + k] ? 8'd0 : sb[(sb_rp + 5'(k) >= 5'd24) ? sb_rp + 5'(k) - 5'd24 : sb_rp + 5'(k)];
            d_at <= d_m[7:0];  d_x <= d_m[15:8];
            ds <= D_PEN0;
        end
        D_PEN0: begin sd <= 5'd0; ds <= D_DRAW; end
        D_DRAW: begin
            if (sd == 5'd16 || (sd == 5'd0 && d_blank)) ds <= D_IDLE;
            sd <= sd + 5'd1;
        end
        default: ds <= D_IDLE;
    endcase

    // scanner (reset: no request may be lost in rom_rows' reset, so the counts stay true)
    if (reset) begin
        ss <= S_IDLE;  ds <= D_IDLE;  s_wait_g <= 1'b0;  s_out <= 5'd0;  s_drop <= 5'd0;  s_lok <= 1'b0;
        sm_wp <= 2'd0;  sm_rp <= 2'd0;  rs_rp <= 2'd0;  rq_wp <= 2'd0;  sm_n <= 3'd0;
        sb_wp <= 5'd0;  sb_rp <= 5'd0;  sb_n <= 6'd0;  r_cnt <= 3'd0;
    end else if (restart) begin
        ss <= S_CLUT0;  sk <= 7'd0;  sa <= 3'd0;  ds <= D_IDLE;
        sm_wp <= 2'd0;  sm_rp <= 2'd0;  rs_rp <= 2'd0;  sm_n <= 3'd0;  sb_wp <= 5'd0;  sb_rp <= 5'd0;  sb_n <= 6'd0;
        r_cnt <= 3'd0;  rq_wp <= 2'd0;  s_lok <= 1'b0;
        s_drop <= s_out + {4'd0, s_issue} - {4'd0, gr_rdy[1]};
    end else case (ss)
        S_IDLE: ;
        S_CLUT0: ss <= S_ATTR;
        S_ATTR: begin
            case (sa)
                3'd1: s_y    <= sram_qb;
                3'd2: s_at   <= sram_qb;
                3'd3: s_code <= sram_qb;
                3'd4: s_x    <= sram_qb;
                default: ;
            endcase
            if (sa == 3'd4) begin sa <= 3'd0; ss <= S_CHECK; end
            else sa <= sa + 3'd1;
        end
        S_CHECK: begin
            if (s_rr[9:4] != 6'd0) ss <= S_NEXT;
            else if (sm_n < 3'd4) begin
                s_row <= s_rw;
                sm[sm_wp] <= {s_reuse, s_zr, s_rw[2:0], s_x, s_at};
                sm_wp <= sm_wp + 2'd1;
                sf <= 3'd0;
                if (s_reuse) ss <= S_NEXT;
                else begin
                    rq[rq_wp] <= s_rw[2:0];  rq_wp <= rq_wp + 2'd1;
                    s_lkey <= {s_code[6:0], s_rw};  s_lok <= 1'b1;
                    ss <= S_ISSUE;
                end
            end
        end
        S_ISSUE: if (s_issue) begin
            gr_req[1]  <= 1'b1;
            gr_addr[1] <= {8'd0, sp_base + soff(sf, s_code[6:0], s_row)};
            s_wait_g   <= 1'b1;
            if (sf == 3'd5) ss <= S_NEXT;
            else sf <= sf + 3'd1;
        end
        S_NEXT: begin
            if (sk == s_last) ss <= S_IDLE;
            else begin sk <= sk + 7'd1; ss <= S_ATTR; end
        end
        default: ss <= S_IDLE;
    endcase
end

endmodule

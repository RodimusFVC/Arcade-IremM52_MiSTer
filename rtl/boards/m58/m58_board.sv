//  Copyright (C) 2026 Rodimus
// Based on MAME m58.cpp (Lee Taylor, BSD-3-Clause)

module m58_board
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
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
    output logic  [1:0] gr_req,             // DDR3 rows (index-0 image): 0 tiles, 1 sprites
    output logic [1:0][24:0] gr_addr,
    input  logic  [1:0] gr_gnt,
    input  logic  [1:0] gr_rdy,
    input  logic [63:0] gr_q,
    output logic  [8:0] tb_aa,              // tile line buffers: {colour, pen} per screen x, drawn a line ahead
    output logic  [7:0] tb_da,
    output logic  [1:0] tb_wa,
    output logic  [8:0] tb_ab,
    input  logic  [7:0] tb_qb0,
    input  logic  [7:0] tb_qb1,
    output logic [11:0] pal_a,
    input  logic  [7:0] pal_q,
    output logic [11:0] clut_a,
    input  logic  [7:0] clut_q,

    output logic [11:0] wram_a,   output logic [7:0] wram_d,  output logic wram_we,  input logic [7:0] wram_q,
    output logic [11:0] vram_aa,  output logic [7:0] vram_da, output logic vram_wa,  input logic [7:0] vram_qa,
    output logic [11:0] vram_ab,                                                     input logic [7:0] vram_qb,
    output logic  [8:0] sram_aa,  output logic [7:0] sram_da, output logic sram_wa,  input logic [7:0] sram_qa,
    output logic  [8:0] sram_ab,                                                     input logic [7:0] sram_qb,
    output logic [11:0] xram_aa,  output logic [7:0] xram_da, output logic xram_wa,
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
wire [11:0] prom      = {rom_rgn[42][3:0], 8'h00};
wire [11:0] CH_LO = prom, CH_HI = prom + 12'h100, SP_PAL = prom + 12'h200, SP_CLUT = prom + 12'h220,
            RD_LO = prom + 12'h320, RD_HI = prom + 12'h420;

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

wire hblank_raw = hcnt >= 9'd256;
wire vblank_raw = vcnt < 9'd42 || vcnt > 9'd265;
wire [8:0] hs_start = 9'd288 + {{4{h_adj[3]}}, h_adj, 1'b0};
wire [3:0] vadj_c   = ($signed(v_adj) > 4'sd3) ? 4'd3 : ($signed(v_adj) < -4'sd3) ? 4'b1101 : v_adj;
wire [8:0] vs_start = 9'd270 + {{5{vadj_c[3]}}, vadj_c};
wire hsync_raw = hcnt >= hs_start && hcnt < hs_start + 9'd32;
wire vsync_raw = vcnt >= vs_start && vcnt < vs_start + 9'd3;

wire [15:0] a = cpu_o.a;
wire mem_wr = ~cpu_o.mreq_n & ~cpu_o.wr_n & cpu_o.rfsh_n;
wire int_ack = ~cpu_o.iorq_n & ~cpu_o.m1_n & cpu_o.mreq_n;
logic mem_wr_d = 1'b0;
always_ff @(posedge clk) mem_wr_d <= mem_wr;
wire mem_wstb = mem_wr & ~mem_wr_d;

wire [3:0] c16 = {hcnt[0], ph};
logic int_n = 1'b1;
always_ff @(posedge clk) begin
    if (reset)                                           int_n <= 1'b1;
    else if (int_ack)                                    int_n <= 1'b1;
    else if (ce_pix && hcnt == 9'd383 && vcnt == 9'd265) int_n <= 1'b0;
end

wire sel_rom  = a < 16'h6000;
wire sel_vram = a[15:12] == 4'h8;
wire sel_pnl  = a[15:12] == 4'h9;
wire sel_sxl  = a == 16'hA000, sel_sxh = a == 16'hA200, sel_syl = a == 16'hA400, sel_pdis = a == 16'hA800;
wire sel_sprt = a >= 16'hC820 && a <= 16'hC87F;
wire sel_io   = a[15:3] == 13'h1A00 && a[2:0] <= 3'd4;
wire sel_wram = a[15:12] == 4'hE;

wire [16:0] rom_off = {1'b0, a} - rom_start;
assign cpu_rom_a = rom_base + rom_off;
wire rom_in = !rom_off[16] && rom_off < rom_len;

logic [7:0] scrollx_lo, scrollx_hi, scrolly, pnl_dis;
logic       flip_reg;
always_ff @(posedge clk) begin
    if (reset) begin
        scrollx_lo <= 8'd0;  scrollx_hi <= 8'd0;  scrolly <= 8'd0;  pnl_dis <= 8'd0;  flip_reg <= 1'b0;
    end else if (mem_wstb) begin
        if (sel_sxl)  scrollx_lo <= cpu_o.dout;
        if (sel_sxh)  scrollx_hi <= cpu_o.dout;
        if (sel_syl)  scrolly    <= cpu_o.dout;
        if (sel_pdis) pnl_dis    <= cpu_o.dout;
        if (sel_io && a[2:0] == 3'd1) flip_reg <= cpu_o.dout[0];
    end
end
assign snd_wr  = mem_wstb && sel_io && a[2:0] == 3'd0;
assign snd_cmd = cpu_o.dout;

wire [15:0] ra = pause ? hs_address : a;
wire        ra_wram = ra[15:12] == 4'hE;
wire        ra_vram = ra[15:12] == 4'h8;
assign wram_a  = ra[11:0];
assign wram_d  = pause ? hs_data_in : cpu_o.dout;
assign wram_we = pause ? hs_write & ra_wram : mem_wr & sel_wram;
assign vram_aa = ra[11:0];
assign vram_da = wram_d;
assign vram_wa = pause ? hs_write & ra_vram : mem_wr & sel_vram;
assign hs_data_out = ra_vram ? vram_qa : wram_q;
assign sram_aa = a[8:0];
assign sram_da = cpu_o.dout;
assign sram_wa = mem_wr & sel_sprt;
assign xram_aa = a[11:0];
assign xram_da = cpu_o.dout;
assign xram_wa = mem_wr & sel_pnl;

logic [7:0] io_q;
always_comb case (a[2:0])
    3'd0: io_q = in0;   3'd1: io_q = in1;   3'd2: io_q = in2;   3'd3: io_q = dsw1;   default: io_q = dsw2;
endcase

logic [7:0] cpu_di;
always_comb begin
    if (int_ack)       cpu_di = 8'hFF;
    else if (sel_rom)  cpu_di = rom_in ? cpu_rom_q : 8'h00;
    else if (sel_vram) cpu_di = vram_qa;
    else if (sel_sxl)  cpu_di = scrollx_lo;
    else if (sel_sxh)  cpu_di = scrollx_hi;
    else if (sel_syl)  cpu_di = scrolly;
    else if (sel_pdis) cpu_di = pnl_dis;
    else if (sel_sprt) cpu_di = sram_qa;
    else if (sel_io)   cpu_di = io_q;
    else if (sel_wram) cpu_di = wram_q;
    else               cpu_di = 8'h00;
end

// per-field assigns: Quartus 17 rejects this assignment pattern (error 10734)
assign cpu_i.reset_n = 1'b1;
assign cpu_i.cen_p   = c16 == 4'd0 && !pause;
assign cpu_i.cen_n   = c16 == 4'd8 && !pause;
assign cpu_i.wait_n  = 1'b1;
assign cpu_i.int_n   = int_n;
assign cpu_i.nmi_n   = 1'b1;
assign cpu_i.di      = cpu_di;

wire       flip = (flip_reg ^ ~dsw2[0]) ^ crt_flip;
wire [8:0] gx = flip ? 9'd255 - hcnt : hcnt;
wire [8:0] gy = flip ? 9'd307 - vcnt : vcnt;
wire [8:0] vn = (vcnt == 9'd281) ? 9'd0 : vcnt + 9'd1;
wire [8:0] gyn = flip ? 9'd307 - vn : vn;

wire [7:0] p_row = 8'(gy - 9'd26);
wire [7:0] p_col = 8'(gx - 9'd200);
wire       p_on  = gx >= 9'd208 && gx <= 9'd255 && pnl_dis == 8'd0;
assign xram_ab = {p_row, 4'(p_col[5:2] + 4'd1)};

// ---- tile layer, one line ahead: a walker steps the next line's pixels (screen x 0-255) and fetches each new tile's
// three plane bytes from DDR3; the consumer writes {colour, pen} per screen x into the tile buffer of that line ----
wire       r_go = ce_pix && hcnt == 9'd383;
logic      r_par = 1'b0;
logic [8:0] r_gy = 9'd0;
logic      r_go_d = 1'b0;                   // one clock after r_go vcnt has stepped: vn / gyn = the line after the next
always_ff @(posedge clk) begin r_go_d <= r_go; if (r_go_d) begin r_par <= vn[0]; r_gy <= gyn; end end

typedef enum logic [2:0] {W_IDLE, W_PRE, W_INIT, W_PIX, W_CODE, W_ATTR, W_META, W_REQ} wstate_t;
wstate_t    ws = W_IDLE;
logic [8:0] w_hx;
logic [8:0] w_sx;
logic [7:0] w_my;
logic [10:0] w_last;
logic       w_first;
logic [7:0] w_code, w_attr;
logic [9:0] w_tile;
logic [1:0] w_p;
logic       w_wait_g = 1'b0;
logic [3:0] w_tiles = 4'd0;                 // tiles fetched and not yet consumed
wire  [8:0] w_gx  = flip ? 9'd255 - w_hx : w_hx;
wire  [8:0] w_mx  = w_gx + w_sx;
wire [10:0] w_idx = {w_mx[8], w_my[7:3], w_mx[7:3]};
wire  [2:0] w_txb = w_attr[5] ? w_mx[2:0] : 3'd7 - w_mx[2:0];
assign vram_ab = {w_idx, ws == W_ATTR};

logic [3:0] pf [32];                        // pixel FIFO {new tile, bit}
logic [4:0] pf_wp = 5'd0, pf_rp = 5'd0;
logic [5:0] pf_n = 6'd0;
logic [7:0] bq [32];                        // plane bytes, request order p2 p1 p0
logic [4:0] bq_wp = 5'd0, bq_rp = 5'd0;
logic [5:0] bq_n = 6'd0;
logic [4:0] mq [16];                        // tile colours
logic [3:0] mq_wp = 4'd0, mq_rp = 4'd0;
logic [4:0] mq_n = 5'd0;

wire        pf_room = pf_n < 6'd30;
wire        w_push  = (ws == W_PIX && pf_room && !w_first && w_idx == w_last) || (ws == W_REQ && w_p == 2'd3);
wire        w_new   = ws == W_REQ;
wire [24:0] w_req_a = {8'd0, tx_base} + (w_p == 2'd0 ? 25'h0000 : w_p == 2'd1 ? 25'h2000 : 25'h4000) +
                      {12'd0, w_tile, w_my[2:0]};

// consumer
logic [8:0] c_hx;
logic [7:0] c_b0, c_b1, c_b2;
logic [4:0] c_col;
wire  [3:0] c_e    = pf[pf_rp];
wire        c_go   = pf_n != 6'd0 && c_hx < 9'd256 && (!c_e[3] || (bq_n >= 6'd3 && mq_n != 5'd0));
wire  [7:0] c_p2   = c_e[3] ? bq[bq_rp]          : c_b0;
wire  [7:0] c_p1   = c_e[3] ? bq[5'(bq_rp + 5'd1)] : c_b1;
wire  [7:0] c_p0   = c_e[3] ? bq[5'(bq_rp + 5'd2)] : c_b2;
wire  [4:0] c_cc   = c_e[3] ? mq[mq_rp] : c_col;
wire        c_pop3 = c_go && c_e[3];
assign tb_aa = c_hx;
assign tb_da = {c_cc, c_p0[c_e[2:0]], c_p1[c_e[2:0]], c_p2[c_e[2:0]]};
assign tb_wa = c_go ? (r_par ? 2'b10 : 2'b01) : 2'b00;

always_ff @(posedge clk) begin
    gr_req[0] <= 1'b0;
    if (gr_gnt[0]) w_wait_g <= 1'b0;
    if (gr_rdy[0]) begin bq[bq_wp] <= gr_q[{w_my[2:0], 3'b000} +: 8]; bq_wp <= bq_wp + 5'd1; end
    bq_n <= bq_n + {5'd0, gr_rdy[0]} - (c_pop3 ? 6'd3 : 6'd0);
    if (c_pop3) begin bq_rp <= bq_rp + 5'd3; mq_rp <= mq_rp + 4'd1; end
    if (w_push) begin pf[pf_wp] <= {w_new, w_txb}; pf_wp <= pf_wp + 5'd1; end
    if (c_go) pf_rp <= pf_rp + 5'd1;
    pf_n <= pf_n + {5'd0, w_push} - {5'd0, c_go};
    if (c_go) begin
        c_hx <= c_hx + 9'd1;
        if (c_e[3]) begin c_b0 <= c_p2; c_b1 <= c_p1; c_b2 <= c_p0; c_col <= c_cc; end
    end
    w_tiles <= w_tiles + {3'd0, ws == W_META} - {3'd0, c_pop3};
    if (reset) begin
        ws <= W_IDLE;  w_wait_g <= 1'b0;
    end else if (r_go) begin
        ws <= W_PRE;
        pf_wp <= 5'd0;  pf_rp <= 5'd0;  pf_n <= 6'd0;  bq_wp <= 5'd0;  bq_rp <= 5'd0;  bq_n <= 6'd0;
        mq_wp <= 4'd0;  mq_rp <= 4'd0;  mq_n <= 5'd0;  w_tiles <= 4'd0;  c_hx <= 9'd0;
    end else case (ws)
        W_IDLE: ;
        W_PRE:  ws <= W_INIT;                   // r_par / r_gy latch this clock
        W_INIT: begin
            w_hx <= 9'd0;  w_first <= 1'b1;
            w_sx <= {scrollx_hi[0], scrollx_lo};
            w_my <= 8'(r_gy - 9'd26) + scrolly;
            ws <= W_PIX;
        end
        W_PIX: if (pf_room) begin
            if (w_first || w_idx != w_last) begin
                if (w_tiles < 4'd8 && mq_n < 5'd15) ws <= W_CODE;
            end else begin
                if (w_hx == 9'd255) ws <= W_IDLE;
                w_hx <= w_hx + 9'd1;
            end
        end
        W_CODE: ws <= W_ATTR;
        W_ATTR: begin w_code <= vram_qb; ws <= W_META; end
        W_META: begin
            w_attr <= vram_qb;  w_tile <= {vram_qb[7:6], w_code};
            mq[mq_wp] <= vram_qb[4:0];  mq_wp <= mq_wp + 4'd1;
            w_last <= w_idx;  w_first <= 1'b0;  w_p <= 2'd0;
            ws <= W_REQ;
        end
        W_REQ: begin
            if (w_p == 2'd3) begin                  // tile's first pixel pushed with the new flag
                if (w_hx == 9'd255) ws <= W_IDLE;
                else ws <= W_PIX;
                w_hx <= w_hx + 9'd1;
            end else if (!w_wait_g && !gr_req[0]) begin
                gr_req[0]  <= 1'b1;
                gr_addr[0] <= w_req_a;
                w_wait_g   <= 1'b1;
                w_p <= w_p + 2'd1;
            end
        end
        default: ws <= W_IDLE;
    endcase
    if (!r_go) mq_n <= mq_n + {4'd0, ws == W_META} - {4'd0, c_pop3};
end

assign lb_ab = gx;
assign lb_wb = (ph == 3'd6) ? (gy[0] ? 2'b10 : 2'b01) : 2'b00;

assign tb_ab = hcnt;
wire [7:0] t_pix = vcnt[0] ? tb_qb1 : tb_qb0;     // {colour, pen}
wire [7:0] spr_now = gy[0] ? lb_qb1 : lb_qb0;
wire [1:0] p_pix  = {xram_qb[{1'b1, p_col[1:0]}], xram_qb[{1'b0, p_col[1:0]}]};
typedef enum logic [1:0] {K_TILE, K_SPR, K_PNL} kind_t;
kind_t      kind, kind_d;
logic [7:0] pidx, pidx_d;
always_comb begin
    if (p_on)                         begin kind = K_PNL;  pidx = {p_row[7:2], p_pix};    end
    else if (spr_now[3:0] != 4'd0)    begin kind = K_SPR;  pidx = {4'd0, spr_now[3:0]};   end
    else                              begin kind = K_TILE; pidx = t_pix;                  end
end
always_comb begin
    pal_a = CH_LO + {4'd0, pidx_d};
    case (ph)
        3'd6: case (kind)
                  K_PNL:   pal_a = RD_LO  + {4'd0, pidx};
                  K_SPR:   pal_a = SP_PAL + {4'd0, pidx};
                  default: pal_a = CH_LO  + {4'd0, pidx};
              endcase
        3'd7: pal_a = (kind_d == K_PNL) ? RD_HI + {4'd0, pidx_d} : CH_HI + {4'd0, pidx_d};
        default: ;
    endcase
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

logic [7:0] pal_lo, rgb_r, rgb_g, rgb_b;
logic       hbl_d, vbl_d, hs_d, vs_d;
wire  [7:0] pv = (kind_d == K_SPR) ? pal_lo : {pal_q[3:0], pal_lo[3:0]};
always_ff @(posedge clk) begin
    if (ph == 3'd6) begin kind_d <= kind; pidx_d <= pidx; end
    if (ph == 3'd7) pal_lo <= pal_q;
    if (ph == 3'd0) begin
        if (kind_d == K_SPR) begin rgb_r <= s2(pv[7:6]); rgb_g <= s3(pv[5:3]); rgb_b <= s3(pv[2:0]); end
        else                 begin rgb_r <= w2(pv[7:6]); rgb_g <= w3(pv[5:3]); rgb_b <= w3(pv[2:0]); end
    end
    if (ce_pix) begin
        hbl_d <= hblank_raw;  vbl_d <= vblank_raw;  hs_d <= hsync_raw;  vs_d <= vsync_raw;
        video_hblank <= hbl_d;  video_vblank <= vbl_d;  video_hs <= hs_d;  video_vs <= vs_d;
        video_r <= rgb_r;  video_g <= rgb_g;  video_b <= rgb_b;
    end
end

typedef enum logic [2:0] {S_IDLE, S_ATTR, S_CHECK, S_FETCH, S_WAIT, S_DRAW, S_NEXT} sstate_t;
sstate_t     ss = S_IDLE;
logic  [4:0] sk;
logic  [2:0] sa;
logic  [7:0] s_y, s_at, s_code, s_x;
logic  [8:0] s_tile;
logic  [3:0] s_row;
logic  [2:0] sf;
logic  [2:0] s_got;
logic        s_wait_g = 1'b0;
logic [12:0] s_lkey;                         // rows of the last fetch: an identical sprite reuses them
logic        s_lok = 1'b0;
logic  [3:0] s_out = 4'd0, s_drop = 4'd0;   // rows requested and not received / to drop after a line restart
wire  [12:0] s_key = {s_at[5], s_code[7], s_rr[4] ^ s_at[7], s_code[5:0], (s_at[7] ? 4'd15 - s_rr[3:0] : s_rr[3:0])};
wire         s_issue = ss == S_FETCH && !s_wait_g && !gr_req[1];
logic  [7:0] s_pl[6];
logic  [4:0] sd;

wire [6:0] s_offs = 7'h20 + {(5'd23 - sk), 2'b00};
assign sram_ab = {2'b00, s_offs} + {6'd0, sa};

wire [9:0] s_sy = 10'd252 - {2'b00, s_y};
wire [9:0] s_rr = {1'b0, gyn} - s_sy;
wire [1:0] sf_half  = sf >= 3'd3 ? 2'd1 : 2'd0;
wire [1:0] sf_plane = sf >= 3'd3 ? 2'(sf - 3'd3) : 2'(sf);
wire [16:0] sf_off  = (sf_plane == 2'd0 ? 17'h8000 : sf_plane == 2'd1 ? 17'h4000 : 17'h0000) +
                      {3'd0, s_tile, sf_half[0], s_row};

wire [3:0] sd_x  = s_at[6] ? 4'd15 - sd[3:0] : sd[3:0];
wire [2:0] sd_b  = 3'd7 - sd_x[2:0];
wire [2:0] sd_pen = sd_x[3] ? {s_pl[3][sd_b], s_pl[4][sd_b], s_pl[5][sd_b]}
                            : {s_pl[0][sd_b], s_pl[1][sd_b], s_pl[2][sd_b]};
assign clut_a = SP_CLUT + {4'd0, s_at[4:0], sd_pen};

wire   lb_we = ss == S_DRAW && sd != 5'd0 && clut_q[3:0] != 4'd0;
assign lb_aa = 9'({1'b0, s_x} + {5'd0, 4'(sd - 5'd1)});
assign lb_da = {4'd0, clut_q[3:0]};
assign lb_wa = lb_we ? (gyn[0] ? 2'b10 : 2'b01) : 2'b00;

always_ff @(posedge clk) begin
    gr_req[1] <= 1'b0;
    if (gr_gnt[1]) s_wait_g <= 1'b0;
    s_out <= s_out + {3'd0, s_issue} - {3'd0, gr_rdy[1]};
    if (gr_rdy[1] && s_drop != 4'd0) s_drop <= s_drop - 4'd1;
    if (gr_rdy[1] && s_drop == 4'd0) begin s_pl[s_got] <= gr_q[{s_row[2:0], 3'b000} +: 8]; s_got <= s_got + 3'd1; end
    if (reset) begin                            // no request may be lost in rom_rows' reset: the counts stay true
        ss <= S_IDLE;  s_wait_g <= 1'b0;  s_out <= 4'd0;  s_drop <= 4'd0;  s_lok <= 1'b0;
    end else if (ce_pix && hcnt == 9'd383) begin
        s_lok <= 1'b0;  s_drop <= s_out + {3'd0, s_issue} - {3'd0, gr_rdy[1]};
        ss <= S_ATTR;  sk <= 5'd0;  sa <= 3'd0;
    end else case (ss)
        S_IDLE: ;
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
            if (s_rr[9:5] == 5'd0) begin
                s_tile <= {s_at[5], s_code[7], s_rr[4] ^ s_at[7], s_code[5:0]};
                s_row  <= s_at[7] ? 4'd15 - s_rr[3:0] : s_rr[3:0];
                if (s_lok && s_lkey == s_key) begin sd <= 5'd0; ss <= S_DRAW; end   // same rows as the last fetch
                else begin sf <= 3'd0; s_got <= 3'd0; s_lkey <= s_key; s_lok <= 1'b1; ss <= S_FETCH; end
            end else ss <= S_NEXT;
        end
        S_FETCH: if (s_issue) begin
            gr_req[1]  <= 1'b1;
            gr_addr[1] <= {8'd0, sp_base + sf_off};
            s_wait_g   <= 1'b1;
            if (sf == 3'd5) ss <= S_WAIT;
            else sf <= sf + 3'd1;
        end
        S_WAIT: if (s_got == 3'd6) begin sd <= 5'd0; ss <= S_DRAW; end
        S_DRAW: begin
            if (sd == 5'd16) ss <= S_NEXT;
            sd <= sd + 5'd1;
        end
        S_NEXT: begin
            if (sk == 5'd23) ss <= S_IDLE;
            else begin sk <= sk + 5'd1; ss <= S_ATTR; end
        end
        default: ss <= S_IDLE;
    endcase
end

endmodule

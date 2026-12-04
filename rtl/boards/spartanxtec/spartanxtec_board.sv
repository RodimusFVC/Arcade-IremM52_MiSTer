//  Copyright (C) 2026 Rodimus
// Based on MAME spartanxtec.cpp (David Haywood, BSD-3-Clause)
// Spartan X, Tecfri bootleg PCB (variant 19): main Z80, sound Z80 + three AY-3-8912, one 64 x 32 tile layer of 8 x 8
// tiles with four row-scroll groups, 256 16 x 16 sprites (4 bytes each). Graphics ROMs are inverted (decoded on read).
// Region slots: 0 main, 1 sound, 2 gfx1 tiles, 3 gfx2 sprites (DDR3; plane = length / 3), 7 PROMs (B / G / R 0x200 each).
// Raster and CPU / PSG clocks: no board documentation; 384 x 264 at 6.144 MHz (60.6 Hz, 256 x 240 shown), Z80s at
// 4.096 MHz, AY at 1.024 MHz, sound timer IRQ 1 kHz. #unverified

module spartanxtec_board
(
    input  logic        clk,                // 49.152 MHz
    input  logic        reset,
    input  logic        pause,
    input  logic [47:0][7:0] rom_rgn,

    input  logic  [7:0] in0, in1, dsw1, dsw2,
    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic        ce_pix,
    output logic  [7:0] video_r, video_g, video_b,
    output logic        video_hs, video_vs, video_hblank, video_vblank,

    output chip_pool_pkg::z80pa_i_t cpu_i,
    input  chip_pool_pkg::z80pa_o_t cpu_o,
    output chip_pool_pkg::z80pa_i_t snd_cpu_i,
    input  chip_pool_pkg::z80pa_o_t snd_cpu_o,
    output chip_pool_pkg::ay8910_i_t [2:0] ay_i,
    input  chip_pool_pkg::ay8910_o_t [2:0] ay_o,
    output logic signed [15:0] audio,

    output logic [17:0] cpu_rom_a,
    input  logic  [7:0] cpu_rom_q,
    output logic [17:0] snd_rom_a,
    input  logic  [7:0] snd_rom_q,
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
    output logic [11:0] xram_aa,  output logic [7:0] xram_da, output logic xram_wa,  input logic [7:0] xram_qa,
    output logic  [9:0] sram_aa,  output logic [7:0] sram_da, output logic sram_wa,  input logic [7:0] sram_qa,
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

function automatic [23:0] r16(input [7:0] lo, input [7:0] hi); r16 = {hi, lo, 8'h00}; endfunction
function automatic [23:0] div3(input [23:0] len);
    case (len)
        24'h006000: div3 = 24'h002000;  24'h00C000: div3 = 24'h004000;
        24'h018000: div3 = 24'h008000;  24'h030000: div3 = 24'h010000;
        default:    div3 = 24'h000000;
    endcase
endfunction
wire [23:0] main_base = r16(rom_rgn[0],  rom_rgn[1]),  main_start = r16(rom_rgn[2],  rom_rgn[3]);
wire [23:0] main_len  = r16(rom_rgn[4],  rom_rgn[5]);
wire [23:0] snd_base  = r16(rom_rgn[6],  rom_rgn[7]),  snd_start  = r16(rom_rgn[8],  rom_rgn[9]);
wire [23:0] snd_len   = r16(rom_rgn[10], rom_rgn[11]);
wire [24:0] g1_base   = {1'b0, r16(rom_rgn[12], rom_rgn[13])};
wire [24:0] g2_base   = {1'b0, r16(rom_rgn[18], rom_rgn[19])};
wire [23:0] g1_plane  = div3(r16(rom_rgn[16], rom_rgn[17]));
wire [23:0] g2_plane  = div3(r16(rom_rgn[22], rom_rgn[23]));
wire [11:0] prom      = {rom_rgn[42][3:0], 8'h00};

// ---- clocks: pixel 49.152 / 8, Z80 / 12, AY / 48, sound timer 1 kHz ----
logic [2:0]  ph = 3'd0;
logic [3:0]  zc = 4'd0;
logic [5:0]  ac = 6'd0;
logic [15:0] tc = 16'd0;
always_ff @(posedge clk) begin
    ph <= ph + 3'd1;
    zc <= (zc == 4'd11) ? 4'd0 : zc + 4'd1;
    ac <= (ac == 6'd47) ? 6'd0 : ac + 6'd1;
    if (!pause) tc <= (tc == 16'd49151) ? 16'd0 : tc + 16'd1;
end
assign ce_pix = ph == 3'd7;
wire cen_p  = zc == 4'd0  && !pause;
wire cen_n  = zc == 4'd6  && !pause;
wire ay_ce  = ac == 6'd0  && !pause;
wire tick1k = tc == 16'd49151 && !pause;

// ---- raster ----
localparam [9:0] H_LAST = 10'd383, XS = 10'd128, XE = 10'd384;
localparam [8:0] V_LAST = 9'd263,  V_VIS = 9'd240;
logic [9:0] hcnt = 10'd0;
logic [8:0] vcnt = 9'd0;
wire        eol = ce_pix && hcnt == H_LAST;
wire  [8:0] vnx = (vcnt == V_LAST) ? 9'd0 : vcnt + 9'd1;
always_ff @(posedge clk) if (ce_pix) begin
    if (hcnt == H_LAST) begin hcnt <= 10'd0; vcnt <= vnx; end
    else hcnt <= hcnt + 10'd1;
end
wire       hblank_raw = hcnt < XS || hcnt >= XE;
wire       vblank_raw = vcnt >= V_VIS;
wire [9:0] hs_start   = 10'd24 + {{5{h_adj[3]}}, h_adj, 1'b0};
wire [3:0] vadj_c     = ($signed(v_adj) > 4'sd3) ? 4'd3 : ($signed(v_adj) < -4'sd3) ? 4'b1101 : v_adj;
wire [8:0] vs_start   = 9'd248 + {{5{vadj_c[3]}}, vadj_c};
wire       hsync_raw  = hcnt >= hs_start && hcnt < hs_start + 10'd32;
wire       vsync_raw  = vcnt >= vs_start && vcnt < vs_start + 9'd3;

// ---- main CPU ----
wire [15:0] a    = cpu_o.a;
wire [7:0]  dout = cpu_o.dout;
wire mem_wr  = ~cpu_o.mreq_n & ~cpu_o.wr_n & cpu_o.rfsh_n;
wire int_ack = ~cpu_o.iorq_n & ~cpu_o.m1_n;
logic mem_wr_d = 1'b0;
always_ff @(posedge clk) mem_wr_d <= mem_wr;
wire mem_wstb = mem_wr & ~mem_wr_d;

wire [15:0] ra = pause ? hs_address : a;
wire sel_rom  = ~a[15];
wire sel_in   = a[15:2] == 14'b1000_0001_0000_00;        // 8100-8103
wire sel_scr  = a[15:8] == 8'hA9 && a[6:2] == 5'd0;      // a900-a903 / a980-a983
wire sel_sprt = a[15:10] == 6'b1100_01;                  // c400-c7ff
wire sel_vram = ra[15:12] == 4'hD;
wire sel_wram = ra[15:12] == 4'hE;

// sound CPU bus (decoded here: the main block clears the latch flag on its read)
wire [15:0] sa    = snd_cpu_o.a;
wire        s_mrd = ~snd_cpu_o.mreq_n & ~snd_cpu_o.rd_n;
wire        s_mwr = ~snd_cpu_o.mreq_n & ~snd_cpu_o.wr_n & snd_cpu_o.rfsh_n;
wire        s_iord = ~snd_cpu_o.iorq_n & ~snd_cpu_o.rd_n & snd_cpu_o.m1_n;
wire        s_iowr = ~snd_cpu_o.iorq_n & ~snd_cpu_o.wr_n;
wire        s_ack  = ~snd_cpu_o.iorq_n & ~snd_cpu_o.m1_n;
wire        s_rom  = sa[15:12] == 4'h0;
wire        s_ram  = sa[15:10] == 6'b1000_00;
wire        s_lat  = sa == 16'hC000;
logic s_mrd_d = 1'b0;
always_ff @(posedge clk) s_mrd_d <= s_mrd & s_lat;
wire snd_latch_rd = s_mrd & s_lat & ~s_mrd_d;

logic [7:0] scr_lo [4], scr_hi [4];
logic [7:0] latch;
logic       latch_pend, irq, snd_irq;
always_ff @(posedge clk) begin
    if (reset) begin
        irq <= 1'b0;  latch_pend <= 1'b0;
    end else begin
        if (eol && vnx == V_VIS) irq <= 1'b1;
        if (mem_wstb) begin
            if (a == 16'h8000) begin latch <= dout; latch_pend <= 1'b1; end
            if (a == 16'h8200) irq <= 1'b0;
            if (sel_scr) begin
                if (a[7]) scr_hi[a[1:0]] <= dout;
                else      scr_lo[a[1:0]] <= dout;
            end
        end
        if (snd_latch_rd) latch_pend <= 1'b0;
    end
end

assign cpu_rom_a = 18'(main_base + ({8'd0, a} - main_start));
wire   rom_in    = {8'd0, a} >= main_start && ({8'd0, a} - main_start) < main_len;

assign wram_a  = ra[11:0];
assign wram_d  = pause ? hs_data_in : dout;
assign wram_we = pause ? hs_write & sel_wram : mem_wr & sel_wram;
assign vram_aa = ra[11:0];
assign vram_da = wram_d;
assign vram_wa = pause ? hs_write & sel_vram : mem_wr & sel_vram;
assign hs_data_out = sel_vram ? vram_qa : wram_q;
assign sram_aa = a[9:0];
assign sram_da = dout;
assign sram_wa = mem_wr & sel_sprt;

logic [7:0] in_q;
always_comb case (a[1:0])
    2'd0: in_q = dsw1;  2'd1: in_q = dsw2;  2'd2: in_q = in0;  default: in_q = in1;
endcase

logic [7:0] cpu_di;
always_comb begin
    if (int_ack)       cpu_di = 8'hFF;
    else if (sel_rom)  cpu_di = rom_in ? cpu_rom_q : 8'h00;
    else if (sel_in)   cpu_di = in_q;
    else if (sel_scr)  cpu_di = a[7] ? scr_hi[a[1:0]] : scr_lo[a[1:0]];
    else if (sel_sprt) cpu_di = sram_qa;
    else if (sel_vram) cpu_di = vram_qa;
    else if (sel_wram) cpu_di = wram_q;
    else               cpu_di = 8'h00;
end

assign cpu_i.reset_n = 1'b1;
assign cpu_i.cen_p   = cen_p;
assign cpu_i.cen_n   = cen_n;
assign cpu_i.wait_n  = 1'b1;
assign cpu_i.int_n   = ~irq;
assign cpu_i.nmi_n   = 1'b1;
assign cpu_i.busrq_n = 1'b1;
assign cpu_i.di      = cpu_di;

// ---- sound CPU: 0000-0fff ROM, 8000-83ff RAM, c000 latch; IO 00 IRQ ack, 12 / 13 AY3, 14 / 15 AY1, 18 / 19 AY2 ----

always_ff @(posedge clk) begin
    if (reset) snd_irq <= 1'b0;
    else if (tick1k) snd_irq <= 1'b1;
    else if (s_iowr && sa[7:0] == 8'h00) snd_irq <= 1'b0;
end

assign snd_rom_a = 18'(snd_base + ({8'd0, sa} - snd_start));
wire   s_rom_in  = {8'd0, sa} >= snd_start && ({8'd0, sa} - snd_start) < snd_len;
assign xram_aa = {2'b00, sa[9:0]};
assign xram_da = snd_cpu_o.dout;
assign xram_wa = s_mwr & s_ram;

// AY n: n = 0 at ports 14 / 15, 1 at 18 / 19, 2 at 12 / 13 (even = address / read, odd = data)
wire [2:0] ay_hit = {sa[7:1] == 7'h09, sa[7:1] == 7'h0C, sa[7:1] == 7'h0A};
logic [7:0] s_io_q;
always_comb begin
    s_io_q = 8'hFF;
    for (int n = 0; n < 3; n++) if (ay_hit[n] && !sa[0]) s_io_q = ay_o[n].dout;
end
always_comb for (int n = 0; n < 3; n++) begin
    ay_i[n].rst    = reset;
    ay_i[n].ce     = ay_ce;
    ay_i[n].sel    = 1'b1;
    ay_i[n].bc2    = 1'b1;
    ay_i[n].din    = snd_cpu_o.dout;
    ay_i[n].ioa_in = 8'hFF;
    ay_i[n].iob_in = 8'hFF;
    ay_i[n].ym     = 1'b0;
    if (ay_hit[n] && s_iowr && !sa[0])      {ay_i[n].bdir, ay_i[n].bc1} = 2'b11;
    else if (ay_hit[n] && s_iowr && sa[0])  {ay_i[n].bdir, ay_i[n].bc1} = 2'b10;
    else if (ay_hit[n] && s_iord && !sa[0]) {ay_i[n].bdir, ay_i[n].bc1} = 2'b01;
    else                                    {ay_i[n].bdir, ay_i[n].bc1} = 2'b00;
end

logic [7:0] snd_di;
always_comb begin
    if (s_ack)       snd_di = 8'hFF;
    else if (s_iord) snd_di = s_io_q;
    else if (s_rom)  snd_di = s_rom_in ? snd_rom_q : 8'h00;
    else if (s_ram)  snd_di = xram_qa;
    else if (s_lat)  snd_di = latch;
    else             snd_di = 8'h00;
end

assign snd_cpu_i.reset_n = 1'b1;
assign snd_cpu_i.cen_p   = cen_p;
assign snd_cpu_i.cen_n   = cen_n;
assign snd_cpu_i.wait_n  = 1'b1;
assign snd_cpu_i.int_n   = ~snd_irq;
assign snd_cpu_i.nmi_n   = ~latch_pend;
assign snd_cpu_i.busrq_n = 1'b1;
assign snd_cpu_i.di      = snd_di;

// three PSGs at equal level (no mixer documentation): sum of the nine channels
logic signed [19:0] mix_sum;
always_ff @(posedge clk) begin
    mix_sum <= 20'($signed(ay_o[0].mix)) + 20'($signed(ay_o[1].mix)) + 20'($signed(ay_o[2].mix));
    audio   <= (mix_sum >>> 3) > 20'sd32767 ? 16'sd32767 : (mix_sum >>> 3) < -20'sd32768 ? -16'sd32768 : 16'(mix_sum >>> 3);
end

// ---- line renderer: line L drawn during line L - 1 into buffer L[0] ----
wire        r_go   = eol && (vnx == V_LAST || vnx <= V_VIS - 9'd2);
wire  [7:0] r_line = (vnx == V_LAST) ? 8'd0 : 8'(vnx + 9'd1);
logic       r_par = 1'b0;
logic [7:0] r_ly = 8'd0;
always_ff @(posedge clk) if (r_go) begin
    r_par <= r_line[0];
    r_ly  <= crt_flip ? 8'd239 - r_line : r_line;
end

// tiles: map x = (screen x + scroll - 100) mod 512; map row r (r < 30) uses scroll group (r + 2) / 8, rows 30-31 none
wire  [4:0] t_row  = r_ly[7:3];
wire  [5:0] t_grp6 = {1'b0, t_row} + 6'd2;
wire [15:0] t_scr  = (t_row < 5'd30) ? {scr_hi[t_grp6[4:3]], scr_lo[t_grp6[4:3]]} : 16'd0;
wire  [8:0] t_mx0  = 9'(16'd128 + t_scr - 16'd100);

typedef enum logic [2:0] {T_IDLE, T_INIT, T_CODE, T_ATTR, T_META, T_REQ, T_DRAIN} tstate_t;
tstate_t    ts = T_IDLE;
logic [5:0] t_col;
logic [5:0] t_n;                            // tiles issued this line (33 cover 256 pixels)
logic [7:0] t_code;
logic [9:0] t_tile;
logic [1:0] t_p;
logic [4:0] t_infl = 5'd0;
logic       t_wait_g = 1'b0;
logic       t_start = 1'b0;

assign vram_ab = {ts == T_ATTR, t_row, t_col};

logic [7:0] tq [16];
logic [3:0] tq_wp = 4'd0, tq_rp = 4'd0;
logic [4:0] tq_n = 5'd0;
logic [6:0] tm [8];                         // {category, flipx, colour5}
logic [2:0] tm_wp = 3'd0, tm_rp = 3'd0;
logic [3:0] tm_n = 4'd0;
logic       tc_busy = 1'b0;
logic [7:0] tc_b [3];
logic [6:0] tc_meta;
logic [2:0] tc_px;
logic [9:0] tc_x;
logic [1:0] tc_pop = 2'd0;

wire t_issue  = ts == T_REQ && !t_wait_g && !gr_req[0] && t_infl < 5'd12;
wire tq_pop1  = tc_pop != 2'd0;
wire tc_take  = !tc_busy && tc_pop == 2'd0 && tm_n != 4'd0 && tq_n >= 5'd3;
wire t_mpush  = ts == T_META && tm_n < 4'd7;
wire [24:0] t_req_a = g1_base + 25'(t_p == 2'd0 ? 24'd0 : t_p == 2'd1 ? g1_plane : {g1_plane[22:0], 1'b0}) +
                      {12'd0, t_tile, 3'd0};

always_ff @(posedge clk) begin
    if (gr_rdy[0]) begin tq[tq_wp] <= ~gr_q[{r_ly[2:0], 3'b000} +: 8]; tq_wp <= tq_wp + 4'd1; end
    if (tq_pop1) tq_rp <= tq_rp + 4'd1;
    tq_n <= tq_n + {4'd0, gr_rdy[0]} - {4'd0, tq_pop1};
    if (r_go) begin tq_wp <= 4'd0; tq_rp <= 4'd0; tq_n <= 5'd0; end
end

always_ff @(posedge clk) begin
    gr_req[0] <= 1'b0;
    t_start   <= 1'b0;
    if (gr_gnt[0]) t_wait_g <= 1'b0;
    if (reset) begin
        ts <= T_IDLE;  t_wait_g <= 1'b0;  t_infl <= 5'd0;
    end else if (r_go) begin
        ts <= T_INIT;  t_infl <= 5'd0;  tm_wp <= 3'd0;  t_n <= 6'd0;
    end else begin
        case (ts)
            T_IDLE: ;
            T_INIT: begin t_col <= t_mx0[8:3]; t_start <= 1'b1; ts <= T_CODE; end
            T_CODE: ts <= T_ATTR;
            T_ATTR: begin t_code <= vram_qb; ts <= T_META; end
            T_META: if (t_mpush) begin
                t_tile <= {vram_qb[7:6], t_code};
                tm[tm_wp] <= {t_row < 5'd6 || vram_qb[4:1] > 4'd12, vram_qb[5], vram_qb[4:0]};
                tm_wp <= tm_wp + 3'd1;
                t_p <= 2'd0;
                ts <= T_REQ;
            end
            T_REQ: if (t_issue) begin
                gr_req[0]  <= 1'b1;
                gr_addr[0] <= t_req_a;
                t_wait_g   <= 1'b1;
                t_p <= t_p + 2'd1;
                if (t_p == 2'd2) begin
                    t_n   <= t_n + 6'd1;
                    t_col <= t_col + 6'd1;
                    ts <= (t_n == 6'd32) ? T_DRAIN : T_CODE;
                end
            end
            T_DRAIN: if (t_infl == 5'd0 && tm_n == 4'd0 && !tc_busy && tc_pop == 2'd0) ts <= T_IDLE;
            default: ts <= T_IDLE;
        endcase
        t_infl <= t_infl + {4'd0, t_issue} - {4'd0, tq_pop1};
    end
end

always_ff @(posedge clk) begin
    if (tc_pop != 2'd0) tc_pop <= tc_pop - 2'd1;
    if (r_go) begin
        tc_busy <= 1'b0;  tm_rp <= 3'd0;  tm_n <= 4'd0;  tc_pop <= 2'd0;
    end else begin
        if (t_start) tc_x <= XS - {7'd0, t_mx0[2:0]};
        if (tc_take) begin
            for (int k = 0; k < 3; k++) tc_b[k] <= tq[4'(tq_rp + 4'(k))];
            tc_meta <= tm[tm_rp];
            tm_rp <= tm_rp + 3'd1;
            tc_px <= 3'd0;
            tc_busy <= 1'b1;
            tc_pop <= 2'd3;
        end
        if (tc_busy) begin
            tc_x  <= tc_x + 10'd1;
            tc_px <= tc_px + 3'd1;
            if (tc_px == 3'd7) tc_busy <= 1'b0;
        end
        tm_n <= tm_n + {3'd0, t_mpush} - {3'd0, tc_take};
    end
end
wire [2:0] tc_bit = tc_meta[5] ? tc_px : 3'd7 - tc_px;
wire [2:0] tc_pen = {tc_b[0][tc_bit], tc_b[1][tc_bit], tc_b[2][tc_bit]};
assign tb_aa = tc_x[8:0];
assign tb_da = {tc_meta[4:0], tc_pen};
assign tx_da = {7'd0, tc_meta[6]};
assign tb_wa = (tc_busy && tc_x >= XS && tc_x < XE) ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// sprites: entry k = {code, y, x, attr}; y = (225 - byte 1) mod 256, rows y..y+15 (no wrap), x = byte 2 + 128
typedef enum logic [3:0] {S_IDLE, S_SCAN, S_CHK, S_B0, S_B2, S_B3, S_B3W, S_REQ, S_WAIT, S_DRAW, S_NEXT} sstate_t;
sstate_t     ss = S_IDLE;
logic [7:0]  s_k;
logic [7:0]  s_code8, s_x, s_attr;
logic [3:0]  s_r;
logic [2:0]  s_f, s_got;
logic [7:0]  s_pl [6];
logic [3:0]  s_d;
logic        s_wait_g = 1'b0;

always_comb case (ss)
    S_B0:    sram_ab = {s_k, 2'd0};
    S_B2:    sram_ab = {s_k, 2'd2};
    S_B3:    sram_ab = {s_k, 2'd3};
    default: sram_ab = {s_k, 2'd1};
endcase
wire [7:0] s_y   = 8'd225 - sram_qb;
wire [8:0] s_rel = {1'b0, r_ly} - {1'b0, s_y};
wire [9:0] s_tile = {s_attr[7:6], s_code8};
wire [1:0] s_pl_i = s_f >= 3'd3 ? 2'(s_f - 3'd3) : s_f[1:0];
wire       s_half = s_f >= 3'd3;
wire [24:0] s_req_a = g2_base + 25'(s_pl_i == 2'd0 ? 24'd0 : s_pl_i == 2'd1 ? g2_plane : {g2_plane[22:0], 1'b0}) +
                      {10'd0, s_tile, s_half, s_r};

always_ff @(posedge clk) begin
    gr_req[1] <= 1'b0;
    if (gr_gnt[1]) s_wait_g <= 1'b0;
    if (gr_rdy[1]) begin s_pl[s_got] <= ~gr_q[{s_r[2:0], 3'b000} +: 8]; s_got <= s_got + 3'd1; end
    if (reset) begin
        ss <= S_IDLE;  s_wait_g <= 1'b0;
    end else if (r_go) begin
        ss <= S_SCAN;  s_k <= 8'd0;
    end else case (ss)
        S_IDLE: ;
        S_SCAN: ss <= S_CHK;
        S_CHK: begin
            if (s_rel < 9'd16) begin s_r <= s_rel[3:0]; ss <= S_B0; end
            else ss <= S_NEXT;
        end
        S_B0:  ss <= S_B2;
        S_B2:  begin s_code8 <= sram_qb; ss <= S_B3; end
        S_B3:  begin s_x <= sram_qb; ss <= S_B3W; end
        S_B3W: begin s_attr <= sram_qb; s_f <= 3'd0; s_got <= 3'd0; ss <= S_REQ; end
        S_REQ: if (!s_wait_g && !gr_req[1]) begin
            gr_req[1]  <= 1'b1;
            gr_addr[1] <= s_req_a;
            s_wait_g   <= 1'b1;
            s_f <= s_f + 3'd1;
            if (s_f == 3'd5) ss <= S_WAIT;
        end
        S_WAIT: if (s_got == 3'd6) begin ss <= S_DRAW; s_d <= 4'd0; end
        S_DRAW: begin
            if (s_d == 4'd15) ss <= S_NEXT;
            s_d <= s_d + 4'd1;
        end
        S_NEXT: begin
            if (s_k == 8'd255) ss <= S_IDLE;
            else begin s_k <= s_k + 8'd1; ss <= S_SCAN; end
        end
        default: ss <= S_IDLE;
    endcase
end

wire [3:0] sd_c   = s_attr[5] ? 4'd15 - s_d : s_d;
wire [2:0] sd_bit = 3'd7 - sd_c[2:0];
wire [2:0] sd_pen = sd_c[3] ? {s_pl[3][sd_bit], s_pl[4][sd_bit], s_pl[5][sd_bit]}
                            : {s_pl[0][sd_bit], s_pl[1][sd_bit], s_pl[2][sd_bit]};
wire [9:0] sd_x   = {2'b00, s_x} + 10'd128 + {6'd0, s_d};
assign lb_aa = sd_x[8:0];
assign lb_da = {s_attr[4:0], ~sd_pen};      // stored inverted: 0 = pen 7 = transparent, the cleared state
assign lb_wa = (ss == S_DRAW && sd_pen != 3'd7 && !sd_x[9]) ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- display ----
logic [2:0] pp = 3'd7;
always_ff @(posedge clk) pp <= ce_pix ? 3'd0 : (pp == 3'd7 ? 3'd7 : pp + 3'd1);

wire [8:0] xr = crt_flip ? 9'd511 - hcnt[8:0] : hcnt[8:0];
assign tb_ab = xr;
assign lb_ab = xr;
assign lb_wb = (pp == 3'd3 && !vblank_raw && !hblank_raw) ? (vcnt[0] ? 2'b10 : 2'b01) : 2'b00;

wire [7:0] tq_d = vcnt[0] ? tb_qb1 : tb_qb0;
wire       cat  = vcnt[0] ? tx_qb1[0] : tx_qb0[0];
wire [7:0] sq_d = vcnt[0] ? lb_qb1 : lb_qb0;
wire       sel_spr = sq_d[2:0] != 3'd0 && !cat;
wire [8:0] idx  = sel_spr ? {1'b0, sq_d[7:3], ~sq_d[2:0]} : {1'b1, tq_d};

logic [11:0] d_ag, d_ab;
always_comb begin
    pal_a = d_ab;
    case (pp)
        3'd1: pal_a = prom + {3'd0, idx} + 12'h400;      // R
        3'd2: pal_a = d_ag;                              // G
        default: ;                                       // B
    endcase
end
logic [7:0] c_r, c_g, c_b;
always_ff @(posedge clk) begin
    if (pp == 3'd1) begin d_ag <= prom + {3'd0, idx} + 12'h200; d_ab <= prom + {3'd0, idx}; end
    if (pp == 3'd2) c_r <= pal_q;
    if (pp == 3'd3) c_g <= pal_q;
    if (pp == 3'd4) c_b <= pal_q;
    if (ce_pix) begin
        video_hblank <= hblank_raw;  video_vblank <= vblank_raw;  video_hs <= hsync_raw;  video_vs <= vsync_raw;
        video_r <= {c_r[3:0], c_r[3:0]};
        video_g <= {c_g[3:0], c_g[3:0]};
        video_b <= {c_b[3:0], c_b[3:0]};
    end
end

endmodule

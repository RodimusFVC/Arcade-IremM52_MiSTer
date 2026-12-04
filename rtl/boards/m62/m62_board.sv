//  Copyright (C) 2026 Rodimus
// Based on MAME m62.cpp, m62_v.cpp (smf, David Haywood, BSD-3-Clause)
// Variants (index 1 byte 0): 7 ldrun, 8 kungfum, 9 ldrun2, 10 ldrun3, 11 ldrun4, 12 battroad, 13 lotlot, 14 kidniki,
// 15 spelunkr, 16 spelunk2, 17 youjyudn, 18 horizon, 20 bkungfu (tile layer drawn by the bkungfu_mcu stand-in).
// Region slots: 0 main, 6 / 5 main bank windows (>= 0x10000), 1 sound, 2-4 gfx1-3 (DDR3; plane = length / 3),
// 7 PROMs (chr 0x000-0x3FF, sprite R/G/B 0x400-0x6FF, sprite height 0x700, text 0x800-0xAFF).

module m62_board
(
    input  logic        clk,                // 49.152 MHz
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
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

    output logic [17:0] cpu_rom_a,
    input  logic  [7:0] cpu_rom_q,
    output logic [11:0] pal_a,              // PROM block port B: palette (display)
    input  logic  [7:0] pal_q,
    output logic [11:0] clut_a,             // PROM block port A: sprite height
    input  logic  [7:0] clut_q,

    output logic  [1:0] gr_req,             // DDR3 rows: 0 tiles / text, 1 sprites
    output logic [1:0][24:0] gr_addr,
    input  logic  [1:0] gr_gnt,
    input  logic  [1:0] gr_rdy,
    input  logic [63:0] gr_q,
    output logic        mcu_req,            // DDR3 row client 2: bkungfu MCU stand-in data ROM
    output logic [24:0] mcu_addr,
    input  logic        mcu_gnt,
    input  logic        mcu_rdy,

    output logic [11:0] wram_a,   output logic [7:0] wram_d,  output logic wram_we,  input logic [7:0] wram_q,
    output logic [13:0] vram_aa,  output logic [7:0] vram_da, output logic vram_wa,  input logic [7:0] vram_qa,
    output logic [13:0] vram_ab,                                                     input logic [7:0] vram_qb,
    output logic [11:0] xram_aa,  output logic [7:0] xram_da, output logic xram_wa,  input logic [7:0] xram_qa,
    output logic [11:0] xram_ab,  output logic [7:0] xram_db, output logic xram_wb,  input logic [7:0] xram_qb,
    output logic  [8:0] sram_aa,  output logic [7:0] sram_da, output logic sram_wa,  input logic [7:0] sram_qa,
    output logic  [8:0] sram_ab,                                                     input logic [7:0] sram_qb,
    output logic  [8:0] lb_aa,    output logic [7:0] lb_da,   output logic [1:0] lb_wa,
    output logic  [8:0] lb_ab,                                output logic [1:0] lb_wb,
    input  logic  [7:0] lb_qb0,   input  logic [7:0] lb_qb1,
    output logic  [8:0] tb_aa,    output logic [7:0] tb_da,   output logic [7:0] tx_da,  output logic [1:0] tb_wa,
    output logic  [8:0] tb_ab,
    input  logic  [7:0] tb_qb0,   input  logic [7:0] tb_qb1,
    input  logic  [7:0] tx_qb0,   input  logic [7:0] tx_qb1,

    output logic        snd_wr,
    output logic  [7:0] snd_cmd,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write
);

wire v_ld1 = variant == 8'd7,  v_kung = variant == 8'd8,  v_ld2 = variant == 8'd9,  v_ld3 = variant == 8'd10;
wire v_ld4 = variant == 8'd11, v_bat  = variant == 8'd12, v_lot = variant == 8'd13, v_kid = variant == 8'd14;
wire v_spk = variant == 8'd15, v_sp2  = variant == 8'd16, v_you = variant == 8'd17, v_hor = variant == 8'd18;
wire v_bkf = variant == 8'd20;
wire split  = v_ld1 | v_ld2 | v_ld3 | v_bat;
wire wide   = v_ld1 | v_ld2 | v_ld3 | v_ld4 | v_lot | v_kid | v_spk | v_sp2;
wire has_fg = v_bat | v_lot | v_kid | v_spk | v_sp2 | v_you;
wire fg_top = has_fg & ~v_lot;

function automatic [23:0] r16(input [7:0] lo, input [7:0] hi); r16 = {hi, lo, 8'h00}; endfunction
wire [23:0] main_base = r16(rom_rgn[0],  rom_rgn[1]),  main_start = r16(rom_rgn[2],  rom_rgn[3]);
wire [23:0] main_len  = r16(rom_rgn[4],  rom_rgn[5]);
wire [23:0] bk_base   = r16(rom_rgn[36], rom_rgn[37]), bk_start   = r16(rom_rgn[38], rom_rgn[39]);
wire [23:0] bk_len    = r16(rom_rgn[40], rom_rgn[41]);
wire [24:0] g1_base   = {1'b0, r16(rom_rgn[12], rom_rgn[13])};
wire [24:0] g2_base   = {1'b0, r16(rom_rgn[18], rom_rgn[19])};
wire [24:0] g3_base   = {1'b0, r16(rom_rgn[24], rom_rgn[25])};
wire [23:0] bk2_base  = r16(rom_rgn[30], rom_rgn[31]), bk2_start  = r16(rom_rgn[32], rom_rgn[33]);
wire [23:0] bk2_len   = r16(rom_rgn[34], rom_rgn[35]);
function automatic [23:0] div3(input [23:0] len);  // graphics regions are 3 planes of 8K-64K
    case (len)
        24'h006000: div3 = 24'h002000;  24'h00C000: div3 = 24'h004000;
        24'h018000: div3 = 24'h008000;  24'h030000: div3 = 24'h010000;
        default:    div3 = 24'h000000;
    endcase
endfunction
wire [23:0] g3_len    = r16(rom_rgn[28], rom_rgn[29]);
wire [23:0] g1_plane  = div3(r16(rom_rgn[16], rom_rgn[17])), g2_plane = div3(r16(rom_rgn[22], rom_rgn[23]));
wire [23:0] g3_plane  = v_bat ? g3_len >> 1 : div3(g3_len);     // Battle Road text: 2 planes
wire [11:0] prom      = {rom_rgn[42][3:0], 8'h00};

logic [9:0] facc = 10'd0;
logic [2:0] ph = 3'd0;
wire [10:0] facc_nx = {1'b0, facc} + 11'd125;     // 8 MHz from 49.152 MHz: 125 / 768
wire        ce_b    = facc_nx >= 11'd768;
always_ff @(posedge clk) begin
    facc <= ce_b ? 10'(facc_nx - 11'd768) : facc_nx[9:0];
    ph   <= ph + 3'd1;
end
assign ce_pix = wide ? ce_b : ph == 3'd7;

wire [9:0] h_last = wide ? 10'd511 : 10'd383;
wire [9:0] xs     = wide ? 10'd64  : 10'd128;
wire [9:0] xe     = wide ? 10'd448 : 10'd384;
logic [9:0] hcnt = 10'd0;
logic [8:0] vcnt = 9'd0;
wire        eol  = ce_pix && hcnt == h_last;
wire  [8:0] vnx  = (vcnt == 9'd283) ? 9'd0 : vcnt + 9'd1;
always_ff @(posedge clk) if (ce_pix) begin
    if (hcnt == h_last) begin hcnt <= 10'd0; vcnt <= vnx; end
    else hcnt <= hcnt + 10'd1;
end

wire       hblank_raw = hcnt < xs || hcnt >= xe;
wire       vblank_raw = vcnt >= 9'd256;
wire [9:0] hs_start   = (wide ? 10'd472 : 10'd24) + {{5{h_adj[3]}}, h_adj, 1'b0};
wire [3:0] vadj_c     = ($signed(v_adj) > 4'sd3) ? 4'd3 : ($signed(v_adj) < -4'sd3) ? 4'b1101 : v_adj;
wire [8:0] vs_start   = 9'd262 + {{5{vadj_c[3]}}, vadj_c};
wire       hsync_raw  = hcnt >= hs_start && hcnt < hs_start + 10'd32;
wire       vsync_raw  = vcnt >= vs_start && vcnt < vs_start + 9'd3;

wire [15:0] a = cpu_o.a;
wire mem_wr = ~cpu_o.mreq_n & ~cpu_o.wr_n & cpu_o.rfsh_n;
wire io_rd  = ~cpu_o.iorq_n & ~cpu_o.rd_n & cpu_o.m1_n;
wire io_wr  = ~cpu_o.iorq_n & ~cpu_o.wr_n;
wire int_ack = ~cpu_o.iorq_n & ~cpu_o.m1_n;
logic mem_wr_d = 1'b0, io_wr_d = 1'b0, io_rd_d = 1'b0;
always_ff @(posedge clk) begin mem_wr_d <= mem_wr; io_wr_d <= io_wr; io_rd_d <= io_rd; end
wire mem_wstb = mem_wr & ~mem_wr_d;
wire io_wstb  = io_wr & ~io_wr_d;
wire io_rstb  = io_rd & ~io_rd_d;

wire cen_p = ce_pix & ~hcnt[0];
wire cen_n = ce_pix &  hcnt[0];

logic [15:0] hscroll, vscroll, textv;
logic [3:0]  bank, bank2;
logic        flip_reg, tb_mask, bgbank;
logic [1:0]  palbank;
logic [7:0]  bankctl0;
logic [1:0]  bankswap;
wire  [29:0] LD2_BANKS = 30'b111111110100001111100010100000;   // Lode Runner 2 bank for level 1-30 (bit n)
wire  [7:0]  ioa  = a[7:0];
wire  [7:0]  dout = cpu_o.dout;

always_ff @(posedge clk) begin
    if (reset) begin
        hscroll <= 16'd0;  vscroll <= 16'd0;  textv <= 16'd0;  bank <= 4'd0;  bank2 <= 4'd0;
        flip_reg <= 1'b0;  tb_mask <= 1'b0;  bgbank <= 1'b0;  palbank <= 2'd0;  bankctl0 <= 8'd0;  bankswap <= 2'd0;
    end else begin
        if (mem_wstb) begin
            if (v_kung && a == 16'hA000) hscroll[7:0]  <= dout;
            if (v_kung && a == 16'hB000) hscroll[15:8] <= dout;
            if (v_ld4  && a == 16'hC800) bank[0] <= dout[0];
            if (v_spk) case (a)
                16'hD000: vscroll[7:0] <= dout;  16'hD001: vscroll[15:8] <= dout;
                16'hD002: hscroll[7:0] <= dout;  16'hD003: hscroll[15:8] <= dout;
                16'hD004: bank <= {2'b00, dout[1:0]};
                16'hD005: palbank <= {1'b0, dout[0]};
                default: ;
            endcase
            if (v_sp2) case (a)
                16'hD000: vscroll[7:0] <= dout;
                16'hD001: hscroll[7:0] <= dout;
                16'hD002: begin hscroll[15:8] <= {7'd0, dout[1]}; vscroll[15:8] <= {7'd0, dout[0]}; palbank <= dout[3:2]; end
                16'hD003: begin bank <= {2'b00, dout[7:6]}; bank2 <= dout[5:2]; end
                default: ;
            endcase
        end
        if (io_wstb) begin
            if (ioa == 8'h01) flip_reg <= dout[0];
            if (v_ld2 && ioa == 8'h80) begin
                bankctl0 <= dout;
                if (dout >= 8'd1 && dout <= 8'd30) bank[0] <= LD2_BANKS[5'(dout - 8'd1)];
            end
            if (v_ld2 && ioa == 8'h81) bankswap <= (bankctl0 == 8'h01 && dout == 8'h0D) ? 2'd2 : 2'd0;
            if (v_ld3 && ioa == 8'h80) vscroll[7:0] <= dout;
            if (v_ld3 && ioa == 8'h81) tb_mask <= dout[0];
            if (v_ld4 && ioa == 8'h82) hscroll[15:8] <= dout;
            if (v_ld4 && ioa == 8'h83) hscroll[7:0]  <= dout;
            if (v_bat) case (ioa)
                8'h80: vscroll[7:0] <= dout;  8'h81: hscroll[15:8] <= dout;  8'h82: hscroll[7:0] <= dout;
                8'h83: bank <= dout[3:0];
                default: ;
            endcase
            if (v_kid) case (ioa)
                8'h80: hscroll[7:0] <= dout;  8'h81: hscroll[15:8] <= dout;
                8'h82: textv[7:0] <= dout;    8'h83: textv[15:8] <= dout;
                8'h84: bgbank <= dout[0];     8'h85: bank <= dout[3:0];
                default: ;
            endcase
            if (v_bkf) case (ioa)
                8'h80: hscroll[7:0] <= dout;  8'h81: hscroll[15:8] <= dout;  8'h83: bgbank <= dout[0];
                default: ;
            endcase
            if (v_you) case (ioa)
                8'h80: hscroll[15:8] <= dout;  8'h81: hscroll[7:0] <= dout;  8'h83: bank[0] <= dout[0];
                default: ;
            endcase
        end
        // Lode Runner 2 protection: after 01 / 0D, the second read of port 0x80 selects bank 1
        if (io_rstb && v_ld2 && ioa == 8'h80 && bankswap != 2'd0) begin
            bankswap <= bankswap - 2'd1;
            if (bankswap == 2'd1) bank[0] <= 1'b1;
        end
    end
end
assign snd_wr  = io_wstb && ioa == 8'h00;
assign snd_cmd = dout;

wire sel_rom_lo = ~a[15] | ((v_ld3 | v_hor | v_bkf) & a[15:14] == 2'b10);
wire bk_8k  = (v_ld2 | v_kid | v_spk) & a[15:13] == 3'b100;
wire bk_16k = (v_ld4 | v_you) & a[15:14] == 2'b10;
wire bk_bat = v_bat & a[15:13] == 3'b101;
wire bk_s2a = v_sp2 & a[15:12] == 4'h8;
wire bk_s2b = v_sp2 & a[15:12] == 4'h9;
wire sel_bank = bk_8k | bk_16k | bk_bat | bk_s2a | bk_s2b;
logic [23:0] rom_off_m;
always_comb begin
    rom_off_m = {8'd0, a};
    if (bk_8k | bk_bat) rom_off_m = 24'h010000 + {7'd0, bank, 13'd0} + {11'd0, a[12:0]};
    if (bk_16k)         rom_off_m = 24'h010000 + {9'd0, bank[0], a[13:0]};
    if (bk_s2a)         rom_off_m = 24'h020000 + {10'd0, bank[1:0], a[11:0]};
    if (bk_s2b)         rom_off_m = 24'h010000 + {8'd0, bank2, a[11:0]};
end
wire        in_bk   = rom_off_m >= 24'h010000;
wire [23:0] off_fix = rom_off_m - main_start;
wire [23:0] off_bk  = rom_off_m - bk_start;
wire [23:0] off_bk2 = rom_off_m - bk2_start;
wire        in_w1   = rom_off_m >= bk_start && off_bk < bk_len;
wire        in_w2   = rom_off_m >= bk2_start && off_bk2 < bk2_len;
assign cpu_rom_a = !in_bk ? 18'(main_base + off_fix) : in_w1 ? 18'(bk_base + off_bk) : 18'(bk2_base + off_bk2);
wire rom_in = in_bk ? (in_w1 | in_w2) : (rom_off_m >= main_start && off_fix < main_len);

// Beyond Kung-Fu: the MCU stand-in writes the tile RAM; mailbox = pool xram (CPU port A at c800-cfff, MCU port B)
logic [13:0] mcu_tv_a;
logic  [7:0] mcu_tv_d;
logic        mcu_tv_we;
logic [10:0] mcu_mb_a;
// a CPU mailbox write reaches the MCU when its write cycle is over: the RAM port writes on every clock of the cycle,
// so an answer written during it would be overwritten
logic        mb_wp = 1'b0;
logic [10:0] mb_wo;
logic  [7:0] mb_wd;
always_ff @(posedge clk) begin
    if (mem_wstb && v_bkf && a[15:11] == 5'b11001) begin mb_wp <= 1'b1; mb_wo <= a[10:0]; mb_wd <= dout; end
    else if (!mem_wr) mb_wp <= 1'b0;
end
logic  [7:0] mcu_mb_d;
logic        mcu_mb_we;
bkungfu_mcu mcu
(
    .clk(clk), .reset(reset), .en(v_bkf), .pause(pause),
    .cpu_wr(mb_wp & ~mem_wr), .cpu_off(mb_wo), .cpu_d(mb_wd),
    .mb_a(mcu_mb_a), .mb_d(mcu_mb_d), .mb_we(mcu_mb_we), .mb_q(xram_qb),
    .tv_a(mcu_tv_a), .tv_d(mcu_tv_d), .tv_we(mcu_tv_we),
    .rom_base(g3_base), .dr_req(mcu_req), .dr_addr(mcu_addr), .dr_gnt(mcu_gnt), .dr_rdy(mcu_rdy), .dr_q(gr_q)
);
assign xram_db = mcu_mb_d;
assign xram_wb = v_bkf & mcu_mb_we;

wire [15:0] ra = pause ? hs_address : a;
wire sel_vram = !v_bkf && (v_kid ? ra[15:12] == 4'hA : (v_spk | v_sp2) ? ra[15:13] == 3'b101 :
                 v_you ? ra[15:11] == 5'b11010 : ra[15:12] == 4'hD);   // bkungfu: tile RAM is the MCU's
wire sel_wram = ra[15:12] == 4'hE;
wire sel_text = ((v_bat | v_spk | v_sp2 | v_you | v_bkf) & a[15:11] == 5'b11001) | (v_lot & a[15:12] == 4'hA) |
                (v_kid & a[15:12] == 4'hD) | (v_hor & a[15:6] == 10'b1100_1000_00);
wire sel_sprt = (v_hor | v_bkf) ? a[15:9] == 7'b1100_000 : a[15:8] == 8'hC0;
wire sel_prot5 = v_ld3 & a == 16'hC800;
wire sel_prot7 = v_ld3 & (a == 16'hCC00 || a == 16'hCFFF);

assign wram_a  = ra[11:0];
assign wram_d  = pause ? hs_data_in : dout;
assign wram_we = pause ? hs_write & sel_wram : mem_wr & sel_wram;
assign vram_aa = v_bkf ? mcu_tv_a : (v_spk | v_sp2) ? {1'b0, ra[12:0]} : {2'b00, ra[11:0]};
assign vram_da = v_bkf ? mcu_tv_d : wram_d;
assign vram_wa = v_bkf ? mcu_tv_we : pause ? hs_write & sel_vram : mem_wr & sel_vram;
assign hs_data_out = sel_vram ? vram_qa : wram_q;
assign xram_aa = v_hor ? {6'd0, a[5:0]} : (v_lot | v_kid) ? a[11:0] : {1'b0, a[10:0]};
assign xram_da = dout;
assign xram_wa = mem_wr & sel_text & ~pause;
assign sram_aa = (v_hor | v_bkf) ? a[8:0] : {1'b0, a[7:0]};
assign sram_da = dout;
assign sram_wa = mem_wr & sel_sprt;

logic [7:0] io_q;
always_comb case (ioa)
    8'h00: io_q = in0;   8'h01: io_q = in1;   8'h02: io_q = in2;   8'h03: io_q = dsw1;   8'h04: io_q = dsw2;
    default: io_q = 8'h00;
endcase

logic [7:0] cpu_di;
always_comb begin
    if (int_ack)                    cpu_di = 8'hFF;
    else if (io_rd)                 cpu_di = io_q;
    else if (sel_rom_lo | sel_bank) cpu_di = rom_in ? cpu_rom_q : 8'h00;
    else if (sel_prot5)             cpu_di = 8'h05;
    else if (sel_prot7)             cpu_di = 8'h07;
    else if (sel_text)              cpu_di = xram_qa;
    else if (sel_sprt)              cpu_di = (v_hor | v_bkf) ? sram_qa : 8'h00;
    else if (sel_vram)              cpu_di = vram_qa;
    else if (sel_wram)              cpu_di = wram_q;
    else                            cpu_di = 8'h00;
end

logic irq = 1'b0;
always_ff @(posedge clk) begin
    if (reset) irq <= 1'b0;
    else if (eol && vnx == 9'd256) irq <= 1'b1;
    else if (int_ack) irq <= 1'b0;
end

assign cpu_i.reset_n = 1'b1;
assign cpu_i.cen_p   = cen_p && !pause;
assign cpu_i.cen_n   = cen_n && !pause;
assign cpu_i.wait_n  = 1'b1;
assign cpu_i.int_n   = ~irq;
assign cpu_i.nmi_n   = 1'b1;
assign cpu_i.di      = cpu_di;

wire       game_flip = flip_reg ^ ~dsw2[0];
wire       mirror    = game_flip ^ crt_flip;

wire       r_go   = eol && (vnx == 9'd283 || vnx <= 9'd254);
wire [7:0] r_line = (vnx == 9'd283) ? 8'd0 : 8'(vnx + 9'd1);
logic      r_par = 1'b0;
logic [7:0] r_ly = 8'd0;                    // unflipped coordinates; the flip mirrors the readout
always_ff @(posedge clk) if (r_go) begin
    r_par <= r_line[0];
    r_ly  <= mirror ? 8'd255 - r_line : r_line;
end

// ---- tile layers: one engine, background pass then text pass ----
localparam [2:0] L_STD8 = 3'd0, L_Y16 = 3'd1, L_LOT = 3'd2, L_KID = 3'd3, L_SP2 = 3'd4, L_BAT = 3'd5;
logic        t_fg = 1'b0;
logic  [6:0] t_row;
logic  [3:0] lw;                            // tile width
logic  [4:0] lh;                            // tile height
logic  [7:0] lcols_m1;
logic [11:0] lmapw;
logic  [9:0] lmaph;
logic  [2:0] lay;
logic [24:0] lbase;
logic [23:0] lplane;
logic [15:0] lsy, lsx;                      // scroll, wrapped by the map size below
always_comb begin
    lw = 4'd8;  lh = 5'd8;  lcols_m1 = 8'd63;  lmapw = 12'd512;  lmaph = 10'd256;  lay = L_STD8;
    lbase = g1_base;  lplane = g1_plane;  lsy = 16'd0;  lsx = hscroll;
    if (!t_fg) begin
        if (v_ld1 | v_ld2 | v_ld3) lsx = 16'd0;
        if ((v_kung | v_bkf) && t_row < 7'd6) lsx = 16'd0;
        if (v_bkf) begin lmapw = 12'd2048; lcols_m1 = 8'd255; end      // 256-tile map
        if (v_ld4) lsx = hscroll - 16'd2;
        if (v_sp2) lsx = hscroll - 16'd1;
        if (v_lot) begin lw = 4'd12; lh = 5'd10; lcols_m1 = 8'd31; lmapw = 12'd384; lmaph = 10'd640; lay = L_LOT;
                         lsx = 16'd320; lsy = 16'd32; end                         // x -64 = +320 (map 384)
        if (v_you) begin lh = 5'd16; lay = L_Y16; end
        if (v_spk | v_sp2) begin lmaph = 10'd512; lsy = vscroll + 16'd128; end
        if (v_ld3 | v_bat) lsy = {8'd0, vscroll[7:0]};
    end else begin
        lbase = g3_base;  lplane = g3_plane;  lw = 4'd12;  lcols_m1 = 8'd31;  lmapw = 12'd384;  lay = L_KID;
        lsx = v_sp2 ? 16'd319 : 16'd320;                                          // x -65 / -64 (map 384)
        if (v_bat) begin lw = 4'd8; lmapw = 12'd256; lay = L_BAT; lsx = 16'd128; end
        if (v_lot) begin lh = 5'd10; lmaph = 10'd640; lay = L_LOT; lsy = 16'd32; end
        if (v_kid) begin lmaph = 10'd512; lsy = textv + 16'd128; end
        if (v_spk | v_sp2) lay = L_SP2;
    end
end
wire       twelve  = lay == L_LOT || lay == L_KID || lay == L_SP2;
wire       msb0    = twelve || lay == L_BAT;
wire [2:0] nreq    = twelve ? 3'd6 : lay == L_BAT ? 3'd2 : 3'd3;
wire [23:0] lemask = (lay == L_LOT ? lplane >> 5 : (lay == L_Y16 || lay == L_KID || lay == L_SP2) ? lplane >> 4 :
                      lplane >> 3) - 24'd1;
// scroll pre-wrapped: power-of-two maps keep the low bits, the 384 / 640 maps only see small constants
function automatic [10:0] wrapv(input [15:0] v, input [11:0] m);
    wrapv = m == 12'd512 ? {2'b00, v[8:0]} : m == 12'd256 ? {3'b000, v[7:0]} : v[10:0];   // 2048: v[10:0]
endfunction

typedef enum logic [3:0] {T_IDLE, T_YINIT, T_YNORM, T_YDIV, T_SC0, T_SC1, T_SC2, T_XINIT, T_XNORM, T_XDIV,
                          T_CODE, T_ATTR, T_META, T_REQ, T_DRAIN} tstate_t;
tstate_t     ts = T_IDLE;
logic [11:0] t_v;
logic  [9:0] t_fy;
logic [11:0] t_px;
logic  [7:0] t_col;
logic  [7:0] t_sclo;
logic [15:0] t_hsx;                         // Horizon row scroll
logic signed [11:0] t_xi;
logic  [7:0] t_code;
logic [11:0] t_tile;
logic  [2:0] t_p;
logic  [4:0] t_infl = 5'd0;
logic        t_wait_g = 1'b0;
logic        t_start = 1'b0;                // first tile of a pass: consumer restart

// map RAM: background = tile RAM (pool vram), text = text RAM (pool xram); bit 0 = attribute byte
wire        t_b = ts == T_ATTR;
wire [13:0] t_idx_bg = v_bkf  ? {t_row[4:0], t_col, t_b} :
                       v_kung ? {2'b00, t_b, t_row[4:0], t_col[5:0]} :
                       v_lot  ? {2'b00, t_row[5:0], t_col[4:0], t_b} :
                       (v_spk | v_sp2) ? {1'b0, t_row[5:0], t_col[5:0], t_b} :
                       v_you  ? {3'b000, t_row[3:0], t_col[5:0], t_b} : {2'b00, t_row[4:0], t_col[5:0], t_b};
wire [11:0] t_idx_fg = (v_lot | v_kid) ? {t_row[5:0], t_col[4:0], t_b} : {1'b0, t_row[4:0], t_col[4:0], t_b};
assign vram_ab = t_idx_bg;
assign xram_ab = v_bkf ? {1'b0, mcu_mb_a} : v_hor ? {6'd0, t_row[4:0], ts == T_SC1} : t_idx_fg;
wire [7:0] t_map_q = t_fg ? xram_qb : vram_qb;

logic [11:0] dc_tile;
logic  [5:0] dc_col;
logic        dc_flipx, dc_grp, dc_opq;
always_comb begin
    logic [7:0] at;
    at = t_map_q;
    dc_tile = {2'b00, at[7:6], t_code};  dc_col = {1'b0, at[4:0]};  dc_flipx = 1'b0;  dc_grp = 1'b0;  dc_opq = 1'b0;
    if (!t_fg) begin
        if (v_ld1 | v_ld2 | v_ld3 | v_kung | v_lot) dc_flipx = at[5];
        if (v_ld1)         dc_grp = at[4:1] >= 4'd12;
        if (v_ld2 | v_ld3) dc_grp = at[4:1] >= 4'd4;
        if (v_kung) begin  dc_grp = t_row < 7'd6 || at[4:1] > 4'd12; dc_opq = 1'b1; end
        if (v_ld4 | v_hor) dc_tile = {1'b0, at[5], at[7:6], t_code};
        if (v_bat) begin   dc_tile = {2'b00, at[6], at[4], t_code}; dc_col = {2'b00, at[3:0]}; dc_flipx = at[5];
                           dc_grp = at[4:1] >= 4'd4; end
        if (v_kid) begin   dc_tile = {bgbank, at[7:5], t_code}; dc_grp = at[7:5] == 3'd7; end
        if (v_spk)         begin dc_tile = {at[5], at[7:6], at[4], t_code}; dc_col = {1'b0, palbank[0], at[3:0]}; end
        if (v_sp2)         begin dc_tile = {at[7:4], t_code}; dc_col = {palbank, at[3:0]}; end
        if (v_you) begin   dc_tile = {2'b00, at[6:5], t_code}; dc_grp = at[4:1] >= 4'd8; end
        if (v_hor)         dc_grp = at[4:1] >= 4'd8;
        if (v_bkf) begin   dc_tile = {bgbank, at[7:5], t_code}; dc_grp = t_row < 7'd6 || at[4:1] > 4'd13; dc_opq = 1'b1; end
    end else begin
        if (v_bat)         begin dc_tile = {2'b00, at[6], at[4], t_code}; dc_col = {2'b00, at[3:0]}; end
        if (v_spk)         begin dc_tile = {3'b000, at[4], t_code}; dc_col = {1'b0, palbank[0], at[3:0]}; end
        if (v_sp2)         begin dc_tile = {3'b000, at[4], t_code}; dc_col = {palbank, at[3:0]}; end
        if (v_you)         dc_col = {2'b00, at[3:0]};
    end
end

// request t_p: planes 0-2 (12-wide: t_p 3-5 = right part)
wire        t_half  = twelve && t_p >= 3'd3;
wire [1:0]  t_pl    = t_half ? 2'(t_p - 3'd3) : t_p[1:0];
wire [24:0] t_ploff = 25'(t_pl == 2'd0 ? 24'd0 : t_pl == 2'd1 ? lplane : {lplane[22:0], 1'b0});
logic [24:0] t_choff;
always_comb case (lay)
    L_Y16:   t_choff = {9'd0, t_tile, 4'd0} + {21'd0, t_fy[3], 3'd0};
    L_LOT:   t_choff = {8'd0, t_tile, 5'd0} + {20'd0, t_half, 4'd0} + {21'd0, t_fy[3], 3'd0};
    L_KID:   t_choff = {9'd0, t_tile, 4'd0} + {21'd0, t_half, 3'd0};
    L_SP2:   t_choff = {10'd0, t_tile, 3'd0} + (t_half ? 25'h2000 : 25'd0);
    default: t_choff = {10'd0, t_tile, 3'd0};
endcase
wire [24:0] t_req_a = lbase + t_ploff + t_choff;

logic [7:0] tq [16];
logic [3:0] tq_wp = 4'd0, tq_rp = 4'd0;
logic [4:0] tq_n = 5'd0;
logic [8:0] tm [8];                         // {opq, grp, flipx, colour6}
logic [2:0] tm_wp = 3'd0, tm_rp = 3'd0;
logic [3:0] tm_n = 4'd0;

logic       tc_busy = 1'b0;
logic [7:0] tc_b [6];
logic [8:0] tc_meta;
logic [3:0] tc_px, tc_px0;
logic [9:0] tc_x;
logic [2:0] tc_pop = 3'd0;
logic       tc_first;

wire t_issue = ts == T_REQ && !t_wait_g && !gr_req[0] && t_infl < 5'd10;
wire tq_pop1 = tc_pop != 3'd0;
wire tc_take = !tc_busy && tc_pop == 3'd0 && tm_n != 4'd0 && tq_n >= {2'b00, nreq};

always_ff @(posedge clk) begin
    if (gr_rdy[0]) begin tq[tq_wp] <= gr_q[{t_fy[2:0], 3'b000} +: 8]; tq_wp <= tq_wp + 4'd1; end
    if (tq_pop1) tq_rp <= tq_rp + 4'd1;
    tq_n <= tq_n + {4'd0, gr_rdy[0]} - {4'd0, tq_pop1};
    if (r_go) begin tq_wp <= 4'd0; tq_rp <= 4'd0; tq_n <= 5'd0; end
end

always_ff @(posedge clk) begin
    gr_req[0] <= 1'b0;
    t_start   <= 1'b0;
    if (gr_gnt[0]) t_wait_g <= 1'b0;
    if (reset) begin
        ts <= T_IDLE;  t_wait_g <= 1'b0;  t_fg <= 1'b0;  t_infl <= 5'd0;
    end else if (r_go) begin
        ts <= T_YINIT;  t_fg <= 1'b0;  t_infl <= 5'd0;  tm_wp <= 3'd0;
    end else begin
        case (ts)
            T_IDLE: ;
            T_YINIT: begin t_v <= {4'd0, r_ly} + {1'b0, wrapv(lsy, {2'b00, lmaph})}; ts <= T_YNORM; end
            T_YNORM: begin                                          // wrap to the map height
                if (t_v >= {2'b00, lmaph}) t_v <= t_v - {2'b00, lmaph};
                else begin t_fy <= t_v[9:0]; t_row <= 7'd0; ts <= T_YDIV; end
            end
            T_YDIV: begin
                if (t_fy >= {5'd0, lh}) begin t_fy <= t_fy - {5'd0, lh}; t_row <= t_row + 7'd1; end
                else ts <= (v_hor && !t_fg) ? T_SC0 : T_XINIT;
            end
            T_SC0: ts <= T_SC1;                                     // Horizon: row scroll from the scroll RAM
            T_SC1: begin t_sclo <= xram_qb; ts <= T_SC2; end
            T_SC2: begin t_hsx <= {xram_qb, t_sclo}; ts <= T_XINIT; end
            T_XINIT: begin
                t_v <= {2'b00, xs} + {1'b0, wrapv((v_hor && !t_fg) ? t_hsx : lsx, lmapw)};
                ts <= T_XNORM;
            end
            T_XNORM: begin                                          // wrap to the map width
                if (t_v >= lmapw) t_v <= t_v - lmapw;
                else begin t_px <= t_v; t_col <= 8'd0; ts <= T_XDIV; end
            end
            T_XDIV: begin
                if (lw == 4'd8 && t_px >= 12'd8) begin t_col <= t_px[10:3]; t_px <= {9'd0, t_px[2:0]}; end   // 8 wide: one step
                else if (t_px >= {8'd0, lw}) begin t_px <= t_px - {8'd0, lw}; t_col <= t_col + 8'd1; end
                else begin t_xi <= $signed({2'b00, xs}) - $signed({2'b00, t_px[9:0]}); t_start <= 1'b1; ts <= T_CODE; end
            end
            T_CODE: ts <= T_ATTR;
            T_ATTR: begin t_code <= t_map_q; ts <= T_META; end
            T_META: if (tm_n < 4'd7) begin
                t_tile <= dc_tile & lemask[11:0];
                tm[tm_wp] <= {dc_opq, dc_grp, dc_flipx, dc_col};
                tm_wp <= tm_wp + 3'd1;
                t_p <= 3'd0;
                ts <= T_REQ;
            end
            T_REQ: if (t_issue) begin
                gr_req[0]  <= 1'b1;
                gr_addr[0] <= t_req_a;
                t_wait_g   <= 1'b1;
                t_p <= t_p + 3'd1;
                if (t_p == nreq - 3'd1) begin
                    if (t_xi + $signed({8'd0, lw}) >= $signed({2'b00, xe})) ts <= T_DRAIN;
                    else begin
                        t_xi  <= t_xi + $signed({8'd0, lw});
                        t_col <= (t_col == lcols_m1) ? 8'd0 : t_col + 8'd1;
                        ts <= T_CODE;
                    end
                end
            end
            T_DRAIN: if (!t_wait_g && t_infl == 5'd0 && tm_n == 4'd0 && !tc_busy && tc_pop == 3'd0) begin
                if (!t_fg && has_fg) begin t_fg <= 1'b1; ts <= T_YINIT; end
                else ts <= T_IDLE;
            end
            default: ts <= T_IDLE;
        endcase
        t_infl <= t_infl + {4'd0, t_issue} - {4'd0, tq_pop1};
    end
end

// consumer: a tile's row bytes + meta, then its pixels into the tile buffer (text pass: opaque pixels only)
wire t_meta_push = ts == T_META && tm_n < 4'd7;
always_ff @(posedge clk) begin
    if (tc_pop != 3'd0) tc_pop <= tc_pop - 3'd1;
    if (r_go) begin
        tc_busy <= 1'b0;  tm_rp <= 3'd0;  tm_n <= 4'd0;  tc_pop <= 3'd0;
    end else begin
        if (t_start) begin tc_x <= xs; tc_first <= 1'b1; tc_px0 <= t_px[3:0]; end
        if (tc_take) begin
            for (int k = 0; k < 6; k++) tc_b[k] <= tq[4'(tq_rp + 4'(k))];
            tc_meta <= tm[tm_rp];
            tm_rp <= tm_rp + 3'd1;
            tc_px <= tc_first ? tc_px0 : 4'd0;
            tc_first <= 1'b0;
            tc_busy <= 1'b1;
            tc_pop <= nreq;
        end
        if (tc_busy) begin
            tc_x  <= tc_x + 10'd1;
            tc_px <= tc_px + 4'd1;
            if (tc_px == lw - 4'd1 || tc_x == xe - 10'd1) tc_busy <= 1'b0;
        end
        tm_n <= tm_n + {3'd0, t_meta_push} - {3'd0, tc_take};
    end
end
wire [3:0] tc_pe  = tc_meta[6] ? lw - 4'd1 - tc_px : tc_px;
wire [2:0] tc_bit = twelve ? (tc_pe < 4'd4 ? 3'(4'd7 - tc_pe) : 3'(4'd11 - tc_pe)) : 3'(4'd7 - tc_pe);
wire       tc_r   = twelve && tc_pe >= 4'd4;
wire [7:0] tc_p0  = tc_r ? tc_b[3] : tc_b[0];
wire [7:0] tc_p1  = tc_r ? tc_b[4] : tc_b[1];
wire [7:0] tc_p2  = tc_r ? tc_b[5] : tc_b[2];
wire [2:0] tc_pen = lay == L_BAT ? {1'b0, tc_p0[tc_bit], tc_p1[tc_bit]} :
                    msb0 ? {tc_p0[tc_bit], tc_p1[tc_bit], tc_p2[tc_bit]} : {tc_p2[tc_bit], tc_p1[tc_bit], tc_p0[tc_bit]};
wire       tc_front = tc_meta[7] & (tc_meta[8] | tc_pen != 3'd0);
assign tb_aa = tc_x[8:0];
assign tb_da = {tc_meta[4:0], tc_pen};
assign tx_da = {5'd0, t_fg, tc_front, tc_meta[5]};
assign tb_wa = (tc_busy && tc_x < xe && (!t_fg || tc_pen != 3'd0)) ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- sprites ----
// split boards: pass 0 draws attr bit 4 = 0, pass 1 attr bit 4 = 1 (above the tiles' front half)
typedef enum logic [3:0] {S_IDLE, S_RD, S_HP, S_CHK, S_REQ, S_WAIT, S_DRAW, S_NEXT} sstate_t;
sstate_t     ss = S_IDLE;
logic        s_pass;
logic [5:0]  s_k;
logic [2:0]  s_b;
logic [7:0]  s_b0, s_b2, s_b3, s_b4, s_b5, s_b6, s_b7;
logic [1:0]  s_i;
logic [10:0] s_code;
logic signed [10:0] s_sy;
logic [3:0]  s_rr;
logic [10:0] s_tile;
logic [2:0]  s_f;
logic [2:0]  s_got;
logic [7:0]  s_pl [6];
logic [4:0]  s_d;
logic        s_wait_g = 1'b0;
wire  [23:0] g2_smask = (g2_plane >> 5) - 24'd1;
wire  [5:0]  s_last = v_hor ? 6'd63 : 6'd31;

wire [2:0] s_rd_byte = s_b == 3'd0 ? 3'd0 : s_b == 3'd1 ? 3'd2 : s_b == 3'd2 ? 3'd3 : s_b == 3'd3 ? 3'd4 :
                       s_b == 3'd4 ? 3'd5 : s_b == 3'd5 ? 3'd6 : 3'd7;
assign sram_ab = {s_k, s_rd_byte};
assign clut_a  = prom + 12'h700 + {7'd0, s_b5[1:0], s_b4[7:5]};      // height PROM: (code >> 5) & 0x1f

wire signed [10:0] s_sy0 = 11'sd369 - $signed({2'b00, s_b3[0], s_b2});
wire signed [10:0] s_r   = $signed({3'b000, r_ly}) - s_sy;
wire [1:0]  s_j     = s_r[5:4];
wire [3:0]  s_rrow  = s_b5[7] ? 4'd15 - s_r[3:0] : s_r[3:0];
wire [10:0] s_tl    = (s_b5[7] ? s_code + {9'd0, s_i} - {9'd0, s_j} : s_code + {9'd0, s_j}) & 11'(g2_smask);
wire [1:0]  s_fpl   = s_f[1:0];
wire [24:0] s_req_a = g2_base + 25'(s_fpl == 2'd0 ? 24'd0 : s_fpl == 2'd1 ? g2_plane : {g2_plane[22:0], 1'b0}) +
                      {9'd0, s_tile, s_f[2], s_rr[3], 3'b000};
wire s_class_ok = !split || (s_b0[4] == s_pass);

always_ff @(posedge clk) begin
    gr_req[1] <= 1'b0;
    if (gr_gnt[1]) s_wait_g <= 1'b0;
    if (gr_rdy[1]) begin
        s_pl[s_got] <= gr_q[{s_rr[2:0], 3'b000} +: 8];
        s_got <= s_got + 3'd1;
    end
    if (reset) begin
        ss <= S_IDLE;  s_wait_g <= 1'b0;
    end else if (r_go) begin
        ss <= S_RD;  s_pass <= 1'b0;  s_k <= 6'd0;  s_b <= 3'd0;
    end else case (ss)
        S_IDLE: ;
        S_RD: begin
            case (s_b)
                3'd1: s_b0 <= sram_qb;  3'd2: s_b2 <= sram_qb;  3'd3: s_b3 <= sram_qb;
                3'd4: s_b4 <= sram_qb;  3'd5: s_b5 <= sram_qb;  3'd6: s_b6 <= sram_qb;
                default: ;
            endcase
            if (s_b == 3'd6) ss <= S_HP;
            s_b <= s_b + 3'd1;
        end
        S_HP: begin
            s_b7 <= sram_qb;
            s_code <= {s_b5[2:0], s_b4};
            ss <= S_CHK;
        end
        S_CHK: begin
            // game flip: the board shows sprites 2 lines lower than a plain mirror
            if (clut_q[3:0] == 4'd1)      begin s_i <= 2'd1; s_code <= s_code & ~11'd1;
                                                s_sy <= s_sy0 - 11'sd16 - (game_flip ? 11'sd2 : 11'sd0); end
            else if (clut_q[3:0] == 4'd2) begin s_i <= 2'd3; s_code <= s_code & ~11'd3;
                                                s_sy <= s_sy0 - 11'sd48 - (game_flip ? 11'sd2 : 11'sd0); end
            else                          begin s_i <= clut_q[1:0];
                                                s_sy <= s_sy0 - (game_flip ? 11'sd2 : 11'sd0); end
            ss <= S_REQ;  s_f <= 3'd7;
        end
        S_REQ: begin
            if (s_f == 3'd7) begin
                if (s_class_ok && s_r >= 11'sd0 && s_r < $signed({5'd0, {s_i, 4'hF}} + 11'sd1)) begin
                    s_tile <= s_tl;  s_rr <= s_rrow;  s_f <= 3'd0;  s_got <= 3'd0;
                end else ss <= S_NEXT;
            end else if (!s_wait_g && !gr_req[1]) begin
                gr_req[1]  <= 1'b1;
                gr_addr[1] <= s_req_a;
                s_wait_g   <= 1'b1;
                if (s_f == 3'd2)      s_f <= 3'd4;
                else if (s_f == 3'd6) ss <= S_WAIT;
                else                  s_f <= s_f + 3'd1;
            end
        end
        S_WAIT: if (s_got == 3'd6) begin ss <= S_DRAW; s_d <= 5'd0; end
        S_DRAW: begin
            if (s_d == 5'd15) ss <= S_NEXT;
            s_d <= s_d + 5'd1;
        end
        S_NEXT: begin
            if (s_k == s_last) begin
                if (split && !s_pass) begin s_pass <= 1'b1; s_k <= 6'd0; s_b <= 3'd0; ss <= S_RD; end
                else ss <= S_IDLE;
            end else begin s_k <= s_k + 6'd1; s_b <= 3'd0; ss <= S_RD; end
        end
        default: ss <= S_IDLE;
    endcase
end

// request order f = 0,1,2 (left half planes), 4,5,6 (right half) -> s_pl[0..5]
wire [3:0] sd_c   = s_b5[6] ? 4'd15 - s_d[3:0] : s_d[3:0];
wire [2:0] sd_bit = 3'd7 - sd_c[2:0];
wire [2:0] sd_pen = sd_c[3] ? {s_pl[5][sd_bit], s_pl[4][sd_bit], s_pl[3][sd_bit]}
                            : {s_pl[2][sd_bit], s_pl[1][sd_bit], s_pl[0][sd_bit]};
wire [9:0] sd_x   = {1'b0, s_b7[0], s_b6} + {6'd0, s_d[3:0]};
assign lb_aa = sd_x[8:0];
assign lb_da = split ? {s_b0[4], s_b0[3:0], sd_pen} : {s_b0[4:0], sd_pen};
assign lb_wa = (ss == S_DRAW && sd_pen != 3'd0 && !sd_x[9]) ? (r_par ? 2'b10 : 2'b01) : 2'b00;

// ---- display ----
logic [2:0] pp = 3'd7;
always_ff @(posedge clk) pp <= ce_pix ? 3'd0 : (pp == 3'd7 ? 3'd7 : pp + 3'd1);

wire [8:0] xr = mirror ? 9'd511 - hcnt[8:0] : hcnt[8:0];
assign tb_ab = xr;
assign lb_ab = xr;
assign lb_wb = (pp == 3'd3 && !vblank_raw && !hblank_raw) ? (vcnt[0] ? 2'b10 : 2'b01) : 2'b00;

wire [7:0] tq_d   = vcnt[0] ? tb_qb1 : tb_qb0;
wire [7:0] tx_d   = vcnt[0] ? tx_qb1 : tx_qb0;
wire [7:0] sq_d   = vcnt[0] ? lb_qb1 : lb_qb0;
wire [2:0] sp_pen = sq_d[2:0];
wire       d_isfg = tx_d[2];
wire       sel_spr = sp_pen != 3'd0 && !(d_isfg & fg_top) && (split ? (sq_d[7] || !tx_d[1]) : !tx_d[1]);
wire [8:0] chr_idx = {tx_d[0], tq_d} + ((d_isfg & v_you) ? 9'd128 : 9'd0);

// palette: 0 = R / G / B 4-bit PROMs, 1 = Spelunker II chr (R / G one byte, B + 0x200), 2 = Battle Road text byte
logic [1:0]  dt_now, d_dt;
logic [11:0] ar_now, ag_now, ab_now, d_ag, d_ab;
always_comb begin
    dt_now = 2'd0;
    ar_now = prom + {4'd0, chr_idx[7:0]};
    if (sel_spr)                ar_now = prom + 12'h400 + {4'd0, split ? {1'b0, sq_d[6:0]} : sq_d};
    else if (d_isfg & v_bat)    begin dt_now = 2'd2; ar_now = prom + 12'h800 + {7'd0, tq_d[5:3], tq_d[1:0]}; end
    else if (d_isfg & v_lot)    ar_now = prom + 12'h800 + {4'd0, tq_d};
    else if (v_sp2)             begin dt_now = 2'd1; ar_now = prom + {3'd0, chr_idx}; end
    ag_now = dt_now != 2'd0 ? ar_now : ar_now + 12'h100;
    ab_now = dt_now == 2'd2 ? ar_now : ar_now + 12'h200;
end
always_comb begin
    pal_a = d_ab;
    case (pp)
        3'd1: pal_a = ar_now;
        3'd2: pal_a = d_ag;
        default: ;
    endcase
end

function automatic [7:0] rn(input [3:0] v);     // 2.2K / 1K / 470 / 220 + 470 pull-down, white = 255
    case (v)
        4'd0:  rn = 8'd3;    4'd1:  rn = 8'd18;   4'd2:  rn = 8'd34;   4'd3:  rn = 8'd49;
        4'd4:  rn = 8'd65;   4'd5:  rn = 8'd80;   4'd6:  rn = 8'd98;   4'd7:  rn = 8'd113;
        4'd8:  rn = 8'd132;  4'd9:  rn = 8'd149;  4'd10: rn = 8'd167;  4'd11: rn = 8'd183;
        4'd12: rn = 8'd204;  4'd13: rn = 8'd221;  4'd14: rn = 8'd240;  default: rn = 8'd255;
    endcase
endfunction
function automatic [7:0] rb2(input [1:0] v);    // Battle Road text: 470 / 220, no pull-down
    case (v) 2'd0: rb2 = 8'd2; 2'd1: rb2 = 8'd62; 2'd2: rb2 = 8'd130; default: rb2 = 8'd204; endcase
endfunction
function automatic [7:0] rb3(input [2:0] v);    // 1K / 470 / 220, no pull-down
    case (v) 3'd0: rb3 = 8'd2; 3'd1: rb3 = 8'd28; 3'd2: rb3 = 8'd54; 3'd3: rb3 = 8'd81;
             3'd4: rb3 = 8'd112; 3'd5: rb3 = 8'd141; 3'd6: rb3 = 8'd174; default: rb3 = 8'd204; endcase
endfunction

logic [7:0] c_r, c_g, c_b;
wire black_band = v_ld3 && tb_mask && (vcnt < 9'd8 || (vcnt >= 9'd248 && vcnt < 9'd256));
wire [7:0] o_r = d_dt == 2'd2 ? rb2(c_r[7:6]) : rn(c_r[3:0]);
wire [7:0] o_g = d_dt == 2'd2 ? rb3(c_r[5:3]) : d_dt == 2'd1 ? rn(c_g[7:4]) : rn(c_g[3:0]);
wire [7:0] o_b = d_dt == 2'd2 ? rb3(c_r[2:0]) : rn(c_b[3:0]);
always_ff @(posedge clk) begin
    if (pp == 3'd1) begin d_dt <= dt_now; d_ag <= ag_now; d_ab <= ab_now; end
    if (pp == 3'd2) c_r <= pal_q;
    if (pp == 3'd3) c_g <= pal_q;
    if (pp == 3'd4) c_b <= pal_q;
    if (ce_pix) begin
        video_hblank <= hblank_raw;  video_vblank <= vblank_raw;  video_hs <= hsync_raw;  video_vs <= vsync_raw;
        video_r <= black_band ? 8'd0 : o_r;
        video_g <= black_band ? 8'd0 : o_g;
        video_b <= black_band ? 8'd0 : o_b;
    end
end

endmodule

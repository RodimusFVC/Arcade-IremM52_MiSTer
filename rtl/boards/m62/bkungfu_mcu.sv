//  Copyright (C) 2026 Rodimus
// Based on MAME m62_bkungfu_mcu.cpp (David Haywood, Andrea Bogazzi, BSD-3-Clause)
// Beyond Kung-Fu tilemap MCU. The real MCU is undumped: this block is a stand-in that carries out the documented
// command set. Mailbox 0x800 bytes (pool RAM; the CPU has the other port), tile RAM
// writes (256 x 32 tiles, 2 bytes each), data ROM 32K read from DDR3 through a one-row cache.
// Commands (mailbox 0): 01 level number, 02 level draw (4-tile strips 175 us apart, 56 columns x 26 rows), 05 nop,
// 08 clear tilemap, 0a HUD stream, 0c mailbox text, 0d / 14 ROM text, 0f object, 10 credits, fe start.
// Slots 10-2c (written by the CPU while running): scores, timer, floor, lives, energy bars. Done = 0xFE written back.
// Structure: leaf helpers (ROM byte, mailbox read / write, page write) return to ret; jobs call only helpers; the
// slot redraw job returns to jret.

module bkungfu_mcu
(
    input  logic        clk,
    input  logic        reset,
    input  logic        en,                 // board running Beyond Kung-Fu
    input  logic        pause,

    input  logic        cpu_wr,             // one clock per CPU write to the mailbox
    input  logic [10:0] cpu_off,
    input  logic  [7:0] cpu_d,

    output logic [10:0] mb_a,               // mailbox, MCU port (read data one clock later)
    output logic  [7:0] mb_d,
    output logic        mb_we,
    input  logic  [7:0] mb_q,

    output logic [13:0] tv_a,               // tile RAM write port
    output logic  [7:0] tv_d,
    output logic        tv_we,

    input  logic [24:0] rom_base,           // data ROM in DDR3 (index-0 address)
    output logic        dr_req,
    output logic [24:0] dr_addr,
    input  logic        dr_gnt,
    input  logic        dr_rdy,
    input  logic [63:0] dr_q
);

localparam [13:0] STEP_CLKS = 14'd8602;    // 175 us at 49.152 MHz

function automatic [7:0] decrypt(input [15:0] a, input [7:0] c);
    logic [7:0] i;
    i = 8'(a[7:0] + a[15:8]);
    if (a[15])     decrypt = 8'hFF;
    else if (i[0]) decrypt = 8'((i ^ (i[1] ? 8'h7E : 8'h12)) - 8'h20 - c);
    else           decrypt = c ^ i ^ (i[1] ? 8'h5E : 8'hAE);
endfunction
function automatic [7:0] payload(input [15:0] a, input [7:0] v);  // v = decrypted byte at a
    logic [7:0] s;
    s = 8'(a[7:0] + a[15:8]);
    if (s[0]) payload = 8'(8'h60 - v);
    else      payload = 8'((v[5] ? 8'hA0 : 8'h60) - v - (v[0] ? 8'h00 : 8'h02));
endfunction

typedef enum logic [6:0] {
    M_CLR, M_IDLE,
    H_RD, H_RDW, H_MBR, H_MBR2, H_MBW, H_PG,                                     // helpers
    J_SLOT, J_SLOT1, J_SLOT2, J_SLOT3, J_SLOT4, J_SLOTD,                        // slot write
    J_UPD,                                                                       // update_slot loop
    J_CMD, J_C01, J_FE,
    J_C08A, J_C08B, J_C08L,
    J_C10A, J_C10B, J_C10C, J_C10D, J_C10L,
    J_T0, J_T1, J_T2, J_TPL, J_TPH, J_TAT, J_TAT2, J_TF, J_TD, J_TSA, J_TSL, J_TGH, J_TSH, J_TTA, J_TADV, J_TADV2, J_TEND, J_THUD, J_THUD2,
    J_O0, J_O1, J_O2, J_O3, J_O4, J_OF, J_OD, J_OA, J_OTA,
    J_S0, J_S1, J_S2, J_S3, J_S4, J_S5, J_S6, J_S7, J_SF, J_SD, J_SA, J_SW, J_SEND,
    J_DONE
} mstate_t;
mstate_t ms = M_CLR, ret = M_IDLE, jret = M_IDLE;

// ---- data ROM byte reads: one-row cache, addresses >= 0x8000 read 0xFF; r_q / r_dec / r_pay for address r_a ----
logic        c_ok = 1'b0, c_pend = 1'b0, r_wait_g = 1'b0;
logic [12:0] c_tag;
logic [63:0] c_row;
logic [15:0] r_a;
logic  [7:0] r_q;
wire         r_hit = c_ok && c_tag == r_a[15:3];
wire  [7:0]  r_dec = decrypt(r_a, r_q);
wire  [7:0]  r_pay = payload(r_a, r_dec);

// ---- registers ----
logic [10:0] clr_a;
logic        cmd_pend = 1'b0, tick_pend = 1'b0, ld_on = 1'b0;
logic  [7:0] cmd;
logic  [7:0] slot_pend = 8'd0;
logic [13:0] ld_cnt = 14'd0;
logic  [7:0] ld_col;
logic  [4:0] ld_row;
logic  [3:0] ld_num;
logic        running = 1'b0, inited = 1'b0;
logic  [7:0] valid = 8'd0;
logic [23:0] p1score, p2score, topscore;
logic [15:0] tmr;
logic  [7:0] floorcount, floorstate, lives, p_energy, b_energy;

logic [10:0] mba;                           // mailbox helper address / data / read result
logic  [7:0] mbd, mbq;
logic [11:0] pg_off;                        // page write helper
logic  [7:0] pg_d;
logic  [1:0] pg_n;

logic  [2:0] sk;                            // slot 0-7 (offset 0x10 + 4 * sk)
logic  [3:0] ui;                            // update / list index
logic  [7:0] v1, v2;                        // slot p1 / p2
logic [15:0] ptr, rec, pos;
logic  [7:0] attr, width, oc, orow, val;
logic  [9:0] ocnt;
logic  [1:0] tsel;                          // text: 0 ROM table, 1 mailbox stream, 2 HUD (command 0a)
logic [10:0] mb_lo, mb_hi, mb_at;
logic  [1:0] stc;                           // strip stream 0-3
logic  [6:0] scnt, cnt0;
logic        s_ok;
logic        s_opnd;                        // strip: next byte is an attribute operand
logic  [7:0] cap_t [4], cap_a [4];
logic  [7:0] c_t, c_a;                      // command 08 fill tile / attribute
logic [11:0] c_p;
logic  [3:0] sw;                            // strip write index

// strip geometry
wire        st_lower = ld_row >= 5'd10;
wire  [7:0] st_entry = {ld_col[7:1], 1'b0} + {7'd0, st_lower};
wire  [4:0] st_srow  = !st_lower ? ld_row + (ld_col[0] ? 5'd10 : 5'd0) : 5'(ld_row - 5'd10) + (ld_col[0] ? 5'd16 : 5'd0);
wire  [4:0] st_half  = st_lower ? 5'd16 : 5'd10;
wire        st_band  = st_srow >= st_half;
wire  [4:0] st_brow  = st_band ? st_srow - st_half : st_srow;
wire  [6:0] st_exp   = st_lower ? 7'd32 : 7'd20;
wire [13:0] st_dst   = 14'(({9'd0, ld_row} + 14'd6) * 14'd512 + {4'd0, ld_col, 3'b000});   // ((row + 6) * 256 + col * 4) * 2

// update_slot write list for slot sk, item ui
function automatic [7:0] digit(input [3:0] v); digit = {4'h3, v}; endfunction
logic [11:0] u_off;
logic  [7:0] u_val;
logic  [3:0] u_n;
logic  [7:0] u_en;
logic  [3:0] lb_full, lb_part;
always_comb begin
    u_en    = (sk == 3'd6) ? p_energy : b_energy;
    lb_full = u_en[6:3];
    lb_part = (ui < lb_full) ? 4'd8 : (ui == lb_full) ? {1'b0, u_en[2:0]} : 4'd0;
    case (sk)
        3'd0: begin u_n = 4'd6; u_off = 12'(12'h014 + {8'd0, ui}) << 1; u_val = digit(4'(p1score  >> ((5 - ui) * 4))); end
        3'd1: begin u_n = 4'd6; u_off = 12'(12'h029 + {8'd0, ui}) << 1; u_val = digit(4'(p2score  >> ((5 - ui) * 4))); end
        3'd2: begin u_n = 4'd6; u_off = 12'(12'h01F + {8'd0, ui}) << 1; u_val = digit(4'(topscore >> ((5 - ui) * 4))); end
        3'd3: begin u_n = 4'd4; u_off = 12'(12'h165 + {8'd0, ui}) << 1; u_val = digit(4'(tmr >> ((3 - ui) * 4))); end
        3'd4: begin u_n = 4'd8; u_off = 12'(12'h0E0 + {7'd0, ui, 1'b0}) << 1;
                    u_val = ($signed({6'd0, ui}) <= $signed({2'd0, floorcount}) - $signed({9'd0, floorstate == 8'h02})) ? 8'hD5 : 8'hD6; end
        3'd5: begin u_n = 4'd1; u_off = 12'h16D << 1; u_val = digit(lives[3:0]); end
        3'd6: begin u_n = (p_energy <= 8'h40) ? 4'd8 : 4'd0; u_off = 12'(12'h097 + {8'd0, ui}) << 1;
                    u_val = lb_part != 4'd0 ? 8'(8'hC4 + 8'd8 - {4'd0, lb_part}) : 8'hC2; end
        default: begin u_n = (b_energy <= 8'h40) ? 4'd8 : 4'd0; u_off = 12'(12'h117 + {8'd0, ui}) << 1;
                    u_val = lb_part != 4'd0 ? 8'(8'hCC + 8'd8 - {4'd0, lb_part}) : 8'hC2; end
    endcase
end
wire [10:0] sk_off = 11'h010 + {6'd0, sk, 2'b00};

function automatic [10:0] fe_off(input [3:0] i);        // command fe completions
    case (i)
        4'd0: fe_off = 11'h010; 4'd1: fe_off = 11'h014; 4'd2: fe_off = 11'h018; 4'd3: fe_off = 11'h01C;
        4'd4: fe_off = 11'h020; 4'd5: fe_off = 11'h024; 4'd6: fe_off = 11'h028; 4'd7: fe_off = 11'h02C;
        4'd8: fe_off = 11'h102; 4'd9: fe_off = 11'h106; 4'd10: fe_off = 11'h118; 4'd11: fe_off = 11'h11C;
        default: fe_off = 11'h000;
    endcase
endfunction

// text byte source: mailbox stream (tsel 1) or ROM
wire [7:0] t_byte = (tsel == 2'd1) ? mbq : r_q;

// ---- RAM ports ----
always_comb begin
    mb_a = mba;  mb_d = mbd;  mb_we = 1'b0;
    tv_a = {pg_off[11:7], pg_n, pg_off[6:0]};  tv_d = pg_d;  tv_we = 1'b0;
    case (ms)
        M_CLR: begin mb_a = clr_a; mb_d = 8'h00; mb_we = 1'b1; end
        H_MBW: mb_we = 1'b1;
        H_PG:  tv_we = 1'b1;
        J_SW:  begin
            tv_a  = st_dst + {10'd0, sw};
            tv_d  = sw[0] ? (s_ok ? cap_a[sw[2:1]] : 8'h19) : (s_ok ? cap_t[sw[2:1]] : 8'h05);
            tv_we = 1'b1;
        end
        default: ;
    endcase
end

always_ff @(posedge clk) begin
    // CPU writes: command at 0, slot triggers 10-2c (while running)
    if (en && cpu_wr) begin
        if (cpu_off == 11'd0) begin cmd <= cpu_d; cmd_pend <= 1'b1; end
        if (running && cpu_off >= 11'h010 && cpu_off < 11'h030 && cpu_off[1:0] == 2'd0)
            slot_pend[3'(cpu_off[5:2] - 4'd4)] <= 1'b1;
    end
    // level draw pacing: a strip every 175 us from command 02
    if (ld_on && !pause && !tick_pend) begin
        if (ld_cnt == 14'd0) begin tick_pend <= 1'b1; ld_cnt <= STEP_CLKS; end
        else ld_cnt <= ld_cnt - 14'd1;
    end
    // DDR3 row fill for the ROM cache
    dr_req <= 1'b0;
    if (dr_gnt) r_wait_g <= 1'b0;
    if (dr_rdy) begin c_row <= dr_q; c_tag <= r_a[15:3]; c_ok <= 1'b1; c_pend <= 1'b0; end

    if (reset || !en) begin
        ms <= M_CLR;  clr_a <= 11'd0;  cmd_pend <= 1'b0;  slot_pend <= 8'd0;  tick_pend <= 1'b0;  ld_on <= 1'b0;
        running <= 1'b0;  inited <= 1'b0;  valid <= 8'd0;  r_wait_g <= 1'b0;  c_ok <= 1'b0;  c_pend <= 1'b0;
        p1score <= 24'd0;  p2score <= 24'd0;  topscore <= 24'd0;  tmr <= 16'd0;  floorcount <= 8'd0;  floorstate <= 8'd0;
        lives <= 8'd0;  p_energy <= 8'd0;  b_energy <= 8'd0;  ld_num <= 4'd0;
    end else case (ms)
        M_CLR: begin clr_a <= clr_a + 11'd1; if (clr_a == 11'h7FF) ms <= M_IDLE; end

        M_IDLE: if (!pause) begin
            if (slot_pend != 8'd0) begin
                for (int k = 7; k >= 0; k--) if (slot_pend[k]) sk <= 3'(k);
                ms <= J_SLOT;
            end else if (cmd_pend) begin cmd_pend <= 1'b0; ms <= J_CMD; end
            else if (tick_pend) begin tick_pend <= 1'b0; ms <= J_S0; end
        end

        // ---- helpers ----
        H_RD: begin
            if (r_a[15]) begin r_q <= 8'hFF; ms <= ret; end
            else if (r_hit) begin r_q <= c_row[{r_a[2:0], 3'b000} +: 8]; ms <= ret; end
            else if (!c_pend && !r_wait_g) begin
                dr_req <= 1'b1;  dr_addr <= rom_base + {9'd0, r_a[15:3], 3'b000};  r_wait_g <= 1'b1;  c_pend <= 1'b1;
                ms <= H_RDW;
            end
        end
        H_RDW:  if (!c_pend) ms <= H_RD;                             // row arrived: H_RD now hits
        H_MBR:  ms <= H_MBR2;
        H_MBR2: begin mbq <= mb_q; ms <= ret; end
        H_MBW:  ms <= ret;
        H_PG:   begin pg_n <= pg_n + 2'd1; if (pg_n == 2'd3) ms <= ret; end

        // ---- slot: read p1 / p2 / p3 (and the trigger for the floor slot), store, redraw, complete ----
        J_SLOT:  begin slot_pend[sk] <= 1'b0; mba <= sk_off + 11'd1; ret <= J_SLOT1; ms <= H_MBR; end
        J_SLOT1: begin v1 <= mbq; mba <= sk_off + 11'd2; ret <= J_SLOT2; ms <= H_MBR; end
        J_SLOT2: begin v2 <= mbq; mba <= sk_off + 11'd3; ret <= J_SLOT3; ms <= H_MBR; end
        J_SLOT3: begin
            case (sk)
                3'd0: p1score  <= {v1, v2, mbq};
                3'd1: p2score  <= {v1, v2, mbq};
                3'd2: topscore <= {v1, v2, mbq};
                3'd3: tmr      <= {v1, v2};
                3'd4: floorcount <= v1;
                3'd5: lives    <= v1;
                3'd6: p_energy <= v1;
                default: b_energy <= v1;
            endcase
            valid[sk] <= 1'b1;
            mba <= sk_off;  ret <= J_SLOT4;  ms <= H_MBR;
        end
        J_SLOT4: begin if (sk == 3'd4) floorstate <= mbq; ui <= 4'd0; jret <= J_SLOTD; ms <= J_UPD; end
        J_SLOTD: begin mba <= sk_off; mbd <= 8'hFE; ret <= M_IDLE; ms <= H_MBW; end

        J_UPD: begin                                                 // update_slot(sk), then jret
            if (inited && ui < u_n) begin pg_off <= u_off; pg_d <= u_val; pg_n <= 2'd0; ui <= ui + 4'd1; ret <= J_UPD; ms <= H_PG; end
            else ms <= jret;
        end

        J_DONE: begin mba <= 11'd0; mbd <= 8'hFE; ret <= M_IDLE; ms <= H_MBW; end   // complete(0)

        // ---- commands ----
        J_CMD: begin
            case (cmd)
                8'h01: begin mba <= 11'd1; ret <= J_C01; ms <= H_MBR; end
                8'h02: begin ld_row <= 5'd0; ld_col <= 8'd0; ld_on <= 1'b1; ld_cnt <= STEP_CLKS; tick_pend <= 1'b0; ms <= M_IDLE; end
                8'h05: ms <= J_DONE;
                8'h08: begin mba <= 11'd1; ret <= J_C08A; ms <= H_MBR; end
                8'h0A: begin tsel <= 2'd2; r_a <= 16'h0140; ret <= J_T0; ms <= H_RD; end
                8'h0C: begin
                    tsel <= 2'd1;  mb_lo <= 11'd3;  mb_hi <= 11'd4;  mb_at <= 11'd5;  ptr <= 16'h0100;
                    ms <= running ? J_TPL : J_DONE;
                end
                8'h0D, 8'h14: begin
                    tsel <= 2'd0;  mb_lo <= 11'd2;  mb_hi <= 11'd3;  mb_at <= 11'd4;
                    if (running) begin mba <= 11'd1; ret <= J_T0; ms <= H_MBR; end else ms <= J_DONE;
                end
                8'h0F: begin mba <= 11'd1; ret <= J_O0; ms <= H_MBR; end
                8'h10: if (running) begin mba <= 11'd1; ret <= J_C10A; ms <= H_MBR; end else ms <= J_DONE;
                8'hFE: begin running <= 1'b1; ui <= 4'd0; ms <= J_FE; end
                default: ms <= M_IDLE;
            endcase
        end
        J_C01: begin ld_num <= mbq[3:0]; ms <= J_DONE; end
        J_FE:  begin mba <= fe_off(ui); mbd <= 8'hFE; ui <= ui + 4'd1; ret <= (ui == 4'd12) ? M_IDLE : J_FE; ms <= H_MBW; end

        // 08: every tile = mailbox 2, attribute = mailbox 1 (if running); inited = 0
        J_C08A: begin c_a <= mbq; mba <= 11'd2; ret <= J_C08B; ms <= H_MBR; end
        J_C08B: begin c_t <= mbq; c_p <= 12'd0; inited <= 1'b0; ms <= running ? J_C08L : J_DONE; end
        J_C08L: begin
            pg_off <= c_p;  pg_d <= c_p[0] ? c_a : c_t;  pg_n <= 2'd0;  c_p <= c_p + 12'd1;
            ret <= (c_p == 12'hFFF) ? J_DONE : J_C08L;  ms <= H_PG;
        end

        // 10: digits of mailbox 1 (high, low nibble) + attribute mailbox 4 at mailbox 3:2
        J_C10A: begin val <= mbq; mba <= 11'd2; ret <= J_C10B; ms <= H_MBR; end
        J_C10B: begin pos[7:0] <= mbq; mba <= 11'd3; ret <= J_C10C; ms <= H_MBR; end
        J_C10C: begin pos[15:8] <= mbq; mba <= 11'd4; ret <= J_C10D; ms <= H_MBR; end
        J_C10D: begin attr <= mbq; ui <= 4'd0; ms <= J_C10L; end
        J_C10L: begin
            pg_off <= 12'(pos + {14'd0, ui[1:0]});
            pg_d   <= ui[0] ? attr : (ui[1] ? {4'h3, val[3:0]} : {4'h3, val[7:4]});
            pg_n <= 2'd0;  ui <= ui + 4'd1;
            ret <= (ui == 4'd3) ? J_DONE : J_C10L;  ms <= H_PG;
        end

        // ---- text: 00 end, 01 attribute, 02 position lo / hi, else a tile (+ attribute), position + 2 within the row ----
        J_T0: begin                                                  // ROM table entry address / HUD pointer lo
            if (tsel == 2'd0) begin r_a <= {7'd0, mbq, 1'b0}; ret <= J_T1; ms <= H_RD; end
            else begin ptr[7:0] <= r_q; r_a <= 16'h0141; ret <= J_T2; ms <= H_RD; end
        end
        J_T1: begin ptr[7:0] <= r_q; r_a <= r_a + 16'd1; ret <= J_T2; ms <= H_RD; end
        J_T2: begin
            ptr[15:8] <= r_q;
            if (tsel == 2'd2) begin pos <= 16'd0; attr <= 8'd0; ms <= J_TF; end
            else ms <= J_TPL;
        end
        J_TPL: begin mba <= mb_lo; ret <= J_TPH; ms <= H_MBR; end   // position / attribute from the mailbox
        J_TPH: begin pos[7:0] <= mbq; mba <= mb_hi; ret <= J_TAT; ms <= H_MBR; end
        J_TAT: begin pos[15:8] <= mbq; mba <= mb_at; ret <= J_TAT2; ms <= H_MBR; end
        J_TAT2: begin attr <= mbq; ms <= J_TF; end
        J_TF: begin                                                  // next stream byte
            if (tsel == 2'd1) begin mba <= ptr[10:0]; ret <= J_TD; ms <= H_MBR; end
            else begin r_a <= ptr; ret <= J_TD; ms <= H_RD; end
            ptr <= ptr + 16'd1;
        end
        J_TD: begin
            case (t_byte)
                8'h00:   ms <= J_TEND;
                8'h01:   begin if (tsel == 2'd1) begin mba <= ptr[10:0]; ms <= H_MBR; end else begin r_a <= ptr; ms <= H_RD; end
                               ptr <= ptr + 16'd1; ret <= J_TSA; end
                8'h02:   begin if (tsel == 2'd1) begin mba <= ptr[10:0]; ms <= H_MBR; end else begin r_a <= ptr; ms <= H_RD; end
                               ptr <= ptr + 16'd1; ret <= J_TSL; end
                default: begin pg_off <= pos[11:0]; pg_d <= t_byte; pg_n <= 2'd0; ret <= J_TTA; ms <= H_PG; end
            endcase
        end
        J_TSA: begin attr <= t_byte; mbd <= t_byte; mba <= mb_at;
                     if (tsel == 2'd2) ms <= J_TF; else begin ret <= J_TF; ms <= H_MBW; end end
        J_TSL: begin pos[7:0] <= t_byte; mbd <= t_byte; mba <= mb_lo;
                     if (tsel == 2'd2) ms <= J_TGH; else begin ret <= J_TGH; ms <= H_MBW; end end
        J_TGH: begin if (tsel == 2'd1) begin mba <= ptr[10:0]; ms <= H_MBR; end else begin r_a <= ptr; ms <= H_RD; end
                     ptr <= ptr + 16'd1; ret <= J_TSH; end
        J_TSH: begin pos[15:8] <= t_byte; mbd <= t_byte; mba <= mb_hi;
                     if (tsel == 2'd2) ms <= J_TF; else begin ret <= J_TF; ms <= H_MBW; end end
        J_TTA: begin pg_off <= 12'(pos + 16'd1); pg_d <= attr; pg_n <= 2'd0; ret <= J_TADV; ms <= H_PG; end
        J_TADV: begin
            pos <= {pos[15:7], 7'(pos[6:0] + 7'd2)};
            if (tsel == 2'd2) ms <= J_TF;
            else begin mba <= mb_lo; mbd <= {pos[7], 7'(pos[6:0] + 7'd2)}; ret <= J_TADV2; ms <= H_MBW; end
        end
        J_TADV2: begin mba <= mb_hi; mbd <= pos[15:8]; ret <= J_TF; ms <= H_MBW; end
        J_TEND: begin
            if (tsel == 2'd2) begin inited <= 1'b1; sk <= 3'd0; ms <= J_THUD; end
            else ms <= J_DONE;
        end
        J_THUD: begin                                                // 0a: redraw every valid slot, then complete
            if (valid[sk]) begin ui <= 4'd0; jret <= J_THUD2; ms <= J_UPD; end
            else ms <= J_THUD2;
        end
        J_THUD2: begin if (sk == 3'd7) ms <= J_DONE; else begin sk <= sk + 3'd1; ms <= J_THUD; end end

        // ---- object 80-90: record {width, dest lo, dest hi, stream lo, stream hi}; 5f attribute, 5e / 60 end ----
        J_O0: begin
            if (mbq < 8'h80 || mbq > 8'h90) ms <= J_DONE;
            else begin r_a <= 16'h0100 + {7'd0, 8'(mbq - 8'h80), 1'b0}; ret <= J_O1; ms <= H_RD; end
        end
        J_O1: begin rec[7:0] <= r_q; r_a <= r_a + 16'd1; ret <= J_O2; ms <= H_RD; end
        J_O2: begin
            rec[15:8] <= r_q;
            if ({r_q, rec[7:0]} == 16'd0 || {r_q, rec[7:0]} >= 16'h7FFB) ms <= J_DONE;
            else begin r_a <= {r_q, rec[7:0]}; ui <= 4'd0; ret <= J_O3; ms <= H_RD; end
        end
        J_O3: begin
            case (ui)
                4'd0: width <= r_q;
                4'd1: pos[7:0] <= r_q;
                4'd2: pos[15:8] <= {4'd0, r_q[3:0]};
                4'd3: ptr[7:0] <= r_q;
                default: ptr[15:8] <= r_q;
            endcase
            ui <= ui + 4'd1;
            if (ui == 4'd4) ms <= J_O4;
            else begin r_a <= r_a + 16'd1; ret <= J_O3; ms <= H_RD; end
        end
        J_O4: begin
            if (width == 8'd0 || width > 8'h20 || ptr >= 16'h8000) ms <= J_DONE;
            else begin attr <= 8'd0; ocnt <= 10'd0; oc <= 8'd0; orow <= 8'd0; ms <= J_OF; end
        end
        J_OF: begin
            if (ptr >= 16'h8000 || ocnt == 10'd512) ms <= J_DONE;
            else begin r_a <= ptr; ptr <= ptr + 16'd1; ret <= J_OD; ms <= H_RD; end
        end
        J_OD: begin
            if (r_dec == 8'h5F) begin
                if (ptr >= 16'h8000) ms <= J_DONE;
                else begin r_a <= ptr; ptr <= ptr + 16'd1; ret <= J_OA; ms <= H_RD; end
            end else if (r_dec == 8'h5E || r_dec == 8'h60) ms <= J_DONE;
            else begin
                pg_off <= 12'(pos + {8'd0, orow} * 16'h80 + {7'd0, oc, 1'b0});
                pg_d <= r_pay;  pg_n <= 2'd0;  ret <= J_OTA;  ms <= H_PG;
                ocnt <= ocnt + 10'd1;
                if (oc == width - 8'd1) begin oc <= 8'd0; orow <= orow + 8'd1; end else oc <= oc + 8'd1;
            end
        end
        J_OA:  begin attr <= r_pay; ms <= J_OF; end
        J_OTA: begin pg_off <= pg_off + 12'd1; pg_d <= attr; pg_n <= 2'd0; ret <= J_OF; ms <= H_PG; end

        // ---- level strip (column ld_col, row ld_row): blank 4 tiles, decode the entry's 4 streams, write 4 tiles ----
        J_S0: begin s_ok <= 1'b0; sw <= 4'd0; ret <= J_S1; ms <= J_SW; end
        J_SW: begin sw <= sw + 4'd1; if (sw == 4'd7) ms <= ret; end
        J_S1: begin r_a <= 16'h0200 + {11'd0, ld_num, 1'b0}; ret <= J_S2; ms <= H_RD; end
        J_S2: begin ptr[7:0] <= r_q; r_a <= r_a + 16'd1; ret <= J_S3; ms <= H_RD; end
        J_S3: begin
            if ({r_q, ptr[7:0]} < 16'h153D || {r_q, ptr[7:0]} + {7'd0, st_entry, 1'b0} >= 16'h7FFF) ms <= J_SEND;
            else begin r_a <= {r_q, ptr[7:0]} + {7'd0, st_entry, 1'b0}; ret <= J_S4; ms <= H_RD; end
        end
        J_S4: begin rec[7:0] <= r_pay; r_a <= r_a + 16'd1; ret <= J_S5; ms <= H_RD; end
        J_S5: begin
            if ({r_pay, rec[7:0]} < 16'h1AED || {r_pay, rec[7:0]} >= 16'h7FF8) ms <= J_SEND;
            else begin rec[15:8] <= r_pay; stc <= 2'd0; ms <= J_S6; end
        end
        J_S6: begin r_a <= rec + {13'd0, stc, 1'b0}; ret <= J_S7; ms <= H_RD; end   // stream pointer, payload word
        J_S7: begin
            if (r_a == rec + {13'd0, stc, 1'b0}) begin ptr[7:0] <= r_pay; r_a <= r_a + 16'd1; ret <= J_S7; ms <= H_RD; end
            else if ({r_pay, ptr[7:0]} < 16'h2349 || {r_pay, ptr[7:0]} >= 16'h8000) ms <= J_SEND;
            else begin ptr <= {r_pay, ptr[7:0]}; attr <= 8'd0; scnt <= 7'd0; s_opnd <= 1'b0; ms <= J_SF; end
        end
        J_SF: begin
            if (ptr >= 16'h8000) ms <= J_SEND;
            else begin r_a <= ptr; ptr <= ptr + 16'd1; ret <= J_SD; ms <= H_RD; end
        end
        J_SD: begin
            if (s_opnd) begin attr <= r_pay; s_opnd <= 1'b0; ms <= J_SF; end
            else if (r_pay == 8'h00) ms <= J_SA;
            else if (r_pay == 8'h01) begin s_opnd <= 1'b1; ms <= J_SF; end
            else begin
                if (stc[1] == st_band && scnt[5:1] == st_brow) begin cap_t[{stc[0], scnt[0]}] <= r_pay; cap_a[{stc[0], scnt[0]}] <= attr; end
                scnt <= scnt + 7'd1;
                ms <= (scnt == 7'd63) ? J_SA : J_SF;                // 64 cells end the stream
            end
        end
        J_SA: begin                                                  // stream done: all four must have the same count
            if (stc != 2'd0 && scnt != cnt0) ms <= J_SEND;
            else begin
                cnt0 <= scnt;
                if (stc != 2'd3) begin stc <= stc + 2'd1; ms <= J_S6; end
                else if (scnt == st_exp) begin s_ok <= 1'b1; sw <= 4'd0; ret <= J_SEND; ms <= J_SW; end
                else ms <= J_SEND;
            end
        end
        J_SEND: begin
            ld_row <= (ld_row == 5'd25) ? 5'd0 : ld_row + 5'd1;
            if (ld_row == 5'd25) ld_col <= ld_col + 8'd1;
            if (ld_row == 5'd25 && ld_col == 8'h37) begin ld_on <= 1'b0; tick_pend <= 1'b0; ms <= J_DONE; end
            else ms <= M_IDLE;
        end
        default: ms <= M_IDLE;
    endcase
end

endmodule

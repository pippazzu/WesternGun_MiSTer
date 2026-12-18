// Taito Western Gun (G-92), main PCB
// Sheet WNR00003 "Score Displays": playfield. Rocks, cacti, cactus removal,
// rock and cactus hit outputs, score and time display, time storage and the
// G-ON latch.
// Trace: docs/trace/WNR00003_PLAYFIELD_TRACE.md
// Logic notes: docs/PLAYFIELD_LOGIC.md
//
// Clocking. Everything that the board does asynchronously (S-R latches,
// counters clocked by other signals, asynchronous loads and clears) is a
// register updated on every `clk`, so a change settles within a few system
// clocks. The testbench runs `clk` at four times the crystal, with `ce_osc`
// on every fourth clock (the OSC_CLK falling edge that steps the timing chain).
// The two RC timers (A7 74121, E12 555) count `ce_osc` ticks.
//
// The three P-ROMs are outside the module: it drives their addresses and takes
// their data, so the core supplies the ROM contents.
//
// Names follow the sheet; a trailing _n is the sheet's overbar. Names in
// CAPS_WITH_UNDERSCORES that the sheet does not print are the trace's.

`timescale 1ns/1ps

module wnr00003_playfield #(
    // Trace U1: A7's A inputs. 1 = /CACTUS (E10 pin 6), the reading that makes
    // a cactus-hit sound; 0 = CACTUS, as drawn without an overbar.
    parameter        CACTUS_SOUND_A_INVERTED = 1,

    // A7 74121 pulse, 22 kOhm x 1 uF: ln2 x RC x 14.314 MHz, in ce_osc ticks
    parameter integer A7_TICKS = 218_278,

    // E12 555 time base, in ce_osc ticks (trace U3). Default: 2.0 s per count,
    // the manual's factory setting, split as the drawn 680 k / (470 k + 500 k
    // pot at its maximum) divider splits it. The first high time after the
    // reset is released is ln3/ln2 longer (the capacitor starts discharged).
    parameter integer TIME_HIGH_TICKS       = 18_029_056,
    parameter integer TIME_LOW_TICKS        = 10_598_944,
    parameter integer TIME_FIRST_HIGH_TICKS = 28_575_388
) (
    input  wire       clk,
    input  wire       ce_osc,

    // from the timing chain, WNR00002
    input  wire [8:0] H,              // 1(H) .. 256(H)
    input  wire [8:0] V,              // 1(V) .. 256(V)
    input  wire       COMP_SYNC_R_n,  // /COMP SYNC (R)

    // from other sections, and the start input
    input  wire       HIT3,           // steps the hit counter C4
    input  wire       HIT5,           // clears the rock hit latch B7
    input  wire       HITL1,          // B13: right score
    input  wire       HITR1,          // B10: left score
    input  wire       BULLET_L_n,     // /BULLET(L)
    input  wire       BULLET_R_n,     // /BULLET(R)
    input  wire       RST_n,          // /RST: clears the cactus latches A6
    input  wire       G_MAN_C_n,      // /G-MAN(C): gunman pixel, hides rocks
    input  wire       G_ON_PULSE_n,   // /G-ON PULSE, connector 5 (start)
    // Playing time, the pot on manual page 6 (130-230 s, 180 s factory): seconds
    // per game, which scale the three 555 times; 0 keeps the TIME_* parameters
    input  wire [7:0] PLAY_SECONDS,

    // P-ROMs: C3 and D4 share their address, C7 has its own
    output wire [4:0] ROCK_ROM_A,     // C3, D4 A0-A4
    input  wire [7:0] C3_D,           // C3 B0-B7
    input  wire [7:0] D4_D,           // D4 B0-B7
    output wire [4:0] C7_A,           // C7 A0-A4
    input  wire [7:0] C7_D,           // C7 B0-B7

    // video and game signals
    output wire       CACTUS,
    output wire       CACTUS_n,
    output wire       ROCKS,
    output wire       SCORE,
    output wire       SCORE_CACTUS_n,      // /SCORE & CACTUS
    output wire       SCORE_CACTUS_OUT_n,  // /SCORE & CACTUS OUT, to the mixer
    output wire       ROCKS_OUT,           // to the mixer
    output wire       ROCK_HIT_n,          // /ROCK HIT, connector 6
    output wire       CACTUS_SOUND,
    output wire       G_ON,
    output wire       G_ON_n,
    output wire       G_ON_PULSE,
    output wire       TIME_UP_n,

    // counters, for tests and the core's debug view
    output wire [3:0] HIT_COUNT,           // C4 QD QC QB QA
    output wire [7:0] TIME_BCD,            // A11 tens, A12 units
    output wire [7:0] SCORE_L_BCD,         // C10 tens, B10 units (counts HITR1)
    output wire [7:0] SCORE_R_BCD          // C13 tens, B13 units (counts HITL1)
);

    // ---- H and V cells: A3 74154 and B3 7442 ---------------------------------
    // Hn is low in 32-pixel cell n (32H-256H), Vn low in 32-line cell n
    // (32V-128V; B3's D input is grounded, so lines 256-261 are cell 0).
    wire [3:0] h_cell = H[8:5];
    wire [2:0] v_cell = V[7:5];
    function cell_n(input [3:0] which, input [3:0] n);
        cell_n = (which != n);
    endfunction

    wire H5_n  = cell_n(h_cell, 5),  H7_n  = cell_n(h_cell, 7);
    wire H8_n  = cell_n(h_cell, 8),  H9_n  = cell_n(h_cell, 9);
    wire H10_n = cell_n(h_cell, 10), H11_n = cell_n(h_cell, 11);
    wire V1_n  = cell_n({1'b0, v_cell}, 1), V3_n = cell_n({1'b0, v_cell}, 3);
    wire V4_n  = cell_n({1'b0, v_cell}, 4), V6_n = cell_n({1'b0, v_cell}, 6);
    wire V7_n  = cell_n({1'b0, v_cell}, 7);

    // ---- edges of the inputs that clock something ---------------------------
    reg hit3_q = 1'b0, hitl1_q = 1'b0, hitr1_q = 1'b0, bullet_q = 1'b0, a7_a_q = 1'b1;

    // B6 gate 3: BULLET_ANY = NAND(/BULLET(R), /BULLET(L))
    wire BULLET_ANY = ~(BULLET_R_n & BULLET_L_n);
    wire bullet_rise = BULLET_ANY & ~bullet_q;

    // ---- hit counter C4 (7493), clocked by HIT3 falling, never cleared --------
    reg [3:0] hit_count = 4'd0;
    always @(posedge clk)
        if (hit3_q & ~HIT3) hit_count <= hit_count + 4'd1;
    assign HIT_COUNT = hit_count;
    wire HIT_CNT_A = hit_count[0], HIT_CNT_B = hit_count[1], HIT_CNT_C = hit_count[2];

    // ---- rocks: C3/D4 rock map, D3 74150 --------------------------------------
    assign ROCK_ROM_A = {HIT_CNT_B, HIT_CNT_A, V[7], V[6], V[5]};
    // D3 E0..E7 = C3 B7..B0, E8..E15 = D4 B7..B0; W is inverted
    wire [15:0] d3_e = {D4_D[0], D4_D[1], D4_D[2], D4_D[3], D4_D[4], D4_D[5], D4_D[6], D4_D[7],
                        C3_D[0], C3_D[1], C3_D[2], C3_D[3], C3_D[4], C3_D[5], C3_D[6], C3_D[7]};
    wire ROCKS_WINDOW_n = ~d3_e[h_cell];

    // ---- cactus windows and removal latches ----------------------------------
    reg [4:1] shot = 4'b0000;          // A6 74279: CAC1_SHOT .. CAC4_SHOT

    // A4 74157, S = HIT_CNT_C: three cacti move between two H cells
    wire CAC1_H_n = HIT_CNT_C ? H10_n : H8_n;
    wire CAC2_H_n = HIT_CNT_C ? H8_n  : H5_n;
    wire CAC3_H_n = HIT_CNT_C ? H10_n : H7_n;

    // B4 7427, B5 7425 gate 1
    wire CAC1_WIN = ~(CAC1_H_n | V1_n | shot[1]);
    wire CAC2_WIN = ~(CAC2_H_n | V3_n | shot[2]);
    wire CAC3_WIN = ~(CAC3_H_n | V6_n | shot[3]);
    wire CAC4_WIN = ~(V4_n | H9_n | shot[4]);
    // B5 gate 2
    wire CACTUS_WINDOW_n = ~(CAC1_WIN | CAC2_WIN | CAC3_WIN | CAC4_WIN);

    // ---- cactus and rock shapes: C7, C8 74151 mirrored by A9 ------------------
    assign C7_A = {CACTUS_WINDOW_n, V[4], V[3], V[2], V[1]};
    wire [2:0] c8_sel = {H[4] ^ H[8], H[3] ^ H[8], H[2] ^ H[8]};  // MIR_16, MIR_8, MIR_4
    wire CACTUS_ROCKS_n = ~C7_D[c8_sel];                            // /CACTUS & ROCKS

    // B8, E10, D8
    assign CACTUS   = ~(CACTUS_WINDOW_n | CACTUS_ROCKS_n);
    assign CACTUS_n = ~CACTUS;
    assign ROCKS    = ~(ROCKS_WINDOW_n | CACTUS_ROCKS_n);
    assign ROCKS_OUT = ROCKS & G_MAN_C_n;

    // A5, B6 gate 2: a bullet pixel on a cactus pixel in window k.
    // The cactus comes through the C7 P-ROM read one system clock after the
    // counters, the bullet straight off them; where a bullet pixel starts as a
    // cactus pixel ends they would overlap for that clock. So the gate sees a
    // bullet from one clock after it starts (bullet_q), as the bullet-end gate
    // E10 in wnr00004_control.v. See docs/BULLETS_LOGIC.md.
    wire [4:1] cac_hit = {CAC4_WIN, CAC3_WIN, CAC2_WIN, CAC1_WIN}
                       & {4{CACTUS & BULLET_ANY & bullet_q}};

    // A6: set by a hit, cleared by /RST. On the board a hit while /RST is low
    // makes the latch oscillate (set, window off, hit gone, reset, window on);
    // here /RST wins.
    always @(posedge clk)
        shot <= {4{RST_n}} & (shot | cac_hit);

    // ---- G-ON latch, time storage, E12 555 ------------------------------------
    // /G-ON PULSE low sets the transistor latch (through the diode on /G-ON);
    // /TIME UP low releases it. The pulse also loads 90 into the time counters,
    // so it wins.
    reg       g_on = 1'b0;
    reg [3:0] time_tens = 4'd0, time_units = 4'd0;   // A11, A12 (74192)

    assign G_ON       = g_on;
    assign G_ON_n     = ~g_on;
    assign G_ON_PULSE = ~G_ON_PULSE_n;                // E13 9 -> 8

    // A13: NOR of each counter's outputs; B9 gate 1
    assign TIME_UP_n = ~((time_tens == 4'd0) & (time_units == 4'd0));

    always @(posedge clk)
        g_on <= ~G_ON_PULSE_n | (g_on & TIME_UP_n);

    // E12: held in reset (output low, capacitor discharged) while G-ON is low
    localparam [1:0] T_FIRST = 2'd0, T_HIGH = 2'd1, T_LOW = 2'd2;
    // counter wide enough for the longest of the three times
    localparam integer T_MAX = TIME_FIRST_HIGH_TICKS > TIME_HIGH_TICKS ?
        (TIME_FIRST_HIGH_TICKS > TIME_LOW_TICKS ? TIME_FIRST_HIGH_TICKS : TIME_LOW_TICKS) :
        (TIME_HIGH_TICKS > TIME_LOW_TICKS ? TIME_HIGH_TICKS : TIME_LOW_TICKS);
    // PLAY_SECONDS: each time per second of a 90-count game, from the parameters'
    // 180 s; the split between the three stays the parameters'
    localparam integer FIRST_PER_S = TIME_FIRST_HIGH_TICKS / 180;
    localparam integer HIGH_PER_S  = TIME_HIGH_TICKS / 180;
    localparam integer LOW_PER_S   = TIME_LOW_TICKS / 180;
    localparam integer T_RUN_MAX   = 255 * (FIRST_PER_S > HIGH_PER_S ?
        (FIRST_PER_S > LOW_PER_S ? FIRST_PER_S : LOW_PER_S) :
        (HIGH_PER_S > LOW_PER_S ? HIGH_PER_S : LOW_PER_S));
    localparam integer T_BITS = $clog2((T_MAX > T_RUN_MAX ? T_MAX : T_RUN_MAX) + 1);
    reg [T_BITS-1:0] len_first = TIME_FIRST_HIGH_TICKS - 1;
    reg [T_BITS-1:0] len_high  = TIME_HIGH_TICKS - 1;
    reg [T_BITS-1:0] len_low   = TIME_LOW_TICKS - 1;
    always @(posedge clk)
        if (PLAY_SECONDS == 8'd0) begin
            len_first <= TIME_FIRST_HIGH_TICKS - 1;
            len_high  <= TIME_HIGH_TICKS - 1;
            len_low   <= TIME_LOW_TICKS - 1;
        end else begin
            len_first <= PLAY_SECONDS * FIRST_PER_S - 1;
            len_high  <= PLAY_SECONDS * HIGH_PER_S - 1;
            len_low   <= PLAY_SECONDS * LOW_PER_S - 1;
        end
    reg [1:0]  t555_phase = T_FIRST;
    reg [T_BITS-1:0] t555_count = 0;
    wire [T_BITS-1:0] t555_len = t555_phase == T_FIRST ? len_first :
                           t555_phase == T_HIGH  ? len_high : len_low;
    // >= rather than ==, so that a shorter time chosen mid-period ends it
    wire t555_end = ce_osc & (t555_count >= t555_len);
    // TICK (E13 pin 2) rises, so A12 counts down, when the 555 output falls
    wire tick_rise = g_on & t555_end & (t555_phase != T_LOW);

    always @(posedge clk)
        if (!g_on) begin
            t555_phase <= T_FIRST;
            t555_count <= 0;
        end else if (ce_osc) begin
            if (t555_end) begin
                t555_count <= 0;
                t555_phase <= t555_phase == T_LOW ? T_HIGH : T_LOW;
            end else
                t555_count <= t555_count + 1'b1;
        end

    // A12 units, A11 tens, counting down; /LOAD = /G-ON PULSE loads 90
    always @(posedge clk)
        if (!G_ON_PULSE_n) begin
            time_tens  <= 4'd9;
            time_units <= 4'd0;
        end else if (tick_rise) begin
            time_units <= time_units == 4'd0 ? 4'd9 : time_units - 4'd1;
            if (time_units == 4'd0)
                time_tens <= time_tens == 4'd0 ? 4'd9 : time_tens - 4'd1;
        end
    assign TIME_BCD = {time_tens, time_units};

    // ---- score counters: B10/C10 and B13/C13 (7490), cleared by G-ON PULSE ----
    // B10 and B13 use only their divide-by-5 half (QB-QD), so the units digit
    // is 0, 2, 4, 6, 8; C10 and C13 count tens when it wraps.
    reg [2:0] score_l_u5 = 3'd0, score_r_u5 = 3'd0;
    reg [3:0] score_l_tens = 4'd0, score_r_tens = 4'd0;

    always @(posedge clk)
        if (G_ON_PULSE) begin
            score_l_u5 <= 3'd0; score_l_tens <= 4'd0;
            score_r_u5 <= 3'd0; score_r_tens <= 4'd0;
        end else begin
            if (hitr1_q & ~HITR1) begin
                score_l_u5 <= score_l_u5 == 3'd4 ? 3'd0 : score_l_u5 + 3'd1;
                if (score_l_u5 == 3'd4)
                    score_l_tens <= score_l_tens == 4'd9 ? 4'd0 : score_l_tens + 4'd1;
            end
            if (hitl1_q & ~HITL1) begin
                score_r_u5 <= score_r_u5 == 3'd4 ? 3'd0 : score_r_u5 + 3'd1;
                if (score_r_u5 == 3'd4)
                    score_r_tens <= score_r_tens == 4'd9 ? 4'd0 : score_r_tens + 4'd1;
            end
        end
    assign SCORE_L_BCD = {score_l_tens, score_l_u5, 1'b0};
    assign SCORE_R_BCD = {score_r_tens, score_r_u5, 1'b0};

    // ---- score and time display -----------------------------------------------
    // B11, C11, B12, C12 (74151), select 16H, 32H, 64H: one digit per
    // 16-pixel slot. Slots 4 and 5 are open inputs: code 15, blanked.
    reg [3:0] digit;
    always @* case (H[6:4])
        3'd0: digit = time_tens;
        3'd1: digit = time_units;
        3'd2: digit = score_l_tens;
        3'd3: digit = SCORE_L_BCD[3:0];
        3'd6: digit = score_r_tens;
        3'd7: digit = SCORE_R_BCD[3:0];
        default: digit = 4'd15;
    endcase

    // D12 7448, /LT high, /RBI = 16H: a zero in an even slot (tens) is blanked
    reg [6:0] seg;   // {g, f, e, d, c, b, a}
    always @* begin
        case (digit)
            4'd0:  seg = 7'b0111111;
            4'd1:  seg = 7'b0000110;
            4'd2:  seg = 7'b1011011;
            4'd3:  seg = 7'b1001111;
            4'd4:  seg = 7'b1100110;
            4'd5:  seg = 7'b1101101;
            4'd6:  seg = 7'b1111100;
            4'd7:  seg = 7'b0000111;
            4'd8:  seg = 7'b1111111;
            4'd9:  seg = 7'b1100111;
            4'd10: seg = 7'b1011000;
            4'd11: seg = 7'b1001100;
            4'd12: seg = 7'b1100010;
            4'd13: seg = 7'b1101001;
            4'd14: seg = 7'b1111000;
            default: seg = 7'b0000000;
        endcase
        if (digit == 4'd0 && !H[4]) seg = 7'b0000000;
    end
    wire seg_a = seg[0], seg_b = seg[1], seg_c = seg[2], seg_d = seg[3];
    wire seg_e = seg[4], seg_f = seg[5], seg_g = seg[6];

    // C9, B9 gate 2, D10 gate 1, D11 gate 1: stroke positions in the slot
    wire COL_L   = H[3] & ~H[2] & ~H[1];   // pixels 8, 9
    wire COL_R   = H[3] &  H[2] &  H[1];   // pixels 14, 15
    wire ROW_TOP = H[3] & ~V[2] & ~V[1];
    wire ROW_BAR = H[3] &  V[2] &  V[1];
    wire UPPER   = V[3];
    wire LOWER   = ~V[3];

    // D13, D11, D10 segment gates and D9 (its pin 6 taken as high, trace U2)
    wire DIGIT_PIX = (seg_e & COL_L & LOWER)  | (seg_d & LOWER & ROW_BAR) |
                     (seg_c & LOWER & COL_R)  | (seg_b & COL_R & UPPER)   |
                     (seg_a & UPPER & ROW_TOP) | (seg_g & ROW_BAR & UPPER) |
                     (seg_f & COL_L & UPPER);

    // A9 gate 3, A10, B9 gates 3 and 4
    wire DIGIT_ROWS  = V[4] ^ V[3];                    // lines 8-23 of a cell
    wire DIGIT_CELLS = ~(H5_n & H8_n & H11_n);
    wire V7_ON       = ~V7_n;
    assign SCORE = DIGIT_PIX & DIGIT_ROWS & DIGIT_CELLS & V7_ON;

    assign SCORE_CACTUS_n     = ~(SCORE | CACTUS);            // B8 gate 1
    assign SCORE_CACTUS_OUT_n = SCORE_CACTUS_n & COMP_SYNC_R_n; // D8 gate 1

    // ---- rock hit latch B7 (7474 FF2) ----------------------------------------
    // D = ROCKS, clocked by BULLET_ANY rising; /CLR = NOR(HIT5, /G-ON)
    reg rock_hit = 1'b0;
    always @(posedge clk)
        if (HIT5 | ~g_on)   rock_hit <= 1'b0;
        else if (bullet_rise) rock_hit <= ROCKS;
    assign ROCK_HIT_n = ~rock_hit;                         // B6 gate 1

    // ---- cactus-hit sound: A7 74121, A8 gate 2 ----------------------------------
    // Fires when BULLET_ANY rises while A is low, or A falls while BULLET_ANY is
    // high; not retriggerable.
    wire a7_a = CACTUS_SOUND_A_INVERTED ? CACTUS_n : CACTUS;
    wire a7_trigger = (bullet_rise & ~a7_a) | (a7_a_q & ~a7_a & BULLET_ANY);
    localparam integer A7_BITS = $clog2(A7_TICKS + 1);
    reg        a7_q = 1'b0;
    reg [A7_BITS-1:0] a7_count = 0;
    always @(posedge clk)
        if (a7_q) begin
            if (ce_osc) begin
                if (a7_count == A7_TICKS - 1) a7_q <= 1'b0;
                a7_count <= a7_count + 1'b1;
            end
        end else if (a7_trigger) begin
            a7_q     <= 1'b1;
            a7_count <= 0;
        end
    assign CACTUS_SOUND = a7_q & ~V[5];                    // NOR(/Q, 32V)

    // ---- input history for the edge detectors --------------------------------
    always @(posedge clk) begin
        hit3_q   <= HIT3;
        hitl1_q  <= HITL1;
        hitr1_q  <= HITR1;
        bullet_q <= BULLET_ANY;
        a7_a_q   <= a7_a;
    end

endmodule

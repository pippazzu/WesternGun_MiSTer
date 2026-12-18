// Taito Western Gun (G-92), main PCB
// Sheet WNR00004 "Bullet Direction & Video Comp": triggers, gun switches,
// bullet direction latches, gun state, rock deflection, bullet end, round
// reset, and the video composite mixer.
// Trace: docs/trace/WNR00004_TRACE.md
// Logic notes: docs/BULLETS_LOGIC.md
//
// Clocking, as in the other modules: S-R latches are registers updated on each
// system clock; the trigger 74121s count ce_osc ticks.
//
// The mixer's resistor network is a weighted sum of TTL output levels. The
// module outputs the eight drive lines and a 0-255 level computed from the
// drawn resistors and two TTL level parameters (trace U7); the core may use
// either.
//
// Names follow the sheet; a trailing _n is an overbar. Names in
// CAPS_WITH_UNDERSCORES that the sheet does not print are the trace's.

`timescale 1ns/1ps

module wnr00004_control #(
    // Trace U3: the trigger one-shots' A inputs: 1 = /G-ON (shots only during a
    // game), 0 = G-ON as the label may also be read
    parameter         TRIGGER_A_IS_G_ON_N = 1,
    // F10 / G10 74121, ln2 x R x 0.1 uF x 14.314 MHz in ce_osc ticks.
    // F10 33 kOhm: 2.29 ms. G10 (trace U4): 33 kOhm, or 39 kOhm = 38_695.
    parameter integer TRIG_L_TICKS = 32_742,
    parameter integer TRIG_R_TICKS = 32_742,
    // Trace U7: TTL output levels in the mixer, millivolts
    parameter integer VOH_MV = 3400,
    parameter integer VOL_MV = 200
) (
    input  wire       clk,
    input  wire       ce_osc,

    // controls (connectors 27-36): 1 while pulled / selected
    input  wire       TRIGGER_L, TRIGGER_R,
    input  wire       UP_L_n, CENTER_L_n, DOWN_L_n,   // gun switch L: 27, 29, 31 (low = selected)
    input  wire       UP_R_n, CENTER_R_n, DOWN_R_n,   // gun switch R: 28, 30, 32

    // timing chain
    input  wire       H_BL_n,
    input  wire       V256_n,
    input  wire       COMP_SYNC_n,
    input  wire       COMP_SYNC_R_n,

    // playfield
    input  wire       G_ON_n,          // /G-ON
    input  wire       G_ON_PULSE_n,    // /G-ON PULSE (connector 5)
    input  wire       ROCKS,
    input  wire       CACTUS_n,
    input  wire       ROCKS_OUT,
    input  wire       SCORE_CACTUS_OUT_n,

    // gunman generation (WNR00003)
    input  wire       COMP_WINDOW_L_n,
    input  wire       G_MAN_L, G_MAN_R, G_MAN_C,
    input  wire       G_MAN_BODY, G_MAN_FOOT,
    input  wire [15:0] ROW_n,          // O5 outputs; N(p) is pin p
    input  wire       GUN_TIP1, GUN_TIP2, GUN_TIP3,
    input  wire [3:0] HC,              // 2HC, 4HC, 8HC, 16HC
    input  wire       G_MAN_L_OUT, G_MAN_R_OUT,

    // bullets and hits (WNR00002)
    input  wire       BULLET_L, BULLET_R, BULLET_L_n, BULLET_R_n,
    input  wire       HIT3, HIT5_n, HIT6,

    // to the gunman generation: gun state of the drawn gunman
    output wire       GUN_A, GUN_B, GUN_C, GUN_D,
    // to the bullets
    output wire       H_L, K_L, K_L_n, J_L, J_L_n, M_L,
    output wire       H_R, K_R, K_R_n, J_R, J_R_n, M_R,
    // round resets
    output wire       RST_n, RST1_n,
    output wire       CONN40,          // connector 40, off-board
    output wire       CONN37,          // connector 37: shot signal, off-board

    // video
    output wire [7:0] VIDEO_DRIVE,     // the mixer's TTL drivers, see below
    output wire [7:0] VIDEO_LEVEL,     // node voltage, 0 = 0 V, 255 = VOH

    // for tests
    output wire       SHOT_L, SHOT_R,
    output wire       DIM_BODY, DIM_FOOT
);

    // ---- section 1: triggers (H12 latches 4 and 2), F10 / G10, F11 ----------------
    // The switch rests on the /R pin and grounds the /S pin when pulled, so with
    // an ideal changeover switch Q is the trigger (the 100 Ohm / 1 kOhm / 0.1 uF
    // networks are not modelled).
    wire trig_l = TRIGGER_L;
    wire trig_r = TRIGGER_R;

    wire TRIG_A = TRIGGER_A_IS_G_ON_N ? G_ON_n : ~G_ON_n;           // trace U3
    reg  trig_l_q = 1'b0, trig_r_q = 1'b0, trig_a_q = 1'b1;
    always @(posedge clk) begin
        trig_l_q <= trig_l;
        trig_r_q <= trig_r;
        trig_a_q <= TRIG_A;
    end
    wire f10_fire = (trig_l & ~trig_l_q & ~TRIG_A) | (trig_a_q & ~TRIG_A & trig_l);
    wire g10_fire = (trig_r & ~trig_r_q & ~TRIG_A) | (trig_a_q & ~TRIG_A & trig_r);
    wire f10_q, g10_q;
    wnr00002_one_shot #(.TICKS(TRIG_L_TICKS)) f10 (.clk(clk), .ce_osc(ce_osc), .fire(f10_fire), .q(f10_q));
    wnr00002_one_shot #(.TICKS(TRIG_R_TICKS)) g10 (.clk(clk), .ce_osc(ce_osc), .fire(g10_fire), .q(g10_q));

    // lockout: a shot needs no bullet in flight (0.01 uF on F11's outputs not
    // modelled, trace U8)
    wire LOCK_L = ~H_L;                                             // F11 gate 2
    wire LOCK_R = ~H_R;                                             // F11 gate 3
    wire FIRE_L = ~(f10_q & LOCK_L);                                // F11 gate 1
    wire FIRE_R = ~(g10_q & LOCK_R);                                // F11 gate 4
    // shot output: high while either fire gate is open, except in a hit sequence
    wire SHOT_ANY = ~(FIRE_L & FIRE_R);                             // E10 gate 3
    assign CONN37 = SHOT_ANY & HIT5_n;                              // J1 gate 1

    // ---- section 2: direction latches, SHOT, gun pose -------------------------------
    wire gun_up_l, gun_ctr_l, gun_dn_l, gun_up_r, gun_ctr_r, gun_dn_r;
    wnr00004_player_latches left (                  // H12 latches 3, 1; I12; H11 latch 4
        .clk(clk), .FIRE(FIRE_L), .SHOT_SET_n(~f10_q), .RST1_n(RST1_n), .M(M_L),
        .UP_n(UP_L_n), .CENTER_n(CENTER_L_n), .DOWN_n(DOWN_L_n),
        .UP_Q(), .CENTER_Q(), .H(H_L), .SHOT(SHOT_L),
        .GUN_UP(gun_up_l), .GUN_CTR(gun_ctr_l), .GUN_DN(gun_dn_l),
        .ROCKS(ROCKS), .BULLET(BULLET_L), .K(K_L), .K_n(K_L_n), .J(J_L), .J_n(J_L_n)
    );
    wnr00004_player_latches right (                 // H11 latches 3, 1; I11; H11 latch 2
        .clk(clk), .FIRE(FIRE_R), .SHOT_SET_n(~g10_q), .RST1_n(RST1_n), .M(M_R),
        .UP_n(UP_R_n), .CENTER_n(CENTER_R_n), .DOWN_n(DOWN_R_n),
        .UP_Q(), .CENTER_Q(), .H(H_R), .SHOT(SHOT_R),
        .GUN_UP(gun_up_r), .GUN_CTR(gun_ctr_r), .GUN_DN(gun_dn_r),
        .ROCKS(ROCKS), .BULLET(BULLET_R), .K(K_R), .K_n(K_R_n), .J(J_R), .J_n(J_R_n)
    );

    // ---- section 3: gun state mux H10 (S = /COMP WINDOW(L): left inside its window)
    wire sel_r = COMP_WINDOW_L_n;
    assign GUN_A = sel_r ? gun_up_r  : gun_up_l;
    assign GUN_B = sel_r ? gun_ctr_r : gun_ctr_l;
    assign GUN_C = sel_r ? gun_dn_r  : gun_dn_l;
    assign GUN_D = sel_r ? SHOT_R    : SHOT_L;

    // ---- section 5: bullet end and round reset ----------------------------------------
    wire END_COND = ~(H_BL_n & CACTUS_n & HIT5_n & V256_n);         // E9
    // E10 sees a bullet pixel from one system clock after it starts. The
    // playfield's cactus pixels come through a P-ROM read and end up to one
    // clock after the counters, so a bullet pixel starting where a cactus pixel
    // ends would otherwise overlap it for that clock and end the bullet on a
    // pixel the beam never shows them sharing. The pixel's end is not delayed,
    // and a real end (a pixel, eight clocks) still resets the latches within
    // the tick. On the board the same overlap is a few gate delays: see
    // docs/BULLETS_LOGIC.md.
    reg  bul_l_q = 1'b0, bul_r_q = 1'b0;
    always @(posedge clk) begin
        bul_l_q <= BULLET_L;
        bul_r_q <= BULLET_R;
    end
    wire END_L    = ~(END_COND & BULLET_L & bul_l_q);               // E10 gate 4
    wire END_R    = ~(END_COND & BULLET_R & bul_r_q);               // E10 gate 1
    assign M_L    = END_L & G_ON_PULSE_n;                           // F12 gate 4
    assign M_R    = END_R & G_ON_PULSE_n;                           // F12 gate 1
    wire GM_OVERLAP = G_MAN_L & G_MAN_R;                            // D8 gate 3
    wire RND_RST  = ~(G_ON_n | GM_OVERLAP | HIT3);                  // F13 gate 3
    assign RST1_n = RND_RST;                                        // F12 gate 3
    assign RST_n  = G_ON_PULSE_n & RND_RST;                         // F12 gate 2
    assign CONN40 = ~GM_OVERLAP & HIT6;                             // C5 gate 1, D8 gate 4

    // ---- section 6: video composite -------------------------------------------------------
    // N(p) = O5 pin p: pins 2, 3, 8-11 are rows 1, 2, 7-10; pins 16, 17 rows 14, 15
    wire N2 = ROW_n[1], N3 = ROW_n[2], N8 = ROW_n[7], N9 = ROW_n[8];
    wire N10 = ROW_n[9], N11 = ROW_n[10], N16 = ROW_n[14], N17 = ROW_n[15];
    wire ROWS_7_9  = ~(N8 & N9 & N10);                              // K2 gate 2
    wire R_ROWS    = ~(ROWS_7_9 & G_MAN_R);                         // K2 gate 1
    wire BODY_ROWS = ~(N2 & N3 & R_ROWS & N11);                     // K1 gate 1
    assign DIM_BODY = ~(G_MAN_C & G_MAN_BODY & BODY_ROWS);          // K1 gate 2
    wire J3_11 = ~N11;                                              // J3 gate 4
    wire J3_8  = ~(HC[1] & J3_11);                                  // J3 gate 3
    wire J3_3  = ~GUN_TIP3;                                         // J3 gate 1
    wire J3_6  = ~(HC[2] & J3_3);                                   // J3 gate 2
    wire LOW_PARTS = ~(N16 & N17 & J3_8 & GUN_TIP1 & GUN_TIP2 & J3_6); // J2
    assign DIM_FOOT = ~(G_MAN_C & LOW_PARTS & G_MAN_FOOT);          // K2 gate 3
    wire MIX_1   = DIM_BODY & COMP_SYNC_R_n;                        // J1 gate 2
    wire MIX_2   = DIM_FOOT & COMP_SYNC_R_n;                        // J1 gate 3
    wire BULLETS = ~(BULLET_R_n & BULLET_L_n);                      // I5 gate 1

    // drive lines and their resistors to the mix node
    //   0 MIX_1 270, 1 MIX_2 270, 2 G-MAN(L) OUT 1k, 3 G-MAN(R) OUT 1k,
    //   4 ROCKS OUT 1.8k, 5 /SCORE & CACTUS OUT 1k, 6 BULLETS 470, 7 /COMP SYNC 330
    assign VIDEO_DRIVE = {COMP_SYNC_n, BULLETS, SCORE_CACTUS_OUT_n, ROCKS_OUT,
                          G_MAN_R_OUT, G_MAN_L_OUT, MIX_2, MIX_1};
    wnr00004_mixer #(.VOH_MV(VOH_MV), .VOL_MV(VOL_MV)) mixer (.drive(VIDEO_DRIVE), .level(VIDEO_LEVEL));

endmodule


// The mixer node's level for a combination of drive lines (bit order as
// VIDEO_DRIVE above): one table entry per combination, computed when the design
// is built. Unloaded node voltage: sum(G_i V_i) / sum(G_i), conductances in uS,
// scaled to 0-255 for 0 V - VOH. No load is drawn at the node or at connector 38.
module wnr00004_mixer #(
    parameter integer VOH_MV = 3400,
    parameter integer VOL_MV = 200
) (
    input  wire [7:0] drive,
    output wire [7:0] level
);
    wire [7:0] level_table [0:255];
    genvar d;
    generate
        for (d = 0; d < 256; d = d + 1) begin : entry
            localparam [7:0] LEVEL = mixer_level(d);
            assign level_table[d] = LEVEL;
        end
    endgenerate
    assign level = level_table[drive];

    function [7:0] mixer_level(input [7:0] drive);
        integer i, g, gsum, vsum;
        begin
            gsum = 0; vsum = 0;
            for (i = 0; i < 8; i = i + 1) begin
                case (i)
                    0, 1:    g = 1_000_000 / 270;
                    2, 3, 5: g = 1_000_000 / 1000;
                    4:       g = 1_000_000 / 1800;
                    6:       g = 1_000_000 / 470;
                    default: g = 1_000_000 / 330;
                endcase
                gsum = gsum + g;
                vsum = vsum + g * (drive[i] ? VOH_MV : VOL_MV);
            end
            mixer_level = (vsum / gsum) * 255 / VOH_MV;
        end
    endfunction

endmodule


// One player's half of section 2 and 4: direction latches, SHOT, gun pose,
// rock deflection and K / J.
module wnr00004_player_latches (
    input  wire clk,
    input  wire FIRE,          // F11: low while the trigger pulse is on and no bullet is in flight
    input  wire SHOT_SET_n,    // F10 / G10 /Q
    input  wire RST1_n,
    input  wire M,
    input  wire UP_n, CENTER_n, DOWN_n,
    output wire UP_Q, CENTER_Q,
    output wire H,
    output wire SHOT,
    output wire GUN_UP, GUN_CTR, GUN_DN,
    input  wire ROCKS,
    input  wire BULLET,
    output wire K, K_n, J, J_n
);
    // gun-switch gates (7432): low when that position is selected and FIRE is low
    wire SET_UP     = FIRE | UP_n;
    wire SET_CENTER = FIRE | CENTER_n;
    wire SET_DOWN   = FIRE | DOWN_n;

    // UP and CENTER: 74279, set (Q high) by /RST(1) or M, reset by the gate.
    // DOWN: two NANDs of a 7410 with the same function. SHOT: 74279, set by the
    // trigger pulse, reset by /RST(1). A set input wins over the reset.
    reg up_q = 1'b1, center_q = 1'b1, down_q = 1'b1, shot = 1'b0;
    always @(posedge clk) begin
        if (!RST1_n || !M)    up_q <= 1'b1;
        else if (!SET_UP)     up_q <= 1'b0;
        if (!RST1_n || !M)    center_q <= 1'b1;
        else if (!SET_CENTER) center_q <= 1'b0;
        if (!RST1_n || !M)    down_q <= 1'b1;
        else if (!SET_DOWN)   down_q <= 1'b0;
        if (!SHOT_SET_n)      shot <= 1'b1;
        else if (!RST1_n)     shot <= 1'b0;
    end
    assign UP_Q     = up_q;
    assign CENTER_Q = center_q;
    assign H        = ~(up_q & center_q & down_q);                // I12 / I11 gate 2
    assign SHOT     = shot;
    wire   SHOT_n   = ~shot;                                      // H9
    assign GUN_UP   = UP_n | SHOT_n;
    assign GUN_CTR  = CENTER_n | SHOT_n;
    assign GUN_DN   = DOWN_n | SHOT_n;

    // rock deflection (I13 / I10): a NAND latch set by a bullet pixel on a rock,
    // held only for a level shot (CENTER_Q low)
    wire ROCK_HIT = ~(ROCKS & BULLET);
    wire ROCK_EN  = ~center_q;
    reg  defl = 1'b0;
    always @(posedge clk)
        defl <= ~ROCK_HIT | (defl & ROCK_EN);
    wire DEFL   = defl;
    wire DEFL_N = ~(DEFL & ROCK_EN);
    assign K    = center_q ^ DEFL;                                // I9
    assign K_n  = ~K;                                             // H9
    assign J_n  = up_q ^ DEFL_N;                                  // I9
    assign J    = ~J_n;                                           // H9
endmodule

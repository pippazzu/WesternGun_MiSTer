// Taito Western Gun (G-92), main PCB
// Sheet WNR00003 "Score Displays", lower left "Gunman Generation": row select,
// body PROM N6, diode matrix, gun matrix, walking counters, facing, output
// gates. One circuit draws both gunmen; inside the left gunman's window every
// 74157 here selects the left player's signals, elsewhere the right player's.
// Trace: docs/trace/WNR00003_GUNMAN_TRACE.md
// Logic notes: docs/GUNMAN_LOGIC.md
//
// The pixel path is combinational on the position counters. The walking
// counters (J5, J6) are registers, the J4 555 a counter of ce_osc ticks.
// The N6 P-ROM is outside the module (address out, data in).
//
// Names follow the sheet; a trailing _n is an overbar. ROW_k is O5 output k
// (active low), COLn the diode matrix columns, as in the trace.

`timescale 1ns/1ps

module wnr00003_gunman #(
    // J4 555: 4.7 kOhm from Vcc to pin 7, 15 kOhm from pin 7 to pins 6 and 2,
    // timing capacitor WALK_CAP_NF. Trace U5: the schematic draws 47 uF, the
    // assembly drawing lists 4.7 uF for C2 beside the 555. One walking frame
    // lasts 0.693 x (4.7 k + 2 x 15 k) x C: 1.13 s with 47 uF, 0.113 s with 4.7 uF.
    // 4.7 uF: the real cabinet's steps are about 0.13 s apart (TV Game Museum
    // vol. 1); 47 uF stays the tested alternative.
    parameter integer WALK_CAP_NF      = 4_700,
    // The 555 times in ce_osc ticks at 14.314 MHz: high 0.693 x 19.7 k x C,
    // low 0.693 x 15 k x C, first high after the reset is released
    // ln3 x 19.7 k x C (the capacitor starts discharged). A testbench may
    // override them to shorten the run.
    parameter integer WALK_HIGH_TICKS  = 0.693 * 19_700.0 * WALK_CAP_NF * 1.0e-9 * 14.314e6,
    parameter integer WALK_LOW_TICKS   = 0.693 * 15_000.0 * WALK_CAP_NF * 1.0e-9 * 14.314e6,
    parameter integer WALK_FIRST_TICKS = 1.0986 * 19_700.0 * WALK_CAP_NF * 1.0e-9 * 14.314e6,
    // Trace U3: O1 pins 2 and 13 on /E(L), /E(R) as read (0), or on E(L), E(R) (1).
    // As read, standing gunmen face backwards after /RST and after every push
    // (checked in the renders); the gun is drawn by the diode matrix,
    // so only the facing can turn it. 1 is the default.
    parameter         FACE_FROM_E      = 1
) (
    input  wire       clk,
    input  wire       ce_osc,

    // position counters and flags (WNR00002, wnr00002_position)
    input  wire [3:0] HPOS_L,         // 2H(L), 4H(L), 8H(L), 16H(L)
    input  wire [3:0] VPOS_L,         // 1V(L) .. 8V(L)
    input  wire       H_WINDOW_L, V_WINDOW_L,
    input  wire       E_L, E_L_n, F_L, G_L,
    input  wire [3:0] HPOS_R,
    input  wire [3:0] VPOS_R,
    input  wire       H_WINDOW_R, V_WINDOW_R,
    input  wire       E_R, E_R_n, F_R, G_R,

    // hit logic and gun state
    input  wire       HITL7, HITR7,
    input  wire       FLASH_L, FLASH_R,
    input  wire       GUN_A, GUN_B, GUN_C, GUN_D,   // WNR00004 gun-state lines A-D

    // playfield and timing
    input  wire       G_ON,
    input  wire       SCORE_CACTUS_n,  // /SCORE & CACTUS
    input  wire       COMP_SYNC_R_n,   // /COMP SYNC (R)

    // N6 P-ROM (blue)
    output wire [4:0] N6_A,
    input  wire [7:0] N6_D,

    output wire       COMP_WINDOW_L, COMP_WINDOW_L_n, COMP_WINDOW_R_n,
    output wire       G_MAN_BODY, G_MAN_FOOT,
    output wire       G_MAN_L, G_MAN_R, G_MAN_C, G_MAN_C_n,
    output wire       G_MAN_L_OUT, G_MAN_R_OUT,
    output wire       FOOTSTEPS_L, FOOTSTEPS_R,      // connectors 7 and 8
    output wire [15:0] ROW_n,                        // O5 outputs; N(p) = pin p
    output wire       GUN_TIP1, GUN_TIP2, GUN_TIP3,  // G(1), G(2), G(3)
    output wire       GUN_n,                         // /GUN: column A1, the gun tip (to the bullets)
    output wire [1:0] FRAME_L, FRAME_R,              // walking frame 0-2
    output wire [3:0] HC                             // 2HC, 4HC, 8HC, 16HC
);

    // ---- section 7: windows (K3) -------------------------------------------------
    assign COMP_WINDOW_L_n = ~(H_WINDOW_L & V_WINDOW_L);
    assign COMP_WINDOW_L   = ~COMP_WINDOW_L_n;
    assign COMP_WINDOW_R_n = ~(H_WINDOW_R & V_WINDOW_R);
    wire   SCORE_CACTUS    = ~SCORE_CACTUS_n;

    // ---- section 5: walking clock J4 (555, reset by G-ON) and counters ----------
    localparam [1:0] T_FIRST = 2'd0, T_HIGH = 2'd1, T_LOW = 2'd2;
    // counter wide enough for the longest of the three times
    localparam integer W_MAX = WALK_FIRST_TICKS > WALK_HIGH_TICKS ?
        (WALK_FIRST_TICKS > WALK_LOW_TICKS ? WALK_FIRST_TICKS : WALK_LOW_TICKS) :
        (WALK_HIGH_TICKS > WALK_LOW_TICKS ? WALK_HIGH_TICKS : WALK_LOW_TICKS);
    localparam integer W_BITS = $clog2(W_MAX + 1);
    reg [1:0]  walk_phase = T_FIRST;
    reg [W_BITS-1:0] walk_count = 0;
    wire [W_BITS-1:0] walk_len = walk_phase == T_FIRST ? WALK_FIRST_TICKS - 1 :
                           walk_phase == T_HIGH  ? WALK_HIGH_TICKS - 1 : WALK_LOW_TICKS - 1;
    wire walk_end = ce_osc & (walk_count == walk_len);
    always @(posedge clk)
        if (!G_ON) begin
            walk_phase <= T_FIRST;
            walk_count <= 0;
        end else if (ce_osc) begin
            if (walk_end) begin
                walk_count <= 0;
                walk_phase <= walk_phase == T_LOW ? T_HIGH : T_LOW;
            end else
                walk_count <= walk_count + 1'b1;
        end
    wire J4_OUT   = G_ON & (walk_phase != T_LOW);
    wire WALK_CLK = ~J4_OUT;                                      // L4 pin 6
    // J5 / J6 FF1 count on WALK_CLK falling: the 555 output rising
    wire walk_step = G_ON & walk_end & (walk_phase == T_LOW);

    // J5 (left) and J6 (right): 0 -> 1 -> 2, cleared on reaching 3 (L5 gates)
    // and held at 0 while F.G is high.
    reg [1:0] walk_l = 2'd0, walk_r = 2'd0;
    wire CLR_L = ~(F_L & G_L);         // settled: the count-3 clear lasts only ns
    wire CLR_R = ~(F_R & G_R);
    always @(posedge clk) begin
        if (!CLR_L)         walk_l <= 2'd0;
        else if (walk_step) walk_l <= walk_l == 2'd2 ? 2'd0 : walk_l + 2'd1;
        if (!CLR_R)         walk_r <= 2'd0;
        else if (walk_step) walk_r <= walk_r == 2'd2 ? 2'd0 : walk_r + 2'd1;
    end
    assign FRAME_L = walk_l;
    assign FRAME_R = walk_r;

    assign FOOTSTEPS_L = ~(CLR_L & WALK_CLK);                     // I3 gate 2 (NAND)
    assign FOOTSTEPS_R =  (CLR_R & WALK_CLK);                     // L1 gate 2 (AND)

    // ---- 74157s O6, K6, M6: S = /COMP WINDOW(L) selects left (0) or right (1)
    wire sel_r = COMP_WINDOW_L_n;
    wire [3:0] GV   = sel_r ? VPOS_R : VPOS_L;                    // O6
    wire [3:0] GH   = sel_r ? HPOS_R : HPOS_L;                    // M6
    wire [1:0] walk = sel_r ? walk_r : walk_l;                    // K6 1-3
    wire FRAME0 = walk == 2'd0, FRAME1 = walk == 2'd1, FRAME2 = walk == 2'd2;
    wire GM_HIT = sel_r ? HITR7 : HITL7;                          // K6 4

    // ---- section 6: facing (O1) and the H XOR (M2) -------------------------------
    wire FACE_L = FACE_FROM_E ? E_L : E_L_n;
    wire FACE_R = FACE_FROM_E ? E_R : E_R_n;
    wire FACE   = COMP_WINDOW_L ? FACE_L : FACE_R;
    assign HC = GH ^ {4{FACE}};
    wire HC2 = HC[0], HC4 = HC[1], HC8 = HC[2], HC16 = HC[3];

    // ---- section 1: row select (O5 74154, disabled by a hit) and body (N6, N7)
    assign ROW_n = GM_HIT ? 16'hFFFF : ~(16'b1 << GV);
    assign N6_A  = {GM_HIT, GV};
    // N7 D7..D0 = N6 B0..B7, select 4HC 8HC 16HC
    assign G_MAN_BODY = N6_D[3'd7 - {HC16, HC8, HC4}];

    // ---- section 2: main diode matrix ---------------------------------------------
    // A column is pulled up (15 kOhm) and pulled low by a diode while its row
    // is low: a wired AND of the rows with a diode on it.
    wire HOLSTER_ROW = ROW_n[7]  | GUN_D;                         // M3 gate 3
    wire FOOT_A      = ROW_n[14] | ~FRAME1;                       // M4 gate 2
    wire FOOT_B      = ROW_n[15] |  FRAME1;                       // M5 gate 3
    wire FOOT_C      = ~FRAME0   | ROW_n[15];                     // M4 gate 4
    wire FOOT_D      = ROW_n[14] | ~FRAME2;                       // M5 gate 2

    wire COL1 = ROW_n[7] & ROW_n[8] & ROW_n[9] & ROW_n[10];
    wire COL2 = ROW_n[7] & ROW_n[9];
    wire COL3 = ROW_n[10];
    wire COL4 = HOLSTER_ROW & FOOT_A;
    wire COL5 = ROW_n[14] & FOOT_B;
    wire COL6 = ROW_n[12] & ROW_n[13] & ROW_n[14] & ROW_n[15];
    wire COL7 = FOOT_C;
    wire COL8 = ROW_n[11] & ROW_n[12] & ROW_n[13] & ROW_n[14];
    wire COL9 = FOOT_D;
    // COLB1, COLB2: no diodes, always high

    // ---- section 4: gun matrix -----------------------------------------------------
    wire GA4  = ROW_n[4]  | GUN_A;    // N2 pin 8   = G(1)
    wire GA5  = ROW_n[5]  | GUN_A;    // N2 pin 11
    wire GA6  = ROW_n[6]  | GUN_A;    // N2 pin 3
    wire GA7  = ROW_n[7]  | GUN_A;    // N2 pin 6
    wire GA8  = ROW_n[8]  | GUN_A;    // O2 pin 3
    wire GB6  = ROW_n[6]  | GUN_B;    // O2 pin 11  = G(2)
    wire GB7  = ROW_n[7]  | GUN_B;    // O2 pin 6
    wire GC7  = ROW_n[7]  | GUN_C;    // O2 pin 8
    wire GC8  = ROW_n[8]  | GUN_C;    // N3 pin 8
    wire GC9  = ROW_n[9]  | GUN_C;    // N3 pin 11
    wire GC10 = ROW_n[10] | GUN_C;    // N3 pin 3
    wire GC11 = ROW_n[11] | GUN_C;    // N3 pin 6   = G(3)
    assign GUN_TIP1 = GA4;
    assign GUN_TIP2 = GB6;
    assign GUN_TIP3 = GC11;

    wire GUN_A7 = GA7 & GA8 & GB7 & GC7 & GC8;
    wire GUN_B2 = GA7 & GB7 & GC8;
    wire GUN_A4 = GA6 & GB7 & GC9;
    wire GUN_A3 = GA5 & GB6 & GB7 & GC10;
    wire GUN_A1 = GA4 & GB6 & GC11;
    assign GUN_n  = GUN_A1;

    // ---- section 3: column gates and M1 (74150, select 2HC 4HC 8HC 16HC) ------
    wire N1_6 = COL7 & (COL8 | ~FRAME2);
    wire [15:0] M1_E = {
        1'b1,                              // E15: not drawn, open (trace U1)
        GUN_A1,                            // E14
        GUN_A3,                            // E13
        COL9 & GUN_A4,                     // E12
        N1_6 & GUN_B2,                     // E11
        N1_6 & GUN_A7,                     // E10
        COL6 | FRAME2, COL6 | FRAME2,      // E9, E8
        1'b1, 1'b1,                        // E7, E6: COLB2, COLB1
        COL5, COL5,                        // E5, E4
        COL4,                              // E3
        (GUN_D | COL3) & COL4,             // E2
        GUN_D | COL2,                      // E1
        GUN_D | COL1                       // E0
    };
    assign G_MAN_FOOT = ~M1_E[HC];         // W: drawn where the input is low

    // ---- section 7: output gates ------------------------------------------------------
    wire GMAN_PIX_n = ~(G_MAN_FOOT | G_MAN_BODY);                             // K4
    assign G_MAN_L  = ~(GMAN_PIX_n | COMP_WINDOW_L_n | SCORE_CACTUS | FLASH_L); // L3
    assign G_MAN_R  = ~(GMAN_PIX_n | COMP_WINDOW_R_n | SCORE_CACTUS | FLASH_R);
    assign G_MAN_C_n = ~(G_MAN_L | G_MAN_R);                                  // K4
    assign G_MAN_C   = ~G_MAN_C_n;                                            // L4
    assign G_MAN_L_OUT = (HITL7 ^ G_MAN_L) & COMP_SYNC_R_n;                   // L2, L1
    assign G_MAN_R_OUT = (G_MAN_R ^ HITR7) & COMP_SYNC_R_n;

endmodule

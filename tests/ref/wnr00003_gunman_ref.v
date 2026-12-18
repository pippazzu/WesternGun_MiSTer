// Pin-wired reference: WNR00003 gunman generation, IC by IC, pin by pin.
// Trace: docs/trace/WNR00003_GUNMAN_TRACE.md (sections 1-7).
//
// Built from the trace's net tables only, independently of
// rtl/wnr00003_gunman.v, for the comparison testbench.
//
// The diode matrices are tri1 columns (the R-block 15 kOhm pull-ups) with one
// `diode` per diode on the sheet. J4 (555) is the behavioural stand-in from
// tests/ref/ttl.v. The 0.001 uF capacitors on G-MAN(L) and G-MAN(R) (L3 pins 6
// and 8) are a filter that swallows pulses shorter than CAP_FILTER_NS: without
// them the different gate depths of the window and pixel paths make G-MAN pulse
// for a few ns when a window opens, and an edge latch on WNR00002 catches it.
// Gate 2 of L4 is in the position reference.

`timescale 1ns/1ps

module wnr00003_gunman_ref #(
    // J4: R6 4.7 kOhm (Vcc to pin 7), R7 15 kOhm (pin 7 to pins 6, 2), C2.
    // Trace U5: C2 is 47 uF on the schematic, 4.7 uF on the assembly drawing.
    parameter integer WALK_CAP_NF      = 4_700,
    parameter integer WALK_HIGH_TICKS  = 0.693 * (4_700.0 + 15_000.0) * WALK_CAP_NF * 1.0e-9 * 14.314e6,
    parameter integer WALK_LOW_TICKS   = 0.693 * 15_000.0 * WALK_CAP_NF * 1.0e-9 * 14.314e6,
    parameter integer WALK_FIRST_TICKS = 1.0986 * (4_700.0 + 15_000.0) * WALK_CAP_NF * 1.0e-9 * 14.314e6,
    parameter         FACE_FROM_E      = 1,          // trace U3: O1 pins 2, 13 on E, not /E
    parameter         N6_FILE = "gunman_n6.hex",
    parameter real    CAP_FILTER_NS = 5.0
) (
    input  wire       TB,             // crystal time base for J4
    input  wire [3:0] HPOS_L, VPOS_L, HPOS_R, VPOS_R,
    input  wire       H_WINDOW_L, V_WINDOW_L, E_L, E_L_n, F_L, G_L,
    input  wire       H_WINDOW_R, V_WINDOW_R, E_R, E_R_n, F_R, G_R,
    input  wire       HITL7, HITR7, FLASH_L, FLASH_R,
    input  wire       GUN_A, GUN_B, GUN_C, GUN_D,
    input  wire       G_ON, SCORE_CACTUS_n, COMP_SYNC_R_n,

    output wire       COMP_WINDOW_L, COMP_WINDOW_L_n, COMP_WINDOW_R_n,
    output wire       G_MAN_BODY, G_MAN_FOOT,
    output wire       G_MAN_L, G_MAN_R, G_MAN_C, G_MAN_C_n,
    output wire       G_MAN_L_OUT, G_MAN_R_OUT,
    output wire       FOOTSTEPS_L, FOOTSTEPS_R,
    output wire [15:0] ROW_n,
    output wire       GUN_TIP1, GUN_TIP2, GUN_TIP3,
    output wire       GUN_n,          // column A1, also leaves to the right
    output wire [3:0] HC
);
    wire P = 1'b1, GND = 1'b0, OPEN = 1'b1;

    // ---- section 7: windows -----------------------------------------------------------
    wire SCORE_CACTUS;
    ttl_7400 K3 (
        .p4(H_WINDOW_L), .p5(V_WINDOW_L), .p6(COMP_WINDOW_L_n),
        .p9(COMP_WINDOW_L_n), .p10(COMP_WINDOW_L_n), .p8(COMP_WINDOW_L),
        .p12(H_WINDOW_R), .p13(V_WINDOW_R), .p11(COMP_WINDOW_R_n),
        .p1(SCORE_CACTUS_n), .p2(SCORE_CACTUS_n), .p3(SCORE_CACTUS)
    );

    // ---- section 5: walking clock and counters ----------------------------------
    wire J4_OUT, WALK_CLK, FRAME0, FRAME1, FRAME2, FRAME0_n, FRAME1_n, FRAME2_n, GM_HIT;
    wire J5_Q1, J5_Q1n, J5_Q2, J5_Q2n, J6_Q1, J6_Q1n, J6_Q2, J6_Q2n;
    wire CLR_L, CLR_R, L5_3, L5_11, L5_6, L5_8;
    wire LF0, LF1, LF2, RF0, RF1, RF2;
    wire GMAN_PIX_n;

    timer_555 #(.FIRST(WALK_FIRST_TICKS), .HIGH(WALK_HIGH_TICKS), .LOW(WALK_LOW_TICKS))
        J4 (.p4(G_ON), .TB(TB), .p3(J4_OUT));

    ttl_7404 L4 (    // gate 2 (F(R)) is in the position reference
        .p5(J4_OUT), .p6(WALK_CLK),
        .p13(FRAME0), .p12(FRAME0_n),
        .p11(FRAME1), .p10(FRAME1_n),
        .p9(FRAME2), .p8(FRAME2_n),
        .p1(G_MAN_C_n), .p2(G_MAN_C),
        .p3(GND), .p4()
    );

    ttl_74107 J5 (
        .p1(P), .p4(P), .p12(WALK_CLK), .p13(CLR_L), .p3(J5_Q1), .p2(J5_Q1n),
        .p8(P), .p11(P), .p9(J5_Q1), .p10(CLR_L), .p5(J5_Q2), .p6(J5_Q2n)
    );
    ttl_74107 J6 (
        .p1(P), .p4(P), .p12(WALK_CLK), .p13(CLR_R), .p3(J6_Q1), .p2(J6_Q1n),
        .p8(P), .p11(P), .p9(J6_Q1), .p10(CLR_R), .p5(J6_Q2), .p6(J6_Q2n)
    );
    ttl_7400 L5 (
        .p1(J5_Q1), .p2(J5_Q2), .p3(L5_3),
        .p12(F_L), .p13(G_L), .p11(L5_11),
        .p4(J6_Q1), .p5(J6_Q2), .p6(L5_6),
        .p9(F_R), .p10(G_R), .p8(L5_8)
    );
    ttl_7408 K5 (
        .p4(J5_Q1n), .p5(J5_Q2n), .p6(LF0),
        .p1(J5_Q1), .p2(J5_Q2n), .p3(LF1),
        .p12(J5_Q1n), .p13(J5_Q2), .p11(LF2),
        .p10(L5_3), .p9(L5_11), .p8(CLR_L)
    );
    ttl_7408 L6 (
        .p1(J6_Q1n), .p2(J6_Q2n), .p3(RF0),
        .p4(J6_Q1), .p5(J6_Q2n), .p6(RF1),
        .p9(J6_Q1n), .p10(J6_Q2), .p8(RF2),
        .p12(L5_6), .p13(L5_8), .p11(CLR_R)
    );
    ttl_7400 I3 (    // gate 2 only; gates 3, 4 are in the timing reference, gate 1 free
        .p5(CLR_L), .p4(WALK_CLK), .p6(FOOTSTEPS_L),
        .p1(GND), .p2(GND), .p3(), .p9(GND), .p10(GND), .p8(), .p12(GND), .p13(GND), .p11()
    );

    // ---- 74157s: S = /COMP WINDOW(L) ------------------------------------------------
    wire GV1, GV2, GV4, GV8, GH2, GH4, GH8, GH16;
    ttl_74157 O6 (
        .p1(COMP_WINDOW_L_n), .p15(GND),
        .p2(VPOS_L[0]), .p3(VPOS_R[0]), .p4(GV1),
        .p5(VPOS_L[1]), .p6(VPOS_R[1]), .p7(GV2),
        .p11(VPOS_L[2]), .p10(VPOS_R[2]), .p9(GV4),
        .p14(VPOS_L[3]), .p13(VPOS_R[3]), .p12(GV8)
    );
    ttl_74157 K6 (
        .p1(COMP_WINDOW_L_n), .p15(GND),
        .p2(LF0), .p3(RF0), .p4(FRAME0),
        .p5(LF1), .p6(RF1), .p7(FRAME1),
        .p11(LF2), .p10(RF2), .p9(FRAME2),
        .p14(HITL7), .p13(HITR7), .p12(GM_HIT)
    );
    ttl_74157 M6 (
        .p1(COMP_WINDOW_L_n), .p15(GND),
        .p2(HPOS_L[0]), .p3(HPOS_R[0]), .p4(GH2),
        .p5(HPOS_L[1]), .p6(HPOS_R[1]), .p7(GH4),
        .p11(HPOS_L[2]), .p10(HPOS_R[2]), .p9(GH8),
        .p14(HPOS_L[3]), .p13(HPOS_R[3]), .p12(GH16)
    );

    // ---- section 6: facing and the H XOR ------------------------------------------
    wire O1_3, O1_11, FACE;
    wire O1_2  = FACE_FROM_E ? E_L : E_L_n;
    wire O1_13 = FACE_FROM_E ? E_R : E_R_n;
    ttl_7400 O1 (
        .p1(COMP_WINDOW_L), .p2(O1_2), .p3(O1_3),
        .p12(COMP_WINDOW_L_n), .p13(O1_13), .p11(O1_11),
        .p5(O1_3), .p4(O1_11), .p6(FACE),
        .p9(GND), .p10(GND), .p8()
    );
    ttl_7486 M2 (
        .p4(GH2), .p5(FACE), .p6(HC[0]),
        .p9(GH4), .p10(FACE), .p8(HC[1]),
        .p12(GH8), .p13(FACE), .p11(HC[2]),
        .p1(GH16), .p2(FACE), .p3(HC[3])
    );

    // ---- section 1: row select and body --------------------------------------------
    wire [7:0] N6_B;
    ttl_74154 O5 (
        .p23(GV1), .p22(GV2), .p21(GV4), .p20(GV8), .p18(GM_HIT), .p19(GM_HIT),
        .p1(ROW_n[0]), .p2(ROW_n[1]), .p3(ROW_n[2]), .p4(ROW_n[3]), .p5(ROW_n[4]),
        .p6(ROW_n[5]), .p7(ROW_n[6]), .p8(ROW_n[7]), .p9(ROW_n[8]), .p10(ROW_n[9]),
        .p11(ROW_n[10]), .p13(ROW_n[11]), .p14(ROW_n[12]), .p15(ROW_n[13]),
        .p16(ROW_n[14]), .p17(ROW_n[15])
    );
    prom_82s123 #(.FILE(N6_FILE)) N6 (
        .p10(GV1), .p11(GV2), .p12(GV4), .p13(GV8), .p14(GM_HIT), .p15(GND),
        .p1(N6_B[0]), .p2(N6_B[1]), .p3(N6_B[2]), .p4(N6_B[3]),
        .p5(N6_B[4]), .p6(N6_B[5]), .p7(N6_B[6]), .p9(N6_B[7])
    );
    ttl_74151 N7 (
        .p12(N6_B[0]), .p13(N6_B[1]), .p14(N6_B[2]), .p15(N6_B[3]),
        .p1(N6_B[4]), .p2(N6_B[5]), .p3(N6_B[6]), .p4(N6_B[7]),
        .p11(HC[1]), .p10(HC[2]), .p9(HC[3]), .p7(GND),
        .p5(G_MAN_BODY), .p6()
    );

    // ---- section 2: main diode matrix ----------------------------------------------
    tri1 COL1, COL2, COL3, COL4, COL5, COL6, COL7, COL8, COL9, COLB1, COLB2;
    wire HOLSTER_ROW, FOOT_A, FOOT_B, FOOT_C, FOOT_D, M3_6, M4_3, M4_8, M5_3, M5_11;

    diode D7a  (.anode(COL1), .cathode(ROW_n[7]));
    diode D7b  (.anode(COL2), .cathode(ROW_n[7]));
    diode D8a  (.anode(COL1), .cathode(ROW_n[8]));
    diode D9a  (.anode(COL1), .cathode(ROW_n[9]));
    diode D9b  (.anode(COL2), .cathode(ROW_n[9]));
    diode D10a (.anode(COL1), .cathode(ROW_n[10]));
    diode D10b (.anode(COL3), .cathode(ROW_n[10]));
    diode D11a (.anode(COL8), .cathode(ROW_n[11]));
    diode D12a (.anode(COL6), .cathode(ROW_n[12]));
    diode D12b (.anode(COL8), .cathode(ROW_n[12]));
    diode D13a (.anode(COL6), .cathode(ROW_n[13]));
    diode D13b (.anode(COL8), .cathode(ROW_n[13]));
    diode D14a (.anode(COL5), .cathode(ROW_n[14]));
    diode D14b (.anode(COL6), .cathode(ROW_n[14]));
    diode D14c (.anode(COL8), .cathode(ROW_n[14]));
    diode D15a (.anode(COL6), .cathode(ROW_n[15]));
    diode DHOL (.anode(COL4), .cathode(HOLSTER_ROW));
    diode DFA  (.anode(COL4), .cathode(FOOT_A));
    diode DFB  (.anode(COL5), .cathode(FOOT_B));
    diode DFC  (.anode(COL7), .cathode(FOOT_C));
    diode DFD  (.anode(COL9), .cathode(FOOT_D));

    ttl_7432 M3 (
        .p9(ROW_n[7]), .p10(GUN_D), .p8(HOLSTER_ROW),
        .p5(GUN_D), .p4(COL3), .p6(M3_6),
        .p1(GND), .p2(GND), .p3(), .p12(GND), .p13(GND), .p11()
    );
    ttl_7432 M4 (
        .p5(ROW_n[14]), .p4(FRAME1_n), .p6(FOOT_A),
        .p13(FRAME0_n), .p12(ROW_n[15]), .p11(FOOT_C),
        .p1(GUN_D), .p2(COL1), .p3(M4_3),
        .p10(COL6), .p9(FRAME2), .p8(M4_8)
    );
    ttl_7432 M5 (
        .p10(ROW_n[15]), .p9(FRAME1), .p8(FOOT_B),
        .p5(ROW_n[14]), .p4(FRAME2_n), .p6(FOOT_D),
        .p1(GUN_D), .p2(COL2), .p3(M5_3),
        .p13(COL8), .p12(FRAME2_n), .p11(M5_11)
    );

    // ---- section 4: gun matrix ------------------------------------------------------------
    tri1 GUN_A7, GUN_B2, GUN_A4, GUN_A3, GUN_A1;
    assign GUN_n = GUN_A1;
    wire N2_6, N2_11, N2_3, O2_3, O2_6, O2_8, N3_8, N3_11, N3_3;

    ttl_7432 N2 (
        .p9(ROW_n[4]), .p10(GUN_A), .p8(GUN_TIP1),
        .p12(ROW_n[5]), .p13(GUN_A), .p11(N2_11),
        .p1(ROW_n[6]), .p2(GUN_A), .p3(N2_3),
        .p4(ROW_n[7]), .p5(GUN_A), .p6(N2_6)
    );
    ttl_7432 O2 (
        .p1(ROW_n[8]), .p2(GUN_A), .p3(O2_3),
        .p13(ROW_n[6]), .p12(GUN_B), .p11(GUN_TIP2),
        .p5(ROW_n[7]), .p4(GUN_B), .p6(O2_6),
        .p10(ROW_n[7]), .p9(GUN_C), .p8(O2_8)
    );
    ttl_7432 N3 (
        .p9(ROW_n[8]), .p10(GUN_C), .p8(N3_8),
        .p12(ROW_n[9]), .p13(GUN_C), .p11(N3_11),
        .p1(ROW_n[10]), .p2(GUN_C), .p3(N3_3),
        .p4(ROW_n[11]), .p5(GUN_C), .p6(GUN_TIP3)
    );
    diode GD1  (.anode(GUN_A1), .cathode(GUN_TIP1));
    diode GD2  (.anode(GUN_A3), .cathode(N2_11));
    diode GD3  (.anode(GUN_A4), .cathode(N2_3));
    diode GD4  (.anode(GUN_A7), .cathode(N2_6));
    diode GD5  (.anode(GUN_B2), .cathode(N2_6));
    diode GD6  (.anode(GUN_A7), .cathode(O2_3));
    diode GD7  (.anode(GUN_A3), .cathode(GUN_TIP2));
    diode GD8  (.anode(GUN_A1), .cathode(GUN_TIP2));
    diode GD9  (.anode(GUN_A7), .cathode(O2_6));
    diode GD10 (.anode(GUN_B2), .cathode(O2_6));
    diode GD11 (.anode(GUN_A4), .cathode(O2_6));
    diode GD12 (.anode(GUN_A3), .cathode(O2_6));
    diode GD13 (.anode(GUN_A7), .cathode(O2_8));
    diode GD14 (.anode(GUN_A7), .cathode(N3_8));
    diode GD15 (.anode(GUN_B2), .cathode(N3_8));
    diode GD16 (.anode(GUN_A4), .cathode(N3_11));
    diode GD17 (.anode(GUN_A3), .cathode(N3_3));
    diode GD18 (.anode(GUN_A1), .cathode(GUN_TIP3));

    // ---- section 3: column gates and M1 --------------------------------------------
    wire L1_3, N1_6, N1_8, N1_3, N1_11, L_HITX, R_HITX;

    ttl_7408 L1 (
        .p1(M3_6), .p2(COL4), .p3(L1_3),
        .p5(WALK_CLK), .p4(CLR_R), .p6(FOOTSTEPS_R),
        .p13(L_HITX), .p12(COMP_SYNC_R_n), .p11(G_MAN_L_OUT),
        .p9(R_HITX), .p10(COMP_SYNC_R_n), .p8(G_MAN_R_OUT)
    );

    ttl_7408 N1 (
        .p5(COL7), .p4(M5_11), .p6(N1_6),
        .p9(N1_6), .p10(GUN_A7), .p8(N1_8),
        .p2(N1_6), .p1(GUN_B2), .p3(N1_3),
        .p12(COL9), .p13(GUN_A4), .p11(N1_11)
    );

    ttl_74150 M1 (
        .p8(M4_3), .p7(M5_3), .p6(L1_3), .p5(COL4), .p4(COL5), .p3(COL5),
        .p2(COLB1), .p1(COLB2),
        .p23(M4_8), .p22(M4_8), .p21(N1_8), .p20(N1_3), .p19(N1_11),
        .p18(GUN_A3), .p17(GUN_A1), .p16(OPEN),          // E15 not drawn (trace U1)
        .p15(HC[0]), .p14(HC[1]), .p13(HC[2]), .p11(HC[3]), .p9(GND),
        .p10(G_MAN_FOOT)
    );

    // ---- section 7: output gates ---------------------------------------------------
    ttl_7402 K4 (    // gates 4 and 1; gate 3 (F(L)) is in the position reference
        .p12(G_MAN_FOOT), .p11(G_MAN_BODY), .p13(GMAN_PIX_n),
        .p3(G_MAN_L), .p2(G_MAN_R), .p1(G_MAN_C_n),
        .p5(GND), .p6(GND), .p4(), .p8(GND), .p9(GND), .p10()
    );
    wire L3_6, L3_8;
    ttl_7425 L3 (
        .p4(GMAN_PIX_n), .p5(COMP_WINDOW_L_n), .p2(SCORE_CACTUS), .p1(FLASH_L), .p3(OPEN),
        .p6(L3_6),
        .p10(GMAN_PIX_n), .p12(COMP_WINDOW_R_n), .p9(FLASH_R), .p13(SCORE_CACTUS), .p11(OPEN),
        .p8(L3_8)
    );
    // 0.001 uF to ground on each output (inertial delay: short pulses vanish)
    assign #(CAP_FILTER_NS) G_MAN_L = L3_6;
    assign #(CAP_FILTER_NS) G_MAN_R = L3_8;
    ttl_7486 L2 (    // gates 3 and 4; gate 2 is in the position reference
        .p10(HITL7), .p9(G_MAN_L), .p8(L_HITX),
        .p12(G_MAN_R), .p13(HITR7), .p11(R_HITX),
        .p1(GND), .p2(GND), .p3(), .p4(GND), .p5(GND), .p6()
    );

endmodule

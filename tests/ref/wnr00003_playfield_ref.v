// Pin-wired reference: WNR00003 playfield, IC by IC, pin by pin.
// Trace: docs/trace/WNR00003_PLAYFIELD_TRACE.md (sections 1-7).
//
// Built from the trace's net tables only, independently of
// rtl/wnr00003_playfield.v, for the comparison testbench.
//
// Behavioural stand-ins, not pin-level circuits:
//   - A7 74121 and E12 555: RC times given in crystal ticks (tests/ref/ttl.v).
//   - The G-ON latch (2SB77H, 2SC458, two 1S2075 diodes): a set/reset latch.
//   - The 0.001 uF and 100 pF capacitors on the window and video lines are left
//     out; they only slow edges.
// Open TTL inputs are tied high, as they read on the board.
//
// The cactus latches A6 take their set inputs (the A5 / B6 hit gates) through
// a filter that ignores pulses shorter than LATCH_MIN_PULSE_NS, the minimum
// pulse a 74279 needs, as the edge latches in wnr00002_position_ref.v. With
// TPD = 1 ns the cactus decode glitches for a nanosecond at a window edge
// (H 288, line 33), and a bullet pixel that starts where a cactus pixel ends
// overlaps it for a few gate delays; neither removes a cactus here. A model
// assumption, not a schematic value: see docs/BULLETS_LOGIC.md.

`timescale 1ns/1ps

module wnr00003_playfield_ref #(
    parameter CACTUS_SOUND_A_INVERTED = 1,   // trace U1, as in the module
    parameter integer A7_TICKS = 218_278,
    parameter integer TIME_HIGH_TICKS = 18_029_056,
    parameter integer TIME_LOW_TICKS = 10_598_944,
    parameter integer TIME_FIRST_HIGH_TICKS = 28_575_388,
    parameter C3_FILE = "rocks_c3.hex",
    parameter D4_FILE = "rocks_d4.hex",
    parameter C7_FILE = "cactus_c7.hex",
    parameter real LATCH_MIN_PULSE_NS = 10.0
) (
    input  wire       TB,             // crystal time base for the RC stand-ins
    input  wire [8:0] H,
    input  wire [8:0] V,
    input  wire       H8_n,           // /8H, E2 pin 10 on WNR00002
    input  wire       V8_n,           // /8V, H5 pin 6 on WNR00002
    input  wire       COMP_SYNC_R_n,
    input  wire       HIT3, HIT5, HITL1, HITR1,
    input  wire       BULLET_L_n, BULLET_R_n, RST_n, G_MAN_C_n, G_ON_PULSE_n,

    output wire       CACTUS, CACTUS_n, ROCKS, SCORE, SCORE_CACTUS_n,
    output wire       SCORE_CACTUS_OUT_n, ROCKS_OUT, ROCK_HIT_n, CACTUS_SOUND,
    output wire       G_ON, G_ON_n, G_ON_PULSE, TIME_UP_n,
    output wire [3:0] HIT_COUNT,
    output wire [7:0] TIME_BCD, SCORE_L_BCD, SCORE_R_BCD
);
    wire P = 1'b1;     // pulled-up logic high
    wire OPEN = 1'b1;  // input not drawn: an open TTL input reads high
    wire GND = 1'b0;

    // ---- section 1: H and V cell decoders --------------------------------------
    wire [15:0] Hc_n;  // H0 .. H15 (sheet labels, active low)
    wire [7:0]  Vc_n;  // V0 .. V7

    ttl_74154 A3 (
        .p23(H[5]), .p22(H[6]), .p21(H[7]), .p20(H[8]), .p18(GND), .p19(GND),
        .p1(Hc_n[0]), .p2(Hc_n[1]), .p3(Hc_n[2]), .p4(Hc_n[3]), .p5(Hc_n[4]),
        .p6(Hc_n[5]), .p7(Hc_n[6]), .p8(Hc_n[7]), .p9(Hc_n[8]), .p10(Hc_n[9]),
        .p11(Hc_n[10]), .p13(Hc_n[11]), .p14(Hc_n[12]), .p15(Hc_n[13]),
        .p16(Hc_n[14]), .p17(Hc_n[15])
    );

    ttl_7442 B3 (
        .p15(V[5]), .p14(V[6]), .p13(V[7]), .p12(GND),
        .p1(Vc_n[0]), .p2(Vc_n[1]), .p3(Vc_n[2]), .p4(Vc_n[3]), .p5(Vc_n[4]),
        .p6(Vc_n[5]), .p7(Vc_n[6]), .p9(Vc_n[7]), .p10(), .p11()
    );

    // ---- section 2: rocks --------------------------------------------------------
    wire HIT_CNT_A, HIT_CNT_B, HIT_CNT_C, HIT_CNT_D;
    wire [7:0] C3_B, D4_B;   // B0 .. B7
    wire ROCKS_WINDOW_n;

    ttl_7493 C4 (
        .p14(HIT3), .p1(HIT_CNT_A), .p2(GND), .p3(GND),
        .p12(HIT_CNT_A), .p9(HIT_CNT_B), .p8(HIT_CNT_C), .p11(HIT_CNT_D)
    );
    assign HIT_COUNT = {HIT_CNT_D, HIT_CNT_C, HIT_CNT_B, HIT_CNT_A};

    prom_82s123 #(.FILE(C3_FILE)) C3 (
        .p10(V[5]), .p11(V[6]), .p12(V[7]), .p13(HIT_CNT_A), .p14(HIT_CNT_B), .p15(GND),
        .p1(C3_B[0]), .p2(C3_B[1]), .p3(C3_B[2]), .p4(C3_B[3]),
        .p5(C3_B[4]), .p6(C3_B[5]), .p7(C3_B[6]), .p9(C3_B[7])
    );

    prom_82s123 #(.FILE(D4_FILE)) D4 (
        .p10(V[5]), .p11(V[6]), .p12(V[7]), .p13(HIT_CNT_A), .p14(HIT_CNT_B), .p15(GND),
        .p1(D4_B[0]), .p2(D4_B[1]), .p3(D4_B[2]), .p4(D4_B[3]),
        .p5(D4_B[4]), .p6(D4_B[5]), .p7(D4_B[6]), .p9(D4_B[7])
    );

    ttl_74150 D3 (
        // E0 (8) .. E7 (1) = C3 B7 .. B0
        .p8(C3_B[7]), .p7(C3_B[6]), .p6(C3_B[5]), .p5(C3_B[4]),
        .p4(C3_B[3]), .p3(C3_B[2]), .p2(C3_B[1]), .p1(C3_B[0]),
        // E8 (23) .. E15 (16) = D4 B7 .. B0
        .p23(D4_B[7]), .p22(D4_B[6]), .p21(D4_B[5]), .p20(D4_B[4]),
        .p19(D4_B[3]), .p18(D4_B[2]), .p17(D4_B[1]), .p16(D4_B[0]),
        .p15(H[5]), .p14(H[6]), .p13(H[7]), .p11(H[8]), .p9(GND),
        .p10(ROCKS_WINDOW_n)
    );

    // ---- section 4: cactus windows and removal latches --------------------------
    wire CAC1_H, CAC2_H, CAC3_H;
    wire CAC1_WIN, CAC2_WIN, CAC3_WIN, CAC4_WIN, CACTUS_WINDOW_n;
    wire CAC1_SHOT, CAC2_SHOT, CAC3_SHOT, CAC4_SHOT;
    wire CAC1_HIT, CAC2_HIT, CAC3_HIT, CAC4_HIT;
    wire #(LATCH_MIN_PULSE_NS) CAC1_HIT_P = CAC1_HIT, CAC2_HIT_P = CAC2_HIT,
                               CAC3_HIT_P = CAC3_HIT, CAC4_HIT_P = CAC4_HIT;  // see the header
    wire BULLET_ANY, ROCK_HIT;

    ttl_74157 A4 (
        .p1(HIT_CNT_C), .p15(GND),
        .p2(Hc_n[8]), .p3(Hc_n[10]), .p4(CAC1_H),
        .p5(Hc_n[5]), .p6(Hc_n[8]),  .p7(CAC2_H),
        .p11(Hc_n[7]), .p10(Hc_n[10]), .p9(CAC3_H),
        .p14(GND), .p13(GND), .p12()                  // section 4 not used
    );

    ttl_7427 B4 (
        .p13(CAC1_H), .p1(Vc_n[1]), .p2(CAC1_SHOT), .p12(CAC1_WIN),
        .p5(CAC2_H),  .p3(Vc_n[3]), .p4(CAC2_SHOT), .p6(CAC2_WIN),
        .p9(CAC3_H),  .p11(Vc_n[6]), .p10(CAC3_SHOT), .p8(CAC3_WIN)
    );

    ttl_7425 B5 (
        .p1(Vc_n[4]), .p2(Hc_n[9]), .p4(CAC4_SHOT), .p5(CAC4_SHOT), .p3(OPEN),
        .p6(CAC4_WIN),
        .p9(CAC4_WIN), .p10(CAC1_WIN), .p12(CAC2_WIN), .p13(CAC3_WIN), .p11(OPEN),
        .p8(CACTUS_WINDOW_n)
    );

    ttl_7410 B6 (
        .p9(BULLET_R_n), .p10(BULLET_L_n), .p11(BULLET_L_n), .p8(BULLET_ANY),
        .p3(CAC4_WIN), .p4(CACTUS), .p5(BULLET_ANY), .p6(CAC4_HIT),
        .p1(ROCK_HIT), .p2(ROCK_HIT), .p13(ROCK_HIT), .p12(ROCK_HIT_n)
    );

    ttl_7410 A5 (
        .p3(CAC1_WIN), .p4(CACTUS), .p5(BULLET_ANY), .p6(CAC1_HIT),
        .p9(CAC2_WIN), .p10(CACTUS), .p11(BULLET_ANY), .p8(CAC2_HIT),
        .p1(CAC3_WIN), .p13(BULLET_ANY), .p2(CACTUS), .p12(CAC3_HIT)
    );

    ttl_74279 A6 (
        .p2(CAC1_HIT_P), .p3(CAC1_HIT_P), .p1(RST_n), .p4(CAC1_SHOT),     // latch 1
        .p6(CAC4_HIT_P), .p5(RST_n), .p7(CAC4_SHOT),                      // latch 2
        .p11(CAC3_HIT_P), .p12(CAC3_HIT_P), .p10(RST_n), .p9(CAC3_SHOT),  // latch 3
        .p15(CAC2_HIT_P), .p14(RST_n), .p13(CAC2_SHOT)                    // latch 4
    );

    // ---- section 3: cactus and rock shapes, outputs ------------------------------
    wire [7:0] C7_B;
    wire MIR_4, MIR_8, MIR_16, DIGIT_ROWS, CACTUS_ROCKS_n;

    prom_82s123 #(.FILE(C7_FILE)) C7 (
        .p10(V[1]), .p11(V[2]), .p12(V[3]), .p13(V[4]), .p14(CACTUS_WINDOW_n), .p15(GND),
        .p1(C7_B[0]), .p2(C7_B[1]), .p3(C7_B[2]), .p4(C7_B[3]),
        .p5(C7_B[4]), .p6(C7_B[5]), .p7(C7_B[6]), .p9(C7_B[7])
    );

    ttl_7486 A9 (
        .p1(H[2]), .p2(H[8]), .p3(MIR_4),
        .p4(H[3]), .p5(H[8]), .p6(MIR_8),
        .p12(H[4]), .p13(H[8]), .p11(MIR_16),
        .p9(V[4]), .p10(V[3]), .p8(DIGIT_ROWS)
    );

    ttl_74151 C8 (
        .p4(C7_B[0]), .p3(C7_B[1]), .p2(C7_B[2]), .p1(C7_B[3]),
        .p15(C7_B[4]), .p14(C7_B[5]), .p13(C7_B[6]), .p12(C7_B[7]),
        .p11(MIR_4), .p10(MIR_8), .p9(MIR_16), .p7(GND),
        .p5(), .p6(CACTUS_ROCKS_n)
    );

    ttl_7402 B8 (
        .p5(CACTUS_WINDOW_n), .p6(CACTUS_ROCKS_n), .p4(CACTUS),
        .p8(ROCKS_WINDOW_n), .p9(CACTUS_ROCKS_n), .p10(ROCKS),
        .p2(SCORE), .p3(CACTUS), .p1(SCORE_CACTUS_n),
        .p11(GND), .p12(GND), .p13()                  // gate 4 not used
    );

    ttl_7400 E10 (
        .p4(CACTUS), .p5(CACTUS), .p6(CACTUS_n),
        .p1(GND), .p2(GND), .p3(), .p9(GND), .p10(GND), .p8(),
        .p12(GND), .p13(GND), .p11()
    );

    ttl_7408 D8 (
        .p1(SCORE_CACTUS_n), .p2(COMP_SYNC_R_n), .p3(SCORE_CACTUS_OUT_n),
        .p4(ROCKS), .p5(G_MAN_C_n), .p6(ROCKS_OUT),
        .p9(GND), .p10(GND), .p8(), .p12(GND), .p13(GND), .p11()
    );

    // ---- section 5: rock hit and cactus hit outputs ------------------------------
    wire B7_CLR, CAC_SND_GATE;

    ttl_7474 B7 (
        .p1(P), .p2(GND), .p3(GND), .p4(P), .p5(), .p6(),          // FF1 not used
        .p12(ROCKS), .p11(BULLET_ANY), .p10(P), .p13(B7_CLR),
        .p9(ROCK_HIT), .p8()
    );

    ttl_7427 A8 (
        .p13(HIT5), .p2(HIT5), .p1(G_ON_n), .p12(B7_CLR),
        .p3(CAC_SND_GATE), .p4(CAC_SND_GATE), .p5(V[5]), .p6(CACTUS_SOUND),
        .p9(GND), .p10(GND), .p11(GND), .p8()
    );

    wire A7_A = CACTUS_SOUND_A_INVERTED ? CACTUS_n : CACTUS;
    ttl_74121 #(.TICKS(A7_TICKS)) A7 (
        .p3(A7_A), .p4(A7_A), .p5(BULLET_ANY), .TB(TB),
        .p1(CAC_SND_GATE), .p6()
    );

    // ---- section 6: score counters ----------------------------------------------
    wire B10_QB, B10_QC, B10_QD, C10_QA, C10_QB, C10_QC, C10_QD;
    wire B13_QB, B13_QC, B13_QD, C13_QA, C13_QB, C13_QC, C13_QD;

    ttl_7490 B10 (
        .p1(HITR1), .p14(OPEN), .p2(G_ON_PULSE), .p3(G_ON_PULSE), .p6(GND), .p7(GND),
        .p12(), .p9(B10_QB), .p8(B10_QC), .p11(B10_QD)
    );
    ttl_7490 C10 (
        .p14(B10_QD), .p1(C10_QA), .p2(G_ON_PULSE), .p3(G_ON_PULSE), .p6(GND), .p7(GND),
        .p12(C10_QA), .p9(C10_QB), .p8(C10_QC), .p11(C10_QD)
    );
    ttl_7490 B13 (
        .p1(HITL1), .p14(OPEN), .p2(G_ON_PULSE), .p3(G_ON_PULSE), .p6(GND), .p7(GND),
        .p12(), .p9(B13_QB), .p8(B13_QC), .p11(B13_QD)
    );
    ttl_7490 C13 (
        .p14(B13_QD), .p1(C13_QA), .p2(G_ON_PULSE), .p3(G_ON_PULSE), .p6(GND), .p7(GND),
        .p12(C13_QA), .p9(C13_QB), .p8(C13_QC), .p11(C13_QD)
    );
    assign SCORE_L_BCD = {C10_QD, C10_QC, C10_QB, C10_QA, B10_QD, B10_QC, B10_QB, GND};
    assign SCORE_R_BCD = {C13_QD, C13_QC, C13_QB, C13_QA, B13_QD, B13_QC, B13_QB, GND};

    // ---- section 7: time storage and G-ON ------------------------------------------
    wire TICK_N, TICK, A12_BO, A11_ZERO, A12_ZERO;
    wire A11_QA, A11_QB, A11_QC, A11_QD, A12_QA, A12_QB, A12_QC, A12_QD;

    timer_555 #(.FIRST(TIME_FIRST_HIGH_TICKS), .HIGH(TIME_HIGH_TICKS), .LOW(TIME_LOW_TICKS))
        E12 (.p4(G_ON), .TB(TB), .p3(TICK_N));

    ttl_7404 E13 (
        .p1(TICK_N), .p2(TICK),
        .p3(G_ON_n), .p4(G_ON),
        .p9(G_ON_PULSE_n), .p8(G_ON_PULSE),
        .p5(GND), .p6(), .p11(GND), .p10(), .p13(GND), .p12()
    );

    ttl_74192 A12 (
        .p4(TICK), .p5(P), .p14(GND), .p11(G_ON_PULSE_n),
        .p15(GND), .p1(GND), .p10(GND), .p9(GND),           // load 0
        .p3(A12_QA), .p2(A12_QB), .p6(A12_QC), .p7(A12_QD),
        .p13(A12_BO), .p12()
    );

    ttl_74192 A11 (
        .p4(A12_BO), .p5(P), .p14(GND), .p11(G_ON_PULSE_n),
        .p15(P), .p1(GND), .p10(GND), .p9(P),               // load 9
        .p3(A11_QA), .p2(A11_QB), .p6(A11_QC), .p7(A11_QD),
        .p13(), .p12()
    );
    assign TIME_BCD = {A11_QD, A11_QC, A11_QB, A11_QA, A12_QD, A12_QC, A12_QB, A12_QA};

    ttl_7425 A13 (
        .p12(A11_QA), .p13(A11_QB), .p9(A11_QC), .p10(A11_QD), .p11(P), .p8(A11_ZERO),
        .p2(A12_QA), .p1(A12_QB), .p5(A12_QC), .p4(A12_QD), .p3(P), .p6(A12_ZERO)
    );

    // G-ON latch stand-in: /G-ON PULSE low pulls /G-ON low through the diode and
    // sets the transistor pair; /TIME UP low pulls its base node low and releases it.
    reg g_on_latch = 1'b0;
    wire settled;
    settle_tick st (.tick(settled));
    always @(G_ON_PULSE_n, TIME_UP_n, settled)
        if (!G_ON_PULSE_n) g_on_latch = 1'b1; else if (!TIME_UP_n) g_on_latch = 1'b0;
    assign #1 G_ON_n = ~g_on_latch;

    // ---- section 6: digit multiplexers, font and score gate ------------------------
    wire MUX_A, MUX_B, MUX_C, MUX_D;
    wire SEG_A, SEG_B, SEG_C, SEG_D, SEG_E, SEG_F, SEG_G;
    wire COL_L, COL_R, ROW_TOP, ROW_BAR, D10_12, B9_6;
    wire SG_E, SG_D, SG_C, SG_B, SG_A, SG_G, SG_F;    // segment gates, active low
    wire DIGIT_PIX, DIGIT_CELLS, V7_ON, SCORE_N;

    ttl_74151 B11 (
        .p4(A11_QA), .p3(A12_QA), .p2(C10_QA), .p1(GND),
        .p15(OPEN), .p14(OPEN), .p13(C13_QA), .p12(GND),
        .p11(H[4]), .p10(H[5]), .p9(H[6]), .p7(GND), .p5(MUX_A), .p6()
    );
    ttl_74151 C11 (
        .p4(A11_QB), .p3(A12_QB), .p2(C10_QB), .p1(B10_QB),
        .p15(OPEN), .p14(OPEN), .p13(C13_QB), .p12(B13_QB),
        .p11(H[4]), .p10(H[5]), .p9(H[6]), .p7(GND), .p5(MUX_B), .p6()
    );
    ttl_74151 B12 (
        .p4(A11_QC), .p3(A12_QC), .p2(C10_QC), .p1(B10_QC),
        .p15(OPEN), .p14(OPEN), .p13(C13_QC), .p12(B13_QC),
        .p11(H[4]), .p10(H[5]), .p9(H[6]), .p7(GND), .p5(MUX_C), .p6()
    );
    ttl_74151 C12 (
        .p4(A11_QD), .p3(A12_QD), .p2(C10_QD), .p1(B10_QD),
        .p15(OPEN), .p14(OPEN), .p13(C13_QD), .p12(B13_QD),
        .p11(H[4]), .p10(H[5]), .p9(H[6]), .p7(GND), .p5(MUX_D), .p6()
    );

    ttl_7448 D12 (
        .p7(MUX_A), .p1(MUX_B), .p2(MUX_C), .p6(MUX_D), .p3(P), .p5(H[4]), .p4(),
        .p13(SEG_A), .p12(SEG_B), .p11(SEG_C), .p10(SEG_D), .p9(SEG_E),
        .p15(SEG_F), .p14(SEG_G)
    );

    ttl_7427 C9 (
        .p3(H[1]), .p4(H[2]), .p5(H8_n), .p6(COL_L),
        .p10(H8_n), .p11(H8_n), .p9(B9_6), .p8(COL_R),
        .p2(H8_n), .p1(V[1]), .p13(V[2]), .p12(ROW_TOP)
    );

    ttl_7400 B9 (
        .p1(A11_ZERO), .p2(A12_ZERO), .p3(TIME_UP_n),
        .p4(H[1]), .p5(H[2]), .p6(B9_6),
        .p9(Vc_n[7]), .p10(Vc_n[7]), .p8(V7_ON),
        .p12(SCORE_N), .p13(SCORE_N), .p11(SCORE)
    );

    ttl_7410 D10 (
        .p2(V[2]), .p13(V[1]), .p1(H[3]), .p12(D10_12),
        .p11(SEG_G), .p9(ROW_BAR), .p10(V[3]), .p8(SG_G),
        .p3(SEG_F), .p4(COL_L), .p5(V[3]), .p6(SG_F)
    );

    ttl_7410 D11 (
        .p1(D10_12), .p2(D10_12), .p13(D10_12), .p12(ROW_BAR),
        .p9(SEG_B), .p10(COL_R), .p11(V[3]), .p8(SG_B),
        .p5(SEG_A), .p4(V[3]), .p3(ROW_TOP), .p6(SG_A)
    );

    ttl_7410 D13 (
        .p13(SEG_E), .p1(COL_L), .p2(V8_n), .p12(SG_E),
        .p3(SEG_D), .p4(V8_n), .p5(ROW_BAR), .p6(SG_D),
        .p10(SEG_C), .p11(V8_n), .p9(COL_R), .p8(SG_C)
    );

    // D9 inputs 11, 3, 12, 1, 2, 4, 5 are the seven segment gates; the trace
    // pairs them only as a set, and a NAND does not care. Pin 6: trace U2, high.
    ttl_7430 D9 (
        .p11(SG_E), .p3(SG_D), .p12(SG_C), .p1(SG_B), .p2(SG_A), .p4(SG_G), .p5(SG_F),
        .p6(P), .p8(DIGIT_PIX)
    );

    ttl_7420 A10 (
        .p1(Hc_n[5]), .p2(Hc_n[8]), .p4(Hc_n[11]), .p5(Hc_n[11]), .p6(DIGIT_CELLS),
        .p12(DIGIT_PIX), .p13(DIGIT_ROWS), .p9(DIGIT_CELLS), .p10(V7_ON), .p8(SCORE_N)
    );

endmodule

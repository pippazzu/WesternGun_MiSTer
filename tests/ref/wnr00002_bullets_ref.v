// Pin-wired reference: WNR00002 bullet generators and hit section, IC by IC,
// pin by pin. Trace: docs/trace/WNR00002_BULLET_HIT_TRACE.md (sections 1-5).
//
// Built from the trace's net tables only, independently of
// rtl/wnr00002_bullets.v, for the comparison testbench. The 74121s and the
// HIT3 RC delay are the behavioural stand-ins from tests/ref/ttl.v, counting
// the crystal time base TB.
//
// I6's outputs (the gun tip, TIP_R and TIP_L) carry a drawn capacitor to
// ground. Without it the different gate depths of the window and pixel paths
// make TIP pulse for a few ns when a gunman window opens, and I7 starts the
// bullet at the window's edge. As for the G-MAN capacitors, it is
// modelled as a filter that swallows pulses shorter than CAP_FILTER_NS. The
// value read, 0.1 uF, would swallow the real gun-tip pulse too (2 pixels,
// 280 ns); a 0.001 uF would not (trace U8).
//
// The bounce flip-flops' clears (G9 / H8 pin 1) take M through a filter that
// ignores pulses shorter than LATCH_MIN_PULSE_NS, as the direction latches in
// the control reference: M can pulse for a few ns where a bullet pixel starts
// and a cactus pixel ends (see that reference's header).

`timescale 1ns/1ps

module wnr00002_bullets_ref #(
    parameter         BOUNCE_STROBE_V1_N = 1,   // trace U1: /1V (1) or 8V (0)
    parameter         V_ENT_IS_VBL       = 1,   // trace U2
    parameter         C6_LOAD_FROM_QN    = 1,   // trace U9
    parameter integer HIT1_TICKS         = 10_804_741,
    parameter integer HIT7_TICKS         = 15_388_570,
    parameter integer HIT3_TICKS         = 386,
    parameter real    CAP_FILTER_NS      = 5.0,
    parameter real    LATCH_MIN_PULSE_NS = 10.0
) (
    input  wire       TB,
    input  wire       CLK, H_BL, V_BL_n, V_RESET_n, V4_n, V1_n, V8, V256_n,
    input  wire       ROCKS,
    input  wire [3:0] HC,
    input  wire       GUN_n, COMP_WINDOW_L_n, COMP_WINDOW_R_n, G_MAN_L, G_MAN_R,
    input  wire       E_L_n, E_R_n,
    input  wire       H_L, K_L, K_L_n, J_L, J_L_n, M_L,
    input  wire       H_R, K_R, K_R_n, J_R, J_R_n, M_R,

    output wire       BULLET_L, BULLET_L_n, BULLET_R, BULLET_R_n,
    output wire       HITL1, HITR1, HITL7, HITR7, FLASH_L, FLASH_R,
    output wire       HIT3, HIT4, HIT5, HIT5_n, HIT6,
    output wire       RUN_L, RUN_R, BOUNCE_L, BOUNCE_R, BSTEP
);
    wire P = 1'b1, GND = 1'b0;

    // ---- shared: I8, I5 gate 2, F9 ---------------------------------------------------
    wire HC2 = HC[0], HC4 = HC[1], HC8 = HC[2], HC16 = HC[3];
    wire HC2_n, ROCK_SAMPLE, KJ_R, KJ_L;
    wire STROBE = BOUNCE_STROBE_V1_N ? V1_n : V8;              // trace U1
    ttl_7400 I8 (
        .p1(HC2), .p2(HC2), .p3(HC2_n),
        .p12(STROBE), .p13(ROCKS), .p11(ROCK_SAMPLE),
        .p9(K_R), .p10(J_R), .p8(KJ_R),
        .p5(K_L), .p4(J_L), .p6(KJ_L)
    );
    wire GUN_TIP_COL_n;
    ttl_7420 I5 (    // gate 1 is on WNR00004
        .p13(HC16), .p12(HC8), .p10(HC4), .p9(HC2_n), .p8(GUN_TIP_COL_n),
        .p1(P), .p2(P), .p4(P), .p5(P), .p6()
    );
    wire BSTEP_R, BSTEP_L;
    ttl_74107 F9 (
        .p1(P), .p4(GND), .p12(V4_n), .p13(V_RESET_n), .p3(BSTEP_R), .p2(),
        .p8(P), .p11(GND), .p9(V4_n), .p10(V_RESET_n), .p5(BSTEP_L), .p6()
    );
    assign BSTEP = BSTEP_R;

    wire #(LATCH_MIN_PULSE_NS) M_L_P = M_L, M_R_P = M_R;   // see the header

    // ---- section 1: start (I6, I7) ---------------------------------------------------
    wire I6_6, I6_8, TIP_R, TIP_L;
    ttl_7427 I6 (
        .p4(GUN_n), .p5(GUN_TIP_COL_n), .p3(COMP_WINDOW_R_n), .p6(I6_6),
        .p11(GUN_n), .p10(GUN_TIP_COL_n), .p9(COMP_WINDOW_L_n), .p8(I6_8),
        .p1(GND), .p2(GND), .p13(GND), .p12()
    );
    // the capacitors to ground on I6 pins 6 and 8 (inertial delay)
    assign #(CAP_FILTER_NS) TIP_R = I6_6;
    assign #(CAP_FILTER_NS) TIP_L = I6_8;
    wire RUN_R_n, RUN_L_n;
    ttl_7474 I7 (
        .p2(H_R), .p1(H_R), .p3(TIP_R), .p4(P), .p5(RUN_R), .p6(RUN_R_n),
        .p12(H_L), .p13(H_L), .p11(TIP_L), .p10(P), .p9(RUN_L), .p8(RUN_L_n)
    );

    // ---- section 3: facing at launch (F8) and BDIR (E8) ------------------------------
    wire FACE_R, FACE_L, BDIR_R, BDIR_L;
    ttl_7474 F8 (
        .p2(E_R_n), .p3(RUN_R), .p4(P), .p1(P), .p5(FACE_R), .p6(),
        .p12(E_L_n), .p11(RUN_L), .p10(P), .p13(P), .p9(FACE_L), .p8()
    );
    ttl_7402 E8 (
        .p12(BSTEP_R), .p11(FACE_R), .p13(BDIR_R),
        .p9(BSTEP_L), .p8(FACE_L), .p10(BDIR_L),
        .p2(GND), .p3(GND), .p1(), .p5(GND), .p6(GND), .p4()
    );

    // ---- section 2: bounce (G9 R, H8 L) --------------------------------------------------
    wire G9_8, G9_6, H8_8, H8_6;
    ttl_7474 G9 (
        .p12(ROCK_SAMPLE), .p11(BULLET_R), .p10(P), .p13(P), .p8(G9_8), .p9(),
        .p3(G9_8), .p2(G9_6), .p1(M_R_P), .p4(P), .p5(BOUNCE_R), .p6(G9_6)
    );
    ttl_7474 H8 (
        .p12(ROCK_SAMPLE), .p11(BULLET_L), .p10(P), .p13(P), .p8(H8_8), .p9(),
        .p3(H8_8), .p2(H8_6), .p1(M_L_P), .p4(P), .p5(BOUNCE_L), .p6(H8_6)
    );

    // ---- section 2: V presets (G8) --------------------------------------------------------
    wire PRE_B_R, PRE_C_R, PRE_B_L, PRE_C_L;
    ttl_7486 G8 (
        .p5(KJ_R), .p4(BOUNCE_R), .p6(PRE_B_R),
        .p1(J_R_n), .p2(BOUNCE_R), .p3(PRE_C_R),
        .p9(KJ_L), .p10(BOUNCE_L), .p8(PRE_B_L),
        .p12(J_L_n), .p13(BOUNCE_L), .p11(PRE_C_L)
    );

    // ---- section 2: V counters (G7 G6 R, F7 F6 L), window and reload --------------
    // trace U2: ENT 10 and D 6 take /V-BL and P, or the reverse
    wire V_ENT = V_ENT_IS_VBL ? V_BL_n : P;
    wire V_D   = V_ENT_IS_VBL ? P : V_BL_n;
    wire V_LOAD_R, V_LOAD_L;
    wire G7_QA, G7_QB, G7_QC, G7_QD, G7_RCO, G6_QA, G6_QB, G6_QC, G6_QD, G6_RCO;
    wire F7_QA, F7_QB, F7_QC, F7_QD, F7_RCO, F6_QA, F6_QB, F6_QC, F6_QD, F6_RCO;
    ttl_74161 G7 (
        .p1(RUN_R), .p2(H_BL), .p3(K_R_n), .p4(PRE_B_R), .p5(PRE_C_R), .p6(V_D),
        .p7(P), .p9(V_LOAD_R), .p10(V_ENT),
        .p11(G7_QD), .p12(G7_QC), .p13(G7_QB), .p14(G7_QA), .p15(G7_RCO)
    );
    ttl_74161 G6 (
        .p1(RUN_R), .p2(H_BL), .p3(P), .p4(P), .p5(P), .p6(P),
        .p7(G7_RCO), .p9(V_LOAD_R), .p10(P),
        .p11(G6_QD), .p12(G6_QC), .p13(G6_QB), .p14(G6_QA), .p15(G6_RCO)
    );
    ttl_74161 F7 (
        .p1(RUN_L), .p2(H_BL), .p3(K_L_n), .p4(PRE_B_L), .p5(PRE_C_L), .p6(V_D),
        .p7(P), .p9(V_LOAD_L), .p10(V_ENT),
        .p11(F7_QD), .p12(F7_QC), .p13(F7_QB), .p14(F7_QA), .p15(F7_RCO)
    );
    ttl_74161 F6 (
        .p1(RUN_L), .p2(H_BL), .p3(P), .p4(P), .p5(P), .p6(P),
        .p7(F7_RCO), .p9(V_LOAD_L), .p10(P),
        .p11(F6_QD), .p12(F6_QC), .p13(F6_QB), .p14(F6_QA), .p15(F6_RCO)
    );
    wire V_LOW_ZERO_R, V_LOW_ZERO_L, V_HIGH_ZERO_R, V_HIGH_ZERO_L;
    ttl_7427 H7 (
        .p9(G7_QD), .p10(G7_QC), .p11(G7_QB), .p8(V_LOW_ZERO_R),
        .p5(F7_QD), .p4(F7_QC), .p3(F7_QB), .p6(V_LOW_ZERO_L),
        .p1(GND), .p2(GND), .p13(GND), .p12()
    );
    ttl_7425 H6 (
        .p5(G6_QD), .p4(G6_QC), .p2(G6_QB), .p1(G6_QA), .p3(P), .p6(V_HIGH_ZERO_R),
        .p9(F6_QD), .p10(F6_QC), .p12(F6_QB), .p13(F6_QA), .p11(P), .p8(V_HIGH_ZERO_L)
    );
    wire V_WIN_R_n, V_WIN_L_n;
    ttl_7400 F5 (
        .p2(G6_RCO), .p1(V_LOW_ZERO_R), .p3(V_LOAD_R),
        .p4(V_HIGH_ZERO_R), .p5(V_LOW_ZERO_R), .p6(V_WIN_R_n),
        .p12(F6_RCO), .p13(V_LOW_ZERO_L), .p11(V_LOAD_L),
        .p9(V_HIGH_ZERO_L), .p10(V_LOW_ZERO_L), .p8(V_WIN_L_n)
    );

    // ---- section 3: H counters (D6 D5 R, E7 D7 L), C6, reload, window -----------------
    wire H_LOAD_R, H_LOAD_L;
    wire D6_QA, D6_QB, D6_QC, D6_QD, D6_RCO, D5_QA, D5_QB, D5_QC, D5_QD, D5_RCO;
    wire E7_QA, E7_QB, E7_QC, E7_QD, E7_RCO, D7_QA, D7_QB, D7_QC, D7_QD, D7_RCO;
    ttl_74161 D6 (
        .p1(RUN_R), .p2(CLK), .p3(BSTEP_R), .p4(BDIR_R), .p5(GND), .p6(P),
        .p7(P), .p9(H_LOAD_R), .p10(P),
        .p11(D6_QD), .p12(D6_QC), .p13(D6_QB), .p14(D6_QA), .p15(D6_RCO)
    );
    ttl_74161 D5 (
        .p1(RUN_R), .p2(CLK), .p3(P), .p4(P), .p5(GND), .p6(GND),
        .p7(D6_RCO), .p9(H_LOAD_R), .p10(P),
        .p11(D5_QD), .p12(D5_QC), .p13(D5_QB), .p14(D5_QA), .p15(D5_RCO)
    );
    ttl_74161 E7 (
        .p1(RUN_L), .p2(CLK), .p3(BSTEP_L), .p4(BDIR_L), .p5(GND), .p6(P),
        .p7(P), .p9(H_LOAD_L), .p10(P),
        .p11(E7_QD), .p12(E7_QC), .p13(E7_QB), .p14(E7_QA), .p15(E7_RCO)
    );
    ttl_74161 D7 (
        .p1(RUN_L), .p2(CLK), .p3(P), .p4(P), .p5(GND), .p6(GND),
        .p7(E7_RCO), .p9(H_LOAD_L), .p10(P),
        .p11(D7_QD), .p12(D7_QC), .p13(D7_QB), .p14(D7_QA), .p15(D7_RCO)
    );
    wire C6_Q_R, C6_Qn_R, C6_Q_L, C6_Qn_L;
    ttl_74107 C6 (
        .p1(P), .p4(P), .p12(D5_RCO), .p13(RUN_R), .p3(C6_Q_R), .p2(C6_Qn_R),
        .p8(P), .p11(P), .p9(D7_RCO), .p10(RUN_L), .p5(C6_Q_L), .p6(C6_Qn_L)
    );
    // trace U9: which C6 output goes to C5 and which to E5 / E6
    wire C6_LD_R  = C6_LOAD_FROM_QN ? C6_Qn_R : C6_Q_R;
    wire C6_WIN_R = C6_LOAD_FROM_QN ? C6_Q_R  : C6_Qn_R;
    wire C6_LD_L  = C6_LOAD_FROM_QN ? C6_Qn_L : C6_Q_L;
    wire C6_WIN_L = C6_LOAD_FROM_QN ? C6_Q_L  : C6_Qn_L;
    ttl_7410 C5 (    // gate 1 is on WNR00004
        .p5(D6_RCO), .p4(C6_LD_R), .p3(D5_RCO), .p6(H_LOAD_R),
        .p9(E7_RCO), .p10(C6_LD_L), .p11(D7_RCO), .p8(H_LOAD_L),
        .p1(P), .p2(P), .p13(P), .p12()
    );
    wire H_ZERO_A_R, H_ZERO_B_R, H_ZERO_A_L, H_ZERO_B_L;
    ttl_7425 E5 (
        .p2(D5_QA), .p5(D6_QB), .p4(D6_QC), .p1(D6_QD), .p3(P), .p6(H_ZERO_A_R),
        .p13(D5_QB), .p12(D5_QC), .p10(D5_QD), .p9(C6_WIN_R), .p11(P), .p8(H_ZERO_B_R)
    );
    ttl_7425 E6 (
        .p2(D7_QA), .p5(E7_QB), .p4(E7_QC), .p1(E7_QD), .p3(P), .p6(H_ZERO_A_L),
        .p13(D7_QB), .p12(D7_QC), .p10(D7_QD), .p9(C6_WIN_L), .p11(P), .p8(H_ZERO_B_L)
    );
    wire H_WIN_R_n, H_WIN_L_n;
    ttl_7400 E4 (
        .p1(H_ZERO_B_R), .p2(H_ZERO_A_R), .p3(H_WIN_R_n),
        .p9(BULLET_R), .p10(BULLET_R), .p8(BULLET_R_n),
        .p13(H_ZERO_B_L), .p12(H_ZERO_A_L), .p11(H_WIN_L_n),
        .p4(BULLET_L), .p5(BULLET_L), .p6(BULLET_L_n)
    );

    // ---- section 4: output (F4) --------------------------------------------------------------
    ttl_7425 F4 (
        .p5(V_WIN_R_n), .p4(RUN_R_n), .p2(H_WIN_R_n), .p1(G7_QA), .p3(P), .p6(BULLET_R),
        .p13(V_WIN_L_n), .p12(RUN_L_n), .p10(H_WIN_L_n), .p9(F7_QA), .p11(P), .p8(BULLET_L)
    );

    // ---- section 5: hit one-shots, flash, HIT3 - HIT6 -------------------------------------
    wire H2_Qn, H1_Qn, I2_Qn, I1_Qn;
    ttl_74121 #(.TICKS(HIT1_TICKS)) H2 (
        .p3(BULLET_R_n), .p4(BULLET_R_n), .p5(G_MAN_L), .TB(TB), .p6(HITL1), .p1(H2_Qn)
    );
    ttl_74121 #(.TICKS(HIT7_TICKS)) H1 (
        .p3(GND), .p4(GND), .p5(H2_Qn), .TB(TB), .p6(HITL7), .p1(H1_Qn)
    );
    ttl_74121 #(.TICKS(HIT1_TICKS)) I2 (
        .p3(BULLET_L_n), .p4(BULLET_L_n), .p5(G_MAN_R), .TB(TB), .p6(HITR1), .p1(I2_Qn)
    );
    ttl_74121 #(.TICKS(HIT7_TICKS)) I1 (
        .p3(GND), .p4(GND), .p5(I2_Qn), .TB(TB), .p6(HITR7), .p1(I1_Qn)
    );
    wire FLASH_T;
    ttl_74107 I4 (    // FF1 is the timing chain's 256V stage; its /Q clocks FF2
        .p8(P), .p11(P), .p9(V256_n), .p10(P), .p5(FLASH_T), .p6(),
        .p1(GND), .p4(GND), .p12(GND), .p13(GND), .p3(), .p2()
    );
    wire PHASE2, HIT6_RC;
    ttl_7400 G1 (
        .p1(H1_Qn), .p2(I1_Qn), .p3(PHASE2),
        .p12(PHASE2), .p13(PHASE2), .p11(HIT6),
        .p10(HIT6), .p9(HIT4), .p8(HIT5),
        .p4(HIT5), .p5(HIT5), .p6(HIT5_n)
    );
    // HIT6 through 270 Ohm, 0.1 uF to ground, to H3 pin 11
    rc_delay #(.TICKS(HIT3_TICKS)) R_HIT6 (.in(HIT6), .TB(TB), .out(HIT6_RC));
    ttl_7402 H3 (
        .p6(FLASH_T), .p5(H2_Qn), .p4(FLASH_L),
        .p8(I2_Qn), .p9(FLASH_T), .p10(FLASH_R),
        .p2(HITL1), .p3(HITR1), .p1(HIT4),
        .p11(HIT6_RC), .p12(PHASE2), .p13(HIT3)
    );

endmodule

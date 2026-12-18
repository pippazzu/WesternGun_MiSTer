// Pin-wired reference: WNR00004 bullet direction, round reset and video
// composite, IC by IC, pin by pin. Trace: docs/trace/WNR00004_TRACE.md.
//
// Built from the trace's net tables only, independently of
// rtl/wnr00004_control.v, for the comparison testbench. F10 / G10 are the
// behavioural 74121 from tests/ref/ttl.v. The triggers' and gun switches'
// 100 Ohm / 1 kOhm / 0.1 uF networks and the 0.01 uF and 330 pF capacitors
// are not modelled (trace U8). The mixer's resistor network is not a circuit
// here: the testbench computes its level from VIDEO_DRIVE.
// Gates on the same packages used by other sections: D8 gates 1-2 (playfield),
// C5 gates 2-3 and I5 gate 2 (bullets).
//
// The direction latches' /M inputs (H11, H12, I11, I12) ignore pulses shorter
// than LATCH_MIN_PULSE_NS, the minimum pulse a 74279 needs, as the edge
// latches in the position reference. With TPD = 1 ns the playfield's cactus
// decode glitches for 1 ns where its column changes (H = 288), and a bullet on
// that pixel turns it into a 1 ns /M pulse through E9 / E10. A real bullet end
// lasts a pixel (140 ns). A real board's glitch depends on gate delays the
// schematics do not give (see the report).

`timescale 1ns/1ps

module wnr00004_control_ref #(
    parameter         TRIGGER_A_IS_G_ON_N = 1,     // trace U3
    parameter integer TRIG_L_TICKS = 32_742,
    parameter integer TRIG_R_TICKS = 32_742,       // trace U4
    parameter real    LATCH_MIN_PULSE_NS = 10.0
) (
    input  wire       TB,
    input  wire       TRIGGER_L, TRIGGER_R,
    input  wire       UP_L_n, CENTER_L_n, DOWN_L_n, UP_R_n, CENTER_R_n, DOWN_R_n,
    input  wire       H_BL_n, V256_n, COMP_SYNC_n, COMP_SYNC_R_n,
    input  wire       G_ON_n, G_ON_PULSE_n, ROCKS, CACTUS_n, ROCKS_OUT, SCORE_CACTUS_OUT_n,
    input  wire       COMP_WINDOW_L_n, G_MAN_L, G_MAN_R, G_MAN_C, G_MAN_BODY, G_MAN_FOOT,
    input  wire [15:0] ROW_n,
    input  wire       GUN_TIP1, GUN_TIP2, GUN_TIP3,
    input  wire [3:0] HC,
    input  wire       G_MAN_L_OUT, G_MAN_R_OUT,
    input  wire       BULLET_L, BULLET_R, BULLET_L_n, BULLET_R_n, HIT3, HIT5_n, HIT6,

    output wire       GUN_A, GUN_B, GUN_C, GUN_D,
    output wire       H_L, K_L, K_L_n, J_L, J_L_n, M_L,
    output wire       H_R, K_R, K_R_n, J_R, J_R_n, M_R,
    output wire       RST_n, RST1_n, CONN40, CONN37,
    output wire [7:0] VIDEO_DRIVE,
    output wire       SHOT_L, SHOT_R, DIM_BODY, DIM_FOOT
);
    wire P = 1'b1, GND = 1'b0, OPEN = 1'b1;

    wire #(LATCH_MIN_PULSE_NS) M_L_P = M_L, M_R_P = M_R;   // see the header

    // ---- section 1: triggers ---------------------------------------------------------
    // The switch rests on 33 / 34 (the /R pins) and grounds 35 / 36 when pulled.
    wire PIN33 = TRIGGER_L, PIN35 = ~TRIGGER_L, PIN34 = TRIGGER_R, PIN36 = ~TRIGGER_R;
    wire TRIG_L, TRIG_R, UP_Q_L, CENTER_Q_L, SET_UP_L, SET_CENTER_L;
    ttl_74279 H12 (
        .p14(PIN33), .p15(PIN35), .p13(TRIG_L),
        .p5(PIN34), .p6(PIN36), .p7(TRIG_R),
        .p10(SET_UP_L), .p11(RST1_n), .p12(M_L_P), .p9(UP_Q_L),
        .p1(SET_CENTER_L), .p2(RST1_n), .p3(M_L_P), .p4(CENTER_Q_L)
    );
    wire TRIG_A = TRIGGER_A_IS_G_ON_N ? G_ON_n : ~G_ON_n;      // trace U3
    wire F10_Q, F10_Qn, G10_Q, G10_Qn;
    ttl_74121 #(.TICKS(TRIG_L_TICKS)) F10 (
        .p5(TRIG_L), .p3(TRIG_A), .p4(TRIG_A), .TB(TB), .p6(F10_Q), .p1(F10_Qn)
    );
    ttl_74121 #(.TICKS(TRIG_R_TICKS)) G10 (
        .p5(TRIG_R), .p3(TRIG_A), .p4(TRIG_A), .TB(TB), .p6(G10_Q), .p1(G10_Qn)
    );
    wire FIRE_L, FIRE_R, LOCK_L, LOCK_R;
    ttl_7400 F11 (
        .p1(F10_Q), .p2(LOCK_L), .p3(FIRE_L),
        .p13(G10_Q), .p12(LOCK_R), .p11(FIRE_R),
        .p4(H_L), .p5(H_L), .p6(LOCK_L),
        .p9(H_R), .p10(H_R), .p8(LOCK_R)
    );

    // ---- section 2: SHOT, direction latches, gun pose ------------------------------------
    wire UP_Q_R, CENTER_Q_R, SET_UP_R, SET_CENTER_R;
    ttl_74279 H11 (
        .p15(F10_Qn), .p14(RST1_n), .p13(SHOT_L),
        .p6(G10_Qn), .p5(RST1_n), .p7(SHOT_R),
        .p10(SET_UP_R), .p11(RST1_n), .p12(M_R_P), .p9(UP_Q_R),
        .p1(SET_CENTER_R), .p2(RST1_n), .p3(M_R_P), .p4(CENTER_Q_R)
    );
    wire SHOT_L_n, SHOT_R_n;
    ttl_7404 H9 (
        .p9(SHOT_L), .p8(SHOT_L_n), .p11(SHOT_R), .p10(SHOT_R_n),
        .p13(K_L), .p12(K_L_n), .p3(J_L_n), .p4(J_L),
        .p5(K_R), .p6(K_R_n), .p1(J_R_n), .p2(J_R)
    );
    wire GUN_UP_L, GUN_CTR_L, GUN_DN_L, GUN_UP_R, GUN_CTR_R, GUN_DN_R, SET_DOWN_L, SET_DOWN_R;
    ttl_7432 G12 (
        .p10(FIRE_L), .p9(UP_L_n), .p8(SET_UP_L),
        .p12(FIRE_L), .p13(CENTER_L_n), .p11(SET_CENTER_L),
        .p5(UP_L_n), .p4(SHOT_L_n), .p6(GUN_UP_L),
        .p1(CENTER_L_n), .p2(SHOT_L_n), .p3(GUN_CTR_L)
    );
    ttl_7432 G11 (
        .p10(FIRE_R), .p9(UP_R_n), .p8(SET_UP_R),
        .p12(FIRE_R), .p13(CENTER_R_n), .p11(SET_CENTER_R),
        .p5(UP_R_n), .p4(SHOT_R_n), .p6(GUN_UP_R),
        .p1(CENTER_R_n), .p2(SHOT_R_n), .p3(GUN_CTR_R)
    );
    ttl_7432 G13 (
        .p13(FIRE_L), .p12(DOWN_L_n), .p11(SET_DOWN_L),
        .p9(FIRE_R), .p10(DOWN_R_n), .p8(SET_DOWN_R),
        .p2(DOWN_L_n), .p1(SHOT_L_n), .p3(GUN_DN_L),
        .p5(DOWN_R_n), .p4(SHOT_R_n), .p6(GUN_DN_R)
    );
    wire I12_12, DOWN_Q_L, I11_12, DOWN_Q_R;
    ttl_7410 I12 (
        .p1(SET_DOWN_L), .p2(SET_DOWN_L), .p13(DOWN_Q_L), .p12(I12_12),
        .p11(I12_12), .p9(RST1_n), .p10(M_L_P), .p8(DOWN_Q_L),
        .p5(UP_Q_L), .p4(CENTER_Q_L), .p3(DOWN_Q_L), .p6(H_L)
    );
    ttl_7410 I11 (
        .p1(SET_DOWN_R), .p2(SET_DOWN_R), .p13(DOWN_Q_R), .p12(I11_12),
        .p11(I11_12), .p9(RST1_n), .p10(M_R_P), .p8(DOWN_Q_R),
        .p5(UP_Q_R), .p4(CENTER_Q_R), .p3(DOWN_Q_R), .p6(H_R)
    );

    // ---- section 3: gun state mux --------------------------------------------------------------
    ttl_74157 H10 (
        .p1(COMP_WINDOW_L_n), .p15(GND),
        .p2(GUN_UP_L), .p3(GUN_UP_R), .p4(GUN_A),
        .p5(GUN_CTR_L), .p6(GUN_CTR_R), .p7(GUN_B),
        .p11(GUN_DN_L), .p10(GUN_DN_R), .p9(GUN_C),
        .p14(SHOT_L), .p13(SHOT_R), .p12(GUN_D)
    );

    // ---- section 4: rock deflection, K and J ---------------------------------------------
    wire ROCK_HIT_L, ROCK_EN_L, DEFL_L, DEFL_N_L, ROCK_HIT_R, ROCK_EN_R, DEFL_R, DEFL_N_R;
    ttl_7400 I13 (
        .p4(ROCKS), .p5(BULLET_L), .p6(ROCK_HIT_L),
        .p1(CENTER_Q_L), .p2(CENTER_Q_L), .p3(ROCK_EN_L),
        .p9(ROCK_HIT_L), .p10(DEFL_N_L), .p8(DEFL_L),
        .p13(DEFL_L), .p12(ROCK_EN_L), .p11(DEFL_N_L)
    );
    ttl_7400 I10 (
        .p4(ROCKS), .p5(BULLET_R), .p6(ROCK_HIT_R),
        .p1(CENTER_Q_R), .p2(CENTER_Q_R), .p3(ROCK_EN_R),
        .p9(ROCK_HIT_R), .p10(DEFL_N_R), .p8(DEFL_R),
        .p13(DEFL_R), .p12(ROCK_EN_R), .p11(DEFL_N_R)
    );
    ttl_7486 I9 (
        .p2(CENTER_Q_L), .p1(DEFL_L), .p3(K_L),
        .p13(UP_Q_L), .p12(DEFL_N_L), .p11(J_L_n),
        .p4(CENTER_Q_R), .p5(DEFL_R), .p6(K_R),
        .p10(UP_Q_R), .p9(DEFL_N_R), .p8(J_R_n)
    );

    // ---- section 5: bullet end, round reset, connector 40 -------------------------------
    wire END_COND, END_L, END_R, SHOT_ANY;
    ttl_7420 E9 (
        .p1(H_BL_n), .p5(CACTUS_n), .p4(HIT5_n), .p2(V256_n), .p6(END_COND),
        .p9(P), .p10(P), .p12(P), .p13(P), .p8()
    );
    ttl_7400 E10 (
        .p13(END_COND), .p12(BULLET_L), .p11(END_L),
        .p2(END_COND), .p1(BULLET_R), .p3(END_R),
        .p9(FIRE_L), .p10(FIRE_R), .p8(SHOT_ANY),
        .p4(GND), .p5(GND), .p6()
    );
    wire RND_RST, GM_OVERLAP, C5_12;
    ttl_7408 F12 (
        .p13(END_L), .p12(G_ON_PULSE_n), .p11(M_L),
        .p1(END_R), .p2(G_ON_PULSE_n), .p3(M_R),
        .p9(RND_RST), .p10(RND_RST), .p8(RST1_n),
        .p5(G_ON_PULSE_n), .p4(RND_RST), .p6(RST_n)
    );
    ttl_7427 F13 (
        .p1(G_ON_n), .p13(GM_OVERLAP), .p2(HIT3), .p12(RND_RST),
        .p3(GND), .p4(GND), .p5(GND), .p6(), .p9(GND), .p10(GND), .p11(GND), .p8()
    );
    ttl_7408 D8 (    // gates 1-2 are the playfield's
        .p9(G_MAN_L), .p10(G_MAN_R), .p8(GM_OVERLAP),
        .p12(C5_12), .p13(HIT6), .p11(CONN40),
        .p1(GND), .p2(GND), .p3(), .p4(GND), .p5(GND), .p6()
    );
    ttl_7410 C5 (    // gates 2-3 are the bullets'
        .p1(GM_OVERLAP), .p2(GM_OVERLAP), .p13(GM_OVERLAP), .p12(C5_12),
        .p3(P), .p4(P), .p5(P), .p6(), .p9(P), .p10(P), .p11(P), .p8()
    );

    // ---- section 6: video composite logic ------------------------------------------------
    wire N2 = ROW_n[1], N3 = ROW_n[2], N8 = ROW_n[7], N9 = ROW_n[8];
    wire N10 = ROW_n[9], N11 = ROW_n[10], N16 = ROW_n[14], N17 = ROW_n[15];
    wire ROWS_7_9, R_ROWS, BODY_ROWS, LOW_PARTS;
    ttl_7410 K2 (
        .p13(N8), .p2(N9), .p1(N10), .p12(ROWS_7_9),
        .p3(ROWS_7_9), .p4(G_MAN_R), .p5(G_MAN_R), .p6(R_ROWS),
        .p11(G_MAN_C), .p9(LOW_PARTS), .p10(G_MAN_FOOT), .p8(DIM_FOOT)
    );
    ttl_7420 K1 (
        .p4(N2), .p5(N3), .p1(R_ROWS), .p2(N11), .p6(BODY_ROWS),
        .p12(G_MAN_C), .p13(G_MAN_BODY), .p9(BODY_ROWS), .p10(BODY_ROWS), .p8(DIM_BODY)
    );
    wire J3_11, J3_8, J3_3, J3_6;
    ttl_7400 J3 (
        .p12(N11), .p13(N11), .p11(J3_11),
        .p9(HC[1]), .p10(J3_11), .p8(J3_8),
        .p1(GUN_TIP3), .p2(GUN_TIP3), .p3(J3_3),
        .p5(HC[2]), .p4(J3_3), .p6(J3_6)
    );
    ttl_7430 J2 (
        .p3(N16), .p2(N17), .p11(J3_8), .p12(J3_8), .p4(GUN_TIP1), .p1(GUN_TIP2),
        .p6(J3_6), .p5(J3_6), .p8(LOW_PARTS)
    );
    wire MIX_1, MIX_2, BULLETS;
    ttl_7408 J1 (
        .p4(DIM_BODY), .p5(COMP_SYNC_R_n), .p6(MIX_1),
        .p9(DIM_FOOT), .p10(COMP_SYNC_R_n), .p8(MIX_2),
        .p1(SHOT_ANY), .p2(HIT5_n), .p3(CONN37),
        .p12(GND), .p13(GND), .p11()       // gate 4 is not on this sheet
    );
    ttl_7420 I5 (    // gate 2 is the bullets'
        .p1(BULLET_R_n), .p2(BULLET_R_n), .p4(BULLET_L_n), .p5(BULLET_L_n), .p6(BULLETS),
        .p9(P), .p10(P), .p12(P), .p13(P), .p8()
    );
    // the drive lines in the mix node's resistor order (see the module)
    assign VIDEO_DRIVE = {COMP_SYNC_n, BULLETS, SCORE_CACTUS_OUT_n, ROCKS_OUT,
                          G_MAN_R_OUT, G_MAN_L_OUT, MIX_2, MIX_1};

endmodule

// Pin-wired reference: WNR00002 gunman position, IC by IC, pin by pin.
// Trace: docs/trace/WNR00002_POSITION_TRACE.md (sections 1-7).
//
// Built from the trace's net tables only, independently of
// rtl/wnr00002_position.v, for the comparison testbench.
//
// Not modelled: the 100 ohm / 1 kOhm / 0.1 uF networks on the joystick pins
// (the switches are ideal: the lever rests on the /S contact), and the
// 0.001 uF and 0.1 uF capacitors on the V-edge and V-start lines.
//
// The 0.001 uF capacitors on the right player's /H2 and /H0 inputs (L11) are
// modelled as a filter that swallows pulses shorter than CAP_FILTER_NS. The
// sheet draws none on the left player's (L10); LEFT_CAPS = 1 adds them.
//
// The four edge latches (J11, K11) ignore set pulses shorter than
// LATCH_MIN_PULSE_NS, the minimum pulse a 74279 needs. With TPD = 1 ns the
// pixel path is a few ns deeper than the H decode, so a gunman pixel lit in
// the tick before a limit cell overlaps the cell by about 2 ns. A real board's
// overlap depends on gate delays the schematics do not give (see the report).
// Gates of L4, K4, L2 and J7 used by other sections are in those references.

`timescale 1ns/1ps

module wnr00002_position_ref #(
    parameter [3:0] LIMIT_LEFT_CELL  = 4'd2,   // trace U1, labels H2 / H0
    parameter [3:0] LIMIT_RIGHT_CELL = 4'd0,
    parameter [3:0] START_CELL_L     = 4'd3,   // trace U2
    parameter       START_R_16V_INVERTED = 1,  // trace U3
    parameter       LEFT_CAPS = 0,             // 0: as drawn, no capacitors on L10's inputs
    parameter real  CAP_FILTER_NS = 5.0,
    parameter real  LATCH_MIN_PULSE_NS = 10.0
) (
    input  wire        CLK, H_BL, V_BL, V_BL_n, V_RESET_n,
    input  wire        V1_n, V16, V16_n, V64, V128, V256,
    input  wire [15:0] Hc_n,          // WNR00003 A3 outputs H0 .. H15
    input  wire        G_MAN_L, G_MAN_R, RST_n, RST1_n, HIT5_n,
    input  wire        LEFT_L, RIGHT_L, UP_L, DOWN_L,
    input  wire        LEFT_R, RIGHT_R, UP_R, DOWN_R,
    output wire [8:0]  HPOS_L, HPOS_R,
    output wire [7:0]  VPOS_L, VPOS_R,
    output wire        H_WINDOW_L, H_WINDOW_L_n, V_WINDOW_L, V_WINDOW_L_n,
    output wire        H_WINDOW_R, H_WINDOW_R_n, V_WINDOW_R, V_WINDOW_R_n,
    output wire        E_L, E_L_n, F_L, G_L, E_R, E_R_n, F_R, G_R
);
    wire P = 1'b1, GND = 1'b0, OPEN = 1'b1;

    // ---- section 1: joystick latches -------------------------------------------
    // A pushed lever leaves the /S contact (pulled up) and grounds the /R contact.
    wire LEFT_n_R, RIGHT_n_R, DOWN_n_R, UP_n_R, LEFT_n_L, RIGHT_n_L, DOWN_n_L, UP_n_L;

    ttl_74279 J12 (
        .p2(LEFT_R),  .p3(HIT5_n), .p1(~LEFT_R),  .p4(LEFT_n_R),      // latch 1: 10, 12
        .p11(RIGHT_R), .p12(HIT5_n), .p10(~RIGHT_R), .p9(RIGHT_n_R),  // latch 3: 14, 16
        .p6(DOWN_R),  .p5(~DOWN_R), .p7(DOWN_n_R),                    // latch 2: 18, 20
        .p15(UP_R),   .p14(~UP_R),  .p13(UP_n_R)                      // latch 4: 22, 24
    );
    ttl_74279 K12 (
        .p2(LEFT_L),  .p3(HIT5_n), .p1(~LEFT_L),  .p4(LEFT_n_L),
        .p11(RIGHT_L), .p12(HIT5_n), .p10(~RIGHT_L), .p9(RIGHT_n_L),
        .p6(DOWN_L),  .p5(~DOWN_L), .p7(DOWN_n_L),
        .p15(UP_L),   .p14(~UP_L),  .p13(UP_n_L)
    );

    // ---- section 2: facing and walking flags; section 3: H presets ------------
    wire H_MOVE_R, H_MOVE_L, STEP_R, STEP_L, J10_6, J10_8, J8_8, K9_8;
    wire PRESET_A_R, PRESET_B_R, PRESET_A_L, PRESET_B_L;

    ttl_7410 J8 (
        .p5(LEFT_n_R), .p4(RST_n), .p3(E_R_n), .p6(E_R),
        .p1(E_R), .p2(RIGHT_n_R), .p13(RIGHT_n_R), .p12(E_R_n),
        .p9(H_MOVE_R), .p11(RIGHT_n_R), .p10(STEP_R), .p8(J8_8)
    );
    ttl_7410 K9 (
        .p5(LEFT_n_L), .p3(E_L_n), .p4(E_L_n), .p6(E_L),
        .p1(E_L), .p2(RST_n), .p13(RIGHT_n_L), .p12(E_L_n),
        .p9(H_MOVE_L), .p11(RIGHT_n_L), .p10(STEP_L), .p8(K9_8)
    );
    ttl_7400 J9 (
        .p12(LEFT_n_R), .p13(RIGHT_n_R), .p11(H_MOVE_R),
        .p4(J10_6), .p5(J10_6), .p6(STEP_R),
        .p10(H_MOVE_R), .p9(STEP_R), .p8(PRESET_A_R),
        .p1(J8_8), .p2(J8_8), .p3(PRESET_B_R)
    );
    ttl_7400 K10 (
        .p12(LEFT_n_L), .p13(RIGHT_n_L), .p11(H_MOVE_L),
        .p4(J10_8), .p5(J10_8), .p6(STEP_L),
        .p10(H_MOVE_L), .p9(STEP_L), .p8(PRESET_A_L),
        .p1(K9_8), .p2(K9_8), .p3(PRESET_B_L)
    );
    ttl_7404 L4 (    // gate 2 only; the gunman section uses the others
        .p3(H_MOVE_R), .p4(F_R),
        .p1(GND), .p2(), .p5(GND), .p6(), .p9(GND), .p8(), .p11(GND), .p10(), .p13(GND), .p12()
    );
    ttl_7402 K4 (    // gate 3 only
        .p8(H_MOVE_L), .p9(H_MOVE_L), .p10(F_L),
        .p2(GND), .p3(GND), .p1(), .p5(GND), .p6(GND), .p4(), .p11(GND), .p12(GND), .p13()
    );

    // ---- section 3: H edges and the frame pulse ---------------------------------
    wire L11_11, L11_8, L11_3, L11_6, L10_11, L10_6, L10_3, L10_8;
    wire R_OK_R, L_OK_R, R_OK_L, L_OK_L, FRAME_R, FRAME_L;
    wire HLIM_LEFT_n = Hc_n[LIMIT_LEFT_CELL], HLIM_RIGHT_n = Hc_n[LIMIT_RIGHT_CELL];
    // inertial delay: a pulse shorter than the delay never reaches the output
    wire #(CAP_FILTER_NS) HLIM_LEFT_n_C = HLIM_LEFT_n;
    wire #(CAP_FILTER_NS) HLIM_RIGHT_n_C = HLIM_RIGHT_n;
    wire HLIM_LEFT_n_L  = LEFT_CAPS ? HLIM_LEFT_n_C : HLIM_LEFT_n;
    wire HLIM_RIGHT_n_L = LEFT_CAPS ? HLIM_RIGHT_n_C : HLIM_RIGHT_n;

    ttl_7400 L11 (
        .p12(HLIM_LEFT_n_C), .p13(HLIM_LEFT_n_C), .p11(L11_11),
        .p10(L11_11), .p9(G_MAN_R), .p8(L11_8),
        .p1(HLIM_RIGHT_n_C), .p2(HLIM_RIGHT_n_C), .p3(L11_3),
        .p4(L11_3), .p5(G_MAN_R), .p6(L11_6)
    );
    ttl_7400 L10 (
        .p12(HLIM_LEFT_n_L), .p13(HLIM_LEFT_n_L), .p11(L10_11),
        .p5(L10_11), .p4(G_MAN_L), .p6(L10_6),
        .p1(HLIM_RIGHT_n_L), .p2(HLIM_RIGHT_n_L), .p3(L10_3),
        .p10(L10_3), .p9(G_MAN_L), .p8(L10_8)
    );
    // edge latch inputs: pulses shorter than the latch's minimum never set it
    wire #(LATCH_MIN_PULSE_NS) L11_8_P = L11_8, L11_6_P = L11_6;
    wire #(LATCH_MIN_PULSE_NS) L10_6_P = L10_6, L10_8_P = L10_8;
    ttl_74279 J11 (
        .p11(RIGHT_n_R), .p12(RST1_n), .p10(L11_8_P), .p9(R_OK_R),
        .p2(LEFT_n_R), .p3(RST1_n), .p1(L11_6_P), .p4(L_OK_R),
        .p6(OPEN), .p5(OPEN), .p7(), .p15(OPEN), .p14(OPEN), .p13()
    );
    ttl_74279 K11 (
        .p11(RIGHT_n_L), .p12(RST1_n), .p10(L10_6_P), .p9(R_OK_L),
        .p2(LEFT_n_L), .p3(RST1_n), .p1(L10_8_P), .p4(L_OK_L),
        .p6(OPEN), .p5(OPEN), .p7(), .p15(OPEN), .p14(OPEN), .p13()
    );
    ttl_74107 #(.INIT1(1'b1), .INIT2(1'b1)) M10 (
        .p1(P), .p4(GND), .p12(V1_n), .p13(V_RESET_n), .p3(), .p2(FRAME_L),
        .p8(P), .p11(GND), .p9(V1_n), .p10(V_RESET_n), .p5(), .p6(FRAME_R)
    );
    ttl_7410 J10 (
        .p3(FRAME_R), .p4(R_OK_R), .p5(L_OK_R), .p6(J10_6),
        .p11(FRAME_L), .p10(R_OK_L), .p9(L_OK_L), .p8(J10_8),
        .p1(GND), .p2(GND), .p13(GND), .p12()
    );

    // ---- section 4: H counters, windows, start --------------------------------------
    wire M7_RCO, L7_RCO, M8_RCO, L8_RCO, H_LOAD_n_R, H_LOAD_n_L, H_START_R, H_START_L;

    ttl_74161 M7 (
        .p1(H_START_R), .p2(CLK), .p3(PRESET_A_R), .p4(PRESET_B_R), .p5(GND), .p6(P),
        .p7(P), .p10(P), .p9(H_LOAD_n_R),
        .p14(HPOS_R[0]), .p13(HPOS_R[1]), .p12(HPOS_R[2]), .p11(HPOS_R[3]), .p15(M7_RCO)
    );
    ttl_74161 L7 (
        .p1(H_START_R), .p2(CLK), .p3(P), .p4(P), .p5(GND), .p6(GND),
        .p7(M7_RCO), .p10(P), .p9(H_LOAD_n_R),
        .p14(HPOS_R[4]), .p13(HPOS_R[5]), .p12(HPOS_R[6]), .p11(HPOS_R[7]), .p15(L7_RCO)
    );
    ttl_74161 M8 (
        .p1(H_START_L), .p2(CLK), .p3(PRESET_A_L), .p4(PRESET_B_L), .p5(GND), .p6(P),
        .p7(P), .p10(P), .p9(H_LOAD_n_L),
        .p14(HPOS_L[0]), .p13(HPOS_L[1]), .p12(HPOS_L[2]), .p11(HPOS_L[3]), .p15(M8_RCO)
    );
    ttl_74161 L8 (
        .p1(H_START_L), .p2(CLK), .p3(P), .p4(P), .p5(GND), .p6(GND),
        .p7(M8_RCO), .p10(P), .p9(H_LOAD_n_L),
        .p14(HPOS_L[4]), .p13(HPOS_L[5]), .p12(HPOS_L[6]), .p11(HPOS_L[7]), .p15(L8_RCO)
    );
    ttl_74107 L9 (
        .p1(P), .p4(P), .p12(L8_RCO), .p13(H_START_L), .p3(HPOS_L[8]), .p2(),
        .p8(P), .p11(P), .p9(L7_RCO), .p10(H_START_R), .p5(HPOS_R[8]), .p6()
    );
    ttl_7420 K7 (
        .p9(M7_RCO), .p13(L7_RCO), .p10(HPOS_R[8]), .p12(HPOS_R[8]), .p8(H_LOAD_n_R),
        .p1(HPOS_R[8]), .p2(HPOS_R[7]), .p4(HPOS_R[6]), .p5(HPOS_R[5]), .p6(H_WINDOW_R_n)
    );
    ttl_7420 K8 (
        .p9(M8_RCO), .p13(L8_RCO), .p10(HPOS_L[8]), .p12(HPOS_L[8]), .p8(H_LOAD_n_L),
        .p1(HPOS_L[8]), .p2(HPOS_L[7]), .p4(HPOS_L[6]), .p5(HPOS_L[5]), .p6(H_WINDOW_L_n)
    );
    wire V_SLOT, L2_6;
    ttl_7404 J7 (    // gates 3, 4, 5; gate 2 (/16V) is in the timing reference
        .p5(H_WINDOW_R_n), .p6(H_WINDOW_R),
        .p9(H_WINDOW_L_n), .p8(H_WINDOW_L),
        .p11(L2_6), .p10(V_SLOT),
        .p1(GND), .p2(), .p3(GND), .p4(), .p13(GND), .p12()
    );
    ttl_7474 M11 (    // /PR 4 not drawn, /PR 10 an unconnected stub: both float high
        .p2(RST_n), .p3(Hc_n[START_CELL_L]), .p1(RST_n), .p4(OPEN), .p5(H_START_L), .p6(),
        .p12(RST_n), .p11(Hc_n[9]), .p13(RST_n), .p10(OPEN), .p9(H_START_R), .p8()
    );

    // ---- section 5: V control, V edges, G -----------------------------------------
    wire V_MOVE_R, V_MOVE_L, ROW_STILL_R, ROW_STILL_L;
    wire TOP_R, BOTTOM_R, TOP_L, BOTTOM_L, D_OK_R, U_OK_R, D_OK_L, U_OK_L;

    ttl_7400 L12 (
        .p5(DOWN_n_R), .p4(UP_n_R), .p6(V_MOVE_R),
        .p9(DOWN_n_L), .p10(UP_n_L), .p8(V_MOVE_L),
        .p1(G_R), .p2(G_R), .p3(ROW_STILL_R),
        .p12(G_L), .p13(G_L), .p11(ROW_STILL_L)       // trace U5: written L11
    );
    ttl_7400 O13 (
        .p2(V_BL), .p1(G_MAN_R), .p3(TOP_R),
        .p5(V256), .p4(G_MAN_R), .p6(BOTTOM_R),
        .p13(V_BL), .p12(G_MAN_L), .p11(TOP_L),
        .p10(V256), .p9(G_MAN_L), .p8(BOTTOM_L)
    );
    ttl_74279 L13 (
        .p2(DOWN_n_R), .p3(RST1_n), .p1(TOP_R), .p4(D_OK_R),
        .p11(UP_n_R), .p12(RST1_n), .p10(BOTTOM_R), .p9(U_OK_R),
        .p6(OPEN), .p5(OPEN), .p7(), .p15(OPEN), .p14(OPEN), .p13()
    );
    ttl_74279 M12 (
        .p2(DOWN_n_L), .p3(RST1_n), .p1(TOP_L), .p4(D_OK_L),
        .p11(UP_n_L), .p12(RST1_n), .p10(BOTTOM_L), .p9(U_OK_L),
        .p6(OPEN), .p5(OPEN), .p7(), .p15(OPEN), .p14(OPEN), .p13()
    );
    ttl_7420 M13 (
        .p12(V_MOVE_R), .p10(D_OK_R), .p9(U_OK_R), .p13(HIT5_n), .p8(G_R),
        .p1(V_MOVE_L), .p2(D_OK_L), .p4(U_OK_L), .p5(HIT5_n), .p6(G_L)
    );

    // ---- section 6: V preset rows and diodes -------------------------------------
    wire ROW_DN_R, ROW_UP_R, ROW_DN_L, ROW_UP_L;
    tri1 PRE_A_R, PRE_B_R, PRE_C_R, PRE_A_L, PRE_B_L, PRE_C_L;   // O11 / O12, 15 kOhm

    ttl_7432 N13 (
        .p10(DOWN_n_R), .p9(G_R), .p8(ROW_DN_R),
        .p12(G_R), .p13(UP_n_R), .p11(ROW_UP_R),
        .p4(DOWN_n_L), .p5(G_L), .p6(ROW_DN_L),
        .p2(G_L), .p1(UP_n_L), .p3(ROW_UP_L)
    );
    // right player: five diodes
    diode DR1 (.anode(PRE_B_R), .cathode(ROW_DN_R));
    diode DR2 (.anode(PRE_C_R), .cathode(ROW_DN_R));
    diode DR3 (.anode(PRE_A_R), .cathode(ROW_STILL_R));
    diode DR4 (.anode(PRE_C_R), .cathode(ROW_STILL_R));
    diode DR5 (.anode(PRE_C_R), .cathode(ROW_UP_R));
    // left player: five diodes
    diode DL1 (.anode(PRE_B_L), .cathode(ROW_DN_L));
    diode DL2 (.anode(PRE_C_L), .cathode(ROW_DN_L));
    diode DL3 (.anode(PRE_A_L), .cathode(ROW_STILL_L));
    diode DL4 (.anode(PRE_C_L), .cathode(ROW_STILL_L));
    diode DL5 (.anode(PRE_C_L), .cathode(ROW_UP_L));

    // ---- section 7: V counters, windows, start ---------------------------------------
    wire O8_RCO, N8_RCO, O9_RCO, N9_RCO, V_LOAD_n_R, V_LOAD_n_L, V_START_R, V_START_L;
    wire O7_6, O7_8;

    ttl_74161 O8 (
        .p1(V_START_R), .p2(H_BL), .p3(PRE_A_R), .p4(PRE_B_R), .p5(PRE_C_R), .p6(P),
        .p7(P), .p10(V_BL_n), .p9(V_LOAD_n_R),
        .p14(VPOS_R[0]), .p13(VPOS_R[1]), .p12(VPOS_R[2]), .p11(VPOS_R[3]), .p15(O8_RCO)
    );
    ttl_74161 N8 (
        .p1(V_START_R), .p2(H_BL), .p3(GND), .p4(GND), .p5(GND), .p6(GND),
        .p7(O8_RCO), .p10(P), .p9(V_LOAD_n_R),
        .p14(VPOS_R[4]), .p13(VPOS_R[5]), .p12(VPOS_R[6]), .p11(VPOS_R[7]), .p15(N8_RCO)
    );
    ttl_74161 O9 (
        .p1(V_START_L), .p2(H_BL), .p3(PRE_A_L), .p4(PRE_B_L), .p5(PRE_C_L), .p6(P),
        .p7(P), .p10(V_BL_n), .p9(V_LOAD_n_L),
        .p14(VPOS_L[0]), .p13(VPOS_L[1]), .p12(VPOS_L[2]), .p11(VPOS_L[3]), .p15(O9_RCO)
    );
    ttl_74161 N9 (
        .p1(V_START_L), .p2(H_BL), .p3(GND), .p4(GND), .p5(GND), .p6(GND),
        .p7(O9_RCO), .p10(P), .p9(V_LOAD_n_L),
        .p14(VPOS_L[4]), .p13(VPOS_L[5]), .p12(VPOS_L[6]), .p11(VPOS_L[7]), .p15(N9_RCO)
    );
    ttl_7400 O10 (
        .p9(O8_RCO), .p10(N8_RCO), .p8(V_LOAD_n_R),
        .p4(V_WINDOW_R_n), .p5(V_WINDOW_R_n), .p6(V_WINDOW_R),
        .p12(O9_RCO), .p13(N9_RCO), .p11(V_LOAD_n_L),
        .p1(V_WINDOW_L_n), .p2(V_WINDOW_L_n), .p3(V_WINDOW_L)
    );
    ttl_7420 N10 (
        .p1(VPOS_R[4]), .p2(VPOS_R[5]), .p4(VPOS_R[6]), .p5(VPOS_R[7]), .p6(V_WINDOW_R_n),
        .p9(VPOS_L[4]), .p10(VPOS_L[5]), .p12(VPOS_L[6]), .p13(VPOS_L[7]), .p8(V_WINDOW_L_n)
    );
    ttl_7474 M9 (
        .p2(RST_n), .p1(RST_n), .p4(P), .p3(O7_6), .p5(V_START_R), .p6(),
        .p12(RST_n), .p13(RST_n), .p10(P), .p11(O7_8), .p9(V_START_L), .p8()
    );
    ttl_7427 O7 (
        .p4(V_SLOT), .p5(V_SLOT), .p3(START_R_16V_INVERTED ? V16_n : V16), .p6(O7_6),
        .p9(V_SLOT), .p10(V_SLOT), .p11(V16), .p8(O7_8),
        .p1(GND), .p2(GND), .p13(GND), .p12()
    );
    ttl_7486 L2 (    // gate 2 only; the gunman section uses gates 3 and 4
        .p5(V128), .p4(V64), .p6(L2_6),
        .p1(GND), .p2(GND), .p3(), .p9(GND), .p10(GND), .p8(), .p12(GND), .p13(GND), .p11()
    );

endmodule

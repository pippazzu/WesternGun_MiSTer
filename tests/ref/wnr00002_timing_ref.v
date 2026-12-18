// Pin-wired reference: WNR00002 timing chain, IC by IC, pin by pin.
// Trace: docs/trace/WNR00002_TIMING_TRACE.md (sections 1-5).
//
// Built from the trace's net tables only, independently of
// rtl/wnr00002_timing.v, for the comparison testbench.
//
// Not simulated: the crystal oscillator (E2 sections 5->6 and 3->4, the
// 330 ohm resistors, 0.1 uF, 100 pF and the crystal). The testbench drives
// OSC_B, the node that feeds the E2 9->8 buffer.

`timescale 1ns/1ps

module wnr00002_timing_ref (
    input  wire       OSC_B,
    output wire       CLK,
    output wire [8:0] H,
    output wire [8:0] V,
    output wire       H8_n, H256_n, V1_n, V4_n, V8_n, V16_n, V256_n,
    output wire       H_RESET, H_RESET_n, V_RESET, V_RESET_n,
    output wire       H_BL, H_BL_n, V_BL, V_BL_n,
    output wire       H_SYNC_n, V_SYNC_n, COMP_SYNC, COMP_SYNC_n, COMP_SYNC_R_n
);
    wire P = 1'b1;   // pulled-up logic high
    wire GND = 1'b0; // inputs of gates used elsewhere on the board

    wire OSC_CLK, H_TC, H_80, F3_11, V_TC;

    // --- section 1: oscillator buffer and clock divider --------------------
    ttl_7404 E2 (
        .p5(GND),   .p6(),          // oscillator, not simulated
        .p3(GND),   .p4(),          // oscillator, not simulated
        .p9(OSC_B), .p8(OSC_CLK),
        .p11(H[3]), .p10(H8_n),
        .p1(V[2]),  .p2(V4_n),
        .p13(V[0]), .p12(V1_n)
    );

    ttl_74107 E3 (
        // FF1: 256H
        .p1(P), .p4(P), .p12(H[7]), .p13(H_RESET_n), .p3(H[8]), .p2(H256_n),
        // FF2: CLK = OSC_CLK / 2
        .p8(P), .p11(P), .p9(OSC_CLK), .p10(P), .p5(CLK), .p6()
    );

    // --- section 2: H counter ----------------------------------------------
    ttl_7493 G2 (
        .p14(CLK), .p1(H[0]), .p2(H_RESET), .p3(H_RESET),
        .p12(H[0]), .p9(H[1]), .p8(H[2]), .p11(H[3])
    );

    ttl_7493 G3 (
        .p14(H[3]), .p1(H[4]), .p2(H_RESET), .p3(H_RESET),
        .p12(H[4]), .p9(H[5]), .p8(H[6]), .p11(H[7])
    );

    // --- section 3: H reset, H blank, H sync -------------------------------
    ttl_7430 F2 (
        .p1(H[8]), .p2(H[7]), .p3(P), .p4(H[6]), .p5(H[1]), .p6(H[2]),
        .p11(P), .p12(P), .p8(H_TC)
    );

    ttl_7474 #(.INIT1(1'b1), .INIT2(1'b1)) H4 (
        // FF1: V reset
        .p1(P), .p2(V_TC), .p3(H_RESET), .p4(P), .p5(V_RESET_n), .p6(V_RESET),
        // FF2: H reset
        .p13(P), .p12(H_TC), .p11(CLK), .p10(P), .p9(H_RESET_n), .p8(H_RESET)
    );

    ttl_7400 F3 (
        .p1(H[4]),      .p2(H[6]),  .p3(H_80),
        .p4(H[5]),      .p5(H_BL),  .p6(H_SYNC_n),
        .p9(H_RESET_n), .p10(F3_11), .p8(H_BL),
        .p12(H_80),     .p13(H_BL), .p11(F3_11)
    );

    ttl_7400 I3 (
        .p1(GND), .p2(GND), .p3(),          // gate 1: unused (pin audit)
        .p4(GND), .p5(GND), .p6(),          // gate 2: footsteps L, in the gunman reference
        .p9(H_BL), .p10(H_BL), .p8(H_BL_n),
        .p12(COMP_SYNC), .p13(COMP_SYNC), .p11(COMP_SYNC_n)
    );

    // --- section 4: V counter and V reset ----------------------------------
    ttl_7493 G5 (
        .p14(H_RESET), .p1(V[0]), .p2(V_RESET), .p3(V_RESET),
        .p12(V[0]), .p9(V[1]), .p8(V[2]), .p11(V[3])
    );

    ttl_7493 G4 (
        .p14(V[3]), .p1(V[4]), .p2(V_RESET), .p3(V_RESET),
        .p12(V[4]), .p9(V[5]), .p8(V[6]), .p11(V[7])
    );

    ttl_74107 I4 (
        // FF1: 256V
        .p1(P), .p4(P), .p12(V[7]), .p13(V_RESET_n), .p3(V[8]), .p2(V256_n),
        // FF2: not in this section
        .p8(GND), .p11(GND), .p9(GND), .p10(GND), .p5(), .p6()
    );

    ttl_7410 H5 (
        .p1(V[0]), .p2(V[8]), .p13(V[2]), .p12(V_TC),
        .p3(V[3]), .p4(V[3]), .p5(V[3]),  .p6(V8_n),
        .p9(V[2]), .p10(V8_n), .p11(V_BL), .p8(V_SYNC_n)
    );

    // --- section 5: V blank, V sync, composite sync ------------------------
    ttl_7427 I6 (
        .p1(V_BL), .p2(V_BL), .p13(V_RESET), .p12(V_BL_n),
        .p3(GND), .p4(GND), .p5(GND), .p6(),
        .p9(GND), .p10(GND), .p11(GND), .p8()
    );

    ttl_7427 H7 (
        .p1(V[4]), .p2(V[4]), .p13(V_BL_n), .p12(V_BL),
        .p3(GND), .p4(GND), .p5(GND), .p6(),
        .p9(GND), .p10(GND), .p11(GND), .p8()
    );

    ttl_7404 J7 (
        .p3(V[4]), .p4(V16_n),
        .p1(GND), .p2(), .p5(GND), .p6(), .p9(GND), .p8(),
        .p11(GND), .p10(), .p13(GND), .p12()
    );

    ttl_7486 L2 (
        .p1(V_SYNC_n), .p2(H_SYNC_n), .p3(COMP_SYNC),
        .p4(GND), .p5(GND), .p6(), .p9(GND), .p10(GND), .p8(),
        .p12(GND), .p13(GND), .p11()
    );

    // Undesignated inverter (trace U2). Not an identified part.
    assign #1 COMP_SYNC_R_n = ~COMP_SYNC;

endmodule

// Taito Western Gun (G-92), main PCB
// Sheet WNR00002 "Hit & Gunman Positions", top left ("H-SYC", "V-SYC"):
// clock divider, H and V counters, H/V reset, blanks and syncs.
// Trace: docs/trace/WNR00002_TIMING_TRACE.md
// Logic notes: docs/TIMING_LOGIC.md
//
// The board's ripple counters and asynchronous clears are modelled as one
// synchronous circuit stepped once per crystal half-pixel:
//
//   ce_osc   one pulse per falling edge of OSC_CLK (E2 pin 8, 14.314 MHz).
//            E3 FF2 toggles on each, so CLK falls on every other ce_osc
//            (clk_fall: the 7493s count) and rises on the ones in between
//            (clk_rise: H4 FF2 samples F2).
//
// Every output is the value the board settles to between two OSC_CLK edges.
// The crystal oscillator itself (E2 sections 5-6 and 3-4) is not modelled.
//
// Names follow the sheet: 1(H) is H[0] ... 256(H) is H[8], and the same for V;
// a trailing _n is the sheet's overbar.

`timescale 1ns/1ps

module wnr00002_timing (
    input  wire       clk,        // system clock
    input  wire       ce_osc,     // OSC_CLK falling edge, 14.314 MHz

    output reg        CLK = 1'b1, // E3 pin 5, 7.157 MHz pixel clock
    output wire       clk_fall,   // with ce_osc: CLK falls on this tick
    output wire       clk_rise,   // with ce_osc: CLK rises on this tick

    output wire [8:0] H,          // 1(H) .. 256(H): G2, G3, E3 FF1
    output wire [8:0] V,          // 1(V) .. 256(V): G5, G4, I4 FF1
    output wire       H8_n,       // E2 pin 10
    output wire       H256_n,     // E3 pin 2
    output wire       V1_n,       // E2 pin 12
    output wire       V4_n,       // E2 pin 2
    output wire       V8_n,       // H5 pin 6
    output wire       V16_n,      // J7 pin 4
    output wire       V256_n,     // I4 pin 2

    output wire       H_RESET,    // H4 pin 8
    output wire       H_RESET_n,  // H4 pin 9
    output wire       V_RESET,    // H4 pin 6
    output wire       V_RESET_n,  // H4 pin 5

    output wire       H_BL,       // F3 pin 8
    output wire       H_BL_n,     // I3 pin 8
    output wire       V_BL,       // H7 pin 12
    output wire       V_BL_n,     // I6 pin 12

    output wire       H_SYNC_n,   // F3 pin 6
    output wire       V_SYNC_n,   // H5 pin 8
    output wire       COMP_SYNC,  // L2 pin 3
    output wire       COMP_SYNC_n,   // I3 pin 11
    output wire       COMP_SYNC_R_n  // undesignated inverter (trace U2)
);

    assign clk_fall = ce_osc &  CLK;
    assign clk_rise = ce_osc & ~CLK;

    // ---- state -------------------------------------------------------------
    // The board has no power-on reset; it locks within a frame from any state.
    // This model starts on the first tick of a frame: CLK has just risen and
    // H4 has just set both H-RESET and V-RESET.
    reg [8:0] hcount = 9'd0;     // G2 (1H-8H), G3 (16H-128H), E3 FF1 (256H)
    reg [8:0] vcount = 9'd0;     // G5 (1V-8V), G4 (16V-128V), I4 FF1 (256V)
    reg       h4_ff2_q = 1'b0;   // H4 FF2 Q = /H-RESET
    reg       h4_ff1_q = 1'b0;   // H4 FF1 Q = /V-RESET
    reg       h_bl_latch = 1'b1; // F3 gates 3-4 cross-coupled pair
    reg       v_bl_latch = 1'b1; // I6 / H7 cross-coupled pair

    assign H = hcount;
    assign V = vcount;

    // ---- decoders ------------------------------------------------------------
    // F2 (7430): 256H 128H 64H 4H 2H -> low at count 454 (1H is not decoded)
    wire H_TC_n = ~(H[8] & H[7] & H[6] & H[2] & H[1]);
    // H5 gate 1 (7410): 256V 4V 1V -> low at line 261
    wire V_TC_n = ~(V[8] & V[2] & V[0]);

    assign H_RESET_n = h4_ff2_q;
    assign H_RESET   = ~h4_ff2_q;
    assign V_RESET_n = h4_ff1_q;
    assign V_RESET   = ~h4_ff1_q;

    // H-RESET edges, both made by H4 FF2 on a CLK rising edge
    wire h_reset_rise = clk_rise &  h4_ff2_q & ~H_TC_n;
    wire h_reset_fall = clk_rise & ~h4_ff2_q &  H_TC_n;

    always @(posedge clk) if (ce_osc) begin
        CLK <= ~CLK;                               // E3 FF2, J = K = P

        // H counter: counts on CLK falling, cleared while H-RESET is high.
        // H-RESET clears it the moment it rises (R0 pins are asynchronous).
        if (h_reset_rise)
            hcount <= 9'd0;
        else if (clk_fall && !H_RESET)
            hcount <= hcount + 9'd1;

        // H4 FF2: D = F2, clocked by CLK rising
        if (clk_rise)
            h4_ff2_q <= H_TC_n;

        // V counter: counts on H-RESET falling, cleared while V-RESET is high.
        // H4 FF1: D = H5 gate 1, clocked by H-RESET rising; V-RESET clears the
        // counter the moment it rises.
        if (h_reset_rise) begin
            h4_ff1_q <= V_TC_n;
            if (!V_TC_n)
                vcount <= 9'd0;
        end else if (h_reset_fall && !V_RESET)
            vcount <= vcount + 9'd1;
    end

    // ---- blank latches -----------------------------------------------------
    // The cross-coupled gates are written as their settled value; the registers
    // only hold the latch state from one tick to the next.
    //
    // F3 gate 1: H_80 = NAND(16H, 64H), low from count 80
    // F3 gate 4: pin 11 = NAND(H_80, H-BL)
    // F3 gate 3: H-BL = NAND(/H-RESET, pin 11)
    //   -> set by /H-RESET low (count 0), cleared by H_80 low
    wire H_80 = ~(H[4] & H[6]);
    assign H_BL   = ~H_RESET_n | (H_80 & h_bl_latch);
    assign H_BL_n = ~H_BL;                         // I3 gate 3

    // I6 gate 1: /V-BL = NOR(V-BL, V-BL, V-RESET)
    // H7 gate 1: V-BL  = NOR(16V, 16V, /V-BL)
    //   -> set by V-RESET (line 0), cleared by 16V
    assign V_BL   = ~V[4] & (V_RESET | v_bl_latch);
    assign V_BL_n = ~(V_BL | V_RESET);

    always @(posedge clk) begin
        h_bl_latch <= H_BL;
        v_bl_latch <= V_BL;
    end

    // ---- inverters -----------------------------------------------------------
    assign H8_n   = ~H[3];
    assign H256_n = ~H[8];
    assign V1_n   = ~V[0];
    assign V4_n   = ~V[2];
    assign V8_n   = ~V[3];                         // H5 gate 2, all inputs 8V
    assign V16_n  = ~V[4];
    assign V256_n = ~V[8];

    // ---- syncs ---------------------------------------------------------------
    assign H_SYNC_n  = ~(H[5] & H_BL);             // F3 gate 2: 32H, H-BL
    assign V_SYNC_n  = ~(V[2] & V8_n & V_BL);      // H5 gate 3: 4V, /8V, V-BL
    assign COMP_SYNC = V_SYNC_n ^ H_SYNC_n;        // L2 gate 1
    assign COMP_SYNC_n   = ~COMP_SYNC;             // I3 gate 4
    // Stand-in, not original circuitry: the sheet draws an inverter with no
    // designator or pins (trace U2).
    assign COMP_SYNC_R_n = ~COMP_SYNC;

endmodule

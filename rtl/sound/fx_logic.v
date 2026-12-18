// The TTL parts of WNR00001 (model/sound/logic.py): the input edges once a sample, the
// 74107 toggles (pins 7, 8), the 74121 one-shots (pins 10, 12) as counters of samples, and
// the clamp and switch controls. As the earlier sound_logic.v.
`timescale 1ns/1ps
`default_nettype none
`include "fx_gen.vh"

module fx_logic (
    input  wire       clk,
    input  wire       rst,               // power-on: the pins as they are, no edges
    input  wire       step,              // one sample with `pins`
    input  wire [7:0] pins,              // bit i: pin 6 + i
    output reg        q_left = `FX_Q_LEFT0,    // 74107 FF2, FF1
    output reg        q_right = `FX_Q_RIGHT0,
    output reg        gun = 1'b0,        // IC6, IC7 (switches A, B)
    output reg        scream = 1'b0,
    output reg  [7:0] lv = 8'd0          // the pins of the last step
);
    reg [7:0] prev = 8'd0;
    reg [15:0] rem6 = 0, rem7 = 0;
    wire r7  = pins[1] && !prev[1];
    wire r8  = pins[2] && !prev[2];
    wire r10 = pins[4] && !prev[4];
    wire r12 = pins[6] && !prev[6];
    wire [15:0] n6 = (rem6 == 0 && r10) ? `FX_IC6_SAMPLES : rem6;
    wire [15:0] n7 = (rem7 == 0 && r12) ? `FX_IC7_SAMPLES : rem7;

    always @(posedge clk) begin
        if (rst) begin
            prev <= pins; lv <= pins;
            q_left <= `FX_Q_LEFT0; q_right <= `FX_Q_RIGHT0;
            gun <= 1'b0; scream <= 1'b0;
            rem6 <= 0; rem7 <= 0;
        end else if (step) begin
            prev <= pins;
            lv <= pins;
            if (r7) q_left <= !q_left;
            if (r8) q_right <= !q_right;
            gun <= n6 != 0;
            rem6 <= (n6 != 0) ? n6 - 1'b1 : 16'd0;
            scream <= n7 != 0;
            rem7 <= (n7 != 0) ? n7 - 1'b1 : 16'd0;
        end
    end
endmodule

`default_nettype wire

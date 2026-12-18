// The TTL parts of WNR00001 (model/sound/logic.py): input edges once per sample, the 74107
// toggles (pins 7, 8), the 74121 one-shots (pins 10, 12) as counters of IC6_SAMPLES and
// IC7_SAMPLES samples, and the switch and clamp controls.
`timescale 1ns/1ps
`include "sound_blocks.vh"
module sound_logic (
    input  wire clk,
    input  wire rst,                 // power-on: the pins as they are, no edges
    input  wire step,                // one sample with pins
    input  wire [7:0] pins,          // bit i: pin 6 + i
    output reg  q_left, q_right,     // 74107 FF2, FF1
    output reg  gun, scream,         // IC6, IC7 outputs (switches A, B)
    output reg  [7:0] lv             // the pins of the last step
);
    reg [7:0] prev;
    integer rem6, rem7;
    reg r7, r8, r10, r12;

    always @(posedge clk) begin
        if (rst) begin
            prev <= pins; lv <= pins;
            q_left <= 1'b0; q_right <= 1'b0;     // the reference's power-on states
            gun <= 1'b0; scream <= 1'b0;
            rem6 = 0; rem7 = 0;
        end else if (step) begin
            r7 = pins[1] && !prev[1];
            r8 = pins[2] && !prev[2];
            r10 = pins[4] && !prev[4];
            r12 = pins[6] && !prev[6];
            prev <= pins;
            lv <= pins;
            if (r7) q_left <= !q_left;
            if (r8) q_right <= !q_right;
            if (rem6 == 0 && r10) rem6 = `IC6_SAMPLES;
            if (rem6 != 0) begin rem6 = rem6 - 1; gun <= 1'b1; end else gun <= 1'b0;
            if (rem7 == 0 && r12) rem7 = `IC7_SAMPLES;
            if (rem7 != 0) begin rem7 = rem7 - 1; scream <= 1'b1; end else scream <= 1'b0;
        end
    end
endmodule

// The sound board on the fixed-point cores (rtl/sound/fx_board.v) for a synthesis of its
// own (tests/sound/fx/synth.sh): pins and the step from registers, the output ports
// folded into a few outputs so none of the board is optimised away.
`timescale 1ns/1ps
`include "fx_gen.vh"
module fx_synth_top (
    input  wire       clk,
    input  wire       rst_in, step_in,
    input  wire [7:0] pins_in,
    output reg  [7:0] o,
    output reg        ready_o
);
    reg rst, step;
    reg [7:0] pins;
    wire ready;
    wire signed [51:0] p5;
    wire [`FX_NOUT_ALL*52-1:0] outs;
    always @(posedge clk) begin rst <= rst_in; step <= step_in; pins <= pins_in; end
    fx_board board (.clk(clk), .rst(rst), .step(step), .pins(pins), .noise_en(1'b1),
                    .probe_m(52'sd0), .probe_f({6{52'd0}}), .ready(ready), .p5(p5),
                    .outs(outs), .cycles());
    integer i;
    reg [51:0] f;
    always @(posedge clk) begin
        f = p5;
        for (i = 0; i < `FX_NOUT_ALL; i = i + 1) f = f ^ outs[i*52 +: 52];
        o <= f[7:0] ^ f[15:8] ^ f[23:16] ^ f[31:24] ^ f[39:32] ^ f[47:40] ^ {4'd0, f[51:48]};
        ready_o <= ready;
    end
endmodule

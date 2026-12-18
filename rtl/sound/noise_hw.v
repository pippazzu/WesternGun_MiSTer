// The noise at TR2's collector (model/sound/twin/noise_hw.py), bit for bit: a 64-bit
// xorshift; each value the sum of twelve 16-bit uniforms minus their mean; a new value
// whenever the position passes NOISE_DEN (steps of NOISE_STEP 24ths); linear
// interpolation, the scale and the high-pass in exact integers, each rounded once.
`timescale 1ns/1ps
`include "sound_blocks.vh"
module noise_hw (
    input  wire clk,
    input  wire rst,
    input  wire step,                    // one sample
    input  wire enable,                  // 0: the scenario has no noise (scale 0)
    output reg  signed [63:0] noise_c    // NOISE_DC + the noise, fixed point
);
    reg [63:0] state;
    reg signed [31:0] p0, p1;
    integer k;
    reg signed [63:0] x_prev, y_prev;

    function automatic [63:0] xorshift(input [63:0] x);
        reg [63:0] v;
        begin
            v = x ^ (x << 13);
            v = v ^ (v >> 7);
            xorshift = v ^ (v << 17);
        end
    endfunction

    // one value: three generator steps, twelve 16-bit uniforms; returns {state, value}
    function automatic [95:0] draw(input [63:0] x);
        reg [63:0] v;
        integer total, i;
        begin
            v = x; total = 0;
            for (i = 0; i < `NOISE_UNIFORMS / 4; i = i + 1) begin
                v = xorshift(v);
                total = total + v[15:0] + v[31:16] + v[47:32] + v[63:48];
            end
            total = total - `NOISE_UNIFORMS * 65535 / 2;
            draw = {v, total[31:0]};
        end
    endfunction

    function automatic signed [127:0] round_shift(input signed [127:0] acc, input integer sh);
        round_shift = (sh > 0) ? (acc + (128'sd1 <<< (sh - 1))) >>> sh : acc <<< (-sh);
    endfunction

    reg [95:0] dv;
    reg signed [63:0] x24, x, yv;
    reg signed [127:0] w1, w2;
    always @(posedge clk) begin
        if (rst) begin
            dv = draw(`NOISE_SEED); p0 = dv[31:0];
            dv = draw(dv[95:32]);   p1 = dv[31:0];
            state = dv[95:32];
            k = 0; x_prev = 0; y_prev = 0;
            noise_c <= `NOISE_DC;
        end else if (step) begin
            k = k + `NOISE_STEP;
            while (k > `NOISE_DEN) begin
                k = k - `NOISE_DEN;
                dv = draw(state);
                state = dv[95:32];
                p0 = p1; p1 = dv[31:0];
            end
            x24 = `NOISE_DEN * p0 + k * (p1 - p0);
            w1 = x24;
            w1 = w1 * `NOISE_SCALE;
            x = enable ? round_shift(w1, `NOISE_SCALE_SHIFT) : 64'sd0;
            w1 = x - x_prev;
            w2 = y_prev;
            w1 = w1 * `NOISE_B + w2 * `NOISE_A;
            yv = round_shift(w1, `NOISE_COEF_SHIFT);
            x_prev = x; y_prev = yv;
            noise_c <= `NOISE_DC + yv;
        end
    end
endmodule

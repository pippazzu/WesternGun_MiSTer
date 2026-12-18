// The noise at TR2's collector less its DC (model/sound/fixed/noise.py), bit for bit, in
// volts with 28 fraction bits: a 64-bit xorshift; each value the sum of twelve 16-bit
// uniforms less their mean; a new value whenever the position passes NOISE_DEN (steps of
// NOISE_STEP 24ths); linear interpolation, the scale and the high-pass in exact integers,
// each rounded once.
//
// A sample's value is made during the sample before (it does not depend on the board):
// `step` moves it to `noise`, where it stays for the sample, and starts the next one; busy
// until that is made (a few dozen clocks: one generator step a clock, the products over two
// clocks each). The first value is made at power-on. `enable` is taken as each value is
// made. Widths: a value is below 6 * 65535 in size, so x24 < 2^24, x24 * SCALE < 2^50,
// x < 2^40, and the high-pass output stays below |x - x_prev| * B / (2^26 - A) < 2^46.
`timescale 1ns/1ps
`default_nettype none
`include "fx_gen.vh"

(* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *)
module fx_noise (
    input  wire clk,
    input  wire step,                    // one sample: noise <= the next value
    input  wire enable,                  // 0: no noise (the scale 0)
    output reg  signed [51:0] noise = 0,
    output wire busy
);
    localparam integer MAXDRAW = `FX_NOISE_STEP / `FX_NOISE_DEN + 1;
    localparam integer NSTEP = `FX_NOISE_UNIFORMS / 4;       // generator steps a value
    localparam integer HALF = `FX_NOISE_UNIFORMS * 65535 / 2;

    function automatic [63:0] xorshift(input [63:0] x);
        reg [63:0] v;
        begin
            v = x ^ (x << 13);
            v = v ^ (v >> 7);
            xorshift = v ^ (v << 17);
        end
    endfunction

    // one value at elaboration (the power-on values): {state, value}
    function automatic [95:0] draw(input [63:0] x);
        reg [63:0] v;
        reg signed [31:0] total;
        integer i;
        begin
            v = x; total = 0;
            for (i = 0; i < NSTEP; i = i + 1) begin
                v = xorshift(v);
                total = total + v[15:0] + v[31:16] + v[47:32] + v[63:48];
            end
            total = total - HALF;
            draw = {v, total};
        end
    endfunction

    localparam [95:0] D0 = draw(`FX_NOISE_SEED);
    localparam [95:0] D1 = draw(D0[95:32]);
    localparam signed [26:0] SCALE = `FX_NOISE_SCALE, CA = `FX_NOISE_A, CB = `FX_NOISE_B;

    reg [63:0] state = D1[95:32];
    reg signed [31:0] p0 = D0[31:0], p1 = D1[31:0];
    reg signed [31:0] total = 0;
    reg [17:0] s4 = 0;                         // the last step's four uniforms
    reg [7:0] k = 0;
    reg [3:0] nd = 0, ns = 0;
    reg signed [47:0] x_prev = 0, x = 0;
    reg signed [55:0] y_prev = 0, y = 0;
    reg signed [21:0] dp = 0;                  // |p1 - p0| < 2^20
    reg signed [29:0] kdp = 0;
    reg signed [24:0] x24 = 0;                 // < 2^24
    reg signed [55:0] w = 0;
    reg signed [48:0] dx = 0;
    reg signed [55:0] ph_b = 0, ph_a = 0;      // the products' high halves (<< 24 to come)
    reg signed [55:0] pl_b = 0, pl_a = 0;
    reg signed [87:0] wb = 0, wa = 0;
    reg ready = 1'b0;

    wire [63:0] xs = xorshift(state);
    wire [17:0] xs4 = xs[15:0] + xs[31:16] + xs[47:32] + xs[63:48];

    localparam P_IDLE = 4'd0, P_POS = 4'd1, P_DRAWN = 4'd2, P_DRAW = 4'd3, P_DIF = 4'd4,
               P_KDP = 4'd5, P_X24 = 4'd6, P_W = 4'd7, P_X = 4'd8, P_DX = 4'd9, P_HP = 4'd10,
               P_HP2 = 4'd11, P_Y = 4'd12;
    reg [3:0] ph = P_POS;                      // power-on: make the first value
    assign busy = !ready;

    always @(posedge clk) begin
        case (ph)
        P_IDLE: ;
        P_POS: begin k <= k + `FX_NOISE_STEP; nd <= 0; ph <= P_DRAWN; end
        P_DRAWN:                               // a new value while k passes NOISE_DEN
            if (k > `FX_NOISE_DEN && nd < MAXDRAW) begin
                total <= 0; s4 <= 0; ns <= 0; ph <= P_DRAW;
            end else ph <= P_DIF;
        P_DRAW: begin                          // a generator step a clock, its sum the next
            total <= total + s4;
            if (ns != NSTEP) begin
                state <= xs; s4 <= xs4; ns <= ns + 1'b1;
            end else begin
                p0 <= p1; p1 <= total + s4 - HALF;
                k <= k - `FX_NOISE_DEN; nd <= nd + 1'b1;
                ph <= P_DRAWN;
            end
        end
        P_DIF: begin dp <= p1 - p0; ph <= P_KDP; end
        P_KDP: begin kdp <= $signed({1'b0, k}) * dp; ph <= P_X24; end
        P_X24: begin x24 <= `FX_NOISE_DEN * p0 + kdp; ph <= P_W; end
        P_W:   begin w <= x24 * SCALE; ph <= P_X; end
        P_X: begin
            x <= enable ? (w + (56'sd1 <<< (`FX_NOISE_SCALE_SHIFT - 1))) >>> `FX_NOISE_SCALE_SHIFT : 48'sd0;
            ph <= P_DX;
        end
        P_DX: begin dx <= x - x_prev; ph <= P_HP; end
        P_HP: begin                            // the products in halves of 24 bits
            ph_b <= $signed(dx[48:24]) * CB;     pl_b <= $signed({1'b0, dx[23:0]}) * CB;
            ph_a <= $signed(y_prev[48:24]) * CA; pl_a <= $signed({1'b0, y_prev[23:0]}) * CA;
            ph <= P_HP2;
        end
        P_HP2: begin
            wb <= ($signed({{32{ph_b[55]}}, ph_b}) <<< 24) + pl_b;
            wa <= ($signed({{32{ph_a[55]}}, ph_a}) <<< 24) + pl_a;
            ph <= P_Y;
        end
        P_Y: begin
            y <= (wb + wa + (88'sd1 <<< (`FX_NOISE_COEF_SHIFT - 1))) >>> `FX_NOISE_COEF_SHIFT;
            x_prev <= x;
            ready <= 1'b1; ph <= P_IDLE;
        end
        default: ph <= P_IDLE;
        endcase
        if (step && ready) begin               // the board takes the value; make the next
            noise <= y[51:0];
            y_prev <= y;
            ready <= 1'b0; ph <= P_POS;
        end
    end
endmodule

`default_nettype wire

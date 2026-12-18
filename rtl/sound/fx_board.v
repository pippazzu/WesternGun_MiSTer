// The WNR00001 sound board on fixed-point cores (model/sound/fixed/board.py), bit for bit.
//
// Nine cores (fx_core.v), each running its block's program once a sample: a core per
// ringing filter (F_fsl_a, F_fsl_b, F_fsr_a, F_fsr_b, F_pon, F_rock), the shot (S), the
// scream (G) and the mixer with the output (M); the logic (fx_logic.v) and the noise
// (fx_noise.v). A sample: the logic and the noise step (the noise's value was made during
// the sample before), and every core starts. The mixer
// takes the filters' outputs of the same sample (its `wait` holds until the filters are
// done); everything else it exchanges passes one sample late, through the x registers
// (the mixer's mix_b and load currents to the filters, the shot and the scream; the shot's
// and the scream's outputs to the mixer). When every core is done the x registers take
// the new values and p5 the output.
//
// The cores' instances, sizes and memory files come from model/sound/fixed/gen.py
// (fx_gen.vh, fx_cores.vh: build output).
//
// Values are volts with 28 fraction bits, currents amperes with 40 (isa.py's formats).
`timescale 1ns/1ps
`default_nettype none
`include "fx_gen.vh"

module fx_board (
    input  wire               clk,
    input  wire               rst,           // the logic at power-on: the pins as they are
    input  wire               step,          // one sample with `pins` (taken when ready)
    input  wire [7:0]         pins,          // bit i: pin 6 + i
    input  wire               noise_en,      // 0: no noise (the check's quiet scenarios)
    input  wire signed [51:0] probe_m,       // test currents (A, 40 fraction bits): the
    input  wire [6*52-1:0]    probe_f,       // mixer's base, each filter (fsl_a lowest)
    output wire               ready,
    output reg  signed [51:0] p5 = 0,        // pin 5 of the last sample (V, 28 fraction bits)
    output wire [`FX_NOUT_ALL*52-1:0] outs,  // every core's output ports (tests)
    output reg  [15:0]        cycles = 0     // clocks of the last sample, from start to done
);
    localparam S_IDLE = 1'b0, S_RUN = 1'b1;
    reg st = S_IDLE;
    wire noise_busy;
    assign ready = st == S_IDLE && !noise_busy;     // the noise's next value is made
    wire take = step && ready && !rst;

    // ---- logic and noise -------------------------------------------------------------------------
    wire q_left, q_right, gun, scream;
    wire [7:0] lv;
    fx_logic logic_ (.clk(clk), .rst(rst), .step(take), .pins(pins), .q_left(q_left), .q_right(q_right),
                     .gun(gun), .scream(scream), .lv(lv));
    wire signed [51:0] noise;
    fx_noise noise_ (.clk(clk), .step(take), .enable(noise_en), .noise(noise), .busy(noise_busy));

    // ---- the exchanged values, one sample late -------------------------------------------------
    reg signed [51:0] x_mix_b = `FX_X0_X_MIX_B, x_v_gun = `FX_X0_X_V_GUN, x_v_scr = `FX_X0_X_V_SCR;
    reg signed [51:0] il_fsl_a = `FX_X0_IL_FSL_A, il_fsl_b = `FX_X0_IL_FSL_B, il_fsr_a = `FX_X0_IL_FSR_A,
                      il_fsr_b = `FX_X0_IL_FSR_B, il_pon = `FX_X0_IL_PON, il_rock = `FX_X0_IL_ROCK;

    // ---- the board's signals (the cores' input ports) -------------------------------------------
    wire [51:0] sig [0:`FX_NSIG-1];
    assign sig[`FX_SIG_CLAMP_FSL_A] = {51'd0, !q_left};
    assign sig[`FX_SIG_CLAMP_FSL_B] = {51'd0, q_left};
    assign sig[`FX_SIG_CLAMP_FSR_A] = {51'd0, !q_right};
    assign sig[`FX_SIG_CLAMP_FSR_B] = {51'd0, q_right};
    assign sig[`FX_SIG_CLAMP_PON]   = {51'd0, lv[5]};      // pin 11
    assign sig[`FX_SIG_CLAMP_ROCK]  = {51'd0, lv[7]};      // pin 13
    assign sig[`FX_SIG_SW_A]        = {51'd0, gun};
    assign sig[`FX_SIG_SW_B]        = {51'd0, scream};
    assign sig[`FX_SIG_SW_D]        = {51'd0, lv[0]};      // pin 6
    assign sig[`FX_SIG_TTL9]        = {51'd0, lv[3]};      // pin 9
    assign sig[`FX_SIG_NOISE]       = noise;
    assign sig[`FX_SIG_PROBE_FSL_A] = probe_f[0*52 +: 52];
    assign sig[`FX_SIG_PROBE_FSL_B] = probe_f[1*52 +: 52];
    assign sig[`FX_SIG_PROBE_FSR_A] = probe_f[2*52 +: 52];
    assign sig[`FX_SIG_PROBE_FSR_B] = probe_f[3*52 +: 52];
    assign sig[`FX_SIG_PROBE_PON]   = probe_f[4*52 +: 52];
    assign sig[`FX_SIG_PROBE_ROCK]  = probe_f[5*52 +: 52];
    assign sig[`FX_SIG_PROBE_M]     = probe_m;
    assign sig[`FX_SIG_X_MIX_B]     = x_mix_b;
    assign sig[`FX_SIG_X_V_GUN]     = x_v_gun;
    assign sig[`FX_SIG_X_V_SCR]     = x_v_scr;
    assign sig[`FX_SIG_IL_FSL_A]    = il_fsl_a;
    assign sig[`FX_SIG_IL_FSL_B]    = il_fsl_b;
    assign sig[`FX_SIG_IL_FSR_A]    = il_fsr_a;
    assign sig[`FX_SIG_IL_FSR_B]    = il_fsr_b;
    assign sig[`FX_SIG_IL_PON]      = il_pon;
    assign sig[`FX_SIG_IL_ROCK]     = il_rock;

    // ---- the cores ---------------------------------------------------------------------------------
    reg go = 1'b0;
    reg [`FX_NCORES-1:0] fin = 0;              // done this sample
    wire [`FX_NCORES-1:0] dones;
    wire [`FX_NF-1:0] f_dones;
    reg  [`FX_NF-1:0] f_fin = 0;
    // the filters are done (registered: low from the start of a sample)
    reg late_ok = 1'b0;
    always @(posedge clk) late_ok <= !go && &(f_fin | f_dones);

`include "fx_cores.vh"

    // the filters' outputs, live (the mixer reads them after its wait)
    assign sig[`FX_SIG_F_FSL_A]     = out_F_fsl_a[`FX_F_FSL_A_O_F_FSL_A*52 +: 52];
    assign sig[`FX_SIG_F_FSL_B]     = out_F_fsl_b[`FX_F_FSL_B_O_F_FSL_B*52 +: 52];
    assign sig[`FX_SIG_F_FSR_A]     = out_F_fsr_a[`FX_F_FSR_A_O_F_FSR_A*52 +: 52];
    assign sig[`FX_SIG_F_FSR_B]     = out_F_fsr_b[`FX_F_FSR_B_O_F_FSR_B*52 +: 52];
    assign sig[`FX_SIG_F_PON]       = out_F_pon[`FX_F_PON_O_F_PON*52 +: 52];
    assign sig[`FX_SIG_F_ROCK]      = out_F_rock[`FX_F_ROCK_O_F_ROCK*52 +: 52];
    assign dones = `FX_DONES;
    assign f_dones = `FX_F_DONES;
    assign outs = `FX_OUTS;

    // ---- a sample --------------------------------------------------------------------------------
    wire all_done = &fin;                      // every core done (registered: a clock after the last)
    reg [15:0] cyc = 0;
    always @(posedge clk) begin
        go <= 1'b0;
        cyc <= cyc + 1'b1;
        case (st)
        S_IDLE: if (take) begin
            go <= 1'b1; fin <= 0; f_fin <= 0; cyc <= 0; st <= S_RUN;
        end
        default: begin                         // S_RUN
            if (!go) begin
                fin <= fin | dones;
                f_fin <= f_fin | f_dones;
            end
            if (!go && all_done) begin
                x_mix_b <= out_M[`FX_M_O_MIX_B*52 +: 52];
                x_v_gun <= out_S[`FX_S_O_V_GUN*52 +: 52];
                x_v_scr <= out_G[`FX_G_O_V_SCR*52 +: 52];
                il_fsl_a <= out_M[`FX_M_O_IL_FSL_A*52 +: 52];
                il_fsl_b <= out_M[`FX_M_O_IL_FSL_B*52 +: 52];
                il_fsr_a <= out_M[`FX_M_O_IL_FSR_A*52 +: 52];
                il_fsr_b <= out_M[`FX_M_O_IL_FSR_B*52 +: 52];
                il_pon <= out_M[`FX_M_O_IL_PON*52 +: 52];
                il_rock <= out_M[`FX_M_O_IL_ROCK*52 +: 52];
                p5 <= out_M[`FX_M_O_P5*52 +: 52];
                cycles <= cyc;
                st <= S_IDLE;
            end
        end
        endcase
    end
endmodule

`default_nettype wire

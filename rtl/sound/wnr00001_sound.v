// The WNR00001 sound board, one 192 kHz sample per `step`, as model/sound/board.py steps
// the twin (model/sound/twin/board.py with pwl_hw blocks and the integer noise source):
//
//   the logic takes the pins; the filters get their clamp levels (the footsteps also the
//   output network's mix_b of the last sample) and step; the noise source steps, the
//   shot amplifier and (twice) the scream oscillator step on it; the output network gets
//   the filter outputs, the shot amplifier's output, the scream's coupling node, pin 9's
//   level, its switches, and steps.
//
// The filters, the noise source and the shot amplifier run side by side (none reads
// another's output of the same sample); the output network waits for all of them. The
// probes are the SPICE bench's (model/sound/board.py _probes), in fixed point.
`timescale 1ns/1ps
`include "sound_blocks.vh"
module wnr00001_sound (
    input  wire clk,
    input  wire rst,
    input  wire step,                // start a sample
    input  wire [7:0] pins,          // bit i: connector pin 6 + i (logic level)
    input  wire noise_en,
    output reg  ready,               // the sample is done; probes valid
    output wire [NPROBE*64-1:0] probes,
    output wire err
);
    localparam NPROBE = 22;
    localparam signed [63:0] LO = `TTL_LOW, HI = `TTL_HIGH;

    // ---- logic and noise ---------------------------------------------------------------------
    reg lstep, nstep;
    wire q_left, q_right, gun, scream_on;
    wire [7:0] lv;
    sound_logic logic_ (.clk(clk), .rst(rst), .step(lstep), .pins(pins),
                        .q_left(q_left), .q_right(q_right), .gun(gun), .scream(scream_on), .lv(lv));
    wire signed [63:0] noise_c;
    noise_hw noise_ (.clk(clk), .rst(rst), .step(nstep), .enable(noise_en), .noise_c(noise_c));

    // ---- blocks ------------------------------------------------------------------------------
    reg go_fs, go_pon, go_rock, go_na, go_scr, go_out;
    reg [`FOOTSTEPS_NIN*64-1:0] u_fs;
    reg [`PON_NIN*64-1:0] u_pon;
    reg [`ROCK_NIN*64-1:0] u_rock;
    reg [`NOISE_AMP_NIN*64-1:0] u_na;
    reg [`SCREAM_NIN*64-1:0] u_scr;
    reg [`OUT_NIN*64-1:0] u_out;
    reg [`OUT_NSW-1:0] sw_out;
    wire rdy_fs, rdy_pon, rdy_rock, rdy_na, rdy_scr, rdy_out;
    wire e_fs, e_pon, e_rock, e_na, e_scr, e_out;
    wire [`FOOTSTEPS_NOBS*64-1:0] y_fs;
    wire [`PON_NOBS*64-1:0] y_pon;
    wire [`ROCK_NOBS*64-1:0] y_rock;
    wire [`NOISE_AMP_NOBS*64-1:0] y_na;
    wire [`SCREAM_NOBS*64-1:0] y_scr;
    wire [`OUT_NOBS*64-1:0] y_out;

    pwl_engine `PWL_FOOTSTEPS_PARAMS fs_ (.clk(clk), .rst(rst), .go(go_fs), .u(u_fs), .sw(1'b0),
                                          .ready(rdy_fs), .y_out(y_fs), .err(e_fs));
    pwl_engine `PWL_PON_PARAMS pon_ (.clk(clk), .rst(rst), .go(go_pon), .u(u_pon), .sw(1'b0),
                                     .ready(rdy_pon), .y_out(y_pon), .err(e_pon));
    pwl_engine `PWL_ROCK_PARAMS rock_ (.clk(clk), .rst(rst), .go(go_rock), .u(u_rock), .sw(1'b0),
                                       .ready(rdy_rock), .y_out(y_rock), .err(e_rock));
    pwl_engine `PWL_NOISE_AMP_PARAMS na_ (.clk(clk), .rst(rst), .go(go_na), .u(u_na), .sw(1'b0),
                                          .ready(rdy_na), .y_out(y_na), .err(e_na));
    pwl_engine `PWL_SCREAM_PARAMS scr_ (.clk(clk), .rst(rst), .go(go_scr), .u(u_scr), .sw(1'b0),
                                        .ready(rdy_scr), .y_out(y_scr), .err(e_scr));
    pwl_engine `PWL_OUT_PARAMS out_ (.clk(clk), .rst(rst), .go(go_out), .u(u_out), .sw(sw_out),
                                     .ready(rdy_out), .y_out(y_out), .err(e_out));
    assign err = e_fs | e_pon | e_rock | e_na | e_scr | e_out;

    `define OBS(y, idx) y[(idx)*64 +: 64]

    // ---- the sample's sequence ---------------------------------------------------------------
    integer state, scr_left;
    localparam T_IDLE = 0, T_LOGIC = 1, T_GO1 = 2, T_WAIT1 = 3, T_GOOUT = 4, T_WAITOUT = 5, T_DONE = 6;

    always @(posedge clk) begin
        go_fs <= 0; go_pon <= 0; go_rock <= 0; go_na <= 0; go_scr <= 0; go_out <= 0;
        lstep <= 0; nstep <= 0;
        if (rst) begin
            state <= T_IDLE;
            ready <= 1'b1;
            u_fs <= 0; u_pon <= 0; u_rock <= 0; u_na <= 0; u_scr <= 0; u_out <= 0; sw_out <= 0;
        end else case (state)
        T_IDLE: if (step) begin
            ready <= 1'b0;
            lstep <= 1; nstep <= 1;
            state <= T_LOGIC;
        end
        T_LOGIC: state <= T_GO1;           // logic and noise registered their outputs
        T_GO1: begin
            // footsteps: clamps (filter A while its 74107 Q is low, B while /Q is low), mix_b
            `OBS(u_fs, `FOOTSTEPS_IN_FSL_A_TTL) <= !q_left ? LO : HI;
            `OBS(u_fs, `FOOTSTEPS_IN_FSL_B_TTL) <= q_left ? LO : HI;
            `OBS(u_fs, `FOOTSTEPS_IN_FSR_A_TTL) <= !q_right ? LO : HI;
            `OBS(u_fs, `FOOTSTEPS_IN_FSR_B_TTL) <= q_right ? LO : HI;
            `OBS(u_fs, `FOOTSTEPS_IN_MIX_B) <= `OBS(y_out, `OUT_OBS_MIX_B);
            `OBS(u_fs, `FOOTSTEPS_IN_FSL_A_MIRROR) <= `FOOTSTEPS_U0_FSL_A_MIRROR;
            `OBS(u_fs, `FOOTSTEPS_IN_FSL_B_MIRROR) <= `FOOTSTEPS_U0_FSL_B_MIRROR;
            `OBS(u_fs, `FOOTSTEPS_IN_FSR_A_MIRROR) <= `FOOTSTEPS_U0_FSR_A_MIRROR;
            `OBS(u_fs, `FOOTSTEPS_IN_FSR_B_MIRROR) <= `FOOTSTEPS_U0_FSR_B_MIRROR;
            // pon, rock: clamped while pins 11, 13 are high
            `OBS(u_pon, `PON_IN_PON_TTL) <= lv[5] ? LO : HI;
            `OBS(u_pon, `PON_IN_PON_MIRROR) <= `PON_U0_PON_MIRROR;
            `OBS(u_rock, `ROCK_IN_ROCK_TTL) <= lv[7] ? LO : HI;
            `OBS(u_rock, `ROCK_IN_ROCK_MIRROR) <= `ROCK_U0_ROCK_MIRROR;
            // the shot amplifier and the scream oscillator on the noise
            `OBS(u_na, `NOISE_AMP_IN_NOISE_C) <= noise_c;
            `OBS(u_na, `NOISE_AMP_IN_MIRROR) <= `NOISE_AMP_U0_MIRROR;
            `OBS(u_scr, `SCREAM_IN_VCC) <= `SCREAM_U0_VCC;
            `OBS(u_scr, `SCREAM_IN_VSW) <= `SCREAM_U0_VSW;
            `OBS(u_scr, `SCREAM_IN_NOISE_C) <= noise_c;
            go_fs <= 1; go_pon <= 1; go_rock <= 1; go_na <= 1; go_scr <= 1;
            scr_left <= 1;
            state <= T_WAIT1;
        end
        T_WAIT1: begin
            // engines drop ready the clock after go; wait one clock before looking
            if (!go_fs && !go_scr && rdy_fs && rdy_pon && rdy_rock && rdy_na && rdy_scr) begin
                if (scr_left > 0) begin
                    go_scr <= 1;                    // the scream steps twice per sample
                    scr_left <= scr_left - 1;
                end else
                    state <= T_GOOUT;
            end
        end
        T_GOOUT: begin
            `OBS(u_out, `OUT_IN_V5) <= `OUT_U0_V5;
            `OBS(u_out, `OUT_IN_V15) <= `OUT_U0_V15;
            `OBS(u_out, `OUT_IN_VSW) <= `OUT_U0_VSW;
            `OBS(u_out, `OUT_IN_FS_BUS) <= `OBS(y_fs, `FOOTSTEPS_OBS_FS_BUS);
            `OBS(u_out, `OUT_IN_PON) <= `OBS(y_pon, `PON_OBS_PON_OUT);
            `OBS(u_out, `OUT_IN_ROCK) <= `OBS(y_rock, `ROCK_OBS_ROCK_OUT);
            `OBS(u_out, `OUT_IN_GUN_AMP) <= `OBS(y_na, `NOISE_AMP_OBS_OUT);
            `OBS(u_out, `OUT_IN_SW_B_IN) <= `OBS(y_scr, `SCREAM_OBS_SW_B_IN);
            `OBS(u_out, `OUT_IN_PIN9_DRV) <= lv[3] ? HI : LO;
            `OBS(u_out, `OUT_IN_PROBE) <= `OUT_U0_PROBE;
            sw_out[`OUT_SW_SW_A] <= gun;
            sw_out[`OUT_SW_SW_B] <= scream_on;
            sw_out[`OUT_SW_SW_D] <= lv[0];
            go_out <= 1;
            state <= T_WAITOUT;
        end
        T_WAITOUT: if (!go_out && rdy_out) state <= T_DONE;
        T_DONE: begin ready <= 1'b1; state <= T_IDLE; end
        default: state <= T_IDLE;
        endcase
    end

    // ---- probes (model/sound/board.py _probes; run_rtl.PROBES has the order) ----------------
    assign probes = {
        q_right ? HI : LO,                                    // xb.fsr_q
        q_left ? HI : LO,                                     // xb.fsl_q
        scream_on ? HI : LO,                                  // xb.scr_gate
        gun ? HI : LO,                                        // xb.gun_gate
        noise_c,                                              // xb.noise_c
        `OBS(y_scr, `SCREAM_OBS_OUT),                         // xb.scr_out
        `OBS(y_na, `NOISE_AMP_OBS_OUT),                       // xb.gun_amp
        `OBS(y_rock, `ROCK_OBS_ROCK_OUT),                     // xb.rock_out
        `OBS(y_pon, `PON_OBS_PON_OUT),                        // xb.pon_out
        `OBS(y_fs, `FOOTSTEPS_OBS_FSR_B_OUT),                 // xb.fsr_b_out
        `OBS(y_fs, `FOOTSTEPS_OBS_FSR_A_OUT),                 // xb.fsr_a_out
        `OBS(y_fs, `FOOTSTEPS_OBS_FSL_B_OUT),                 // xb.fsl_b_out
        `OBS(y_fs, `FOOTSTEPS_OBS_FSL_A_OUT),                 // xb.fsl_a_out
        `OBS(y_out, `OUT_OBS_FS_BUS),                         // xb.fs_bus
        `OBS(y_out, `OUT_OBS_SW_B_OUT),                       // xb.sw_b_out
        `OBS(y_out, `OUT_OBS_TR4_C),                          // xb.tr4_c
        `OBS(y_out, `OUT_OBS_TR4_B),                          // xb.tr4_b
        `OBS(y_out, `OUT_OBS_ENV),                            // xb.env
        `OBS(y_out, `OUT_OBS_MIX_E),                          // xb.mix_e
        `OBS(y_out, `OUT_OBS_MIX_C),                          // xb.mix_c
        `OBS(y_out, `OUT_OBS_MIX_B),                          // xb.mix_b
        `OBS(y_out, `OUT_OBS_P5)                              // p5
    };
endmodule

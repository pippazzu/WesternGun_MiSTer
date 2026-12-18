// Western Gun on MiSTer: the main board's sound lines to the WNR00001 sound
// board, and its output to the core's audio. Not original circuitry around
// the engine.
//
// SOUND_ENGINE = 0: silence.
//
// SOUND_ENGINE = 1 (the core's setting, mister/WesternGun.sv): the per-block
// engine (rtl/sound/fx_board.v: nine fixed-point cores, bit for bit the twin
// model/sound/fixed, which matches the per-block model and the SPICE
// reference's 56 features), in its own clock clk_snd (SND_HZ). A sample takes
// fewer than 621 clk_snd clocks on average (the shot is the busiest sound); some
// take more. So the engine runs ahead of the 192 kHz output into a FIFO of
// samples, at most AHEAD samples ahead (AHEAD / 192 kHz of delay: 21.3 ms), and
// a sample that takes longer uses up some of that lead. A shot while both
// gunmen walk (4.7 uF, a step each 0.11 s) uses about 1740 samples of it: M
// waits for the footstep filters, then runs the shot's Newton solves; two shots
// 80 ms apart about 3560 (tests/sound/fx/budget.py). A 192 kHz pacer in
// clk_snd takes one sample out each period, once the FIFO is half full; the
// sample crosses to clk with a toggle (it holds still for a whole period).
// Each sample takes the pins as they are when it starts, except that a pin in
// CATCH which left its last sample's level and came back in between (a pulse
// shorter than a sample) takes the other level for one sample: so each such
// pulse reaches the engine, at most a sample late. Connector 37 (pin 10, the
// default CATCH) needs this: the fire gate closes itself, so the shot signal
// is high for one clk (17 ns), where the board has 0.01 uF on F11's outputs
// (WNR00002 trace U8) and about a microsecond. The sound board's one-shot IC6
// takes only its rising edge, so the pulse's width does not change the shot.
// clk_snd is faster than clk, so the synchroniser below sees every clk-long
// pulse. Pin 12 (HIT5) is left out: it drops for one clk where the first hit
// phase hands over to the second (the model's one-shots, a gate-delay glitch
// on the board), and caught it would start a second scream; whether the
// cabinet does is open. Earlier builds never passed it on.
//
// The engine's programs, tables and power-on state are generated for the
// build (python -m model.sound.fixed.gen build/fx_gen, from the per-block
// model, all pins low at power-on) and are in the bitstream; a reset of the
// core does not reset the sound board's circuit (the real board has no reset
// either), only its logic's edge detectors.
//
// The sound-board pins (bit i = pin 6 + i). Which main-board connector reaches
// which pin is in the wiring harness, which is not in the repository (sound
// trace U7). The main board's own connector numbers 7, 8 and 9 match the sound
// board's pins 7, 8, 9. Pins 11 and 12 are set by the real cabinet's sound (TV
// Game Museum vol. 1): the scream starts as the bullet hits (HIT5
// rises, connector 4) and the pon as the dead gunman appears (connector 40
// falls). The rest are the likeliest candidates, unconfirmed:
//   pin 6  mute                 not driven (low, never muted)
//   pin 7  footsteps L          connector 7, FOOTSTEPS_L
//   pin 8  footsteps R          connector 8, FOOTSTEPS_R
//   pin 9  cactus               connector 9, CACTUS_SOUND
//   pin 10 gun (shot)           connector 37, the shot signal
//   pin 11 pon (cowboy hit)     connector 40, HIT6 gated: low while the gunman lies dead
//   pin 12 scream (cowboy hit)  connector 4, HIT5: high through both hit phases
//   pin 13 rock                 connector 6, /ROCK HIT
//
// Audio: pin 5 (SOUND OUT, volts with 28 fraction bits) >>> 14: +-2 V full
// scale, 16-bit signed; the check scenarios stay within +-1.21 V.
`timescale 1ns/1ps
`default_nettype none

module westerngun_sound #(
    parameter         SOUND_ENGINE = 0,
    parameter integer CLK_HZ       = 57_250_000,
    parameter integer SND_HZ       = 119_270_833,
    parameter integer SAMPLE_HZ    = 192_000,
    parameter integer AHEAD        = 4096,        // samples computed ahead at most
    parameter   [7:0] CATCH        = 8'b0001_0000 // pins whose short pulses are caught (bit i: pin 6 + i)
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        clk_snd,
    input  wire        FOOTSTEPS_L, FOOTSTEPS_R, CACTUS_SOUND, CONN4, CONN37, CONN40, ROCK_HIT_n,
    output wire [7:0]  pins,              // bit i = sound-board pin 6 + i
    output wire signed [15:0] audio
);
    assign pins = {ROCK_HIT_n, CONN4, CONN40, CONN37, CACTUS_SOUND,
                   FOOTSTEPS_R, FOOTSTEPS_L, 1'b0};

    function automatic signed [15:0] to16(input signed [51:0] p5);
        reg signed [51:0] s;
        begin
            s = p5 >>> 14;
            to16 = (s > 52'sd32767) ? 16'sd32767 : (s < -52'sd32768) ? -16'sd32768 : s[15:0];
        end
    endfunction

    generate
        if (SOUND_ENGINE == 1) begin : engine
            // ---- into clk_snd ------------------------------------------------------------
            reg [2:0] cdc_rst = 3'b111;
            reg [7:0] cdc_pins = 8'd0, pins_s = 8'd0;
            always @(posedge clk_snd) begin
                cdc_rst <= {cdc_rst[1:0], rst};
                cdc_pins <= pins; pins_s <= cdc_pins;
            end
            wire srst = cdc_rst[2];

            // ---- every pulse to a sample -------------------------------------------------
            // last: the pins the last sample took; away: each pin has differed from it
            // since. A pin that differs now goes in as it is; one that came back goes
            // in at the other level, once.
            reg  [7:0] last = 8'd0, away = 8'd0;
            wire [7:0] moved = pins_s ^ last;
            wire [7:0] caught    = (moved & pins_s) | (~moved & (last ^ away));
            wire [7:0] take_pins = (CATCH & caught) | (~CATCH & pins_s);

            // ---- the board, ahead of the output ------------------------------------------
            localparam integer OQ = 2 * AHEAD;
            localparam integer QB = $clog2(OQ);
            reg [15:0] oq [0:OQ-1];
            reg [QB:0] oq_w = 0, oq_r = 0;         // one bit more than the address
            wire [QB:0] oq_n = oq_w - oq_r;
            reg step = 1'b0, running = 1'b0;
            wire ready;
            wire signed [51:0] p5;
            fx_board board (.clk(clk_snd), .rst(srst), .step(step), .pins(take_pins), .noise_en(1'b1),
                            .probe_m(52'sd0), .probe_f({6{52'd0}}), .ready(ready), .p5(p5),
                            .outs(), .cycles());
            always @(posedge clk_snd) begin
                if (srst || step) begin                // fx_board takes the pins with step
                    last <= take_pins; away <= 8'd0;
                end else
                    away <= away | moved;
            end
            always @(posedge clk_snd) begin
                step <= 1'b0;
                if (srst) begin
                    running <= 1'b0; oq_w <= 0;
                end else if (running) begin
                    if (ready && !step) begin          // a sample made: store it, start the next
                        oq[oq_w[QB-1:0]] <= to16(p5); oq_w <= oq_w + 1'd1;
                        if (oq_n + 1'd1 < AHEAD) step <= 1'b1;
                        else running <= 1'b0;
                    end
                end else if (ready && !step && oq_n < AHEAD) begin
                    step <= 1'b1; running <= 1'b1;
                end
            end

            // ---- 192 kHz out ---------------------------------------------------------------
            reg [31:0] acc = 32'd0;                       // counts down SAMPLE_HZ a clock
            reg        tick = 1'b0;                       // a 192 kHz period has passed
            reg        started = 1'b0, tog = 1'b0;
            reg signed [15:0] word = 16'sd0;
            reg [15:0] oq_head;
            always @(posedge clk_snd) oq_head <= oq[oq_r[QB-1:0]];
            always @(posedge clk_snd) begin
                tick <= acc < SAMPLE_HZ;
                if (acc < SAMPLE_HZ) acc <= acc + SND_HZ - SAMPLE_HZ;
                else acc <= acc - SAMPLE_HZ;
                if (oq_n >= AHEAD / 2) started <= 1'b1;
                if (tick && started && oq_n >= 2) begin   // else hold (late)
                    word <= oq_head; oq_r <= oq_r + 1'd1; tog <= !tog;
                end
                if (srst) begin started <= 1'b0; oq_r <= 0; word <= 0; end
            end

            // ---- into clk ------------------------------------------------------------------
            reg [2:0] cdc_tog = 3'd0;
            reg signed [15:0] cdc_word = 16'sd0, out = 16'sd0;
            always @(posedge clk) begin
                cdc_tog <= {cdc_tog[1:0], tog};
                cdc_word <= word;                         // still for a whole period
                if (cdc_tog[2] != cdc_tog[1]) out <= cdc_word;
            end
            assign audio = out;
        end else begin : silent
            assign audio = 16'sd0;
        end
    endgenerate
endmodule

`default_nettype wire

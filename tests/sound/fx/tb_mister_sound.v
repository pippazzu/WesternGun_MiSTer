// rtl/mister/westerngun_sound.v with the sound board's engine (SOUND_ENGINE = 1) between
// its two clocks, as in the core (clk 57.25 MHz, clk_snd 119.27 MHz): every sample the
// engine makes reaches the audio output once, in order, one each 192 kHz period, with no
// gap once the output has started. A shot (connector 37) makes the engine's busiest
// samples. Connector 37 is high for one clk, as the core makes it (the fire gate closes
// itself), far shorter than a sample: the shot must still be heard. AHEAD is small here
// so that the test is short. Run by tests/sound/fx/run_mister.py.
`timescale 1ns/1ps
`default_nettype none

module tb_mister_sound;
    localparam integer AHEAD = 16;
    localparam integer N     = `TB_SAMPLES;         // samples to check at the output
    reg clk = 1'b0, clk_snd = 1'b0;
    always #8.7336 clk = ~clk;
    always #4.1921 clk_snd = ~clk_snd;

    reg rst = 1'b1, conn37 = 1'b0;
    wire signed [15:0] audio;
    westerngun_sound #(.SOUND_ENGINE(1), .AHEAD(AHEAD)) dut (
        .clk(clk), .rst(rst), .clk_snd(clk_snd),
        .FOOTSTEPS_L(1'b0), .FOOTSTEPS_R(1'b0), .CACTUS_SOUND(1'b0), .CONN37(conn37),
        .CONN4(1'b0), .CONN40(1'b0), .ROCK_HIT_n(1'b0), .pins(), .audio(audio));

    // the engine's samples as they enter the FIFO (pin 5 >> 14, saturated, as the wrapper)
    function automatic signed [15:0] to16(input signed [51:0] p5);
        reg signed [51:0] s;
        begin
            s = p5 >>> 14;
            to16 = (s > 52'sd32767) ? 16'sd32767 : (s < -52'sd32768) ? -16'sd32768 : s[15:0];
        end
    endfunction
    reg [15:0] made [0:N+AHEAD*2+16];
    integer n_made = 0;
    always @(posedge clk_snd)
        if (dut.engine.running && dut.engine.ready && !dut.engine.step) begin
            made[n_made] = to16(dut.engine.p5);
            n_made = n_made + 1;
        end

    // periods in which the output had to hold its sample (the FIFO ran dry)
    integer held = 0;
    always @(posedge clk_snd)
        if (dut.engine.tick && dut.engine.started && dut.engine.oq_n < 2)
            held = held + 1;

    // the output: a new sample each time the toggle is seen
    integer n_out = 0, failures = 0, last = 0, gap_min = 1 << 30, gap_max = 0, now = 0;
    always @(posedge clk) begin
        now = now + 1;
        if (dut.engine.cdc_tog[2] != dut.engine.cdc_tog[1]) begin
            #1;
            if (audio !== made[n_out]) begin
                failures = failures + 1;
                if (failures < 10) $display("FAIL sample %0d: out %0d, made %0d", n_out, audio, made[n_out]);
            end
            if (n_out > 0) begin
                if (now - last < gap_min) gap_min = now - last;
                if (now - last > gap_max) gap_max = now - last;
            end
            last = now;
            n_out = n_out + 1;
        end
    end

    // the shot: 0.5 ms in, one clk long; from then the engine's IC6 must run (the gun
    // gate) and the output must rise well above its level before the shot
    integer n_shot = -1, peak_before = 0, peak_after = 0, a;
    always @(posedge clk) if (n_shot < 0 && conn37) n_shot = n_made;
    always @(posedge clk) if (dut.engine.cdc_tog[2] != dut.engine.cdc_tog[1]) begin
        #1;
        a = audio < 0 ? -audio : audio;
        if (n_shot < 0 || n_out < n_shot) begin
            if (a > peak_before) peak_before = a;
        end else if (a > peak_after) peak_after = a;
    end
    reg gun_seen = 1'b0;
    always @(posedge clk_snd) if (dut.engine.board.logic_.gun) gun_seen = 1'b1;
    initial begin
        repeat (20) @(posedge clk);
        rst = 1'b0;
        #500000 @(posedge clk) conn37 <= 1'b1;
        @(posedge clk) conn37 <= 1'b0;
    end
    initial begin
        wait (n_out == N);
        // a period is 57.25 MHz / 192 kHz = 298.2 clk; the toggle's synchroniser adds a clk
        if (held != 0) begin
            failures = failures + 1;
            $display("FAIL the output held its sample %0d times", held);
        end
        if (gap_min < 297 || gap_max > 300) begin
            failures = failures + 1;
            $display("FAIL output periods %0d..%0d clk", gap_min, gap_max);
        end
        $display("%0d samples out (%0d made), periods %0d..%0d clk", n_out, n_made, gap_min, gap_max);
        $display("shot: connector 37 one clk high; IC6 %0s; output peak %0d before, %0d after",
                 gun_seen ? "ran" : "did not run", peak_before, peak_after);
        if (!gun_seen || peak_after < 8 * (peak_before + 1)) begin
            failures = failures + 1;
            $display("FAIL the shot was not heard");
        end
        if (failures == 0) $display("PASS");
        $finish;
    end
endmodule

`default_nettype wire

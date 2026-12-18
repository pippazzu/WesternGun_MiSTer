// Comparison testbench: rtl/wnr00003_playfield.v against the pin-wired
// reference tests/ref/wnr00003_playfield_ref.v, both fed by the timing module.
//
// Both circuits come from the same trace, so equality catches implementation
// errors, not reading errors.
//
// The system clock runs at 4x the crystal; ce_osc marks every fourth clock.
// Inputs from other sheets change just after a ce_osc edge, as the outputs of
// other modules will. Every output is compared once per crystal tick, half a
// system clock before the next ce_osc edge.
//
// The RC timers are shortened (A7 3000 ticks, 555 5000 ticks per count) so a
// whole game fits in the run. Both values of the U1 parameter run side by
// side, each module against its own reference.
//
// Frames for hit-counter values 0-7 are written to frame_<n>.txt.
//
// Run: python tests/run_sim.py wnr00003_playfield

`timescale 1ns/1ps

module tb_wnr00003_playfield;

    localparam real OSC_HZ = 14.314e6;
    localparam real CLK_NS = 1.0e9 / OSC_HZ / 4.0;
    localparam integer FRAME_TICKS = 910 * 262;

    localparam integer A7_TICKS = 3000;
    localparam integer T_HIGH = 3000, T_LOW = 2000, T_FIRST = 4755;  // FIRST = HIGH x ln3/ln2

    // ---- clocks ------------------------------------------------------------------
    reg clk = 1'b0;
    always #(CLK_NS / 2.0) clk = ~clk;

    reg [1:0] phase = 2'd0;
    wire ce_osc = (phase == 2'd3);
    reg TB = 1'b0;                    // crystal time base, rises with each ce_osc edge
    always @(posedge clk) begin
        phase <= phase + 2'd1;
        TB    <= (phase == 2'd3) || (phase == 2'd0);
    end

    // ---- timing chain -------------------------------------------------
    wire [8:0] H, V;
    wire H8_n, V8_n, COMP_SYNC_R_n, V_RESET, CLK;
    wnr00002_timing timing (
        .clk(clk), .ce_osc(ce_osc), .CLK(CLK), .clk_fall(), .clk_rise(),
        .H(H), .V(V), .H8_n(H8_n), .H256_n(), .V1_n(), .V4_n(), .V8_n(V8_n),
        .V16_n(), .V256_n(), .H_RESET(), .H_RESET_n(), .V_RESET(V_RESET),
        .V_RESET_n(), .H_BL(), .H_BL_n(), .V_BL(), .V_BL_n(), .H_SYNC_n(),
        .V_SYNC_n(), .COMP_SYNC(), .COMP_SYNC_n(), .COMP_SYNC_R_n(COMP_SYNC_R_n)
    );

    // ---- inputs from other sheets ---------------------------------------------------
    reg HIT3 = 0, HIT5 = 0, HITL1 = 0, HITR1 = 0, RST_n = 1, G_ON_PULSE_n = 1;
    reg bullets_on = 0;

    // Bullet dots: 2 pixels in every 8, on lines that cross the four cactus
    // trunks and the rocks. Each dot lies inside one 4-pixel shape bit (counts
    // 8k+1, 8k+2, or 8k+5, 8k+6 on lines 116, 188 and 212, where the trunks sit
    // 4 pixels further on), so the playfield does not change under it. It rises 20 ns after its first pixel
    // starts, once the reference has settled, and falls as its last pixel ends.
    // The reference's gates glitch for a few ns at bit edges; a bullet held
    // across one would fire A7 or set a cactus latch on the glitch (see
    // docs/PLAYFIELD_LOGIC.md).
    function bullet_line(input [8:0] v);
        bullet_line = v == 9'd52 || v == 9'd60 || v == 9'd92 || v == 9'd116 ||
                      v == 9'd148 || v == 9'd156 || v == 9'd188 || v == 9'd212;
    endfunction
    wire [2:0] dot_at = (V == 9'd116 || V == 9'd188 || V == 9'd212) ? 3'd5 : 3'd1;
    wire bullet_dot = bullets_on && bullet_line(V) && H >= 9'd80 &&
                      (H[2:0] == dot_at || H[2:0] == dot_at + 3'd1);
    reg bullet = 1'b0;
    always @(bullet_dot) if (bullet_dot) bullet <= #20 1'b1; else bullet <= 1'b0;
    wire BULLET_L_n = ~(bullet && H < 9'd256);
    wire BULLET_R_n = ~(bullet && H >= 9'd256);

    // A gunman-sized hole, to check that ROCKS OUT is gated by /G-MAN(C). It is
    // off in the dumped frames, which show the playfield alone.
    reg gman_mask = 1'b1;
    wire G_MAN_C_n = ~(gman_mask && H >= 9'd176 && H < 9'd208 && V >= 9'd176 && V < 9'd240);

    // ---- PROMs for the modules ---------------------------------------------------------
    reg [7:0] c3 [0:31], d4 [0:31], c7 [0:31];
    initial begin
        $readmemh("rocks_c3.hex", c3);
        $readmemh("rocks_d4.hex", d4);
        $readmemh("cactus_c7.hex", c7);
    end

    // ---- the circuits: U1 = 1 (default reading) and U1 = 0, each with a reference ---
    `define PF_PORTS(p) \
        .CACTUS(p``CACTUS), .CACTUS_n(p``CACTUS_n), .ROCKS(p``ROCKS), .SCORE(p``SCORE), \
        .SCORE_CACTUS_n(p``SCORE_CACTUS_n), .SCORE_CACTUS_OUT_n(p``SCORE_CACTUS_OUT_n), \
        .ROCKS_OUT(p``ROCKS_OUT), .ROCK_HIT_n(p``ROCK_HIT_n), .CACTUS_SOUND(p``CACTUS_SOUND), \
        .G_ON(p``G_ON), .G_ON_n(p``G_ON_n), .G_ON_PULSE(p``G_ON_PULSE), .TIME_UP_n(p``TIME_UP_n), \
        .HIT_COUNT(p``HIT_COUNT), .TIME_BCD(p``TIME_BCD), \
        .SCORE_L_BCD(p``SCORE_L_BCD), .SCORE_R_BCD(p``SCORE_R_BCD)

    `define PF_WIRES(p) \
        wire p``CACTUS, p``CACTUS_n, p``ROCKS, p``SCORE, p``SCORE_CACTUS_n, \
             p``SCORE_CACTUS_OUT_n, p``ROCKS_OUT, p``ROCK_HIT_n, p``CACTUS_SOUND, \
             p``G_ON, p``G_ON_n, p``G_ON_PULSE, p``TIME_UP_n; \
        wire [3:0] p``HIT_COUNT; \
        wire [7:0] p``TIME_BCD, p``SCORE_L_BCD, p``SCORE_R_BCD;

    `define PF_PACK(p) { p``CACTUS, p``CACTUS_n, p``ROCKS, p``SCORE, p``SCORE_CACTUS_n, \
        p``SCORE_CACTUS_OUT_n, p``ROCKS_OUT, p``ROCK_HIT_n, p``CACTUS_SOUND, p``G_ON, \
        p``G_ON_n, p``G_ON_PULSE, p``TIME_UP_n, p``HIT_COUNT, p``TIME_BCD, \
        p``SCORE_L_BCD, p``SCORE_R_BCD }

    `define PF_INPUTS \
        .HIT3(HIT3), .HIT5(HIT5), .HITL1(HITL1), .HITR1(HITR1), \
        .BULLET_L_n(BULLET_L_n), .BULLET_R_n(BULLET_R_n), .RST_n(RST_n), \
        .G_MAN_C_n(G_MAN_C_n), .G_ON_PULSE_n(G_ON_PULSE_n)

    `define PF_PARAMS(u1) \
        .CACTUS_SOUND_A_INVERTED(u1), .A7_TICKS(A7_TICKS), .TIME_HIGH_TICKS(T_HIGH), \
        .TIME_LOW_TICKS(T_LOW), .TIME_FIRST_HIGH_TICKS(T_FIRST)

    `PF_WIRES(r1_)
    `PF_WIRES(f1_)
    `PF_WIRES(r0_)
    `PF_WIRES(f0_)

    wire [4:0] rock_a1, c7_a1, rock_a0, c7_a0;

    wnr00003_playfield #(`PF_PARAMS(1)) dut1 (
        .clk(clk), .ce_osc(ce_osc), .H(H), .V(V), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        `PF_INPUTS, .PLAY_SECONDS(8'd0),
        .ROCK_ROM_A(rock_a1), .C3_D(c3[rock_a1]), .D4_D(d4[rock_a1]),
        .C7_A(c7_a1), .C7_D(c7[c7_a1]),
        `PF_PORTS(r1_)
    );

    wnr00003_playfield #(`PF_PARAMS(0)) dut0 (
        .clk(clk), .ce_osc(ce_osc), .H(H), .V(V), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        `PF_INPUTS, .PLAY_SECONDS(8'd0),
        .ROCK_ROM_A(rock_a0), .C3_D(c3[rock_a0]), .D4_D(d4[rock_a0]),
        .C7_A(c7_a0), .C7_D(c7[c7_a0]),
        `PF_PORTS(r0_)
    );

    wnr00003_playfield_ref #(`PF_PARAMS(1)) ref1 (
        .TB(TB), .H(H), .V(V), .H8_n(H8_n), .V8_n(V8_n), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        `PF_INPUTS, `PF_PORTS(f1_)
    );

    wnr00003_playfield_ref #(`PF_PARAMS(0)) ref0 (
        .TB(TB), .H(H), .V(V), .H8_n(H8_n), .V8_n(V8_n), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        `PF_INPUTS, `PF_PORTS(f0_)
    );

    wire [44:0] rtl1 = `PF_PACK(r1_), ref1_out = `PF_PACK(f1_);
    wire [44:0] rtl0 = `PF_PACK(r0_), ref0_out = `PF_PACK(f0_);

    // ---- comparison and measurements -------------------------------------------------
    integer t = 0, mismatches1 = 0, mismatches0 = 0, failures = 0;
    integer frame = 0;
    integer sound_pulses1 = 0, sound_pulses0 = 0, rock_hits = 0;
    integer game_ticks = 0, time_counts = 0;
    reg p_snd1 = 0, p_snd0 = 0, p_rockhit_n = 1;
    reg [7:0] p_time = 8'h00;
    integer cactus_px = 0, last_frame_cactus = 0;
    integer c_full = 0, c_shooting = 0, c_shot = 0, c_restored = 0;

    task fail(input [8*60-1:0] what);
        begin
            failures = failures + 1;
            if (failures <= 20) $display("FAIL t=%0d frame=%0d %0s", t, frame, what);
        end
    endtask

    always @(negedge clk) if (phase == 2'd3) begin
        t = t + 1;
        if (rtl1 !== ref1_out) begin
            mismatches1 = mismatches1 + 1;
            if (mismatches1 <= 10)
                $display("MISMATCH U1=1 t=%0d H=%0d V=%0d rtl=%b ref=%b", t, H, V, rtl1, ref1_out);
        end
        if (rtl0 !== ref0_out) begin
            mismatches0 = mismatches0 + 1;
            if (mismatches0 <= 10)
                $display("MISMATCH U1=0 t=%0d H=%0d V=%0d rtl=%b ref=%b", t, H, V, rtl0, ref0_out);
        end

        // events, counted on the module
        if (dut1.a7_q && !p_snd1) sound_pulses1 = sound_pulses1 + 1;
        if (dut0.a7_q && !p_snd0) sound_pulses0 = sound_pulses0 + 1;
        if (!r1_ROCK_HIT_n && p_rockhit_n) rock_hits = rock_hits + 1;
        if (r1_G_ON) game_ticks = game_ticks + 1;
        if (r1_TIME_BCD != p_time) time_counts = time_counts + 1;
        if (r1_CACTUS) cactus_px = cactus_px + 1;

        if (r1_CACTUS_SOUND !== (dut1.a7_q & ~V[5])) fail("CACTUS SOUND is not A7 Q and not 32V");
        if (r1_ROCKS_OUT && !G_MAN_C_n) fail("ROCKS OUT under the gunman");

        p_snd1 = dut1.a7_q; p_snd0 = dut0.a7_q; p_rockhit_n = r1_ROCK_HIT_n;
        p_time = r1_TIME_BCD;
    end

    // cactus pixels per frame, to see shot cacti disappear and come back
    always @(posedge V_RESET) begin
        last_frame_cactus = cactus_px;
        cactus_px = 0;
        frame = frame + 1;
    end

    // ---- frame dumps for rendering -----------------------------------------------------
    integer fd = 0;
    reg [8*16-1:0] fname;
    reg dumping = 0;
    always @(negedge clk) if (phase == 2'd3 && dumping && CLK && V >= 16 && H >= 80) begin
        // One character per pixel: S score/cactus, R rock, . background.
        // Sampled in the second half of each pixel. Count 454 is only half a
        // pixel, so a line is counts 80-453.
        if (H <= 9'd453)
            $fwrite(fd, "%s", !r1_SCORE_CACTUS_OUT_n ? "S" : r1_ROCKS_OUT ? "R" : ".");
        if (H == 9'd453) $fwrite(fd, "\n");
    end

    // dump the visible lines (16-261) of the current frame
    task dump_rest_of_frame(input integer n);
        begin
            $sformat(fname, "frame_%0d.txt", n);
            fd = $fopen(fname, "w");
            dumping = 1; gman_mask = 1'b0;
            @(posedge V_RESET);
            dumping = 0; gman_mask = 1'b1;
            $fclose(fd);
        end
    endtask

    // ---- stimulus ----------------------------------------------------------------------
    // Inputs change 2 ns after a ce_osc edge.
    task tick(input integer n);
        repeat (n) begin
            @(posedge clk); while (!ce_osc) @(posedge clk);
        end
    endtask
    task at_tick; begin tick(1); #2; end endtask

    // a pulse on one input, `width` ticks long, then `gap` ticks
    `define PULSE(sig, width, gap) \
        begin at_tick; sig = ~sig; tick(width); #2; sig = ~sig; tick(gap); end

    task wait_line(input integer line);
        while (V != line[8:0]) at_tick;
    endtask

    integer i;
    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_wnr00003_playfield.vcd");
            $dumpvars(0, tb_wnr00003_playfield);
        end

        // frame 0: power-on state, game off, time 00
        #1 @(posedge V_RESET);

        // frame 1: start a game, score some points
        wait_line(4);
        at_tick; G_ON_PULSE_n = 0; tick(100); #2; G_ON_PULSE_n = 1;
        for (i = 0; i < 27; i = i + 1) `PULSE(HITR1, 10, 10)   // left score 54
        for (i = 0; i < 51; i = i + 1) `PULSE(HITL1, 10, 10)   // right score 102 -> 02
        if (r1_SCORE_L_BCD !== 8'h54) fail("left score after 27 hits is not 54");
        if (r1_SCORE_R_BCD !== 8'h02) fail("right score after 51 hits is not 02 (wraps)");

        // frame 2: hit counter 0, bullets over cacti and rocks
        @(posedge V_RESET); #1 c_full = last_frame_cactus;
        wait_line(17);
        at_tick; bullets_on = 1;
        @(posedge V_RESET); #1 c_shooting = last_frame_cactus;
        at_tick; bullets_on = 0;

        // frame 3: what was shot stays gone
        @(posedge V_RESET); #1 c_shot = last_frame_cactus;

        // frame 4: /RST and HIT5 in the blank bring the cacti back and clear the
        // rock hit. Frames 4-11: hit counter 0-7, one frame each, dumped. In
        // each frame's blank the left score gains 10 and the right score 2, so
        // every digit is drawn in both the tens and the units place.
        wait_line(4);
        `PULSE(RST_n, 50, 0)
        `PULSE(HIT5, 50, 0)
        for (i = 0; i < 8; i = i + 1) begin
            if (i > 0) begin
                wait_line(4);
                `PULSE(HIT3, 20, 20)
                repeat (5) `PULSE(HITR1, 10, 10)
                `PULSE(HITL1, 10, 10)
            end
            dump_rest_of_frame(i);
            #1 if (i == 0) c_restored = last_frame_cactus;
        end

        // frame 12: shoot again with the counter at 8 (QC = 0); the game is over
        // by now, so the rock hit must not latch (B7 /CLR from /G-ON)
        if (r1_G_ON) fail("game still on in frame 12");
        if (r1_TIME_BCD !== 8'h00) fail("game ended with the time not at 00");
        wait_line(17);
        at_tick; bullets_on = 1;
        @(posedge V_RESET); at_tick; bullets_on = 0;
        if (!r1_ROCK_HIT_n) fail("rock hit latched with the game off");
        @(posedge V_RESET);

        $display("");
        $display("ticks compared        %0d (%0d frames)", t, frame);
        $display("module vs reference   U1=1: %0d mismatches, U1=0: %0d mismatches",
                 mismatches1, mismatches0);
        $display("hit counter           %0d", r1_HIT_COUNT);
        $display("scores                left %h, right %h (after 62 and 58 hits)",
                 r1_SCORE_L_BCD, r1_SCORE_R_BCD);
        if (r1_SCORE_L_BCD !== 8'h24 || r1_SCORE_R_BCD !== 8'h16)
            fail("final scores are not 24 and 16 (124 and 116, wrapped)");
        $display("game                  %0d ticks with G-ON, %0d time changes, time now %h",
                 game_ticks, time_counts, r1_TIME_BCD);
        $display("rock hits latched     %0d", rock_hits);
        $display("A7 pulses             U1=1: %0d, U1=0: %0d", sound_pulses1, sound_pulses0);
        $display("cactus pixels/frame   %0d full, %0d while shooting, %0d after, %0d after /RST",
                 c_full, c_shooting, c_shot, c_restored);

        // expected game: the load to 90, then 90 counts; the first count after
        // the long first high time, then one every 5000 ticks
        if (time_counts != 91) fail("time did not load 90 and step to 00");
        if (game_ticks < T_FIRST + 89 * 5000 || game_ticks > T_FIRST + 89 * 5000 + 2)
            fail("game length");
        if (rock_hits == 0) fail("no rock hit was latched");
        if (sound_pulses1 == 0 || sound_pulses0 == 0) fail("A7 never fired");
        if (!(c_shot < c_shooting && c_shooting < c_full && c_restored == c_full))
            fail("shot cacti did not disappear and come back");
        $display("checks failed         %0d", failures);
        $display("");

        if (mismatches1 == 0 && mismatches0 == 0 && failures == 0) $display("PASS");
        else $display("FAIL");
        $finish;
    end

    initial begin
        #(CLK_NS * 4 * FRAME_TICKS * 20);
        $display("FAIL: timeout");
        $finish;
    end

endmodule

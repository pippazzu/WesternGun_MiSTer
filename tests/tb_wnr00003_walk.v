// Walking clock test: the J4 555 at its real timing, both values
// of its capacitor (gunman trace U5: 47 uF on the schematic, 4.7 uF on the
// assembly drawing).
//
// tb_wnr00003_gunman shortens the walking clock so that its run stays short.
// This test leaves the module's and the reference's own 555 timing in place
// (derived from WALK_CAP_NF) and checks, for each capacitor:
//   - every gunman output, module against reference, once per crystal tick;
//   - FOOTSTEPS R: the first rise after G-ON, its period and its high time,
//     against 0.693 x (4.7 k + 2 x 15 k) x C computed here;
//   - the walking frames 0 -> 1 -> 2 on the module's FRAME_R.
// The position inputs are static: no window, no push (F = G = low), so both
// walking counters run and FOOTSTEPS R follows WALK_CLK.
//
// One tick of clk is one crystal tick (ce_osc always high), so the 4.41 s of
// game time for 47 uF stay within about a minute of simulation.
//
// Run: python tests/run_sim.py wnr00003_walk

`timescale 1ns/1ps

module tb_wnr00003_walk;

    localparam real OSC_HZ = 14.314e6;
    localparam real CLK_NS = 1.0e9 / OSC_HZ;

    reg clk = 1'b0;
    always #(CLK_NS / 2.0) clk = ~clk;
    reg G_ON = 1'b0;

    `define GM_PORTS(p) \
        .HPOS_L(4'd0), .VPOS_L(4'd0), .H_WINDOW_L(1'b0), .V_WINDOW_L(1'b0), \
        .E_L(1'b0), .E_L_n(1'b1), .F_L(1'b0), .G_L(1'b0), \
        .HPOS_R(4'd0), .VPOS_R(4'd0), .H_WINDOW_R(1'b0), .V_WINDOW_R(1'b0), \
        .E_R(1'b1), .E_R_n(1'b0), .F_R(1'b0), .G_R(1'b0), \
        .HITL7(1'b0), .HITR7(1'b0), .FLASH_L(1'b0), .FLASH_R(1'b0), \
        .GUN_A(1'b1), .GUN_B(1'b1), .GUN_C(1'b1), .GUN_D(1'b0), \
        .G_ON(G_ON), .SCORE_CACTUS_n(1'b1), .COMP_SYNC_R_n(1'b1), \
        .COMP_WINDOW_L(), .COMP_WINDOW_L_n(), .COMP_WINDOW_R_n(), \
        .G_MAN_BODY(), .G_MAN_FOOT(), .G_MAN_L(p``[0]), .G_MAN_R(p``[1]), \
        .G_MAN_C(p``[2]), .G_MAN_C_n(p``[3]), .G_MAN_L_OUT(p``[4]), .G_MAN_R_OUT(p``[5]), \
        .FOOTSTEPS_L(p``[6]), .FOOTSTEPS_R(p``[7]), .ROW_n(), \
        .GUN_TIP1(), .GUN_TIP2(), .GUN_TIP3(), .HC()

    // ---- 47 uF (schematic) and 4.7 uF (assembly drawing, the default) ----------
    wire [7:0] r47, f47, r4u7, f4u7;
    wire [1:0] frame47, frame4u7;
    wnr00003_gunman #(.WALK_CAP_NF(47_000)) gunman_47 (
        .clk(clk), .ce_osc(1'b1), .N6_A(), .N6_D(8'h00),
        .FRAME_L(), .FRAME_R(frame47), `GM_PORTS(r47)
    );
    wnr00003_gunman_ref #(.WALK_CAP_NF(47_000)) ref_47 (.TB(clk), `GM_PORTS(f47));
    wnr00003_gunman #(.WALK_CAP_NF(4_700)) gunman_4u7 (
        .clk(clk), .ce_osc(1'b1), .N6_A(), .N6_D(8'h00),
        .FRAME_L(), .FRAME_R(frame4u7), `GM_PORTS(r4u7)
    );
    wnr00003_gunman_ref #(.WALK_CAP_NF(4_700)) ref_4u7 (.TB(clk), `GM_PORTS(f4u7));

    // ---- comparison, once per tick ------------------------------------------------
    integer t = 0, mismatches = 0, failures = 0;
    always @(negedge clk) if (G_ON) begin
        t = t + 1;
        if (r47 !== f47 || r4u7 !== f4u7) begin
            mismatches = mismatches + 1;
            if (mismatches <= 10)
                $display("MISMATCH t=%0d 47u rtl=%b ref=%b  4.7u rtl=%b ref=%b",
                         t, r47, f47, r4u7, f4u7);
        end
    end

    task fail(input [8*72-1:0] what);
        begin
            failures = failures + 1;
            $display("FAIL %0s", what);
        end
    endtask

    // ---- FOOTSTEPS R edges, in ticks since G-ON ---------------------------------------
    // rise[k], fall[k]: tick of the k-th rise and fall (k from 0)
    integer rise47 [0:7], fall47 [0:7], rise4u7 [0:31], fall4u7 [0:31];
    integer nr47 = 0, nf47 = 0, nr4u7 = 0, nf4u7 = 0;
    reg last47 = 1'b0, last4u7 = 1'b0;
    always @(negedge clk) if (G_ON) begin
        if (r47[7] && !last47 && nr47 < 8)         begin rise47[nr47] = t;   nr47 = nr47 + 1;   end
        if (!r47[7] && last47 && nf47 < 8)         begin fall47[nf47] = t;   nf47 = nf47 + 1;   end
        if (r4u7[7] && !last4u7 && nr4u7 < 32)     begin rise4u7[nr4u7] = t; nr4u7 = nr4u7 + 1; end
        if (!r4u7[7] && last4u7 && nf4u7 < 32)     begin fall4u7[nf4u7] = t; nf4u7 = nf4u7 + 1; end
        last47 = r47[7]; last4u7 = r4u7[7];
    end

    // ---- walking frames seen on FRAME_R, in order ------------------------------------
    reg [1:0] seq47 [0:7], seq4u7 [0:7];
    integer ns47 = 0, ns4u7 = 0;
    reg [1:0] prev47 = 2'd0, prev4u7 = 2'd0;
    always @(negedge clk) if (G_ON) begin
        if (frame47 != prev47 && ns47 < 8)    begin seq47[ns47] = frame47;    ns47 = ns47 + 1;    end
        if (frame4u7 != prev4u7 && ns4u7 < 8) begin seq4u7[ns4u7] = frame4u7; ns4u7 = ns4u7 + 1; end
        prev47 = frame47; prev4u7 = frame4u7;
    end

    // ---- expected 555 times, from the components --------------------------------------
    localparam real R6 = 4_700.0, R7 = 15_000.0;
    function real ticks(input real seconds);
        ticks = seconds * OSC_HZ;
    endfunction

    // measured ticks against the expected time; 0.1 % covers rounding and ln 3
    task check(input [8*40-1:0] what, input integer measured, input real expected_s);
        real err;
        begin
            err = (measured - ticks(expected_s)) / ticks(expected_s);
            $display("  %0s: %0d ticks = %0.4f s, expected %0.4f s",
                     what, measured, measured / OSC_HZ, expected_s);
            if (err > 0.001 || err < -0.001) fail(what);
        end
    endtask

    task check_cap(input [8*8-1:0] name, input real c,
                   input integer first_rise, input integer second_rise, input integer first_fall);
        begin
            $display("%0s:", name);
            check("first rise after G-ON", first_rise, 1.0986 * (R6 + R7) * c);
            check("period (one walking frame)", second_rise - first_rise, 0.693 * (R6 + 2.0 * R7) * c);
            check("high time", first_fall - first_rise, 0.693 * R7 * c);
        end
    endtask

    integer k;
    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_wnr00003_walk.vcd");
            $dumpvars(0, tb_wnr00003_walk);
        end
        // G-ON low holds the 555 reset, then a game starts
        #(CLK_NS * 100.5);
        G_ON = 1'b1;

        // 47 uF: the first rise and two more walking frames
        wait (nr47 == 3);
        #(CLK_NS * 10);

        $display("");
        check_cap("47 uF", 47.0e-6, rise47[0], rise47[1], fall47[0]);
        check_cap("4.7 uF", 4.7e-6, rise4u7[0], rise4u7[1], fall4u7[0]);
        // every period, not only the first
        for (k = 1; k + 1 < nr4u7; k = k + 1)
            if (rise4u7[k + 1] - rise4u7[k] != rise4u7[1] - rise4u7[0]) fail("4.7 uF period varies");
        if (rise47[2] - rise47[1] != rise47[1] - rise47[0]) fail("47 uF period varies");

        $display("walking frames, 47 uF:  %0d changes, %0d %0d", ns47, seq47[0], seq47[1]);
        if (ns47 < 2 || seq47[0] != 1 || seq47[1] != 2) fail("47 uF walking frames not 0 -> 1 -> 2");
        $display("walking frames, 4.7 uF: %0d changes, %0d %0d %0d %0d",
                 ns4u7, seq4u7[0], seq4u7[1], seq4u7[2], seq4u7[3]);
        if (ns4u7 < 4 || seq4u7[0] != 1 || seq4u7[1] != 2 || seq4u7[2] != 0 || seq4u7[3] != 1)
            fail("4.7 uF walking frames not 0 -> 1 -> 2 -> 0");

        $display("");
        $display("ticks compared        %0d (%0.2f s)", t, t / OSC_HZ);
        $display("module vs reference   %0d mismatches", mismatches);
        $display("checks failed         %0d", failures);
        $display("");
        if (mismatches == 0 && failures == 0) $display("PASS");
        else $display("FAIL");
        $finish;
    end

    initial begin
        #(CLK_NS * OSC_HZ * 6.0);
        $display("FAIL: timeout");
        $finish;
    end

endmodule

// Comparison testbench: rtl/wnr00002_timing.v against the pin-wired
// reference tests/ref/wnr00002_timing_ref.v, plus the timing figures
// measured on the result.
//
// Both circuits come from the same trace, so equality catches implementation
// errors, not reading errors.
//
// Run: python tests/run_sim.py wnr00002_timing   (add +vcd for a waveform)

`timescale 1ns/1ps

module tb_wnr00002_timing;

    localparam real OSC_HZ   = 14.314e6;               // WNN0001A parts list item 2
    localparam real HALF_NS  = 1.0e9 / OSC_HZ / 2.0;
    localparam integer FRAMES = 3;

    // ---- crystal and the two circuits --------------------------------------
    reg OSC_B = 1'b0;
    always #(HALF_NS) OSC_B = ~OSC_B;

    reg run = 1'b0;   // RTL is held at its start state until the reference gets there

    `define TIMING_PORTS(p) \
        .H(p``H), .V(p``V), \
        .H8_n(p``H8_n), .H256_n(p``H256_n), .V1_n(p``V1_n), .V4_n(p``V4_n), \
        .V8_n(p``V8_n), .V16_n(p``V16_n), .V256_n(p``V256_n), \
        .H_RESET(p``H_RESET), .H_RESET_n(p``H_RESET_n), \
        .V_RESET(p``V_RESET), .V_RESET_n(p``V_RESET_n), \
        .H_BL(p``H_BL), .H_BL_n(p``H_BL_n), .V_BL(p``V_BL), .V_BL_n(p``V_BL_n), \
        .H_SYNC_n(p``H_SYNC_n), .V_SYNC_n(p``V_SYNC_n), .COMP_SYNC(p``COMP_SYNC), \
        .COMP_SYNC_n(p``COMP_SYNC_n), .COMP_SYNC_R_n(p``COMP_SYNC_R_n)

    `define TIMING_WIRES(p) \
        wire [8:0] p``H, p``V; \
        wire p``CLK, p``H8_n, p``H256_n, p``V1_n, p``V4_n, p``V8_n, p``V16_n, p``V256_n; \
        wire p``H_RESET, p``H_RESET_n, p``V_RESET, p``V_RESET_n; \
        wire p``H_BL, p``H_BL_n, p``V_BL, p``V_BL_n; \
        wire p``H_SYNC_n, p``V_SYNC_n, p``COMP_SYNC, p``COMP_SYNC_n, p``COMP_SYNC_R_n;

    `TIMING_WIRES(r_)
    `TIMING_WIRES(f_)

    // RTL: clk rises with OSC_B, which is the falling edge of OSC_CLK (E2 pin 8)
    wnr00002_timing dut (
        .clk(OSC_B), .ce_osc(run), .CLK(r_CLK), .clk_fall(), .clk_rise(),
        `TIMING_PORTS(r_)
    );

    wnr00002_timing_ref reference (
        .OSC_B(OSC_B), .CLK(f_CLK),
        `TIMING_PORTS(f_)
    );

    // Every output, in one vector, for the comparison
    `define PACK(p) { p``CLK, p``H, p``V, p``H8_n, p``H256_n, p``V1_n, p``V4_n, \
        p``V8_n, p``V16_n, p``V256_n, p``H_RESET, p``H_RESET_n, p``V_RESET, \
        p``V_RESET_n, p``H_BL, p``H_BL_n, p``V_BL, p``V_BL_n, p``H_SYNC_n, \
        p``V_SYNC_n, p``COMP_SYNC, p``COMP_SYNC_n, p``COMP_SYNC_R_n }

    wire [37:0] rtl_out = `PACK(r_);
    wire [37:0] ref_out = `PACK(f_);

    // ---- measurements (on the RTL; the comparison shows the reference agrees)
    // Sample 0 is the RTL's start state, the first tick of a frame. The
    // previous-sample values below make its edges (CLK, both resets, both
    // blanks just set) count as seen at sample 0.
    integer t = -1;             // samples = half pixel clocks since the start
    integer mismatches = 0, failures = 0;

    reg     p_hres = 1'b0, p_vres = 1'b0, p_hbl = 1'b0, p_vbl = 1'b0;
    reg     p_hs = 1'b1, p_vs = 1'b1, p_clk = 1'b0;
    reg [8:0] p_h = 9'd0, p_v = 9'd0;
    integer t_hres = 0, t_vres = 0, t_hbl = 0, t_hs = 0, t_vbl = 0, t_vs = 0, t_v = 0;
    integer lines = 0, frames_seen = 0;
    integer hbl_first, hbl_last, hs_first, hs_last, vbl_first, vbl_last, vs_first, vs_last;

    task check(input [8*40-1:0] what, input integer got, input integer want);
        if (got !== want) begin
            failures = failures + 1;
            if (failures <= 20)
                $display("FAIL t=%0d %0s: got %0d, want %0d", t, what, got, want);
        end
    endtask

    // Settled values are sampled half an OSC period after each OSC_B rising edge.
    always @(negedge OSC_B) if (run) begin
        t = t + 1;

        if (rtl_out !== ref_out) begin
            mismatches = mismatches + 1;
            if (mismatches <= 10)
                $display("MISMATCH t=%0d rtl=%b ref=%b", t, rtl_out, ref_out);
        end

        check("CLK toggles every sample", r_CLK, !p_clk);

        // line length, between H-RESET rising edges
        if (r_H_RESET && !p_hres) begin
            if (t_hres) check("line length (half clocks)", t - t_hres, 910);
            t_hres = t;
            lines = lines + 1;
        end

        // frame length, between V-RESET rising edges
        if (r_V_RESET && !p_vres) begin
            if (t_vres) begin
                check("frame length (half clocks)", t - t_vres, 910 * 262);
                check("lines per frame", lines, 262);
                frames_seen = frames_seen + 1;
            end
            t_vres = t;
            lines = 0;
        end

        // time each V value lasts: line 0 one clock long, line 261 one short
        if (r_V != p_v) begin
            check("line duration (half clocks)", t - t_v,
                  p_v == 0 ? 912 : p_v == 261 ? 908 : 910);
            t_v = t;
        end

        // H-BL: rises at count 0, last high count 79
        if (r_H_BL && !p_hbl) begin t_hbl = t; hbl_first = r_H; end
        if (!r_H_BL && p_hbl) begin
            hbl_last = p_h;
            check("H-BL length (half clocks)", t - t_hbl, 161);
            check("H-BL first count", hbl_first, 0);
            check("H-BL last count", hbl_last, 79);
        end

        // /H-SYNC: low over counts 32-63
        if (!r_H_SYNC_n && p_hs) begin t_hs = t; hs_first = r_H; end
        if (r_H_SYNC_n && !p_hs) begin
            hs_last = p_h;
            check("/H-SYNC length (half clocks)", t - t_hs, 64);
            check("/H-SYNC first count", hs_first, 32);
            check("/H-SYNC last count", hs_last, 63);
        end

        // V-BL: lines 0-15
        if (r_V_BL && !p_vbl) begin t_vbl = t; vbl_first = r_V; end
        if (!r_V_BL && p_vbl) begin
            vbl_last = p_v;
            check("V-BL length (half clocks)", t - t_vbl, 16 * 910 + 2);
            check("V-BL first line", vbl_first, 0);
            check("V-BL last line", vbl_last, 15);
        end

        // /V-SYNC: low over lines 4-7
        if (!r_V_SYNC_n && p_vs) begin t_vs = t; vs_first = r_V; end
        if (r_V_SYNC_n && !p_vs) begin
            vs_last = p_v;
            check("/V-SYNC length (half clocks)", t - t_vs, 4 * 910);
            check("/V-SYNC first line", vs_first, 4);
            check("/V-SYNC last line", vs_last, 7);
        end

        // composite sync: XOR of the two, inverted on both outputs
        check("COMP SYNC = /V-SYNC xor /H-SYNC", r_COMP_SYNC, r_V_SYNC_n ^ r_H_SYNC_n);
        check("/COMP SYNC", r_COMP_SYNC_n, !r_COMP_SYNC);

        p_hres = r_H_RESET; p_vres = r_V_RESET; p_hbl = r_H_BL; p_vbl = r_V_BL;
        p_hs = r_H_SYNC_n; p_vs = r_V_SYNC_n; p_clk = r_CLK; p_h = r_H; p_v = r_V;
    end

    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_wnr00002_timing.vcd");
            $dumpvars(0, tb_wnr00002_timing);
        end

        // The reference starts from arbitrary counter states and locks within
        // a frame. The RTL starts on the first tick of a frame, so it is released
        // on the OSC edge after the reference sets V-RESET.
        @(posedge f_V_RESET);
        $display("reference reached the start of a frame at %0.1f us", $realtime / 1000.0);
        run <= 1'b1;

        wait (frames_seen == FRAMES);
        @(negedge OSC_B);

        $display("");
        $display("samples compared      %0d (half pixel clocks, %0d frames)", t, FRAMES);
        $display("RTL vs reference      %0d mismatches", mismatches);
        $display("line                  910 half clocks = 455 clocks, %0.3f kHz",
                 OSC_HZ / 910.0 / 1000.0);
        $display("frame                 262 lines, %0.3f Hz", OSC_HZ / 910.0 / 262.0);
        $display("H-BL                  counts %0d-%0d, 80.5 clocks", hbl_first, hbl_last);
        $display("/H-SYNC               counts %0d-%0d, 32 clocks, %0.2f us",
                 hs_first, hs_last, 64.0e6 / OSC_HZ);
        $display("V-BL                  lines %0d-%0d", vbl_first, vbl_last);
        $display("/V-SYNC               lines %0d-%0d", vs_first, vs_last);
        $display("timing checks failed  %0d", failures);
        $display("");
        if (mismatches == 0 && failures == 0) $display("PASS");
        else                                   $display("FAIL");
        $finish;
    end

    initial begin
        #(HALF_NS * 2 * 910 * 262 * (FRAMES + 3));
        $display("FAIL: timeout");
        $finish;
    end

endmodule

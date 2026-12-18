// SPDX-License-Identifier: GPL-3.0-or-later
// The emu top (mister/WesternGun.sv) with the framework's own arcade_video
// (mister/sys/), measured at the emu's video outputs: what MiSTer's analog
// out, direct video and the scaler receive. hps_io and the PLL are
// simulation stand-ins (tests/mister_stub/); sync_fix is taken from
// mister/sys/sys_top.v by tests/run_sim.py. Nothing is downloaded: the emu
// runs on the P-ROM images built into its core (westerngun_proms.hex), which
// is checked first.
//
// For the native 15 kHz output (scandoubler off) and the scandoubled 31 kHz
// output (forced_scandoubler), every line and frame is measured in CE_PIXEL
// pixels and clk_sys clocks: line and frame totals and rates, sync widths and
// polarity, the porches on each side of sync, and whether all of them stay
// the same from line to line and frame to frame. It checks:
//   - 15 kHz, H sync Standard (default): CE_PIXEL steady at one pulse in 8
//     clocks; 455 pixels a line and 262 lines a frame on every line and
//     frame; H: front porch 17, sync 32, back porch 32 pixels (2.4, 4.5 and
//     4.5 us); V: front porch 4, sync 4, back porch 8 lines (the board's);
//     374 x 246 active.
//   - H sync Board: the timing chain's own H sync, as docs/TIMING.md gives
//     it (front porch 33, sync 32, back porch 16 pixels), the same totals.
//   - 31 kHz: twice the line rate, 524 lines, the same frame rate.
//   - Picture Green (default): every pixel's red and blue are 192/256 and
//     185/256 of its green, rounded (white is 191, 255, 184); Grey: red, green
//     and blue equal. Both are seen.
//   - greys (OSD Levels and Brightness, the green channel): only the board's four levels
//     appear, the darkest (cactus, score, dark gunman parts) black, the
//     brightest (bullet) white at 100 %; cactus / background / rock /
//     bullet are Lifted 0 / 146 / 180 / 255, Linear 0 / 83 / 128 / 255,
//     Lifted at 75 % 0 / 110 / 135 / 191.
`timescale 1ns/1ps
`default_nettype none

module tb_westerngun_emu;
    localparam real CLK_NS = 1000.0 / 57.25;

    wire        CLK_VIDEO, CE_PIXEL, VGA_HS, VGA_VS, VGA_DE;
    wire [7:0]  VGA_R, VGA_G, VGA_B;
    wire [1:0]  VGA_SL;

    emu dut (
        .CLK_50M(1'b0), .RESET(1'b0),
        .CLK_VIDEO(CLK_VIDEO), .CE_PIXEL(CE_PIXEL),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
        .VGA_HS(VGA_HS), .VGA_VS(VGA_VS), .VGA_DE(VGA_DE), .VGA_SL(VGA_SL),
        .HDMI_WIDTH(12'd0), .HDMI_HEIGHT(12'd0),
        .CLK_AUDIO(1'b0), .SD_MISO(1'b0), .SD_CD(1'b0),
        .DDRAM_BUSY(1'b0), .DDRAM_DOUT(64'd0), .DDRAM_DOUT_READY(1'b0),
        .UART_CTS(1'b0), .UART_RXD(1'b0), .UART_DSR(1'b0),
        .USER_IN(7'h7f), .OSD_STATUS(1'b0)
    );
    // The sound board's engine is off here: it measures video, and Icarus runs the engine
    // at a few samples a second (tests/sound/fx/run.py checks it against the twin)
    defparam dut.westerngun_core.SOUND_ENGINE = 0;
    // arcade_video leaves video_mixer's HDMI_FREEZE open, which Quartus ties low
    initial force dut.arcade_video.video_mixer.HDMI_FREEZE = 1'b0;

    wire clk = CLK_VIDEO;

    integer failures = 0;
    task fail(input [8*72-1:0] what);
        begin
            failures = failures + 1;
            if (failures <= 30) $display("FAIL %0s", what);
        end
    endtask

    // ---- the drafts, in the core's order ----------------------------------------------------
    reg [7:0] c3 [0:31], d4 [0:31], c7 [0:31], n6 [0:31];
    reg [7:0] rom [0:127];
    integer i, prom_wrong = 0;
    initial begin
        $readmemh("rocks_c3.hex", c3); $readmemh("rocks_d4.hex", d4);
        $readmemh("cactus_c7.hex", c7); $readmemh("gunman_n6.hex", n6);
        for (i = 0; i < 32; i = i + 1) begin
            rom[i] = c3[i]; rom[32 + i] = d4[i]; rom[64 + i] = c7[i]; rom[96 + i] = n6[i];
        end
    end

    // ---- measurements at the emu's outputs ---------------------------------------------------
    // A line starts where H sync starts; a frame where V sync starts (both
    // positive at arcade_video's output).
    integer clocks = 0, ce_gap = 0, ce_gap_min, ce_gap_max;
    integer px = 0, hs_w = 0, de_start = -1, de_len = 0, line_clocks = 0, last_hs_clock = 0;
    integer line_px_min, line_px_max, hs_w_min, hs_w_max, hbp_min, hbp_max, hfp_min, hfp_max;
    integer de_len_min, de_len_max, lclk_min, lclk_max;
    integer lines = 0, vs_w = 0, first_active = -1, active_lines = 0, last_vs_clock = 0;
    integer lines_min, lines_max, vs_w_min, vs_w_max, vbp_min, vbp_max, vfp_min, vfp_max;
    integer act_min, act_max, fclk_min, fclk_max, frames_seen = 0;
    integer hist [0:255];
    integer px_green = 0, px_grey = 0;
    reg [23:0] bright_rgb = 24'd0;        // the brightest pixel seen in Picture Green
    reg     hs_q = 0, vs_q = 0, de_q = 0, measuring = 0, line_ok = 0, frame_ok = 0, keep_hist = 0;

    task reset_stats;
        begin
            ce_gap_min = 1 << 30; ce_gap_max = 0;
            line_px_min = 1 << 30; line_px_max = 0; hs_w_min = 1 << 30; hs_w_max = 0;
            hbp_min = 1 << 30; hbp_max = -1; hfp_min = 1 << 30; hfp_max = -1;
            de_len_min = 1 << 30; de_len_max = 0; lclk_min = 1 << 30; lclk_max = 0;
            lines_min = 1 << 30; lines_max = 0; vs_w_min = 1 << 30; vs_w_max = 0;
            vbp_min = 1 << 30; vbp_max = -1; vfp_min = 1 << 30; vfp_max = -1;
            act_min = 1 << 30; act_max = 0; fclk_min = 1 << 30; fclk_max = 0;
            frames_seen = 0; line_ok = 0; frame_ok = 0;
            for (i = 0; i < 256; i = i + 1) hist[i] = 0;
        end
    endtask

    `define MINMAX(v, lo, hi) begin if ((v) < lo) lo = (v); if ((v) > hi) hi = (v); end

    always @(posedge clk) begin
        clocks = clocks + 1;
        ce_gap = ce_gap + 1;
        if (CE_PIXEL) begin
            if (measuring) `MINMAX(ce_gap, ce_gap_min, ce_gap_max)
            ce_gap = 0;
            if (VGA_HS && !hs_q) begin
                // close the line that ends here
                if (measuring && line_ok) begin
                    `MINMAX(px, line_px_min, line_px_max)
                    `MINMAX(hs_w, hs_w_min, hs_w_max)
                    `MINMAX(clocks - last_hs_clock, lclk_min, lclk_max)
                    if (de_start >= 0) begin
                        `MINMAX(de_start - hs_w, hbp_min, hbp_max)
                        `MINMAX(px - de_start - de_len, hfp_min, hfp_max)
                        `MINMAX(de_len, de_len_min, de_len_max)
                    end
                end
                line_ok = measuring;
                if (de_start >= 0) begin
                    if (first_active < 0) first_active = lines;
                    active_lines = active_lines + 1;
                end
                lines = lines + 1;
                if (VGA_VS) vs_w = vs_w + 1;
                last_hs_clock = clocks;
                px = 0; hs_w = 0; de_start = -1; de_len = 0;
            end
            if (VGA_VS && !vs_q) begin
                if (measuring && frame_ok) begin
                    `MINMAX(lines, lines_min, lines_max)
                    `MINMAX(vs_w, vs_w_min, vs_w_max)
                    `MINMAX(first_active - vs_w, vbp_min, vbp_max)
                    `MINMAX(lines - first_active - active_lines, vfp_min, vfp_max)
                    `MINMAX(active_lines, act_min, act_max)
                    `MINMAX(clocks - last_vs_clock, fclk_min, fclk_max)
                    frames_seen = frames_seen + 1;
                end
                frame_ok = measuring;
                last_vs_clock = clocks;
                // the H sync that starts this frame's first line was counted
                // above, before V sync rose: this frame starts at line 0
                lines = 0; vs_w = 0; first_active = -1; active_lines = 0;
            end
            if (VGA_HS) hs_w = hs_w + 1;
            if (VGA_DE) begin
                if (de_start < 0) de_start = px;
                de_len = de_len + 1;
                if (keep_hist) hist[VGA_G] = hist[VGA_G] + 1;
                if (dut.hps_io.status_r[15]) begin
                    px_grey = px_grey + 1;
                    if (VGA_R !== VGA_G || VGA_R !== VGA_B) fail("Picture Grey: not grey");
                end else begin
                    px_green = px_green + 1;
                    if (VGA_G > bright_rgb[15:8]) bright_rgb = {VGA_R, VGA_G, VGA_B};
                    if (VGA_R !== (VGA_G * 192 + 128) / 256 || VGA_B !== (VGA_G * 185 + 128) / 256)
                        fail("Picture Green: red or blue not the tint's fraction of green");
                end
            end
            px = px + 1;
            hs_q = VGA_HS; vs_q = VGA_VS; de_q = VGA_DE;
        end
    end

    task frames(input integer n);
        repeat (n) @(posedge VGA_VS);
    endtask

    task report(input [8*32-1:0] mode);
        real line_us, khz, hz;
        begin
            line_us = lclk_min * CLK_NS / 1000.0;
            khz = 1000.0 / line_us;
            hz  = 1.0e9 / (fclk_min * CLK_NS);
            $display("%0s: %0d frames measured", mode, frames_seen);
            $display("  CE_PIXEL every %0d-%0d clocks (%0.3f MHz)", ce_gap_min, ce_gap_max,
                     57.25 / ce_gap_min);
            $display("  line  %0d-%0d px, %0d-%0d clocks = %0.3f us, %0.3f kHz", line_px_min,
                     line_px_max, lclk_min, lclk_max, line_us, khz);
            $display("  H: active %0d-%0d, front porch %0d-%0d, sync %0d-%0d (%0.2f us), back porch %0d-%0d px",
                     de_len_min, de_len_max, hfp_min, hfp_max, hs_w_min, hs_w_max,
                     hs_w_min * ce_gap_min * CLK_NS / 1000.0, hbp_min, hbp_max);
            $display("     front porch %0.2f us, back porch %0.2f us",
                     hfp_min * ce_gap_min * CLK_NS / 1000.0, hbp_min * ce_gap_min * CLK_NS / 1000.0);
            $display("  frame %0d-%0d lines, %0d-%0d clocks, %0.3f Hz", lines_min, lines_max,
                     fclk_min, fclk_max, hz);
            $display("  V: active %0d-%0d, front porch %0d-%0d, sync %0d-%0d, back porch %0d-%0d lines",
                     act_min, act_max, vfp_min, vfp_max, vs_w_min, vs_w_max, vbp_min, vbp_max);
        end
    endtask

    task expect_range(input integer lo, hi, want, input [8*48-1:0] what);
        if (lo != want || hi != want) begin
            failures = failures + 1;
            $display("FAIL %0s: %0d-%0d, want %0d", what, lo, hi, want);
        end
    endtask

    // ---- the greys ----------------------------------------------------------------------------
    task check_greys(input [8*28-1:0] curve, input [7:0] g_bg, g_rock, g_white);
        begin
            reset_stats;
            keep_hist = 1;
            frames(1);
            keep_hist = 0;
            $display("greys in the active picture, %0s:", curve);
            for (i = 0; i < 256; i = i + 1)
                if (hist[i]) $display("  %3d: %0d px", i, hist[i]);
            for (i = 0; i < 256; i = i + 1)
                if (hist[i] && i != g_bg && i != 0 && i != g_rock && i != g_white)
                    fail("a grey that is none of the board's levels");
            if (!hist[g_bg] || !hist[0] || !hist[g_rock])
                fail("background, cactus or rock grey missing");
        end
    endtask

    initial begin
        reset_stats;
        // ---- no ROM download: the emu's core holds the drafts from power-on ----
        repeat (100) @(posedge clk);
        for (i = 0; i < 128; i = i + 1)
            if (dut.westerngun_core.prom[i] !== rom[i]) prom_wrong = prom_wrong + 1;
        $display("built-in P-ROMs: %0d of 128 bytes differ from the drafts", prom_wrong);
        if (prom_wrong != 0) fail("the emu's core does not hold the P-ROM drafts at power-on");

        // ---- native 15 kHz ----
        frames(2);
        measuring = 1;
        frames(3);
        measuring = 0;
        report("15 kHz (scandoubler off)");
        expect_range(ce_gap_min, ce_gap_max, 8, "CE_PIXEL period, clocks");
        expect_range(line_px_min, line_px_max, 455, "pixels per line");
        expect_range(lclk_min, lclk_max, 455 * 8, "clocks per line");
        expect_range(de_len_min, de_len_max, 374, "active pixels per line");
        expect_range(hs_w_min, hs_w_max, 32, "H sync, pixels");
        expect_range(hfp_min, hfp_max, 17, "H front porch, pixels");
        expect_range(hbp_min, hbp_max, 32, "H back porch, pixels");
        expect_range(lines_min, lines_max, 262, "lines per frame");
        expect_range(fclk_min, fclk_max, 455 * 262 * 8, "clocks per frame");
        expect_range(act_min, act_max, 246, "active lines");
        expect_range(vs_w_min, vs_w_max, 4, "V sync, lines");
        expect_range(vfp_min, vfp_max, 4, "V front porch, lines");
        expect_range(vbp_min, vbp_max, 8, "V back porch, lines");

        // ---- the board's own H sync ----
        dut.hps_io.status_r[12] = 1'b1;
        reset_stats;
        frames(2);
        measuring = 1;
        frames(2);
        measuring = 0;
        report("15 kHz, H sync = Board");
        expect_range(line_px_min, line_px_max, 455, "pixels per line");
        expect_range(de_len_min, de_len_max, 374, "active pixels per line");
        expect_range(hs_w_min, hs_w_max, 32, "H sync, pixels");
        expect_range(hfp_min, hfp_max, 33, "H front porch, pixels");
        expect_range(hbp_min, hbp_max, 16, "H back porch, pixels");
        expect_range(lines_min, lines_max, 262, "lines per frame");
        expect_range(act_min, act_max, 246, "active lines");
        expect_range(vs_w_min, vs_w_max, 4, "V sync, lines");
        expect_range(vfp_min, vfp_max, 4, "V front porch, lines");
        expect_range(vbp_min, vbp_max, 8, "V back porch, lines");
        dut.hps_io.status_r[12] = 1'b0;

        // ---- the greys, with a game on (gunmen on screen) ----
        dut.hps_io.joystick_0_r[7] = 1'b1;
        frames(1);
        dut.hps_io.joystick_0_r[7] = 1'b0;
        frames(2);
        check_greys("Lifted, 100 %", 8'd146, 8'd180, 8'd255);
        dut.hps_io.status_r[11] = 1'b1;
        frames(1);
        check_greys("Linear, 100 %", 8'd83, 8'd128, 8'd255);
        dut.hps_io.status_r[11] = 1'b0;
        dut.hps_io.status_r[14:13] = 2'd2;
        frames(1);
        check_greys("Lifted, 75 %", 8'd110, 8'd135, 8'd191);
        dut.hps_io.status_r[14:13] = 2'd0;
        // Picture Grey: the same greys, red = green = blue
        dut.hps_io.status_r[15] = 1'b1;
        frames(1);
        check_greys("Lifted, 100 %, Picture Grey", 8'd146, 8'd180, 8'd255);
        dut.hps_io.status_r[15] = 1'b0;
        $display("Picture Green: %0d px checked, brightest (%0d, %0d, %0d), white (%0d, 255, %0d); Picture Grey: %0d px checked",
                 px_green, bright_rgb[23:16], bright_rgb[15:8], bright_rgb[7:0],
                 dut.westerngun_core.tint(8'd255, 9'd192), dut.westerngun_core.tint(8'd255, 9'd185), px_grey);
        if (px_green == 0 || px_grey == 0) fail("a Picture setting not seen");
        if (dut.westerngun_core.tint(8'd255, 9'd192) != 8'd191 || dut.westerngun_core.tint(8'd255, 9'd185) != 8'd184)
            fail("Picture Green: white is not (191, 255, 184)");

        // ---- scandoubled 31 kHz ----
        dut.hps_io.forced_scandoubler_r = 1'b1;
        reset_stats;
        frames(3);
        measuring = 1;
        frames(2);
        measuring = 0;
        report("31 kHz (forced_scandoubler)");
        expect_range(lclk_min, lclk_max, 455 * 4, "clocks per line");
        expect_range(lines_min, lines_max, 524, "lines per frame");
        expect_range(fclk_min, fclk_max, 455 * 262 * 8, "clocks per frame");
        expect_range(act_min, act_max, 492, "active lines");

        if (failures == 0) $display("PASS");
        else $display("FAIL: %0d checks", failures);
        $finish;
    end
endmodule

`default_nettype wire

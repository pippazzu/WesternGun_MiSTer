// Testbench for the P-ROM images built into the MiSTer core
// (rtl/mister/westerngun_core.v, PROM_INIT): the core runs with no ROM
// download.
//
// Two cores run side by side from power-on with the same controls:
//   built_in    PROM_INIT = westerngun_proms.hex (the drafts, as
//               scripts/make_roms.py writes them for the build); no download;
//   downloaded  PROM_INIT empty; the same 128 bytes sent as ioctl index 0,
//               as an MRA with a ROM zip sends them.
//
// Checks:
//   - built_in holds the 128 draft bytes at power-on, before any clock;
//   - downloaded holds zeros at power-on and the drafts after the download;
//   - from the first frame after the download, through Start and a few
//     frames of play, both cores give the same grey, sync and blanking on
//     every clock, and the frames hold rock, cactus and gunman pixels;
//   - a download into built_in replaces its images (the override).
//
// Run: python tests/run_sim.py westerngun_core_proms
`timescale 1ns/1ps

module tb_westerngun_core_proms;

    localparam real CLK_NS = 1.0e9 / 57.25e6;
    reg clk = 1'b0;
    always #(CLK_NS / 2.0) clk = ~clk;

    reg  [31:0] joy0 = 32'd0;
    localparam B_RIGHT = 0, B_FIRE = 4, B_START = 7;

    // ---- built_in: no download until the override check at the end ----
    reg         over_download = 1'b0, over_wr = 1'b0;
    reg  [26:0] over_addr = 27'd0;
    reg  [ 7:0] over_dout = 8'd0;
    wire        a_ce, a_hs, a_vs, a_hb, a_vb;
    wire [ 7:0] a_grey;
    westerngun_core #(.PROM_INIT("westerngun_proms.hex")) built_in (
        .clk(clk), .ioctl_download(over_download), .ioctl_index(8'd0), .ioctl_wr(over_wr),
        .ioctl_addr(over_addr), .ioctl_dout(over_dout), .joystick_0(joy0), .joystick_1(32'd0),
        .status(128'd0), .ce_out(a_ce), .grey(a_grey), .hs(a_hs), .vs(a_vs), .hb(a_hb), .vb(a_vb),
        .audio()
    );

    // ---- downloaded ----
    reg         ioctl_download = 1'b0, ioctl_wr = 1'b0;
    reg  [26:0] ioctl_addr = 27'd0;
    reg  [ 7:0] ioctl_dout = 8'd0;
    wire        b_ce, b_hs, b_vs, b_hb, b_vb;
    wire [ 7:0] b_grey;
    westerngun_core downloaded (
        .clk(clk), .ioctl_download(ioctl_download), .ioctl_index(8'd0), .ioctl_wr(ioctl_wr),
        .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout), .joystick_0(joy0), .joystick_1(32'd0),
        .status(128'd0), .ce_out(b_ce), .grey(b_grey), .hs(b_hs), .vs(b_vs), .hb(b_hb), .vb(b_vb),
        .audio()
    );

    // ---- the drafts ----
    reg [7:0] c3 [0:31], d4 [0:31], c7 [0:31], n6 [0:31];
    reg [7:0] rom [0:127];
    integer i;
    initial begin
        $readmemh("rocks_c3.hex", c3); $readmemh("rocks_d4.hex", d4);
        $readmemh("cactus_c7.hex", c7); $readmemh("gunman_n6.hex", n6);
        for (i = 0; i < 32; i = i + 1) begin
            rom[i] = c3[i]; rom[32 + i] = d4[i]; rom[64 + i] = c7[i]; rom[96 + i] = n6[i];
        end
    end

    integer failures = 0;
    task fail(input [8*72-1:0] what);
        begin
            failures = failures + 1;
            if (failures <= 30) $display("FAIL %0s", what);
        end
    endtask

    // ---- both cores, clock by clock ----
    reg     comparing = 1'b0;
    integer compared = 0, differing = 0, frame = 0;
    integer rock_px = 0, cactus_px = 0, gunman_px = 0;
    reg     vs_q = 1'b0;
    always @(posedge clk) begin
        if (comparing) begin
            compared = compared + 1;
            if ({a_ce, a_hs, a_vs, a_hb, a_vb, a_grey} !== {b_ce, b_hs, b_vs, b_hb, b_vb, b_grey})
                differing = differing + 1;
            if (built_in.ce_osc && built_in.CLK) begin
                if (built_in.board.ROCKS)     rock_px   = rock_px + 1;
                if (!built_in.board.CACTUS_n) cactus_px = cactus_px + 1;
                if (built_in.board.G_MAN_L || built_in.board.G_MAN_R) gunman_px = gunman_px + 1;
            end
        end
        if (a_vs && !vs_q) frame = frame + 1;
        vs_q <= a_vs;
    end
    task frames(input integer n);
        integer target;
        begin
            target = frame + n;
            while (frame < target) @(posedge clk);
        end
    endtask

    integer wrong;
    initial begin
        // ---- power-on contents ----
        #1;
        wrong = 0;
        for (i = 0; i < 128; i = i + 1) if (built_in.prom[i] !== rom[i]) wrong = wrong + 1;
        $display("built in: %0d of 128 bytes differ from the drafts at power-on", wrong);
        if (wrong != 0) fail("the built-in P-ROMs are not the drafts");
        wrong = 0;
        for (i = 0; i < 128; i = i + 1) if (downloaded.prom[i] !== 8'h00) wrong = wrong + 1;
        if (wrong != 0) fail("a core without PROM_INIT does not power up empty");

        // ---- the download, for the second core only ----
        ioctl_download = 1'b1;
        for (i = 0; i < 128; i = i + 1) begin
            @(posedge clk); ioctl_addr = i; ioctl_dout = rom[i]; ioctl_wr = 1'b1;
            @(posedge clk); ioctl_wr = 1'b0;
        end
        @(posedge clk); ioctl_download = 1'b0;
        wrong = 0;
        for (i = 0; i < 128; i = i + 1) if (downloaded.prom[i] !== rom[i]) wrong = wrong + 1;
        if (wrong != 0) fail("the download did not land in the second core");

        // ---- both cores from the next frame on: attract, Start, a walk and a shot ----
        frames(1);
        comparing = 1'b1;
        frames(1);
        joy0[B_START] = 1'b1; frames(1); joy0[B_START] = 1'b0;
        frames(1);
        if (!built_in.board.G_ON || !downloaded.board.G_ON) fail("Start did not start a game in both cores");
        joy0[B_RIGHT] = 1'b1; joy0[B_FIRE] = 1'b1; frames(2);
        joy0[B_RIGHT] = 1'b0; joy0[B_FIRE] = 1'b0; frames(2);
        comparing = 1'b0;
        $display("no download against download: %0d clocks compared, %0d differ", compared, differing);
        $display("built in, 7 frames: %0d rock, %0d cactus and %0d gunman pixels",
                 rock_px, cactus_px, gunman_px);
        if (differing != 0) fail("the core without a download differs from the downloaded one");
        if (rock_px == 0 || cactus_px == 0 || gunman_px == 0) fail("a built-in P-ROM draws nothing");

        // ---- the override: a download replaces the built-in images ----
        over_download = 1'b1;
        for (i = 0; i < 128; i = i + 1) begin
            @(posedge clk); over_addr = i; over_dout = ~rom[i]; over_wr = 1'b1;
            @(posedge clk); over_wr = 1'b0;
        end
        @(posedge clk); over_download = 1'b0;
        wrong = 0;
        for (i = 0; i < 128; i = i + 1) if (built_in.prom[i] !== ~rom[i]) wrong = wrong + 1;
        $display("override: %0d of 128 bytes differ from the downloaded ones", wrong);
        if (wrong != 0) fail("a download did not replace the built-in P-ROMs");

        if (failures == 0) $display("PASS");
        else $display("FAIL: %0d checks", failures);
        $finish;
    end

    initial begin
        #(CLK_NS * 953_680.0 * 20.0);
        $display("FAIL: timeout");
        $finish;
    end
endmodule

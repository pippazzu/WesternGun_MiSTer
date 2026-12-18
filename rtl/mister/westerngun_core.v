// SPDX-License-Identifier: GPL-3.0-or-later
// Taito Western Gun (1975): the core for MiSTer-devel's Template_MiSTer
// framework (mister/WesternGun.sv). Not original circuitry: everything between
// the framework and the main board (rtl/westerngun_board.v), so it can be
// simulated without the framework (tests/tb_westerngun_core.v).
//
// - Clock. clk is 4x the crystal (57.25 MHz from the PLL, docs/MISTER_CORE.md);
//   ce_osc is every fourth clk, from a free-running counter. The board has no
//   reset line and its modules none either: it powers up in the modules'
//   initial state and runs, as the board runs from power-on. There is no OSD
//   reset for the same reason.
// - P-ROMs. C3, D4, C7 and N6, 32 bytes each in that order, are held in
//   registers at 0x00-0x7f and read without a clock, as the board reads its
//   P-ROMs. PROM_INIT names a hex file with their power-up contents: the
//   build writes it from the drafts in prom_draft/ (scripts/make_roms.py), so
//   the core needs no ROM file. A download as ioctl index 0 at 0x00-0x7f
//   overwrites them, for trying other images without a rebuild; the board
//   runs during it, and the picture is right from the frame after it ends.
// - Inputs: hps_io's joystick_0 (left player) and joystick_1 (right player),
//   active high, in the order of the J1 line of WesternGun.sv's CONF_STR:
//   bit 0 right, 1 left, 2 down, 3 up (walking), 4 Fire (trigger),
//   5 Gun up, 6 Gun down (the gun switch: level with neither or both held),
//   7 Start, 8 Coin.
// - Start and Coin: STAND-IN for the credit board (SPN00006A, not traced).
//   Either button of either player pulls connector 5, /G-ON PULSE, low for
//   START_PULSE clocks (1.1 ms), which starts a game (or restarts one, as the
//   connector does on the board).
// - Options, from hps_io's status word:
//     bits 10:8  playing time: 180 s (factory), 130, 150, 200, 230 s
//                (manual page 6; the playfield's 555 times scale with it)
//     bit 11     levels: Lifted (255 sqrt(x)) or Linear (255 x)
//     bit 12     H sync: Standard (17 pixels into the blank) or Board
//     bits 14:13 brightness: 100 %, 90 %, 75 %, 60 %
//     bit 15     picture: Green (the screen's tint) or Grey
// - Video: one sample per pixel clock, in the second half of each pixel (CLK
//   high), as the system test's frame dumps take it: 455 samples a line, 374
//   of them outside H-BL (counts 80-453), 246 lines outside V-BL. The grey
//   is the WNR00004 mixer's node level from black (cactus) to white
//   (bullet); gunman pixels take the rock grey (light parts) and the cactus
//   grey (dark parts). The H sync is moved
//   earlier in the board's blanking for a broadcast-like back porch (below).
//   The picture is green: `grey` is its green and red / blue are fractions of
//   it (below), or all three are `grey`. ce_out is one clk per sampled pixel,
//   for arcade_video.
// - Sound: westerngun_sound (SOUND_ENGINE, default 0: silent; 1: the sound
//   board on its fixed-point cores, in clk_snd).
`timescale 1ns/1ps
`default_nettype none

module westerngun_core #(
    parameter integer CLK_HZ       = 57_250_000,
    parameter integer START_PULSE  = 65_536,
    parameter         SOUND_ENGINE = 0,
    parameter integer SND_HZ       = 119_270_833,   // clk_snd (SOUND_ENGINE = 1)
    // hex file, 128 bytes: the P-ROMs' power-up contents; "" = all zero
    parameter         PROM_INIT    = "",
    // uncertain board readings, as in
    // westerngun_board
    parameter integer WALK_CAP_NF  = 4_700,
    // OSD Picture: Green, red and blue as /256 of green (display choice, below)
    parameter integer TINT_R256    = 192,
    parameter integer TINT_B256    = 185
) (
    input  wire        clk,
    // hps_io ROM download
    input  wire        ioctl_download,
    input  wire [ 7:0] ioctl_index,
    input  wire        ioctl_wr,
    input  wire [26:0] ioctl_addr,
    input  wire [ 7:0] ioctl_dout,
    // hps_io controls
    input  wire [31:0] joystick_0,
    input  wire [31:0] joystick_1,
    input  wire [127:0] status,
    // to arcade_video
    output reg         ce_out = 1'b0,
    output reg  [ 7:0] grey = 8'd0,             // the grey; the picture's green
    output reg  [ 7:0] red = 8'd0,
    output reg  [ 7:0] blue = 8'd0,
    output reg         hs = 1'b0,
    output reg         vs = 1'b0,
    output reg         hb = 1'b1,
    output reg         vb = 1'b1,
    // audio
    output wire signed [15:0] audio,
    input  wire        clk_snd           // the sound board's engine (SOUND_ENGINE = 1)
);
    // ---- crystal: ce_osc every fourth clk, free running ----------------------
    reg [1:0] phase = 2'd0;
    always @(posedge clk) phase <= phase + 2'd1;
    wire ce_osc = (phase == 2'd3);

    // ---- P-ROMs ----------------------------------------------------------------
    reg [7:0] prom [0:127];
    integer i;
    initial begin
        for (i = 0; i < 128; i = i + 1) prom[i] = 8'h00;
        if (PROM_INIT != "") $readmemh(PROM_INIT, prom);
    end
    always @(posedge clk)
        if (ioctl_download && ioctl_wr && ioctl_index == 8'd0 && ioctl_addr[26:7] == 20'd0)
            prom[ioctl_addr[6:0]] <= ioctl_dout;
    wire [4:0] rock_a, c7_a, n6_a;

    // ---- controls ----------------------------------------------------------------
    wire [8:0] j0 = joystick_0[8:0], j1 = joystick_1[8:0];
    // gun switch: up, level or down; level when neither or both are held
    wire up_l = j0[5] & ~j0[6], dn_l = j0[6] & ~j0[5];
    wire up_r = j1[5] & ~j1[6], dn_r = j1[6] & ~j1[5];

    // stand-in for the credit board: Start or Coin -> /G-ON PULSE
    localparam integer SW = $clog2(START_PULSE + 1);
    wire start_btn = j0[7] | j0[8] | j1[7] | j1[8];
    reg  start_q = 1'b0;
    reg [SW-1:0] start_cnt = {SW{1'b0}};
    always @(posedge clk) begin
        start_q <= start_btn;
        if (start_btn & ~start_q) start_cnt <= START_PULSE[SW-1:0];
        else if (start_cnt != 0)  start_cnt <= start_cnt - 1'd1;
    end
    wire g_on_pulse_n = (start_cnt == 0);

    // playing time; 0 = the playfield's own parameters, the factory 180 s
    reg [7:0] play_seconds;
    always @(*)
        case (status[10:8])
            3'd1:    play_seconds = 8'd130;
            3'd2:    play_seconds = 8'd150;
            3'd3:    play_seconds = 8'd200;
            3'd4:    play_seconds = 8'd230;
            default: play_seconds = 8'd0;
        endcase

    // ---- the board ------------------------------------------------------------------
    wire       CLK, H_BL, V_BL, H_SYNC_n, V_SYNC_n, G_MAN_C, G_MAN_DARK, HITL7, HITR7;
    wire [7:0] drive;
    wire       FOOTSTEPS_L, FOOTSTEPS_R, CACTUS_SOUND, ROCK_HIT_n, CONN4, CONN37, CONN40;

    westerngun_board #(.WALK_CAP_NF(WALK_CAP_NF)) board (
        .clk(clk), .ce_osc(ce_osc),
        .LEFT_L(j0[1]), .RIGHT_L(j0[0]), .UP_L(j0[3]), .DOWN_L(j0[2]),
        .LEFT_R(j1[1]), .RIGHT_R(j1[0]), .UP_R(j1[3]), .DOWN_R(j1[2]),
        .TRIGGER_L(j0[4]), .TRIGGER_R(j1[4]),
        .UP_L_n(~up_l), .CENTER_L_n(up_l | dn_l), .DOWN_L_n(~dn_l),
        .UP_R_n(~up_r), .CENTER_R_n(up_r | dn_r), .DOWN_R_n(~dn_r),
        .G_ON_PULSE_n(g_on_pulse_n), .PLAY_SECONDS(play_seconds),
        .ROCK_ROM_A(rock_a), .C3_D(prom[{2'd0, rock_a}]), .D4_D(prom[{2'd1, rock_a}]),
        .C7_A(c7_a), .C7_D(prom[{2'd2, c7_a}]),
        .N6_A(n6_a), .N6_D(prom[{2'd3, n6_a}]),
        .CLK(CLK), .clk_fall(), .H(), .V(), .H_BL(H_BL), .V_BL(V_BL),
        .H_SYNC_n(H_SYNC_n), .V_SYNC_n(V_SYNC_n),
        .VIDEO_DRIVE(drive), .VIDEO_LEVEL(), .G_MAN_C(G_MAN_C), .G_MAN_DARK(G_MAN_DARK),
        .FOOTSTEPS_L(FOOTSTEPS_L), .FOOTSTEPS_R(FOOTSTEPS_R), .CACTUS_SOUND(CACTUS_SOUND),
        .ROCK_HIT_n(ROCK_HIT_n), .CONN4(CONN4), .CONN37(CONN37), .CONN40(CONN40),
        .G_ON(), .HIT_COUNT(), .SCORE_L(), .SCORE_R(), .TIME(),
        .BULLET_L(), .BULLET_R(), .HITL7(HITL7), .HITR7(HITR7)
    );

    // ---- video: the monitor's coupling (display choice, NOT ORIGINAL CIRCUITRY) ------
    // While a gunman lies dead (HITx7, the second hit phase, 1.08 s) the board
    // drives his G-MAN OUT line inverted (HITx7 ^ G_MAN_x, WNR00003 L2): high
    // everywhere outside sync, low on his figure. At the mixer node that lifts
    // the whole picture, blanking included, by one 1 k branch: about 0.2 V, 15
    // of the levels below. The cabinet's monitor (Hitachi T-51T(A), schematic
    // TV_Monitor_Wester_Gun_T-51T-A) couples the video through capacitors with
    // no clamp: 47 uF into TR251's base and 0.1 uF (C254) from the video output
    // TR252 to the tube's cathode, which R262-R264 bias. So the tube sees the
    // picture less its average, and a lift of the whole picture lasting a
    // second shows only for the first frames; the real cabinet's footage (TV
    // Game Museum vol. 1) keeps the background from 65 to 67 of 255. The core
    // feeds a direct-coupled display, so it takes the mixer level with those
    // two lines as they would be without the inversion: the background, rocks,
    // cacti and bullets keep their greys, and the dead gunman, drawn below as a
    // gunman pixel, stays dark. The board's VIDEO_LEVEL (connector 38) keeps the
    // traced lift.
    wire [7:0] level;
    wnr00004_mixer mixer (.drive(drive ^ {4'b0000, HITR7, HITL7, 2'b00}), .level(level));

    // ---- video: greys (display choices, NOT ORIGINAL CIRCUITRY) ------------------
    // The mixer levels (wnr00004_control's table with its default VOH / VOL;
    // 0-255 = 0-3.4 V) of a cactus, background, rock and bullet pixel: drive
    // lines 1000_0011, 1010_0011, 1011_0011 and 1110_0011. Blanking on the
    // board is the background level; sync goes below it.
    localparam [7:0] LEVEL_CACTUS = 8'd170, LEVEL_BG = 8'd185,
                     LEVEL_ROCK   = 8'd193, LEVEL_BULLET = 8'd216;
    // The monitor's brightness and contrast are not on the schematics. The
    // darkest level the board draws (cactus, score) is black and the
    // brightest (bullet) is white; in between, x being the level's place
    // from 0 to 1, OSD "Levels" (status bit 11), as in the Speed
    // Race core:
    //   Lifted (default): 255 sqrt(x), so dim levels near the tube's cut-off
    //     do not fade (sqrt undoes most of a CRT's gamma);
    //   Linear: 255 x, the mixer voltage as it is.
    // Then OSD "Brightness" (status bits 14:13) scales every grey by k/16:
    // 100 % (default), 90 %, 75 %, 60 % (k = 16, 14, 12, 10).
    function integer place(input [7:0] l);     // x, 0-65025 (= 255^2)
        begin
            if (l <= LEVEL_CACTUS)      place = 0;
            else if (l >= LEVEL_BULLET) place = 65025;
            else place = ((l - LEVEL_CACTUS) * 65025 + (LEVEL_BULLET - LEVEL_CACTUS) / 2)
                         / (LEVEL_BULLET - LEVEL_CACTUS);
        end
    endfunction
    function [7:0] grey_linear(input [7:0] l);
        grey_linear = (place(l) + 127) / 255;
    endfunction
    function [7:0] grey_lifted(input [7:0] l);  // round(sqrt(x)), by bits
        integer x, y, b;
        begin
            x = place(l);
            y = 0;
            for (b = 7; b >= 0; b = b - 1)
                if ((y + (1 << b)) * (y + (1 << b)) <= x) y = y + (1 << b);
            if (x - y * y > y && y < 255) y = y + 1;
            grey_lifted = y;
        end
    endfunction
    wire [7:0] lut_linear [0:255], lut_lifted [0:255];
    genvar g;
    generate
        for (g = 0; g < 256; g = g + 1) begin : lut
            localparam [7:0] LINEAR = grey_linear(g), LIFTED = grey_lifted(g);
            assign lut_linear[g] = LINEAR;
            assign lut_lifted[g] = LIFTED;
        end
    endgenerate
    wire linear = status[11];
    reg [4:0] bright_k = 5'd16;
    always @(posedge clk)
        case (status[14:13])
            2'd1:    bright_k <= 5'd14;
            2'd2:    bright_k <= 5'd12;
            2'd3:    bright_k <= 5'd10;
            default: bright_k <= 5'd16;
        endcase
    function [7:0] dim(input [7:0] x, input [4:0] k);   // round(x k / 16)
        reg [12:0] w;
        begin
            w = x * k + 13'd8;
            dim = w[11:4];
        end
    endfunction
    // OSD "Picture" (status bit 15), after Levels and Brightness:
    //   Green (default): green is the grey, red TINT_R256/256 of it and blue
    //     TINT_B256/256, rounded; black stays black. 192 and 185 give
    //     (191, 255, 184) at white, the screen's tint in the cabinet screenshots
    //     (from photos of real cabinets). The manual lists a
    //     colour plate (WNO 90006) but not its colour.
    //   Grey: red, green and blue all the grey.
    wire green_pic = !status[15];
    function [7:0] tint(input [7:0] x, input [8:0] k);  // round(x k / 256)
        reg [16:0] w;
        begin
            w = x * k + 17'd128;
            tint = w[15:8];
        end
    endfunction

    // gunmen in the rock grey (light parts) and the cactus grey, black (dark
    // parts); the core test checks them against the rocks and cacti
    wire [7:0] lvl = G_MAN_C ? (G_MAN_DARK ? LEVEL_CACTUS : LEVEL_ROCK) : level;

    // ---- video: raster ----------------------------------------------------------------
    // One sample per pixel, at the end of CLK's high half (stage 1); the
    // grey is looked up and scaled on the next clock (stage 2), and every
    // output to arcade_video leaves stage 2 together. The picture, its
    // blanking and the V sync are the board's. The H sync (OSD "Sync",
    // status bit 12):
    //   Standard (default; display choice, NOT ORIGINAL CIRCUITRY): 32
    //     pixels starting 17 pixels into the board's 81-pixel H blank, so
    //     17 pixels (2.4 us) of front porch and 32 (4.5 us) of back porch.
    //     The timing chain's /H-SYNC (counts 32-63) leaves 33 pixels before
    //     and only 16 (2.2 us) after, half a broadcast line's back porch: a
    //     TV that takes its black level a few us after sync then samples the
    //     picture, darkening it and upsetting the line. The same change as
    //     the Speed Race core, whose timing chain
    //     is the same. The picture sits 16 pixels later against sync, about
    //     2 us to the right on the tube.
    //   Board: the timing chain's /H-SYNC, for a monitor set up for the
    //     cabinet.
    // Totals and rates are the board's either way: 455 x 262, 15.73 kHz,
    // 60.03 Hz; V sync lines 4-7 of the 16 blanked lines.
    localparam integer H_FP = 17, H_SYNC = 32;
    wire board_sync = status[12];
    wire sample = ce_osc & CLK;          // CLK falls on this clk: the end of its high half
    reg  [6:0] hb_px = 7'd0;             // the sample in hb_q: its place in the H blank
    reg        s2 = 1'b0, hb_q = 1'b1, vb_q = 1'b1, hs_q = 1'b0, vs_q = 1'b0, blank_q = 1'b1;
    reg  [7:0] lvl_q = 8'd0;
    wire [7:0] grey_s2 = blank_q ? 8'd0 : dim(linear ? lut_linear[lvl_q] : lut_lifted[lvl_q], bright_k);
    wire [6:0] hb_px_next = hb_q ? hb_px + 7'd1 : 7'd0;
    always @(posedge clk) begin
        // stage 1: the board, sampled
        s2 <= sample;
        if (sample) begin
            hb_q    <= H_BL;
            vb_q    <= V_BL;
            hb_px   <= hb_px_next;
            hs_q    <= board_sync ? ~H_SYNC_n
                                  : H_BL && hb_px_next >= H_FP && hb_px_next < H_FP + H_SYNC;
            vs_q    <= ~V_SYNC_n;
            blank_q <= H_BL | V_BL;
            lvl_q   <= lvl;
        end
        // stage 2: to arcade_video, which reads it while ce_out is high
        ce_out <= s2;
        if (s2) begin
            hb   <= hb_q;
            vb   <= vb_q;
            hs   <= hs_q;
            vs   <= vs_q;
            grey <= grey_s2;
            red  <= green_pic ? tint(grey_s2, TINT_R256) : grey_s2;
            blue <= green_pic ? tint(grey_s2, TINT_B256) : grey_s2;
        end
    end

    // ---- sound ------------------------------------------------------------------------
    reg [3:0] snd_rst_cnt = 4'hf;
    always @(posedge clk) if (snd_rst_cnt != 0) snd_rst_cnt <= snd_rst_cnt - 1'd1;
    westerngun_sound #(.SOUND_ENGINE(SOUND_ENGINE), .CLK_HZ(CLK_HZ), .SND_HZ(SND_HZ)) sound (
        .clk(clk), .rst(snd_rst_cnt != 0), .clk_snd(clk_snd),
        .FOOTSTEPS_L(FOOTSTEPS_L), .FOOTSTEPS_R(FOOTSTEPS_R), .CACTUS_SOUND(CACTUS_SOUND),
        .CONN4(CONN4), .CONN37(CONN37), .CONN40(CONN40), .ROCK_HIT_n(ROCK_HIT_n),
        .pins(), .audio(audio)
    );
endmodule

`default_nettype wire

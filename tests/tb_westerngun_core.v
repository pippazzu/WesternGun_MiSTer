// Testbench for the MiSTer core (rtl/mister/westerngun_core.v) and the game
// top it wraps (rtl/westerngun_board.v): the whole board as the core runs it,
// from power-on, with the P-ROMs sent through the ROM download.
//
// Checks:
//   - download: the 128 bytes the MRA sends land in the core's P-ROMs;
//   - video timing at the core's output: 455 pixels a line, 374 outside the
//     blank, 32 in H sync; 262 lines a frame, 246 outside the blank, 4 in V
//     sync; the line and frame rates at 57.25 MHz (the porches, the OSD's
//     H sync, Levels and Brightness, and the framework's output:
//     tests/tb_westerngun_emu.v);
//   - every pixel of every frame: the core's grey is the grey of what the
//     board draws there, classified as the system test's frame dumps classify
//     it (tests/tb_wnr00004_system.v): background, score/cactus, rock, bullet,
//     light gunman (= the rock grey), dark gunman (= the cactus grey);
//   - controls: Start (the credit board stand-in) starts a game; the left
//     player walks right; both players draw and fire, and their bullets show;
//     the right player walks left; Coin pulls connector 5 again;
//   - the gunmen: each is the whole figure at the start (190
//     pixels: hat, face, torso, belt, trousers, legs, boots, holster arm);
//     each faces the way it last walked, also backwards, and keeps facing
//     that way when the lever is released; a level shot that runs through
//     the other gunman's face is a hit;
//   - the playing-time option reaches the playfield's 555;
//   - audio is silent (SOUND_ENGINE = 0).
//
// Frames are written to tests/build/core_<scene>.txt, one character per pixel
// as in the system test's dumps; tests/render_core.py renders them and compares
// the start frame with the system test's (system_start.txt).
//
// Run: python tests/run_sim.py westerngun_core
`timescale 1ns/1ps

module tb_westerngun_core;

    localparam real CLK_NS = 1.0e9 / 57.25e6;
    reg clk = 1'b0;
    always #(CLK_NS / 2.0) clk = ~clk;

    // ---- core ----------------------------------------------------------------------
    reg         ioctl_download = 1'b0, ioctl_wr = 1'b0;
    reg  [26:0] ioctl_addr = 27'd0;
    reg  [ 7:0] ioctl_dout = 8'd0;
    reg  [31:0] joy0 = 32'd0, joy1 = 32'd0;
    reg  [127:0] status = 128'd0;
    wire        ce_out, hs, vs, hb, vb;
    wire [ 7:0] grey;
    wire signed [15:0] audio;

    westerngun_core core (
        .clk(clk), .ioctl_download(ioctl_download), .ioctl_index(8'd0), .ioctl_wr(ioctl_wr),
        .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout), .joystick_0(joy0), .joystick_1(joy1),
        .status(status), .ce_out(ce_out), .grey(grey), .hs(hs), .vs(vs), .hb(hb), .vb(vb),
        .audio(audio)
    );

    // button bits (J1 line of mister/WesternGun.sv)
    localparam B_RIGHT = 0, B_LEFT = 1, B_DOWN = 2, B_UP = 3, B_FIRE = 4,
               B_GUN_UP = 5, B_GUN_DOWN = 6, B_START = 7, B_COIN = 8;

    integer failures = 0;
    task fail(input [8*72-1:0] what);
        begin
            failures = failures + 1;
            if (failures <= 30) $display("FAIL frame=%0d %0s", frame, what);
        end
    endtask

    // ---- the drafts, as the MRA sends them --------------------------------------------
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

    // ---- greys and the classification of each pixel --------------------------------------
    // The core's greys (default: Lifted, 100 %) for the mixer levels of the
    // background, a cactus or score pixel, a rock and a bullet
    // (wnr00004_control's table): cactus black, bullet white, 255 sqrt(x)
    localparam [7:0] G_BG = 8'd146, G_CACTUS = 8'd0, G_ROCK = 8'd180, G_BULLET = 8'd255;
    function [7:0] char_of(input [7:0] g);
        char_of = g == G_BG ? "." : g == G_CACTUS ? "S" : g == G_ROCK ? "R" :
                  g == G_BULLET ? "B" : "?";
    endfunction

    // What the board draws, sampled where the core samples (CLK high, the clk
    // on which it falls), classified as tb_wnr00004_system's frame dumps do
    wire sample = core.ce_osc & core.CLK;
    reg [7:0] expect_grey, expect_char;
    reg       gm_l_s = 0, gm_r_s = 0, bul_r_s = 0;
    reg [3:0] row_l_s = 0, row_r_s = 0;
    reg [8:0] v_s = 0;
    always @(posedge clk) if (sample) begin
        gm_l_s  <= core.board.G_MAN_L;        gm_r_s  <= core.board.G_MAN_R;
        row_l_s <= core.board.VPOS_L[3:0];    row_r_s <= core.board.VPOS_R[3:0];
        bul_r_s <= core.board.BULLET_R;       v_s     <= core.board.V;
        if (core.board.G_MAN_C) begin
            expect_char <= core.board.G_MAN_DARK ? "K" : "W";
            expect_grey <= core.board.G_MAN_DARK ? G_CACTUS : G_ROCK;
        end else if (core.board.BULLET_L | core.board.BULLET_R) begin
            expect_char <= "B"; expect_grey <= G_BULLET;
        end else if (!core.board.SC_OUT_n) begin
            expect_char <= "S"; expect_grey <= G_CACTUS;
        end else if (core.board.ROCKS_OUT) begin
            expect_char <= "R"; expect_grey <= G_ROCK;
        end else begin
            expect_char <= "."; expect_grey <= G_BG;
        end
    end

    // ---- the sound pins: each pin's shortest high and low, in clk ---------------------------
    // The sound engine takes its pins once a sample (298 clk); westerngun_sound carries a
    // shorter pulse to the engine for one sample. Connector 37 (pin 10) is such a pulse.
    integer pin_run [0:7], pin_min_hi [0:7], pin_min_lo [0:7], pin_rises [0:7], pi;
    reg [7:0] pins_q = 8'd0;
    reg       pins_watch = 1'b0;
    initial for (pi = 0; pi < 8; pi = pi + 1) begin
        pin_run[pi] = 0; pin_min_hi[pi] = 1 << 30; pin_min_lo[pi] = 1 << 30; pin_rises[pi] = 0;
    end
    always @(posedge clk) begin
        for (pi = 0; pi < 8; pi = pi + 1)
            if (core.sound.pins[pi] !== pins_q[pi]) begin
                if (pins_watch && pin_run[pi] > 0) begin
                    if (pins_q[pi] && pin_run[pi] < pin_min_hi[pi]) pin_min_hi[pi] = pin_run[pi];
                    if (!pins_q[pi] && pin_run[pi] < pin_min_lo[pi]) pin_min_lo[pi] = pin_run[pi];
                end
                if (pins_watch && core.sound.pins[pi]) pin_rises[pi] = pin_rises[pi] + 1;
                pin_run[pi] = pins_watch ? 1 : 0;
            end else if (pin_run[pi] > 0)
                pin_run[pi] = pin_run[pi] + 1;
        pins_q <= core.sound.pins;
    end

    // ---- raster measurements at the core's output ------------------------------------------
    integer frame = 0, px = 0, line_px = 0, line_active = 0, hs_len = 0;
    integer lines = 0, active_lines = 0, vs_lines = 0;
    integer gun_l_x, gun_r_x, bullet_px, gun_l_last = -1, gun_r_last = -1, bullets_last = 0;
    integer frame_clocks = 0, last_vs_clock = 0, clocks = 0, unknown = 0, mismatched = 0;
    reg hs_q = 0, vs_q = 0, hb_q = 1, measuring = 0, line_had_active = 0;
    reg [8*12-1:0] scene = "";

    // The gunmen as drawn. Pixels a frame, and which way each
    // faces: gunman row 3 is the face, 12 pixels; on row 4 its front 4 pixels
    // are open (the N6 draft), so row 4 is short on the side the gunman faces.
    // Rows 3 and 4 hold nothing else while the gun is holstered.
    localparam FACES_RIGHT = 1, FACES_LEFT = 2;
    integer gm_l_px = 0, gm_r_px = 0, gm_l_last = 0, gm_r_last = 0;
    integer l3_a = -1, l3_b = -1, l4_a = -1, l4_b = -1;
    integer r3_a = -1, r3_b = -1, r4_a = -1, r4_b = -1;
    integer face_l = 0, face_r = 0, bullet_r_line = -1;
    function integer facing(input integer a3, input integer b3, input integer a4, input integer b4);
        facing = (a4 == a3 && b4 == b3 - 4) ? FACES_RIGHT :
                 (a4 == a3 + 4 && b4 == b3) ? FACES_LEFT : 0;
    endfunction
    function [8*5-1:0] way(input integer faces);
        way = faces == FACES_RIGHT ? "right" : faces == FACES_LEFT ? "left" : "?";
    endfunction
    // Where each standing gunman is: its first pixel of a frame starts the hat
    // crown, on gunman row 1. hat_*: that pixel's column in the frame dumps;
    // row0_*: the line (V) of gunman row 0. Both are the last whole frame's.
    integer hat_l_x = -1, hat_r_x = -1, top_l = -1, top_r = -1;
    integer hat_l = -1, hat_r = -1, row0_l = -1, row0_r = -1;
    integer fd = 0;
    reg dumping = 0;

    always @(posedge clk) clocks = clocks + 1;

    always @(posedge clk) if (ce_out) begin
        px = px + 1;
        // a line starts where H sync starts
        if (hs && !hs_q) begin
            if (measuring) begin
                if (line_px != 455) fail("pixels per line != 455");
                if (line_active != 0 && line_active != 374) fail("active pixels per line != 374");
            end
            lines = lines + 1;
            if (line_active) active_lines = active_lines + 1;
            if (vs) vs_lines = vs_lines + 1;
            line_px = 0; line_active = 0; hs_len = 0;
        end
        line_px = line_px + 1;
        if (hs) hs_len = hs_len + 1;
        if (!hs && hs_q && measuring && hs_len != 32) fail("H sync != 32 pixels");
        if (!hb && !vb) begin
            line_active = line_active + 1;
            if (measuring) begin
                if (char_of(grey) == "?") begin
                    unknown = unknown + 1;
                    if (unknown <= 5) $display("  grey %0d is none of the board's levels", grey);
                end
                if (grey !== expect_grey) begin
                    mismatched = mismatched + 1;
                    if (mismatched <= 5) $display("  pixel %0d of line: grey %0d, board draws %s",
                                                  line_active, grey, expect_char);
                end
            end
            if (core.board.G_MAN_L && gun_l_x < 0) gun_l_x = line_active;
            if (core.board.G_MAN_R && gun_r_x < 0) gun_r_x = line_active;
            if (gm_l_s) begin
                if (hat_l_x < 0) begin hat_l_x = line_active - 1; top_l = v_s - 1; end
                gm_l_px = gm_l_px + 1;
                if (row_l_s == 4'd3) begin if (l3_a < 0) l3_a = line_active; l3_b = line_active; end
                if (row_l_s == 4'd4) begin if (l4_a < 0) l4_a = line_active; l4_b = line_active; end
            end
            if (gm_r_s) begin
                if (hat_r_x < 0) begin hat_r_x = line_active - 1; top_r = v_s - 1; end
                gm_r_px = gm_r_px + 1;
                if (row_r_s == 4'd3) begin if (r3_a < 0) r3_a = line_active; r3_b = line_active; end
                if (row_r_s == 4'd4) begin if (r4_a < 0) r4_a = line_active; r4_b = line_active; end
            end
            if (bul_r_s) bullet_r_line = v_s;
            if (grey == G_BULLET) bullet_px = bullet_px + 1;
            if (dumping) $fwrite(fd, "%s", char_of(grey));
        end
        if (hb && !hb_q && line_active && dumping) $fwrite(fd, "\n");
        // a frame starts where V sync starts
        if (vs && !vs_q) begin
            if (measuring) begin
                if (lines != 262) fail("lines per frame != 262");
                if (active_lines != 246) fail("active lines != 246");
                if (vs_lines != 4) fail("V sync != 4 lines");
                if (clocks - last_vs_clock != 455 * 262 * 8) fail("frame != 953,680 clocks");
            end
            gun_l_last = gun_l_x; gun_r_last = gun_r_x; bullets_last = bullet_px;
            gun_l_x = -1; gun_r_x = -1; bullet_px = 0;
            gm_l_last = gm_l_px; gm_r_last = gm_r_px; gm_l_px = 0; gm_r_px = 0;
            face_l = facing(l3_a, l3_b, l4_a, l4_b); face_r = facing(r3_a, r3_b, r4_a, r4_b);
            l3_a = -1; l4_a = -1; r3_a = -1; r4_a = -1;
            hat_l = hat_l_x; hat_r = hat_r_x; row0_l = top_l; row0_r = top_r;
            hat_l_x = -1; hat_r_x = -1;
            lines = 0; active_lines = 0; vs_lines = 0;
            last_vs_clock = clocks;
            frame = frame + 1;
        end
        hs_q = hs; vs_q = vs; hb_q = hb;
    end

    // ---- stimulus helpers ---------------------------------------------------------------------
    task frames(input integer n);
        repeat (n) @(posedge vs);
    endtask
    // Walk a gunman up or down until its row 0 is on a line: the lever held
    // while far away (a line a frame), then a frame at a time.
    task walk_to_line(input right_player, input integer line);
        integer tries, at, distance, button;
        begin
            tries = 0;
            at = right_player ? row0_r : row0_l;
            while (at != line && tries < 40) begin
                button = at > line ? B_UP : B_DOWN;
                distance = at > line ? at - line : line - at;
                if (right_player) joy1[button] = 1'b1; else joy0[button] = 1'b1;
                frames(distance > 3 ? distance - 2 : 1);
                if (right_player) joy1[button] = 1'b0; else joy0[button] = 1'b0;
                frames(2);
                at = right_player ? row0_r : row0_l;
                tries = tries + 1;
            end
        end
    endtask
    task dump(input [8*12-1:0] name);
        reg [8*40-1:0] fname;
        begin
            $sformat(fname, "core_%0s.txt", name);
            @(posedge vs); @(posedge clk); #1;
            fd = $fopen(fname, "w");
            $fwrite(fd, "# %0s hits=%0d score L=%0h R=%0h time=%0h gunmen L=%0d,%0d R=%0d,%0d\n", name,
                    core.board.HIT_COUNT, core.board.SCORE_L, core.board.SCORE_R, core.board.TIME,
                    hat_l, row0_l - 16, hat_r, row0_r - 16);
            dumping = 1;
            @(posedge vs); @(posedge clk); #1;
            dumping = 0;
            $fclose(fd);
        end
    endtask
    // connector 5 pulses (Start, Coin)
    integer pulses = 0;
    reg pulse_q = 1'b1;
    always @(posedge clk) begin
        if (!core.g_on_pulse_n && pulse_q) pulses = pulses + 1;
        pulse_q <= core.g_on_pulse_n;
    end

    integer x0, x1, max_bullets, n;
    initial begin
        // ---- ROM download (the board runs meanwhile, as on the MiSTer) ----
        repeat (100) @(posedge clk);
        ioctl_download = 1'b1;
        for (i = 0; i < 128; i = i + 1) begin
            @(posedge clk); ioctl_addr = i; ioctl_dout = rom[i]; ioctl_wr = 1'b1;
            @(posedge clk); ioctl_wr = 1'b0;
            repeat (6) @(posedge clk);
        end
        @(posedge clk); ioctl_download = 1'b0;
        for (i = 0; i < 128; i = i + 1)
            if (core.prom[i] !== rom[i]) fail("P-ROM byte differs after the download");
        $display("download: 128 bytes");

        // ---- power-on picture, game off ----
        frames(2);
        measuring = 1;
        pins_watch = 1;
        frames(2);
        $display("raster: 455 x 262 pixels, 374 x 246 active, %0.3f kHz, %0.3f Hz",
                 57.25e3 / (455 * 8), 57.25e6 / (455 * 262 * 8));
        dump("attract");
        if (core.board.G_ON) fail("game on before Start");

        // ---- Start: the credit-board stand-in pulls connector 5 ----
        joy0[B_START] = 1'b1; frames(1); joy0[B_START] = 1'b0;
        frames(1);
        if (pulses != 1) fail("Start did not make one /G-ON PULSE");
        if (!core.board.G_ON) fail("Start did not start a game");
        if (core.board.TIME !== 8'h90) fail("time not loaded with 90");
        frames(1);
        dump("start");
        x0 = gun_l_last;
        $display("start: left gunman at pixel %0d, right gunman at pixel %0d", gun_l_last, gun_r_last);
        $display("start: %0d and %0d gunman pixels; the left one faces %0s, the right one %0s",
                 gm_l_last, gm_r_last, way(face_l), way(face_r));
        if (gm_l_last != 190 || gm_r_last != 190) fail("a standing gunman is not the whole 190-pixel figure");
        if (face_l != FACES_RIGHT || face_r != FACES_LEFT) fail("the gunmen do not face each other at the start");

        // ---- the left player walks right ----
        joy0[B_RIGHT] = 1'b1; frames(20); joy0[B_RIGHT] = 1'b0; frames(1);
        x1 = gun_l_last;
        $display("left player, 20 frames right: pixel %0d -> %0d", x0, x1);
        if (!(x1 > x0)) fail("left gunman did not walk right");
        // ---- the right player walks left ----
        x0 = gun_r_last;
        joy1[B_LEFT] = 1'b1; frames(20); joy1[B_LEFT] = 1'b0; frames(1);
        $display("right player, 20 frames left: pixel %0d -> %0d", x0, gun_r_last);
        if (!(gun_r_last < x0)) fail("right gunman did not walk left");
        $display("forwards (left player pushed right, right player left): the left one faces %0s, the right one %0s",
                 way(face_l), way(face_r));
        if (face_l != FACES_RIGHT || face_r != FACES_LEFT) fail("a gunman turned while walking forwards");
        dump("walked");

        // ---- both walk backwards: each turns round, and stays so when released ----
        x0 = gun_l_last; x1 = gun_r_last;
        joy0[B_LEFT] = 1'b1; joy1[B_RIGHT] = 1'b1; frames(10);
        joy0[B_LEFT] = 1'b0; joy1[B_RIGHT] = 1'b0; frames(2);
        $display("backwards, 10 frames (left player pushed left, right player right), levers released:");
        $display("  left gunman pixel %0d -> %0d, faces %0s; right gunman pixel %0d -> %0d, faces %0s",
                 x0, gun_l_last, way(face_l), x1, gun_r_last, way(face_r));
        if (!(gun_l_last < x0) || !(gun_r_last > x1)) fail("a gunman did not walk backwards");
        if (face_l != FACES_LEFT || face_r != FACES_RIGHT)
            fail("a gunman walking backwards did not turn round (facing latch E)");
        dump("backward");
        // one push forwards turns each back
        joy0[B_RIGHT] = 1'b1; joy1[B_LEFT] = 1'b1; frames(2);
        joy0[B_RIGHT] = 1'b0; joy1[B_LEFT] = 1'b0; frames(2);
        $display("forwards again, 2 frames: the left one faces %0s, the right one %0s", way(face_l), way(face_r));
        if (face_l != FACES_RIGHT || face_r != FACES_LEFT) fail("a push forwards did not turn a gunman back");

        // ---- both draw: left gun up, right gun down; then fire ----
        joy0[B_GUN_UP] = 1'b1; joy1[B_GUN_DOWN] = 1'b1;
        frames(1);
        joy0[B_FIRE] = 1'b1; joy1[B_FIRE] = 1'b1; frames(2);
        joy0[B_FIRE] = 1'b0; joy1[B_FIRE] = 1'b0;
        if (!core.board.control.SHOT_L || !core.board.control.SHOT_R) fail("guns not drawn");
        if (core.board.control.left.UP_Q || core.board.control.right.down_q)
            fail("bullet directions not latched from the gun switches");
        max_bullets = 0;
        repeat (6) begin
            frames(1);
            if (bullets_last > max_bullets) max_bullets = bullets_last;
        end
        $display("shots: up to %0d bullet pixels a frame", max_bullets);
        if (max_bullets == 0) fail("no bullet on the screen");
        dump("shots");
        // both gun switches back to level: the drawn guns stay out, level
        joy0[B_GUN_UP] = 1'b0; joy1[B_GUN_DOWN] = 1'b0;
        frames(2);
        dump("level");

        // ---- playing time option ----
        status[10:8] = 3'd3;
        repeat (4) @(posedge clk);
        if (core.board.playfield.len_high !== 200 * core.board.playfield.HIGH_PER_S - 1)
            fail("playing time 200 s not applied");
        status[10:8] = 3'd0;
        repeat (4) @(posedge clk);
        if (core.board.playfield.len_high !== 18_029_056 - 1)
            fail("factory playing time is not the playfield's parameter");

        // ---- Coin: one more /G-ON PULSE (it restarts a game, as connector 5 does) ----
        joy1[B_COIN] = 1'b1; frames(1); joy1[B_COIN] = 1'b0;
        frames(1);
        if (pulses != 2) fail("Coin did not make one /G-ON PULSE");
        if (!core.board.G_ON || core.board.TIME !== 8'h90) fail("game not running after Coin");

        // ---- a shot through the face ----
        // The round has restarted: the left gunman's row 0 is on line 58, the
        // right one's on line 74, guns holstered. A level shot runs 6 lines
        // below the shooter's row 0. The left gunman walks down to line 62 and
        // the right one up to line 60: its shot runs on line 66, the left
        // gunman's row 4, the face, where no rock or cactus stands between
        // them. The hat and torso are other rows: 63, 64 and 69 to 72.
        frames(2);
        walk_to_line(1'b0, 62);
        walk_to_line(1'b1, 60);
        if (row0_l != 62 || row0_r != 60) fail("the gunmen did not walk to lines 62 and 60");
        bullet_r_line = -1;
        joy1[B_FIRE] = 1'b1; frames(2); joy1[B_FIRE] = 1'b0;
        n = 0;
        while (!core.board.HITL1 && n < 90) begin frames(1); n = n + 1; end
        $display("face shot: left gunman from line %0d, right from %0d; bullet on line %0d; %0s after %0d frames",
                 row0_l, row0_r, bullet_r_line, core.board.HITL1 ? "hit" : "no hit", n);
        if (bullet_r_line != 66) fail("the level shot did not run on the left gunman's row 4");
        if (!core.board.HITL1) fail("a shot through the left gunman's face was not a hit");
        // the hit gunman flashes: FLASH hides it on every other frame (I4, as
        // traced), so the two dumps are an odd number of frames apart
        dump("face_hit");
        // the hit's sound pins (westerngun_sound): the scream's pin 12 rises with the
        // hit (connector 4, HIT5); the pon's pin 11 falls when the dead gunman
        // appears (connector 40) and pin 12 stays high until the round ends
        if (core.sound.pins[6] !== 1'b1 || core.sound.pins[5] !== 1'b1)
            fail("at the hit: pin 12 (scream) not high or pin 11 (pon) not high");
        frames(7);
        dump("after_hit");
        // while the gunman lies dead the board drives his G-MAN OUT line inverted
        // (HITL7 ^ G_MAN_L, L2), lifting its whole picture; the core shows it as the
        // monitor does, without the lift: the pixel check goes on through it
        n = 0;
        while (!core.board.HITL7 && n < 60) begin frames(1); n = n + 1; end
        frames(3);
        dump("dead");
        $display("hit sound: pin 12 high from the hit; dead gunman %0d frames later, pin 11 %0s, pin 12 %0s",
                 n + 7, core.sound.pins[5] ? "high" : "low", core.sound.pins[6] ? "high" : "low");
        if (!core.board.HITL7) fail("no dead gunman after the hit");
        if (core.sound.pins[5] !== 1'b0 || core.sound.pins[6] !== 1'b1)
            fail("dead gunman: pin 11 (pon) not low or pin 12 (scream) not high");

        measuring = 0;
        // every shot reaches pin 10 (connector 37), however short
        $display("shot signal: connector 37 rose %0d times, shortest high %0d clk", pin_rises[4], pin_min_hi[4]);
        if (pin_rises[4] < 2) fail("a shot did not reach pin 10 (connector 37)");
        for (pi = 0; pi < 8; pi = pi + 1)
            if (pin_rises[pi] > 0)
                $display("  pin %0d: %0d rises; shortest high %0d clk, low %0d clk", pi + 6, pin_rises[pi],
                         pin_min_hi[pi] == 1 << 30 ? -1 : pin_min_hi[pi], pin_min_lo[pi] == 1 << 30 ? -1 : pin_min_lo[pi]);

        $display("pixels checked: %0d frames; %0d greys outside the board's levels, %0d differing",
                 frame, unknown, mismatched);
        if (unknown) fail("greys outside the board's levels");
        if (mismatched) fail("pixels whose grey is not what the board draws");
        if (failures == 0) $display("PASS");
        $finish;
    end

    // audio stays silent without the sound engine
    always @(posedge clk) if (audio !== 16'sd0) begin
        fail("audio not silent");
        $finish;
    end

    initial begin
        #(CLK_NS * 953_680.0 * 300.0);
        $display("FAIL timeout");
        $finish;
    end
endmodule

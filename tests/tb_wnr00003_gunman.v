// System testbench for the gunman: the gunman position (WNR00002) and gunman
// generation (WNR00003) modules against their pin-wired references.
//
// Two complete chains run side by side:
//   modules:    wnr00002_timing -> wnr00003_playfield -> wnr00002_position <-> wnr00003_gunman
//   references: wnr00002_timing_ref -> wnr00003_playfield_ref -> wnr00002_position_ref <-> wnr00003_gunman_ref
// The reference chain starts from arbitrary counter states; the module chain is
// released when the reference timing reaches the start of a frame. From then on
// every output of the four sections is compared once per crystal tick.
//
// Both chains come from the same traces, so equality catches implementation
// errors, not reading errors.
//
// Inputs from the bullet and control sheets are driven here: /RST, /RST(1), /HIT5,
// HITL7, HITR7, FLASH(L/R) and the gun-state lines A-D. A-D are selected per
// drawn gunman by /COMP WINDOW(L), as WNR00004's H10 does.
//
// Frames for the renders are written to gunman_<scene>.txt (see
// tests/render_gunman.py). Gunman pixels are split into light and dark with
// WNR00004's DIM_BODY / DIM_FOOT gates as traced (a stand-in).
//
// Run: python tests/run_sim.py wnr00003_gunman

`timescale 1ns/1ps

module tb_wnr00003_gunman;

    localparam real OSC_HZ = 14.314e6;
    localparam real CLK_NS = 1.0e9 / OSC_HZ / 4.0;
    localparam integer FRAME_TICKS = 910 * 262;

    // Walking clock slowed to about 2 frames per step, so each walking frame
    // can be dumped whole; play timer long enough for the whole run.
    localparam integer W_HIGH = 300_000, W_LOW = 200_000, W_FIRST = 475_489;
    localparam integer T_HIGH = 25_000_000, T_LOW = 5_000_000, T_FIRST = 40_000_000;

    // ---- clocks ------------------------------------------------------------------
    reg clk = 1'b0;
    always #(CLK_NS / 2.0) clk = ~clk;
    reg [1:0] phase = 2'd0;
    wire ce = (phase == 2'd3);
    reg TB = 1'b0;
    always @(posedge clk) begin
        phase <= phase + 2'd1;
        TB    <= (phase == 2'd3) || (phase == 2'd0);
    end
    reg run = 1'b0;
    wire ce_osc = ce & run;

    // ---- shared inputs --------------------------------------------------------------
    reg RST_n = 0, RST1_n = 0, HIT5_n = 1, HITL7 = 0, HITR7 = 0, FLASH_L = 0, FLASH_R = 0;
    reg G_ON_PULSE_n = 1;
    reg LEFT_L = 0, RIGHT_L = 0, UP_L = 0, DOWN_L = 0;
    reg LEFT_R = 0, RIGHT_R = 0, UP_R = 0, DOWN_R = 0;
    localparam [1:0] HOLSTER = 2'd0, GUN_UP = 2'd1, GUN_LEVEL = 2'd2, GUN_DOWN = 2'd3;
    reg [1:0] gun_l = HOLSTER, gun_r = HOLSTER;
    function [3:0] gun_lines(input [1:0] s);   // {D, C, B, A}, a line is active low
        case (s)
            HOLSTER:   gun_lines = 4'b0111;
            GUN_UP:    gun_lines = 4'b1110;
            GUN_LEVEL: gun_lines = 4'b1101;
            default:   gun_lines = 4'b1011;
        endcase
    endfunction

    reg [7:0] c3 [0:31], d4 [0:31], c7 [0:31], n6 [0:31];
    initial begin
        $readmemh("rocks_c3.hex", c3); $readmemh("rocks_d4.hex", d4);
        $readmemh("cactus_c7.hex", c7); $readmemh("gunman_n6.hex", n6);
    end

    `define POS_OUTS(p) \
        .HPOS_L(p``HPOS_L), .VPOS_L(p``VPOS_L), .H_WINDOW_L(p``HW_L), .H_WINDOW_L_n(p``HWn_L), \
        .V_WINDOW_L(p``VW_L), .V_WINDOW_L_n(p``VWn_L), .E_L(p``E_L), .E_L_n(p``En_L), \
        .F_L(p``F_L), .G_L(p``G_L), \
        .HPOS_R(p``HPOS_R), .VPOS_R(p``VPOS_R), .H_WINDOW_R(p``HW_R), .H_WINDOW_R_n(p``HWn_R), \
        .V_WINDOW_R(p``VW_R), .V_WINDOW_R_n(p``VWn_R), .E_R(p``E_R), .E_R_n(p``En_R), \
        .F_R(p``F_R), .G_R(p``G_R)
    `define POS_WIRES(p) \
        wire [8:0] p``HPOS_L, p``HPOS_R; wire [7:0] p``VPOS_L, p``VPOS_R; \
        wire p``HW_L, p``HWn_L, p``VW_L, p``VWn_L, p``E_L, p``En_L, p``F_L, p``G_L; \
        wire p``HW_R, p``HWn_R, p``VW_R, p``VWn_R, p``E_R, p``En_R, p``F_R, p``G_R;
    `define JOY .LEFT_L(LEFT_L), .RIGHT_L(RIGHT_L), .UP_L(UP_L), .DOWN_L(DOWN_L), \
                .LEFT_R(LEFT_R), .RIGHT_R(RIGHT_R), .UP_R(UP_R), .DOWN_R(DOWN_R)

    `define GM_OUTS(p) \
        .COMP_WINDOW_L(p``CW_L), .COMP_WINDOW_L_n(p``CWn_L), .COMP_WINDOW_R_n(p``CWn_R), \
        .G_MAN_BODY(p``BODY), .G_MAN_FOOT(p``FOOT), .G_MAN_L(p``G_MAN_L), .G_MAN_R(p``G_MAN_R), \
        .G_MAN_C(p``G_MAN_C), .G_MAN_C_n(p``G_MAN_C_n), .G_MAN_L_OUT(p``OUT_L), \
        .G_MAN_R_OUT(p``OUT_R), .FOOTSTEPS_L(p``STEPS_L), .FOOTSTEPS_R(p``STEPS_R), \
        .ROW_n(p``ROW_n), .GUN_TIP1(p``TIP1), .GUN_TIP2(p``TIP2), .GUN_TIP3(p``TIP3), .HC(p``HC)
    `define GM_WIRES(p) \
        wire p``CW_L, p``CWn_L, p``CWn_R, p``BODY, p``FOOT, p``G_MAN_L, p``G_MAN_R, \
             p``G_MAN_C, p``G_MAN_C_n, p``OUT_L, p``OUT_R, p``STEPS_L, p``STEPS_R, \
             p``TIP1, p``TIP2, p``TIP3; \
        wire [15:0] p``ROW_n; wire [3:0] p``HC;

    // outputs of both chains: r_ module, f_ reference
    `POS_WIRES(r_)
    `GM_WIRES(r_)
    `POS_WIRES(f_)
    `GM_WIRES(f_)
    wire r_SC_OUT_n, r_ROCKS_OUT, f_SC_OUT_n, f_ROCKS_OUT;

    // =================================================================================
    // module chain
    // =================================================================================
    wire [8:0] H, V;
    wire CLK, clk_rise, H8_n, V8_n, H_BL, V_BL, V_BL_n, V_RESET, V_RESET_n, COMP_SYNC_R_n;
    wnr00002_timing timing (
        .clk(clk), .ce_osc(ce_osc), .CLK(CLK), .clk_fall(), .clk_rise(clk_rise),
        .H(H), .V(V), .H8_n(H8_n), .H256_n(), .V1_n(), .V4_n(), .V8_n(V8_n),
        .V16_n(), .V256_n(), .H_RESET(), .H_RESET_n(), .V_RESET(V_RESET),
        .V_RESET_n(V_RESET_n), .H_BL(H_BL), .H_BL_n(), .V_BL(V_BL), .V_BL_n(V_BL_n),
        .H_SYNC_n(), .V_SYNC_n(), .COMP_SYNC(), .COMP_SYNC_n(), .COMP_SYNC_R_n(COMP_SYNC_R_n)
    );

    wire [4:0] rock_a, c7_a, n6_a;
    wire SCORE_CACTUS_n, G_ON;
    wnr00003_playfield playfield (
        .clk(clk), .ce_osc(ce_osc), .H(H), .V(V), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        .HIT3(1'b0), .HIT5(1'b0), .HITL1(1'b0), .HITR1(1'b0),
        .BULLET_L_n(1'b1), .BULLET_R_n(1'b1), .RST_n(RST_n), .G_MAN_C_n(r_G_MAN_C_n),
        .G_ON_PULSE_n(G_ON_PULSE_n), .PLAY_SECONDS(8'd0),
        .ROCK_ROM_A(rock_a), .C3_D(c3[rock_a]), .D4_D(d4[rock_a]), .C7_A(c7_a), .C7_D(c7[c7_a]),
        .CACTUS(), .CACTUS_n(), .ROCKS(), .SCORE(), .SCORE_CACTUS_n(SCORE_CACTUS_n),
        .SCORE_CACTUS_OUT_n(r_SC_OUT_n), .ROCKS_OUT(r_ROCKS_OUT), .ROCK_HIT_n(), .CACTUS_SOUND(),
        .G_ON(G_ON), .G_ON_n(), .G_ON_PULSE(), .TIME_UP_n(), .HIT_COUNT(), .TIME_BCD(),
        .SCORE_L_BCD(), .SCORE_R_BCD()
    );
    defparam playfield.TIME_HIGH_TICKS = T_HIGH;
    defparam playfield.TIME_LOW_TICKS = T_LOW;
    defparam playfield.TIME_FIRST_HIGH_TICKS = T_FIRST;

    wnr00002_position position (
        .clk(clk), .clk_rise(clk_rise), .H(H), .V(V), .H_BL(H_BL), .V_BL(V_BL),
        .V_BL_n(V_BL_n), .V_RESET_n(V_RESET_n), .G_MAN_L(r_G_MAN_L), .G_MAN_R(r_G_MAN_R),
        .RST_n(RST_n), .RST1_n(RST1_n), .HIT5_n(HIT5_n), `JOY, `POS_OUTS(r_)
    );

    wire [3:0] r_gun = r_CWn_L ? gun_lines(gun_r) : gun_lines(gun_l);
    wire [1:0] r_frame_l, r_frame_r;
    wnr00003_gunman #(.WALK_HIGH_TICKS(W_HIGH), .WALK_LOW_TICKS(W_LOW),
                      .WALK_FIRST_TICKS(W_FIRST)) gunman (
        .clk(clk), .ce_osc(ce_osc),
        .HPOS_L(r_HPOS_L[4:1]), .VPOS_L(r_VPOS_L[3:0]), .H_WINDOW_L(r_HW_L), .V_WINDOW_L(r_VW_L),
        .E_L(r_E_L), .E_L_n(r_En_L), .F_L(r_F_L), .G_L(r_G_L),
        .HPOS_R(r_HPOS_R[4:1]), .VPOS_R(r_VPOS_R[3:0]), .H_WINDOW_R(r_HW_R), .V_WINDOW_R(r_VW_R),
        .E_R(r_E_R), .E_R_n(r_En_R), .F_R(r_F_R), .G_R(r_G_R),
        .HITL7(HITL7), .HITR7(HITR7), .FLASH_L(FLASH_L), .FLASH_R(FLASH_R),
        .GUN_A(r_gun[0]), .GUN_B(r_gun[1]), .GUN_C(r_gun[2]), .GUN_D(r_gun[3]),
        .G_ON(G_ON), .SCORE_CACTUS_n(SCORE_CACTUS_n), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        .N6_A(n6_a), .N6_D(n6[n6_a]), `GM_OUTS(r_),
        .FRAME_L(r_frame_l), .FRAME_R(r_frame_r)
    );

    // =================================================================================
    // reference chain
    // =================================================================================
    wire [8:0] fH, fV;
    wire fCLK, fH8_n, fV1_n, fV8_n, fV16_n, fH_BL, fV_BL, fV_BL_n, fV_RESET, fV_RESET_n, fCSR_n;
    wnr00002_timing_ref ref_timing (
        .OSC_B(TB), .CLK(fCLK), .H(fH), .V(fV), .H8_n(fH8_n), .H256_n(), .V1_n(fV1_n),
        .V4_n(), .V8_n(fV8_n), .V16_n(fV16_n), .V256_n(), .H_RESET(), .H_RESET_n(),
        .V_RESET(fV_RESET), .V_RESET_n(fV_RESET_n), .H_BL(fH_BL), .H_BL_n(), .V_BL(fV_BL),
        .V_BL_n(fV_BL_n), .H_SYNC_n(), .V_SYNC_n(), .COMP_SYNC(), .COMP_SYNC_n(),
        .COMP_SYNC_R_n(fCSR_n)
    );

    wire fSCORE_CACTUS_n, fG_ON;
    wnr00003_playfield_ref #(.TIME_HIGH_TICKS(T_HIGH), .TIME_LOW_TICKS(T_LOW),
                             .TIME_FIRST_HIGH_TICKS(T_FIRST)) ref_playfield (
        .TB(TB), .H(fH), .V(fV), .H8_n(fH8_n), .V8_n(fV8_n), .COMP_SYNC_R_n(fCSR_n),
        .HIT3(1'b0), .HIT5(1'b0), .HITL1(1'b0), .HITR1(1'b0),
        .BULLET_L_n(1'b1), .BULLET_R_n(1'b1), .RST_n(RST_n), .G_MAN_C_n(f_G_MAN_C_n),
        .G_ON_PULSE_n(G_ON_PULSE_n),
        .CACTUS(), .CACTUS_n(), .ROCKS(), .SCORE(), .SCORE_CACTUS_n(fSCORE_CACTUS_n),
        .SCORE_CACTUS_OUT_n(f_SC_OUT_n), .ROCKS_OUT(f_ROCKS_OUT), .ROCK_HIT_n(),
        .CACTUS_SOUND(), .G_ON(fG_ON), .G_ON_n(), .G_ON_PULSE(), .TIME_UP_n(),
        .HIT_COUNT(), .TIME_BCD(), .SCORE_L_BCD(), .SCORE_R_BCD()
    );

    wnr00002_position_ref ref_position (
        .CLK(fCLK), .H_BL(fH_BL), .V_BL(fV_BL), .V_BL_n(fV_BL_n), .V_RESET_n(fV_RESET_n),
        .V1_n(fV1_n), .V16(fV[4]), .V16_n(fV16_n), .V64(fV[6]), .V128(fV[7]), .V256(fV[8]),
        .Hc_n(ref_playfield.Hc_n), .G_MAN_L(f_G_MAN_L), .G_MAN_R(f_G_MAN_R),
        .RST_n(RST_n), .RST1_n(RST1_n), .HIT5_n(HIT5_n), `JOY, `POS_OUTS(f_)
    );

    wire [3:0] f_gun = f_CWn_L ? gun_lines(gun_r) : gun_lines(gun_l);
    wnr00003_gunman_ref #(.WALK_HIGH_TICKS(W_HIGH), .WALK_LOW_TICKS(W_LOW),
                          .WALK_FIRST_TICKS(W_FIRST)) ref_gunman (
        .TB(TB),
        .HPOS_L(f_HPOS_L[4:1]), .VPOS_L(f_VPOS_L[3:0]), .H_WINDOW_L(f_HW_L), .V_WINDOW_L(f_VW_L),
        .E_L(f_E_L), .E_L_n(f_En_L), .F_L(f_F_L), .G_L(f_G_L),
        .HPOS_R(f_HPOS_R[4:1]), .VPOS_R(f_VPOS_R[3:0]), .H_WINDOW_R(f_HW_R), .V_WINDOW_R(f_VW_R),
        .E_R(f_E_R), .E_R_n(f_En_R), .F_R(f_F_R), .G_R(f_G_R),
        .HITL7(HITL7), .HITR7(HITR7), .FLASH_L(FLASH_L), .FLASH_R(FLASH_R),
        .GUN_A(f_gun[0]), .GUN_B(f_gun[1]), .GUN_C(f_gun[2]), .GUN_D(f_gun[3]),
        .G_ON(fG_ON), .SCORE_CACTUS_n(fSCORE_CACTUS_n), .COMP_SYNC_R_n(fCSR_n),
        `GM_OUTS(f_)
    );

    // ---- trace U3 alternative: O1 on /E (FACE_FROM_E = 0), module and reference ---------
    // Fed from the module chain's position outputs; compared with each other only.
    `GM_WIRES(a_)
    `GM_WIRES(g_)
    wire [4:0] n6_a_u3;
    wnr00003_gunman #(.WALK_HIGH_TICKS(W_HIGH), .WALK_LOW_TICKS(W_LOW),
                      .WALK_FIRST_TICKS(W_FIRST), .FACE_FROM_E(0)) gunman_u3 (
        .clk(clk), .ce_osc(ce_osc),
        .HPOS_L(r_HPOS_L[4:1]), .VPOS_L(r_VPOS_L[3:0]), .H_WINDOW_L(r_HW_L), .V_WINDOW_L(r_VW_L),
        .E_L(r_E_L), .E_L_n(r_En_L), .F_L(r_F_L), .G_L(r_G_L),
        .HPOS_R(r_HPOS_R[4:1]), .VPOS_R(r_VPOS_R[3:0]), .H_WINDOW_R(r_HW_R), .V_WINDOW_R(r_VW_R),
        .E_R(r_E_R), .E_R_n(r_En_R), .F_R(r_F_R), .G_R(r_G_R),
        .HITL7(HITL7), .HITR7(HITR7), .FLASH_L(FLASH_L), .FLASH_R(FLASH_R),
        .GUN_A(r_gun[0]), .GUN_B(r_gun[1]), .GUN_C(r_gun[2]), .GUN_D(r_gun[3]),
        .G_ON(G_ON), .SCORE_CACTUS_n(SCORE_CACTUS_n), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        .N6_A(n6_a_u3), .N6_D(n6[n6_a_u3]), `GM_OUTS(a_), .FRAME_L(), .FRAME_R()
    );
    wnr00003_gunman_ref #(.WALK_HIGH_TICKS(W_HIGH), .WALK_LOW_TICKS(W_LOW),
                          .WALK_FIRST_TICKS(W_FIRST), .FACE_FROM_E(0)) ref_gunman_u3 (
        .TB(TB),
        .HPOS_L(r_HPOS_L[4:1]), .VPOS_L(r_VPOS_L[3:0]), .H_WINDOW_L(r_HW_L), .V_WINDOW_L(r_VW_L),
        .E_L(r_E_L), .E_L_n(r_En_L), .F_L(r_F_L), .G_L(r_G_L),
        .HPOS_R(r_HPOS_R[4:1]), .VPOS_R(r_VPOS_R[3:0]), .H_WINDOW_R(r_HW_R), .V_WINDOW_R(r_VW_R),
        .E_R(r_E_R), .E_R_n(r_En_R), .F_R(r_F_R), .G_R(r_G_R),
        .HITL7(HITL7), .HITR7(HITR7), .FLASH_L(FLASH_L), .FLASH_R(FLASH_R),
        .GUN_A(r_gun[0]), .GUN_B(r_gun[1]), .GUN_C(r_gun[2]), .GUN_D(r_gun[3]),
        .G_ON(G_ON), .SCORE_CACTUS_n(SCORE_CACTUS_n), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        `GM_OUTS(g_)
    );
    `define PACK_GM(p) { p``CW_L, p``CWn_L, p``CWn_R, p``BODY, p``FOOT, p``G_MAN_L, p``G_MAN_R,         p``G_MAN_C, p``G_MAN_C_n, p``OUT_L, p``OUT_R, p``STEPS_L, p``STEPS_R, p``ROW_n,         p``TIP1, p``TIP2, p``TIP3, p``HC }
    wire [36:0] u3_rtl_out = `PACK_GM(a_);
    wire [36:0] u3_ref_out = `PACK_GM(g_);

    // ---- comparison ---------------------------------------------------------------------
    `define PACK(p) { p``HPOS_L, p``VPOS_L, p``HW_L, p``HWn_L, p``VW_L, p``VWn_L, p``E_L, \
        p``En_L, p``F_L, p``G_L, p``HPOS_R, p``VPOS_R, p``HW_R, p``HWn_R, p``VW_R, p``VWn_R, \
        p``E_R, p``En_R, p``F_R, p``G_R, p``CW_L, p``CWn_L, p``CWn_R, p``BODY, p``FOOT, \
        p``G_MAN_L, p``G_MAN_R, p``G_MAN_C, p``G_MAN_C_n, p``OUT_L, p``OUT_R, p``STEPS_L, \
        p``STEPS_R, p``ROW_n, p``TIP1, p``TIP2, p``TIP3, p``HC, p``SC_OUT_n, p``ROCKS_OUT }
    wire [100:0] rtl_out = `PACK(r_);
    wire [100:0] ref_out = `PACK(f_);
    wire timing_equal = {H, V, CLK, H_BL, V_BL, V_RESET} === {fH, fV, fCLK, fH_BL, fV_BL, fV_RESET};

    integer t = 0, mismatches = 0, u3_mismatches = 0, timing_mismatches = 0, failures = 0, frame = 0;
    integer gman_l_px = 0;
    always @(negedge clk) if (phase == 2'd3 && run) begin
        t = t + 1;
        if (r_G_MAN_L) gman_l_px = gman_l_px + 1;
        if (!timing_equal) timing_mismatches = timing_mismatches + 1;
        if (u3_rtl_out !== u3_ref_out) u3_mismatches = u3_mismatches + 1;
        if (rtl_out !== ref_out) begin
            mismatches = mismatches + 1;
            if (mismatches <= 10)
                $display("MISMATCH t=%0d frame=%0d H=%0d V=%0d\n  rtl=%b\n  ref=%b",
                         t, frame, H, V, rtl_out, ref_out);
        end
    end

    task fail(input [8*64-1:0] what);
        begin
            failures = failures + 1;
            if (failures <= 30) $display("FAIL frame=%0d %0s", frame, what);
        end
    endtask

    // ---- where each gunman is drawn: first window pixel of each frame ------------
    integer win_h_l, win_v_l, win_h_r, win_v_r;     // this frame's, -1 if none
    integer last_h_l, last_v_l, last_h_r, last_v_r; // last complete frame's
    always @(negedge clk) if (phase == 2'd3 && run && CLK) begin
        if (r_CW_L && win_h_l < 0) begin win_h_l = H; win_v_l = V; end
        if (!r_CWn_R && win_h_r < 0) begin win_h_r = H; win_v_r = V; end
    end
    always @(posedge V_RESET) if (run) begin
        last_h_l = win_h_l; last_v_l = win_v_l; last_h_r = win_h_r; last_v_r = win_v_r;
        win_h_l = -1; win_h_r = -1; win_v_l = -1; win_v_r = -1;
        frame = frame + 1;
    end

    // ---- frame dumps -------------------------------------------------------------------
    // Characters: . background, S score/cactus, R rock, W light gunman, K dark gunman.
    // Light/dark from WNR00004's DIM_BODY and DIM_FOOT (trace), a stand-in.
    wire N2 = r_ROW_n[1], N3 = r_ROW_n[2], N8 = r_ROW_n[7], N9 = r_ROW_n[8];
    wire N10 = r_ROW_n[9], N11 = r_ROW_n[10], N16 = r_ROW_n[14], N17 = r_ROW_n[15];
    wire ROWS_7_9  = ~(N8 & N9 & N10);
    wire R_ROWS    = ~(ROWS_7_9 & r_G_MAN_R);
    wire BODY_ROWS = ~(N2 & N3 & R_ROWS & N11);
    wire DIM_BODY  = r_G_MAN_C & r_BODY & BODY_ROWS;
    wire J3_8 = ~(r_HC[1] & ~N11), J3_6 = ~(r_HC[2] & ~r_TIP3);
    wire LOW_PARTS = ~(N16 & N17 & J3_8 & r_TIP1 & r_TIP2 & J3_6);
    wire DIM_FOOT  = r_G_MAN_C & LOW_PARTS & r_FOOT;
    wire dead_px   = (r_G_MAN_L & HITL7) | (r_G_MAN_R & HITR7);

    integer fd = 0;
    reg dumping = 0;
    always @(negedge clk) if (phase == 2'd3 && dumping && CLK && V >= 16 && H >= 80) begin
        if (H <= 9'd453)
            $fwrite(fd, "%s", r_G_MAN_C ? ((DIM_BODY | DIM_FOOT | dead_px) ? "K" : "W") :
                              !r_SC_OUT_n ? "S" : r_ROCKS_OUT ? "R" : ".");
        if (H == 9'd453) $fwrite(fd, "\n");
    end

    // dump the next whole frame; the header line names the scene
    task dump(input [8*24-1:0] scene);
        reg [8*40-1:0] fname;
        begin
            $sformat(fname, "gunman_%0s.txt", scene);
            @(posedge V_RESET); #1;
            fd = $fopen(fname, "w");
            $fwrite(fd, "# %0s E_L=%0d E_R=%0d frame_L=%0d frame_R=%0d\n",
                    scene, r_E_L, r_E_R, r_frame_l, r_frame_r);
            dumping = 1;
            @(posedge V_RESET); #1;
            dumping = 0;
            // where each window started in the dumped frame, for the renderer
            $fwrite(fd, "# windows L %0d %0d R %0d %0d\n", last_h_l, last_v_l, last_h_r, last_v_r);
            $fclose(fd);
        end
    endtask

    // ---- stimulus helpers ----------------------------------------------------------------
    task frames(input integer n);
        repeat (n) @(posedge V_RESET);
    endtask
    task at_blank;      // just after the start of a frame, inside V-blank
        begin @(posedge V_RESET); #100; end
    endtask

    integer i, n, h0, v0, moves, gs, wf;
    integer stop_l, stop_r, top_l, still_l, still_r;
    initial begin
        if ($test$plusargs("vcd")) begin
            $dumpfile("tb_wnr00003_gunman.vcd");
            $dumpvars(0, tb_wnr00003_gunman);
        end
        // reference timing locks; the module chain starts on its next frame start
        #1 @(posedge fV_RESET);
        run <= 1'b1;
        $display("reference timing locked at %0.1f us", $realtime / 1000.0);

        // /RST held for a frame, then released; start a game (G-ON runs the walking clock)
        frames(2);
        at_blank; RST_n = 1; RST1_n = 1;
        frames(1);
        at_blank; G_ON_PULSE_n = 0; #1000; G_ON_PULSE_n = 1;
        frames(3);

        // ---- standing still: no movement, facing each other, walking frame 0
        h0 = last_h_l; v0 = last_v_l;
        frames(3);
        if (last_h_l != h0 || last_v_l != v0) fail("left gunman moved while still");
        $display("start: left window at H=%0d V=%0d, right at H=%0d V=%0d; E_L=%0d E_R=%0d",
                 last_h_l, last_v_l, last_h_r, last_v_r, r_E_L, r_E_R);
        if (r_E_L !== 1'b0 || r_E_R !== 1'b1) fail("gunmen do not start facing each other");
        if (r_frame_l != 0 || r_frame_r != 0) fail("walking frame not 0 while still");

        // ---- standing renders: each gun state, both players
        for (gs = 0; gs < 4; gs = gs + 1) begin
            at_blank; gun_l = gs; gun_r = gs;
            case (gs)
                0: dump("stand_holster");
                1: dump("stand_up");
                2: dump("stand_level");
                3: dump("stand_down");
            endcase
        end

        // ---- walking renders: push UP (left) and DOWN (right), level gun;
        // dump each walking frame once it has started
        at_blank; gun_l = GUN_LEVEL; gun_r = GUN_LEVEL; UP_L = 1; DOWN_R = 1;
        for (wf = 1; wf <= 3; wf = wf + 1) begin
            n = r_frame_l;
            while (r_frame_l == n) @(posedge clk);
            case (r_frame_l)
                0: dump("walk_frame0");
                1: dump("walk_frame1");
                default: dump("walk_frame2");
            endcase
        end
        h0 = last_v_l; v0 = last_v_r;
        frames(10);
        $display("vertical: left moved %0d lines up, right %0d lines down in 10 frames",
                 h0 - last_v_l, last_v_r - v0);
        if (h0 - last_v_l != 10 || last_v_r - v0 != 10) fail("vertical speed is not 1 line per frame");
        at_blank; UP_L = 0; DOWN_R = 0;

        // ---- horizontal: left walks left, right walks right, until they stop
        at_blank; LEFT_L = 1; RIGHT_R = 1;
        frames(1);
        if (r_E_L !== 1'b1 || r_E_R !== 1'b0) fail("pushing turned neither gunman around");
        h0 = last_h_l; v0 = last_h_r;
        frames(20);
        $display("horizontal: left moved %0d px, right %0d px in 20 frames",
                 h0 - last_h_l, last_h_r - v0);
        // a gunman has stopped when its window stays put for three frames
        stop_l = -1; stop_r = -1; still_l = 0; still_r = 0;
        for (i = 0; i < 150 && (stop_l < 0 || stop_r < 0); i = i + 1) begin
            h0 = last_h_l; v0 = last_h_r;
            frames(1);
            still_l = last_h_l == h0 ? still_l + 1 : 0;
            still_r = last_h_r == v0 ? still_r + 1 : 0;
            if (stop_l < 0 && still_l == 3) stop_l = last_h_l;
            if (stop_r < 0 && still_r == 3) stop_r = last_h_r;
        end
        $display("edges: left stopped with its window at H=%0d, right at H=%0d", stop_l, stop_r);
        if (stop_l < 0 || stop_r < 0) fail("a gunman did not stop at the edge");
        frames(3);
        if (last_h_l != stop_l) fail("left gunman left the edge while pushing into it");

        // pushing the other way releases the edge
        at_blank; LEFT_L = 0; RIGHT_L = 1; RIGHT_R = 0; LEFT_R = 1;
        frames(5);
        if (last_h_l <= stop_l) fail("left gunman did not leave the edge");
        at_blank; RIGHT_L = 0; LEFT_R = 0;

        // ---- /HIT5 holds both gunmen
        at_blank; HIT5_n = 0; UP_L = 1; LEFT_L = 1;
        h0 = last_h_l; v0 = last_v_l;
        frames(5);
        if (last_h_l != h0 || last_v_l != v0) fail("left gunman moved during /HIT5");
        at_blank; HIT5_n = 1; UP_L = 0; LEFT_L = 0;

        // ---- top edge: left walks up until it stops
        at_blank; UP_L = 1;
        top_l = -1; still_l = 0;
        for (i = 0; i < 120 && top_l < 0; i = i + 1) begin
            v0 = last_v_l; frames(1);
            still_l = last_v_l == v0 ? still_l + 1 : 0;
            if (still_l == 3) top_l = last_v_l;
        end
        $display("top edge: left stopped with its window at line %0d", top_l);
        if (top_l < 0) fail("left gunman did not stop at the top");
        at_blank; UP_L = 0;

        // ---- dead gunmen: back to the start positions with /RST, then hit lines high
        at_blank; RST_n = 0; RST1_n = 0;
        frames(1);
        at_blank; RST_n = 1; RST1_n = 1;
        frames(3);
        at_blank; HITL7 = 1; HITR7 = 1;
        dump("dead");
        at_blank; HITL7 = 0; HITR7 = 0;

        // ---- FLASH hides a gunman
        at_blank; FLASH_L = 1;
        frames(1);
        gman_l_px = 0;
        frames(1);
        if (gman_l_px != 0) fail("left gunman drawn during FLASH(L)");
        at_blank; FLASH_L = 0;
        frames(1);

        $display("");
        $display("ticks compared        %0d (%0d frames)", t, frame);
        $display("timing ref vs module  %0d mismatches", timing_mismatches);
        $display("module vs reference   %0d mismatches", mismatches);
        $display("same, FACE_FROM_E = 0 %0d mismatches", u3_mismatches);
        $display("checks failed         %0d", failures);
        $display("");
        if (mismatches == 0 && u3_mismatches == 0 && timing_mismatches == 0 && failures == 0) $display("PASS");
        else $display("FAIL");
        $finish;
    end

    initial begin
        #(CLK_NS * 4.0 * FRAME_TICKS * 400);
        $display("FAIL: timeout");
        $finish;
    end

endmodule

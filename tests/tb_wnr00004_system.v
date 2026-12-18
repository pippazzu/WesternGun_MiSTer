// System testbench for the bullets and control: the whole main board as traced so far, every
// module against its pin-wired reference.
//
// Two complete chains run side by side:
//   modules:    timing, playfield, position, gunman, bullets, control
//   references: the same sections as pin-wired references
// The reference chain starts from arbitrary counter states; the module chain is
// released when the reference timing reaches the start of a frame. From then
// on every output of the six sections is compared once per crystal tick.
// Nothing is stood in: /RST, /RST(1), HIT*, FLASH and the gun state now come
// from the bullet and control sections.
//
// Both chains come from the same traces, so equality catches implementation
// errors, not reading errors.
//
// A scripted duel drives the controls (joysticks, triggers, gun switches) and
// checks the game: shots, bullet speed, bounce, level-shot deflection, cactus
// hits, kills (score, hit counter, rock layout, cactus set), the one-shot
// lengths, and the gunmen collision reset.
//
// Defines: FULL_SCALE uses the drawn one-shot lengths (a kill takes 1.8 s);
// otherwise they are shortened to a few frames. SHORT stops after the first
// shots (for mutation checks). MODULE_ONLY leaves out the
// reference chain (for working on the script; it cannot PASS).
//
// Frames for the renders are written to system_<scene>.txt (see
// tests/render_system.py).
//
// Run: python tests/run_sim.py wnr00004_system [-DFULL_SCALE]

`timescale 1ns/1ps

module tb_wnr00004_system;

    localparam real OSC_HZ = 14.314e6;
    localparam real CLK_NS = 1.0e9 / OSC_HZ / 4.0;
    localparam integer FRAME_TICKS = 910 * 262;   // crystal ticks per frame

    // walking clock about 2 frames per step; play timer long enough for the run
    localparam integer W_HIGH = 300_000, W_LOW = 200_000, W_FIRST = 475_489;
    localparam integer T_HIGH = 25_000_000, T_LOW = 5_000_000, T_FIRST = 40_000_000;
`ifdef FULL_SCALE
    localparam integer HIT1 = 10_804_741, HIT7 = 15_388_570;   // 0.755 s, 1.075 s
`else
    localparam integer HIT1 = 715_000, HIT7 = 953_000;         // about 3 and 4 frames
`endif
    // Trace alternatives (ALT): every uncertain reading of the bullet and control traces at once, for a
    // module-versus-reference run: U1 8V, U2 /V-BL on D, U9 C6 Q to C5, U3 G-ON
    // on the trigger one-shots, U4 39 kOhm.
`ifdef ALT
    localparam U1 = 0, U2 = 0, U9 = 0, U3 = 0;
    localparam integer TRIG_R = 38_695;
`else
    localparam U1 = 1, U2 = 1, U9 = 1, U3 = 1;
    localparam integer TRIG_R = 32_742;
`endif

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

    // ---- controls -------------------------------------------------------------------
    reg G_ON_PULSE_n = 1;
    reg LEFT_L = 0, RIGHT_L = 0, UP_L = 0, DOWN_L = 0;
    reg LEFT_R = 0, RIGHT_R = 0, UP_R = 0, DOWN_R = 0;
    reg TRIGGER_L = 0, TRIGGER_R = 0;
    localparam [1:0] SW_UP = 2'd0, SW_CENTER = 2'd1, SW_DOWN = 2'd2;
    reg [1:0] sw_l = SW_CENTER, sw_r = SW_CENTER;
    wire UP_L_n = sw_l != SW_UP, CENTER_L_n = sw_l != SW_CENTER, DOWN_L_n = sw_l != SW_DOWN;
    wire UP_R_n = sw_r != SW_UP, CENTER_R_n = sw_r != SW_CENTER, DOWN_R_n = sw_r != SW_DOWN;
    `define JOY .LEFT_L(LEFT_L), .RIGHT_L(RIGHT_L), .UP_L(UP_L), .DOWN_L(DOWN_L), \
                .LEFT_R(LEFT_R), .RIGHT_R(RIGHT_R), .UP_R(UP_R), .DOWN_R(DOWN_R)
    `define CONTROLS .TRIGGER_L(TRIGGER_L), .TRIGGER_R(TRIGGER_R), \
        .UP_L_n(UP_L_n), .CENTER_L_n(CENTER_L_n), .DOWN_L_n(DOWN_L_n), \
        .UP_R_n(UP_R_n), .CENTER_R_n(CENTER_R_n), .DOWN_R_n(DOWN_R_n)

    reg [7:0] c3 [0:31], d4 [0:31], c7 [0:31], n6 [0:31];
    initial begin
        $readmemh("rocks_c3.hex", c3); $readmemh("rocks_d4.hex", d4);
        $readmemh("cactus_c7.hex", c7); $readmemh("gunman_n6.hex", n6);
    end

    // ---- the nets of one chain, prefix r_ (modules) or f_ (references) -----------
    `define CHAIN_WIRES(p) \
        wire [8:0] p``H, p``V; \
        wire p``CLK, p``H8_n, p``V1_n, p``V4_n, p``V8_n, p``V16_n, p``H_BL, p``H_BL_n, p``V_BL, \
             p``V_BL_n, p``V_RESET, p``V_RESET_n, p``V256_n, p``CS_n, p``CSR_n; \
        wire p``CACTUS_n, p``ROCKS, p``SC_n, p``SC_OUT_n, p``ROCKS_OUT, p``G_ON, p``G_ON_n; \
        wire [3:0] p``HIT_COUNT; wire [7:0] p``SCORE_L, p``SCORE_R, p``TIME; \
        wire [8:0] p``HPOS_L, p``HPOS_R; wire [7:0] p``VPOS_L, p``VPOS_R; \
        wire p``HW_L, p``HWn_L, p``VW_L, p``VWn_L, p``E_L, p``En_L, p``F_L, p``G_L; \
        wire p``HW_R, p``HWn_R, p``VW_R, p``VWn_R, p``E_R, p``En_R, p``F_R, p``G_R; \
        wire p``CW_L, p``CWn_L, p``CWn_R, p``BODY, p``FOOT, p``G_MAN_L, p``G_MAN_R, \
             p``G_MAN_C, p``G_MAN_C_n, p``OUT_L, p``OUT_R, p``STEPS_L, p``STEPS_R, \
             p``TIP1, p``TIP2, p``TIP3, p``GUN_n; \
        wire [15:0] p``ROW_n; wire [3:0] p``HC; \
        wire p``BUL_L, p``BUL_L_n, p``BUL_R, p``BUL_R_n, p``HITL1, p``HITR1, p``HITL7, p``HITR7, \
             p``FLASH_L, p``FLASH_R, p``HIT3, p``HIT4, p``HIT5, p``HIT5_n, p``HIT6, \
             p``RUN_L, p``RUN_R, p``BNC_L, p``BNC_R, p``BSTEP; \
        wire p``GUN_A, p``GUN_B, p``GUN_C, p``GUN_D, p``H_L, p``K_L, p``K_L_n, p``J_L, p``J_L_n, \
             p``M_L, p``H_R, p``K_R, p``K_R_n, p``J_R, p``J_R_n, p``M_R, p``RST_n, p``RST1_n, \
             p``CONN40, p``CONN37, p``SHOT_L, p``SHOT_R, p``DIM_BODY, p``DIM_FOOT; \
        wire [7:0] p``DRIVE;
    `CHAIN_WIRES(r_)
    `CHAIN_WIRES(f_)

    `define POS_OUTS(p) \
        .HPOS_L(p``HPOS_L), .VPOS_L(p``VPOS_L), .H_WINDOW_L(p``HW_L), .H_WINDOW_L_n(p``HWn_L), \
        .V_WINDOW_L(p``VW_L), .V_WINDOW_L_n(p``VWn_L), .E_L(p``E_L), .E_L_n(p``En_L), \
        .F_L(p``F_L), .G_L(p``G_L), \
        .HPOS_R(p``HPOS_R), .VPOS_R(p``VPOS_R), .H_WINDOW_R(p``HW_R), .H_WINDOW_R_n(p``HWn_R), \
        .V_WINDOW_R(p``VW_R), .V_WINDOW_R_n(p``VWn_R), .E_R(p``E_R), .E_R_n(p``En_R), \
        .F_R(p``F_R), .G_R(p``G_R)
    `define GM_INS(p) \
        .HPOS_L(p``HPOS_L[4:1]), .VPOS_L(p``VPOS_L[3:0]), .H_WINDOW_L(p``HW_L), .V_WINDOW_L(p``VW_L), \
        .E_L(p``E_L), .E_L_n(p``En_L), .F_L(p``F_L), .G_L(p``G_L), \
        .HPOS_R(p``HPOS_R[4:1]), .VPOS_R(p``VPOS_R[3:0]), .H_WINDOW_R(p``HW_R), .V_WINDOW_R(p``VW_R), \
        .E_R(p``E_R), .E_R_n(p``En_R), .F_R(p``F_R), .G_R(p``G_R), \
        .HITL7(p``HITL7), .HITR7(p``HITR7), .FLASH_L(p``FLASH_L), .FLASH_R(p``FLASH_R), \
        .GUN_A(p``GUN_A), .GUN_B(p``GUN_B), .GUN_C(p``GUN_C), .GUN_D(p``GUN_D), \
        .G_ON(p``G_ON), .SCORE_CACTUS_n(p``SC_n), .COMP_SYNC_R_n(p``CSR_n)
    `define GM_OUTS(p) \
        .COMP_WINDOW_L(p``CW_L), .COMP_WINDOW_L_n(p``CWn_L), .COMP_WINDOW_R_n(p``CWn_R), \
        .G_MAN_BODY(p``BODY), .G_MAN_FOOT(p``FOOT), .G_MAN_L(p``G_MAN_L), .G_MAN_R(p``G_MAN_R), \
        .G_MAN_C(p``G_MAN_C), .G_MAN_C_n(p``G_MAN_C_n), .G_MAN_L_OUT(p``OUT_L), \
        .G_MAN_R_OUT(p``OUT_R), .FOOTSTEPS_L(p``STEPS_L), .FOOTSTEPS_R(p``STEPS_R), \
        .ROW_n(p``ROW_n), .GUN_TIP1(p``TIP1), .GUN_TIP2(p``TIP2), .GUN_TIP3(p``TIP3), \
        .GUN_n(p``GUN_n), .HC(p``HC)
    `define BUL_INS(p) \
        .ROCKS(p``ROCKS), .HC(p``HC), .GUN_n(p``GUN_n), .COMP_WINDOW_L_n(p``CWn_L), \
        .COMP_WINDOW_R_n(p``CWn_R), .G_MAN_L(p``G_MAN_L), .G_MAN_R(p``G_MAN_R), \
        .E_L_n(p``En_L), .E_R_n(p``En_R), \
        .H_L(p``H_L), .K_L(p``K_L), .K_L_n(p``K_L_n), .J_L(p``J_L), .J_L_n(p``J_L_n), .M_L(p``M_L), \
        .H_R(p``H_R), .K_R(p``K_R), .K_R_n(p``K_R_n), .J_R(p``J_R), .J_R_n(p``J_R_n), .M_R(p``M_R)
    `define BUL_OUTS(p) \
        .BULLET_L(p``BUL_L), .BULLET_L_n(p``BUL_L_n), .BULLET_R(p``BUL_R), .BULLET_R_n(p``BUL_R_n), \
        .HITL1(p``HITL1), .HITR1(p``HITR1), .HITL7(p``HITL7), .HITR7(p``HITR7), \
        .FLASH_L(p``FLASH_L), .FLASH_R(p``FLASH_R), .HIT3(p``HIT3), .HIT4(p``HIT4), \
        .HIT5(p``HIT5), .HIT5_n(p``HIT5_n), .HIT6(p``HIT6), \
        .RUN_L(p``RUN_L), .RUN_R(p``RUN_R), .BOUNCE_L(p``BNC_L), .BOUNCE_R(p``BNC_R), .BSTEP(p``BSTEP)
    `define CTL_INS(p) \
        `CONTROLS, .H_BL_n(p``H_BL_n), .V256_n(p``V256_n), .COMP_SYNC_n(p``CS_n), \
        .COMP_SYNC_R_n(p``CSR_n), .G_ON_n(p``G_ON_n), .G_ON_PULSE_n(G_ON_PULSE_n), \
        .ROCKS(p``ROCKS), .CACTUS_n(p``CACTUS_n), .ROCKS_OUT(p``ROCKS_OUT), \
        .SCORE_CACTUS_OUT_n(p``SC_OUT_n), .COMP_WINDOW_L_n(p``CWn_L), .G_MAN_L(p``G_MAN_L), \
        .G_MAN_R(p``G_MAN_R), .G_MAN_C(p``G_MAN_C), .G_MAN_BODY(p``BODY), .G_MAN_FOOT(p``FOOT), \
        .ROW_n(p``ROW_n), .GUN_TIP1(p``TIP1), .GUN_TIP2(p``TIP2), .GUN_TIP3(p``TIP3), .HC(p``HC), \
        .G_MAN_L_OUT(p``OUT_L), .G_MAN_R_OUT(p``OUT_R), .BULLET_L(p``BUL_L), .BULLET_R(p``BUL_R), \
        .BULLET_L_n(p``BUL_L_n), .BULLET_R_n(p``BUL_R_n), .HIT3(p``HIT3), .HIT5_n(p``HIT5_n), \
        .HIT6(p``HIT6)
    `define CTL_OUTS(p) \
        .GUN_A(p``GUN_A), .GUN_B(p``GUN_B), .GUN_C(p``GUN_C), .GUN_D(p``GUN_D), \
        .H_L(p``H_L), .K_L(p``K_L), .K_L_n(p``K_L_n), .J_L(p``J_L), .J_L_n(p``J_L_n), .M_L(p``M_L), \
        .H_R(p``H_R), .K_R(p``K_R), .K_R_n(p``K_R_n), .J_R(p``J_R), .J_R_n(p``J_R_n), .M_R(p``M_R), \
        .RST_n(p``RST_n), .RST1_n(p``RST1_n), .CONN40(p``CONN40), .CONN37(p``CONN37), \
        .VIDEO_DRIVE(p``DRIVE), \
        .SHOT_L(p``SHOT_L), .SHOT_R(p``SHOT_R), .DIM_BODY(p``DIM_BODY), .DIM_FOOT(p``DIM_FOOT)

    // =================================================================================
    // module chain
    // =================================================================================
    wire r_clk_rise;
    wnr00002_timing timing (
        .clk(clk), .ce_osc(ce_osc), .CLK(r_CLK), .clk_fall(), .clk_rise(r_clk_rise),
        .H(r_H), .V(r_V), .H8_n(r_H8_n), .H256_n(), .V1_n(r_V1_n), .V4_n(r_V4_n), .V8_n(r_V8_n),
        .V16_n(r_V16_n), .V256_n(r_V256_n), .H_RESET(), .H_RESET_n(), .V_RESET(r_V_RESET),
        .V_RESET_n(r_V_RESET_n), .H_BL(r_H_BL), .H_BL_n(r_H_BL_n), .V_BL(r_V_BL), .V_BL_n(r_V_BL_n),
        .H_SYNC_n(), .V_SYNC_n(), .COMP_SYNC(), .COMP_SYNC_n(r_CS_n), .COMP_SYNC_R_n(r_CSR_n)
    );

    wire [4:0] rock_a, c7_a, n6_a;
    wnr00003_playfield #(.TIME_HIGH_TICKS(T_HIGH), .TIME_LOW_TICKS(T_LOW),
                         .TIME_FIRST_HIGH_TICKS(T_FIRST)) playfield (
        .clk(clk), .ce_osc(ce_osc), .H(r_H), .V(r_V), .COMP_SYNC_R_n(r_CSR_n),
        .HIT3(r_HIT3), .HIT5(r_HIT5), .HITL1(r_HITL1), .HITR1(r_HITR1),
        .BULLET_L_n(r_BUL_L_n), .BULLET_R_n(r_BUL_R_n), .RST_n(r_RST_n), .G_MAN_C_n(r_G_MAN_C_n),
        .G_ON_PULSE_n(G_ON_PULSE_n), .PLAY_SECONDS(8'd0),
        .ROCK_ROM_A(rock_a), .C3_D(c3[rock_a]), .D4_D(d4[rock_a]), .C7_A(c7_a), .C7_D(c7[c7_a]),
        .CACTUS(), .CACTUS_n(r_CACTUS_n), .ROCKS(r_ROCKS), .SCORE(), .SCORE_CACTUS_n(r_SC_n),
        .SCORE_CACTUS_OUT_n(r_SC_OUT_n), .ROCKS_OUT(r_ROCKS_OUT), .ROCK_HIT_n(), .CACTUS_SOUND(),
        .G_ON(r_G_ON), .G_ON_n(r_G_ON_n), .G_ON_PULSE(), .TIME_UP_n(), .HIT_COUNT(r_HIT_COUNT),
        .TIME_BCD(r_TIME), .SCORE_L_BCD(r_SCORE_L), .SCORE_R_BCD(r_SCORE_R)
    );

    wnr00002_position position (
        .clk(clk), .clk_rise(r_clk_rise), .H(r_H), .V(r_V), .H_BL(r_H_BL), .V_BL(r_V_BL),
        .V_BL_n(r_V_BL_n), .V_RESET_n(r_V_RESET_n), .G_MAN_L(r_G_MAN_L), .G_MAN_R(r_G_MAN_R),
        .RST_n(r_RST_n), .RST1_n(r_RST1_n), .HIT5_n(r_HIT5_n), `JOY, `POS_OUTS(r_)
    );

    wire [1:0] r_frame_l, r_frame_r;
    wnr00003_gunman #(.WALK_HIGH_TICKS(W_HIGH), .WALK_LOW_TICKS(W_LOW),
                      .WALK_FIRST_TICKS(W_FIRST)) gunman (
        .clk(clk), .ce_osc(ce_osc), `GM_INS(r_),
        .N6_A(n6_a), .N6_D(n6[n6_a]), `GM_OUTS(r_), .FRAME_L(r_frame_l), .FRAME_R(r_frame_r)
    );

    wnr00002_bullets #(.HIT1_TICKS(HIT1), .HIT7_TICKS(HIT7), .BOUNCE_STROBE_V1_N(U1),
                       .V_ENT_IS_VBL(U2), .C6_LOAD_FROM_QN(U9)) bullets (
        .clk(clk), .ce_osc(ce_osc), .clk_rise(r_clk_rise), .V(r_V), .V1_n(r_V1_n), .V4_n(r_V4_n),
        .H_BL(r_H_BL), .V_BL_n(r_V_BL_n), .V_RESET_n(r_V_RESET_n), `BUL_INS(r_), `BUL_OUTS(r_)
    );

    wire [7:0] r_LEVEL;
    wnr00004_control #(.TRIGGER_A_IS_G_ON_N(U3), .TRIG_R_TICKS(TRIG_R)) control (
        .clk(clk), .ce_osc(ce_osc), `CTL_INS(r_), `CTL_OUTS(r_), .VIDEO_LEVEL(r_LEVEL)
    );

`ifndef MODULE_ONLY
    // =================================================================================
    // reference chain
    // =================================================================================
    wnr00002_timing_ref ref_timing (
        .OSC_B(TB), .CLK(f_CLK), .H(f_H), .V(f_V), .H8_n(f_H8_n), .H256_n(), .V1_n(f_V1_n),
        .V4_n(f_V4_n), .V8_n(f_V8_n), .V16_n(f_V16_n), .V256_n(f_V256_n), .H_RESET(), .H_RESET_n(),
        .V_RESET(f_V_RESET), .V_RESET_n(f_V_RESET_n), .H_BL(f_H_BL), .H_BL_n(f_H_BL_n),
        .V_BL(f_V_BL), .V_BL_n(f_V_BL_n), .H_SYNC_n(), .V_SYNC_n(), .COMP_SYNC(),
        .COMP_SYNC_n(f_CS_n), .COMP_SYNC_R_n(f_CSR_n)
    );

    wnr00003_playfield_ref #(.TIME_HIGH_TICKS(T_HIGH), .TIME_LOW_TICKS(T_LOW),
                             .TIME_FIRST_HIGH_TICKS(T_FIRST)) ref_playfield (
        .TB(TB), .H(f_H), .V(f_V), .H8_n(f_H8_n), .V8_n(f_V8_n), .COMP_SYNC_R_n(f_CSR_n),
        .HIT3(f_HIT3), .HIT5(f_HIT5), .HITL1(f_HITL1), .HITR1(f_HITR1),
        .BULLET_L_n(f_BUL_L_n), .BULLET_R_n(f_BUL_R_n), .RST_n(f_RST_n), .G_MAN_C_n(f_G_MAN_C_n),
        .G_ON_PULSE_n(G_ON_PULSE_n),
        .CACTUS(), .CACTUS_n(f_CACTUS_n), .ROCKS(f_ROCKS), .SCORE(), .SCORE_CACTUS_n(f_SC_n),
        .SCORE_CACTUS_OUT_n(f_SC_OUT_n), .ROCKS_OUT(f_ROCKS_OUT), .ROCK_HIT_n(),
        .CACTUS_SOUND(), .G_ON(f_G_ON), .G_ON_n(f_G_ON_n), .G_ON_PULSE(), .TIME_UP_n(),
        .HIT_COUNT(f_HIT_COUNT), .TIME_BCD(f_TIME), .SCORE_L_BCD(f_SCORE_L), .SCORE_R_BCD(f_SCORE_R)
    );

    wnr00002_position_ref ref_position (
        .CLK(f_CLK), .H_BL(f_H_BL), .V_BL(f_V_BL), .V_BL_n(f_V_BL_n), .V_RESET_n(f_V_RESET_n),
        .V1_n(f_V1_n), .V16(f_V[4]), .V16_n(f_V16_n), .V64(f_V[6]), .V128(f_V[7]), .V256(f_V[8]),
        .Hc_n(ref_playfield.Hc_n), .G_MAN_L(f_G_MAN_L), .G_MAN_R(f_G_MAN_R),
        .RST_n(f_RST_n), .RST1_n(f_RST1_n), .HIT5_n(f_HIT5_n), `JOY, `POS_OUTS(f_)
    );

    wnr00003_gunman_ref #(.WALK_HIGH_TICKS(W_HIGH), .WALK_LOW_TICKS(W_LOW),
                          .WALK_FIRST_TICKS(W_FIRST)) ref_gunman (
        .TB(TB), `GM_INS(f_), `GM_OUTS(f_)
    );

    wnr00002_bullets_ref #(.HIT1_TICKS(HIT1), .HIT7_TICKS(HIT7), .BOUNCE_STROBE_V1_N(U1),
                           .V_ENT_IS_VBL(U2), .C6_LOAD_FROM_QN(U9)) ref_bullets (
        .TB(TB), .CLK(f_CLK), .H_BL(f_H_BL), .V_BL_n(f_V_BL_n), .V_RESET_n(f_V_RESET_n),
        .V4_n(f_V4_n), .V1_n(f_V1_n), .V8(f_V[3]), .V256_n(f_V256_n), `BUL_INS(f_), `BUL_OUTS(f_)
    );

    wnr00004_control_ref #(.TRIGGER_A_IS_G_ON_N(U3), .TRIG_R_TICKS(TRIG_R)) ref_control (
        .TB(TB), `CTL_INS(f_), `CTL_OUTS(f_)
    );
`endif

    // ---- comparison ---------------------------------------------------------------------
    `define PK_PLAY(p) { p``CACTUS_n, p``ROCKS, p``SC_n, p``SC_OUT_n, p``ROCKS_OUT, p``G_ON, \
        p``G_ON_n, p``HIT_COUNT, p``SCORE_L, p``SCORE_R, p``TIME }
    `define PK_POS(p) { p``HPOS_L, p``VPOS_L, p``HW_L, p``HWn_L, p``VW_L, p``VWn_L, p``E_L, \
        p``En_L, p``F_L, p``G_L, p``HPOS_R, p``VPOS_R, p``HW_R, p``HWn_R, p``VW_R, p``VWn_R, \
        p``E_R, p``En_R, p``F_R, p``G_R }
    `define PK_GM(p) { p``CW_L, p``CWn_L, p``CWn_R, p``BODY, p``FOOT, p``G_MAN_L, p``G_MAN_R, \
        p``G_MAN_C, p``G_MAN_C_n, p``OUT_L, p``OUT_R, p``STEPS_L, p``STEPS_R, p``ROW_n, \
        p``TIP1, p``TIP2, p``TIP3, p``GUN_n, p``HC }
    `define PK_BUL(p) { p``BUL_L, p``BUL_L_n, p``BUL_R, p``BUL_R_n, p``HITL1, p``HITR1, \
        p``HITL7, p``HITR7, p``FLASH_L, p``FLASH_R, p``HIT3, p``HIT4, p``HIT5, p``HIT5_n, \
        p``HIT6, p``RUN_L, p``RUN_R, p``BNC_L, p``BNC_R, p``BSTEP }
    `define PK_CTL(p) { p``GUN_A, p``GUN_B, p``GUN_C, p``GUN_D, p``H_L, p``K_L, p``K_L_n, \
        p``J_L, p``J_L_n, p``M_L, p``H_R, p``K_R, p``K_R_n, p``J_R, p``J_R_n, p``M_R, \
        p``RST_n, p``RST1_n, p``CONN40, p``CONN37, p``SHOT_L, p``SHOT_R, p``DIM_BODY, p``DIM_FOOT, p``DRIVE }
    // evaluated once per comparison point (continuous compares of these wide
    // buses would re-evaluate on every gate change in the references)
    reg timing_equal, play_equal, pos_equal, gm_equal, bul_equal, ctl_equal, level_equal;
    integer t = 0, frame = 0, timing_mismatches = 0, failures = 0;
    integer mm_play = 0, mm_pos = 0, mm_gm = 0, mm_bul = 0, mm_ctl = 0, mm_level = 0, shown = 0;
    always @(negedge clk) if (phase == 2'd3 && run) begin
        t = t + 1;
        timing_equal = {r_H, r_V, r_CLK, r_H_BL, r_V_BL, r_V_RESET}
                   === {f_H, f_V, f_CLK, f_H_BL, f_V_BL, f_V_RESET};
        play_equal  = `PK_PLAY(r_) === `PK_PLAY(f_);
        pos_equal   = `PK_POS(r_)  === `PK_POS(f_);
        gm_equal    = `PK_GM(r_)   === `PK_GM(f_);
        bul_equal   = `PK_BUL(r_)  === `PK_BUL(f_);
        ctl_equal   = `PK_CTL(r_)  === `PK_CTL(f_);
        // the mixer level from the reference's drive lines, with the module's table
        level_equal = r_LEVEL === control.mixer.level_table[f_DRIVE];
        if (!timing_equal) timing_mismatches = timing_mismatches + 1;
        if (!play_equal)  mm_play  = mm_play + 1;
        if (!pos_equal)   mm_pos   = mm_pos + 1;
        if (!gm_equal)    mm_gm    = mm_gm + 1;
        if (!bul_equal)   mm_bul   = mm_bul + 1;
        if (!ctl_equal)   mm_ctl   = mm_ctl + 1;
        if (!level_equal) mm_level = mm_level + 1;
`ifndef MODULE_ONLY
        if (!(play_equal && pos_equal && gm_equal && bul_equal && ctl_equal && level_equal)
            && shown < 12) begin
            shown = shown + 1;
            $display("MISMATCH t=%0d frame=%0d H=%0d V=%0d play %b pos %b gm %b bul %b ctl %b",
                     t, frame, r_H, r_V, play_equal, pos_equal, gm_equal, bul_equal, ctl_equal);
            if (!bul_equal) $display("  bul rtl=%b\n      ref=%b", `PK_BUL(r_), `PK_BUL(f_));
            if (!ctl_equal) $display("  ctl rtl=%b\n      ref=%b", `PK_CTL(r_), `PK_CTL(f_));
            if (!play_equal) $display("  play rtl=%b\n       ref=%b", `PK_PLAY(r_), `PK_PLAY(f_));
        end
`endif
    end

    task fail(input [8*72-1:0] what);
        begin
            failures = failures + 1;
            if (failures <= 40) $display("FAIL frame=%0d %0s", frame, what);
        end
    endtask

    // ---- per-frame observations (module chain) ------------------------------------
    // first pixel of each gunman window and of each bullet, this frame and last
    integer win_h_l, win_v_l, win_h_r, win_v_r, bh_l, bv_l, bh_r, bv_r;
    integer last_h_l, last_v_l, last_h_r, last_v_r, lbh_l, lbv_l, lbh_r, lbv_r;
    always @(negedge clk) if (phase == 2'd3 && run && r_CLK) begin
        if (r_CW_L && win_h_l < 0) begin win_h_l = r_H; win_v_l = r_V; end
        if (!r_CWn_R && win_h_r < 0) begin win_h_r = r_H; win_v_r = r_V; end
        if (r_BUL_L && bh_l < 0) begin bh_l = r_H; bv_l = r_V; end
        if (r_BUL_R && bh_r < 0) begin bh_r = r_H; bv_r = r_V; end
    end
    always @(posedge r_V_RESET) if (run) begin
        last_h_l = win_h_l; last_v_l = win_v_l; last_h_r = win_h_r; last_v_r = win_v_r;
        lbh_l = bh_l; lbv_l = bv_l; lbh_r = bh_r; lbv_r = bv_r;
        win_h_l = -1; win_h_r = -1; win_v_l = -1; win_v_r = -1;
        bh_l = -1; bv_l = -1; bh_r = -1; bv_r = -1;
        frame = frame + 1;
        if (frame % 25 == 0) $display("  ... frame %0d, %0.0f ms simulated", frame, $realtime / 1.0e6);
    end

    // one-shot lengths, in crystal ticks
    integer hl1_n = 0, hl1_len = -1, hl7_n = 0, hl7_len = -1, hit3_n = 0, hit3_len = -1;
    integer f10_n = 0, f10_len = -1;
    always @(negedge clk) if (phase == 2'd3 && run) begin
        if (r_HITL1) hl1_n = hl1_n + 1; else if (hl1_n) begin hl1_len = hl1_n; hl1_n = 0; end
        if (r_HITL7) hl7_n = hl7_n + 1; else if (hl7_n) begin hl7_len = hl7_n; hl7_n = 0; end
        if (r_HIT3)  hit3_n = hit3_n + 1; else if (hit3_n) begin hit3_len = hit3_n; hit3_n = 0; end
        if (control.f10_q) f10_n = f10_n + 1; else if (f10_n) begin f10_len = f10_n; f10_n = 0; end
    end

    // ---- frame dumps -------------------------------------------------------------------
    // Characters: . background, S score/cactus, R rock, B bullet, W light gunman,
    // K dark gunman (DIM_BODY or DIM_FOOT low, or a dead gunman).
    integer fd = 0;
    reg dumping = 0;
    wire dark = !r_DIM_BODY || !r_DIM_FOOT || (r_G_MAN_L && r_HITL7) || (r_G_MAN_R && r_HITR7);
    always @(negedge clk) if (phase == 2'd3 && dumping && r_CLK && r_V >= 16 && r_H >= 80) begin
        if (r_H <= 9'd453)
            $fwrite(fd, "%s", r_G_MAN_C ? (dark ? "K" : "W") :
                              (r_BUL_L | r_BUL_R) ? "B" :
                              !r_SC_OUT_n ? "S" : r_ROCKS_OUT ? "R" : ".");
        if (r_H == 9'd453) $fwrite(fd, "\n");
    end
    task dump(input [8*24-1:0] scene);
        reg [8*40-1:0] fname;
        begin
            $sformat(fname, "system_%0s.txt", scene);
            @(posedge r_V_RESET); #1;
            fd = $fopen(fname, "w");
            $fwrite(fd, "# %0s hits=%0d score L=%0h R=%0h\n", scene, r_HIT_COUNT, r_SCORE_L, r_SCORE_R);
            dumping = 1;
            @(posedge r_V_RESET); #1;
            dumping = 0;
            $fclose(fd);
        end
    endtask

    // ---- stimulus helpers ----------------------------------------------------------------
    task frames(input integer n);
        repeat (n) @(posedge r_V_RESET);
    endtask
    // Controls change just after a crystal edge (the system clock edge where
    // ce_osc counts and TB rises), so that neither chain's one-shots count that
    // edge, and the module chain's registers (three system clocks deep from a
    // control) settle before the next comparison point, as the reference's
    // gates do.
    task sync;
        begin
            @(posedge clk); #1;
            while (phase != 2'd0) begin @(posedge clk); #1; end
        end
    endtask
    task at_blank;
        begin @(posedge r_V_RESET); sync; end
    endtask
    task pull(input left);       // pull a trigger for 2 frames, then release
        begin
            at_blank;
            if (left) TRIGGER_L = 1; else TRIGGER_R = 1;
            frames(2); sync;
            TRIGGER_L = 0; TRIGGER_R = 0;
        end
    endtask
    task show_bullets;
        $display("  frame %0d: bullet L at %0d,%0d  R at %0d,%0d  H_L=%b H_R=%b K_L=%b J_L=%b",
                 frame, lbh_l, lbv_l, lbh_r, lbv_r, r_H_L, r_H_R, r_K_L, r_J_L);
    endtask

    // ---- the script --------------------------------------------------------------------
    integer i, n, h0, v0, cnt0, rocks0, score0, kills, cactus0;
    integer bounced, deflected;

    // rock pixels in the next frame, to see the layout change
    integer rock_px = 0, rock_count = 0;
    reg counting = 0;
    always @(negedge clk) if (phase == 2'd3 && counting && r_CLK && r_ROCKS) rock_px = rock_px + 1;
    task count_rocks;
        begin
            @(posedge r_V_RESET); rock_px = 0; counting = 1;
            @(posedge r_V_RESET); counting = 0; rock_count = rock_px;
        end
    endtask

    // where the cacti are: the sum of H + 512 V over cactus pixels in a frame
    integer cactus_sig = 0, cactus_now = 0;
    reg cact_counting = 0;
    always @(negedge clk) if (phase == 2'd3 && cact_counting && r_CLK && !r_CACTUS_n)
        cactus_sig = cactus_sig + r_H + 512 * r_V;
    task cactus_where;
        begin
            @(posedge r_V_RESET); cactus_sig = 0; cact_counting = 1;
            @(posedge r_V_RESET); cact_counting = 0; cactus_now = cactus_sig;
        end
    endtask

    // walk a gunman vertically by n lines (1 line per frame)
    task walk_v(input left, input down, input integer lines);
        begin
            at_blank;
            if (left) begin DOWN_L = down; UP_L = !down; end
            else      begin DOWN_R = down; UP_R = !down; end
            frames(lines);
            at_blank; DOWN_L = 0; UP_L = 0; DOWN_R = 0; UP_R = 0;
            frames(2);
        end
    endtask

    // Where a round restarts. /RST clears the start latches M9; each sets on the
    // next rise of O7 = NOR(V_SLOT, 16V or /16V), V_SLOT = XNOR(128V, 64V): lines
    // 64, 96, 128, 160 for the left gunman (window from line 58), 80, 112, 144,
    // 176 for the right (window from 74). So the line /RST ends on picks the start
    // line: the window is first - 6 + 32k for the first rise after it.
    integer rst_v = 0;
    reg rst1_seen = 1'b0;
    always @(negedge clk) if (phase == 2'd3 && run && !r_RST1_n) rst1_seen = 1'b1;
    always @(posedge r_RST_n) rst_v = r_V;
    function integer start_line(input integer v, input integer first);
        integer b;
        begin
            start_line = first - 6;
            for (b = first + 96; b >= first; b = b - 32) if (b > v) start_line = b - 6;
        end
    endfunction

    // walk a gunman vertically until its window starts on line v (or the walk
    // passes it, or 150 frames)
    integer wn;
    task walk_to(input left, input integer v);
        begin
            if ((left ? last_v_l : last_v_r) != v) begin
                at_blank;
                if (left) begin DOWN_L = last_v_l < v; UP_L = last_v_l > v; end
                else      begin DOWN_R = last_v_r < v; UP_R = last_v_r > v; end
                wn = 0;
                while (wn < 150 && (left ? (DOWN_L ? last_v_l < v : last_v_l > v)
                                         : (DOWN_R ? last_v_r < v : last_v_r > v))) begin
                    frames(1); wn = wn + 1;
                end
                at_blank; DOWN_L = 0; UP_L = 0; DOWN_R = 0; UP_R = 0;
                frames(2);
                if ((left ? last_v_l : last_v_r) != v)
                    $display("  walk to line %0d stopped at %0d after %0d frames (%0s)", v,
                             left ? last_v_l : last_v_r, wn, left ? "left" : "right");
            end
        end
    endtask

    // one kill by the right gunman on the left gunman: the left gunman walks back
    // to its first start line (58) if the round put it lower, and the right gunman
    // walks until its level shot runs on line 66, through the left gunman's torso
    // (a line clear of rocks and cacti in every layout from the gun to the target)
    task kill_left;
        begin
            cnt0 = r_HIT_COUNT; score0 = r_SCORE_R;
            walk_to(1, 58);
            walk_to(0, last_v_l + 2);
            $display("  aim: L %0d,%0d R %0d,%0d G-ON %b", last_h_l, last_v_l, last_h_r, last_v_r, r_G_ON);
            sw_r = SW_CENTER;
            pull(0);
            n = 0;
            while (!r_HITL1 && n < 90 && r_H_R) begin frames(1); n = n + 1; end
            frames(1);
            if (!r_HITL1 && !r_HITL7) begin
                $display("  shot missed: bullet last at %0d,%0d", lbh_r, lbv_r);
                fail("kill shot missed");
            end else begin
                $display("  hit: left gunman at %0d,%0d, frame %0d", last_h_l, last_v_l, frame);
                if (!r_HIT5 || r_HIT5_n) fail("HIT5 not high during the hit sequence");
                if (r_H_R) fail("bullet still in flight during the hit");
                while (r_HITL1) @(posedge clk);
                repeat (8) @(posedge clk);          // H1 fires as H2 ends
                if (!r_HITL7) fail("second phase did not follow the first");
                while (r_HITL7) @(posedge clk);
                frames(3);
                if (r_SCORE_R != score0 + 2 && !(score0[3:0] == 8 && r_SCORE_R == score0 + 8))
                    fail("a kill did not add 2 to the shooter's score");
                if (r_HIT_COUNT != ((cnt0 + 1) & 15)) fail("HIT3 did not step the hit counter");
                $display("  restart: /RST ended on line %0d; L %0d,%0d R %0d,%0d", rst_v,
                         last_h_l, last_v_l, last_h_r, last_v_r);
                if (last_h_l != 152 || last_v_l != start_line(rst_v, 64) ||
                    last_h_r != 344 || last_v_r != start_line(rst_v, 80))
                    fail("the round did not restart from the start positions");
                if (r_SHOT_L || r_SHOT_R) fail("guns not holstered after the round reset");
                $display("  kill done: hits=%0d score L=%0h R=%0h; HITL1 %0d ticks, HITL7 %0d, HIT3 %0d",
                         r_HIT_COUNT, r_SCORE_L, r_SCORE_R, hl1_len, hl7_len, hit3_len);
            end
        end
    endtask

    // FLASH(L) seen high and low during a first phase
    integer flash_hi = 0, flash_lo = 0;
    always @(negedge clk) if (phase == 2'd3 && run && r_HITL1) begin
        if (r_FLASH_L) flash_hi = flash_hi + 1; else flash_lo = flash_lo + 1;
    end

    initial begin
`ifndef MODULE_ONLY
        #1 @(posedge f_V_RESET);
`endif
        run <= 1'b1;
        $display("reference timing locked at %0.1f us", $realtime / 1000.0);
`ifndef MODULE_ONLY
        // the flash toggle has no reset: start the module's from the reference's
        #1000 bullets.flash_t = ref_bullets.FLASH_T;
`endif
`ifdef ALT
        // ---- the alternatives: shots outside and inside a game, every direction;
        // compared only (the game checks assume the default readings)
        frames(3);
        at_blank; TRIGGER_L = 1; TRIGGER_R = 1; frames(2); sync; TRIGGER_L = 0; TRIGGER_R = 0;
        frames(40);
        at_blank; G_ON_PULSE_n = 0; repeat (14) sync; G_ON_PULSE_n = 1;
        frames(3);
        sw_l = SW_DOWN; sw_r = SW_UP;
        at_blank; TRIGGER_L = 1; TRIGGER_R = 1; frames(2); sync; TRIGGER_L = 0; TRIGGER_R = 0;
        frames(40);
        sw_l = SW_CENTER; sw_r = SW_CENTER;
        at_blank; TRIGGER_L = 1; TRIGGER_R = 1; frames(2); sync; TRIGGER_L = 0; TRIGGER_R = 0;
        frames(40);
`else
        // ---- no game: /RST and /RST(1) held, triggers do nothing
        frames(3);
        if (r_RST_n || r_RST1_n) fail("/RST not held while no game is on");
        pull(1);
        frames(1);
        if (r_SHOT_L || r_H_L) fail("a shot outside a game");

        // ---- game start
        at_blank; G_ON_PULSE_n = 0; repeat (14) sync; G_ON_PULSE_n = 1;
        frames(3);
        $display("start: L window %0d,%0d  R window %0d,%0d", last_h_l, last_v_l, last_h_r, last_v_r);
        if (!r_G_ON || !r_RST_n || !r_RST1_n) fail("game did not start");
        if (r_SHOT_L || r_SHOT_R) fail("guns drawn before the first shot");
        count_rocks; rocks0 = rock_count;
        dump("start");

`ifndef FULL_SCALE
        // ---- two shots at once: left DOWN (bounces off the rock below it),
        // right LEVEL (meets the rock under the left gunman and is deflected up)
        sw_l = SW_DOWN; sw_r = SW_CENTER;
        at_blank; TRIGGER_L = 1; TRIGGER_R = 1; frames(2); sync; TRIGGER_L = 0; TRIGGER_R = 0;
        if (!r_SHOT_L || !r_SHOT_R) fail("SHOT not set by the trigger");
        if (!r_H_L || !r_H_R) fail("no bullet in flight after the trigger");
        frames(4);
        dump("two_shots");
        // pulling again while the bullet flies changes nothing
        n = control.left.down_q;
        pull(1);
        if (control.left.down_q != n || !r_H_L) fail("a second pull changed the bullet in flight");
        bounced = 0; deflected = 0; n = 0;
        while ((r_H_L || r_H_R) && n < 90) begin
            frames(1); n = n + 1;
            if (r_BNC_L && !bounced) begin
                bounced = 1; $display("  left bullet bounced at %0d,%0d, frame %0d", lbh_l, lbv_l, frame);
            end
            if (r_K_R && !r_J_R && !deflected) begin
                deflected = 1; $display("  right bullet deflected up at %0d,%0d, frame %0d", lbh_r, lbv_r, frame);
            end
        end
        $display("  both bullets ended after %0d frames", n);
        if (r_H_L || r_H_R) fail("bullets did not end");
        if (!bounced)   fail("the down shot did not bounce off the rock");
        if (!deflected) fail("the level shot was not deflected by the rock");
        if (!r_SHOT_L || !r_SHOT_R) fail("gun not drawn after the shot");

`ifndef SHORT
        // ---- bullet speed in both directions (trace U11): left level shot at
        // line 64, right UP shot; count pixels over 8 frames
        sw_l = SW_CENTER; sw_r = SW_UP;
        at_blank; TRIGGER_L = 1; TRIGGER_R = 1; frames(2); sync; TRIGGER_L = 0; TRIGGER_R = 0;
        frames(2);
        h0 = lbh_l; v0 = lbh_r; n = lbv_r;
        frames(8);
        $display("speed: left bullet %0d px, right bullet %0d px and %0d lines in 8 frames",
                 lbh_l - h0, lbh_r - v0, lbv_r - n);
        if (lbh_l - h0 != 32 || v0 - lbh_r != 32) fail("bullet H speed is not 4 pixels per frame");
        if (n - lbv_r != 24) fail("diagonal bullet V speed is not 3 lines per frame");

        // ---- cactus hit: while the left bullet flies on to the right blank, the
        // right gunman walks down 36 lines; then it shoots DOWN at the cactus to
        // its lower left
        walk_v(0, 1, 36);
        n = 0;
        while ((r_H_L || r_H_R) && n < 80) begin frames(1); n = n + 1; end
        $display("level shot ended at %0d,%0d (right blank)", lbh_l, lbv_l);
        if (r_H_L) fail("the level shot did not end at the right blank");
        sw_r = SW_DOWN;
        n = playfield.shot;
        pull(0);
        while (r_H_R) frames(1);
        frames(1);
        $display("cactus shot ended at %0d,%0d; cactus latches %b -> %b", lbh_r, lbv_r, n[3:0], playfield.shot);
        if (playfield.shot == n) fail("the cactus hit did not remove a cactus");
        dump("cactus_hit");

        // ---- kills: the right gunman (now 36 lines down) walks up to line its
        // level shot up with the left gunman's torso, four times
        kill_left;
        if (flash_hi == 0 || flash_lo == 0) fail("FLASH(L) did not alternate during the first phase");
        count_rocks;
        $display("rock pixels: %0d at hit count 0, %0d at hit count %0d", rocks0, rock_count, r_HIT_COUNT);
        if (rock_count == rocks0) fail("the rock layout did not change after a kill");
        if (playfield.shot != 0) fail("the cactus did not come back for the new round");
        cactus_where; cactus0 = cactus_now;
        for (kills = 2; kills <= 4; kills = kills + 1) kill_left;
        cactus_where;
        $display("cactus set: %0s at hit count %0d", cactus_now == cactus0 ? "unchanged" : "changed", r_HIT_COUNT);
        if (cactus_now == cactus0 || r_HIT_COUNT != 4) fail("the cactus set did not change at hit count 4 (QC)");
        dump("after_kills");

        // ---- collision: the gunmen walk into each other
        walk_v(1, 1, 8);
        // /RST(1) low at a comparison point; pixels that only touch give a
        // zero-width glitch there, which no register sees
        at_blank; RIGHT_L = 1; LEFT_R = 1;
        n = 0; rst1_seen = 0;
        while (!rst1_seen && n < 120) begin frames(1); n = n + 1; end
        at_blank; RIGHT_L = 0; LEFT_R = 0;
        frames(3);
        $display("collision: reset after %0d frames; L %0d,%0d R %0d,%0d", n, last_h_l, last_v_l, last_h_r, last_v_r);
        if (last_h_l != 152 || last_h_r != 344) fail("the collision did not reset the round");
`endif
`else
        // ---- full scale: one kill with the drawn one-shot lengths
        kill_left;
`endif

`endif
        $display("");
        $display("one-shots (crystal ticks): HITL1 %0d (parameter %0d), HITL7 %0d (%0d), HIT3 %0d, trigger %0d",
                 hl1_len, HIT1, hl7_len, HIT7, hit3_len, f10_len);
`ifndef ALT `ifndef SHORT
        if (hl1_len != HIT1 || hl7_len != HIT7) fail("a hit one-shot's length differs from its parameter");
`endif `endif
        $display("ticks compared        %0d (%0d frames)", t, frame);
        $display("timing ref vs module  %0d mismatches", timing_mismatches);
        $display("module vs reference   playfield %0d, position %0d, gunman %0d, bullets %0d, control %0d, level %0d",
                 mm_play, mm_pos, mm_gm, mm_bul, mm_ctl, mm_level);
        $display("checks failed         %0d", failures);
        $display("");
`ifdef MODULE_ONLY
        $display("MODULE_ONLY: no comparison");
`else
        if (timing_mismatches + mm_play + mm_pos + mm_gm + mm_bul + mm_ctl + mm_level == 0 && failures == 0)
            $display("PASS");
        else
            $display("FAIL");
`endif
        $finish;
    end

    initial begin
        #(CLK_NS * 4.0 * FRAME_TICKS * 900);
        $display("FAIL: timeout");
        $finish;
    end

endmodule

// Taito Western Gun (G-92): the main PCB, sheets WNR00002, WNR00003 and
// WNR00004, as one module: the six section modules joined the way the traces
// connect them (and as tests/tb_wnr00004_system.v joins them).
//
// Clock: clk is 4x the 14.314 MHz crystal; ce_osc comes every fourth clk (the
// OSC_CLK falling edge that steps the timing chain). Every section module
// takes the same two.
//
// Outside the board, and so ports here:
// - the controls (connectors 27-36 and the joysticks), as ideal switches;
// - connector 5, /G-ON PULSE, the start input (the credit board that drives it
//   is not traced);
// - the four P-ROMs C3, D4, C7, N6: address out, data in;
// - the playing-time pot (PLAY_SECONDS, see wnr00003_playfield);
// - the video: the timing chain's counters, blanks and syncs, and the
//   WNR00004 mixer's drive lines and node level;
// - the connectors the sound board and the cabinet take (4, 5, 6, 7, 8, 9,
//   37, 40). Which sound-board pin each one reaches is in the wiring harness, which
//   is not in the repository (sound trace U7); see westerngun_sound.v.
//
// Open readings stay parameters of the section modules, with their defaults;
// the uncertain readings are passed through here so a build can
// choose them.
`timescale 1ns/1ps
`default_nettype none

module westerngun_board #(
    // gunman U5: walking clock capacitor, 47 uF drawn, 4.7 uF listed
    parameter integer WALK_CAP_NF          = 4_700,
    // position U1: H cells that stop a gunman (H0 = the right edge)
    parameter [3:0]   LIMIT_RIGHT_CELL     = 4'd0,
    // position U3: the right player's V start on /16V (1, as read) or 16V (0)
    parameter         START_R_16V_INVERTED = 1,
    // bullet U1: the "7V" label at I8 pin 12, /1V (1) or 8V (0)
    parameter         BOUNCE_STROBE_V1_N   = 1,
    // playfield U1: A7's A inputs, /CACTUS (1) or CACTUS (0) as drawn
    parameter         CACTUS_SOUND_A_INVERTED = 1
) (
    input  wire       clk,
    input  wire       ce_osc,

    // joysticks (position latches): 1 while pushed
    input  wire       LEFT_L, RIGHT_L, UP_L, DOWN_L,
    input  wire       LEFT_R, RIGHT_R, UP_R, DOWN_R,
    // triggers: 1 while pulled; gun switches: low = that position selected
    input  wire       TRIGGER_L, TRIGGER_R,
    input  wire       UP_L_n, CENTER_L_n, DOWN_L_n,
    input  wire       UP_R_n, CENTER_R_n, DOWN_R_n,
    // connector 5
    input  wire       G_ON_PULSE_n,
    // playing time in seconds; 0 = the playfield's parameters (180 s)
    input  wire [7:0] PLAY_SECONDS,

    // P-ROMs
    output wire [4:0] ROCK_ROM_A,          // C3 and D4
    input  wire [7:0] C3_D, D4_D,
    output wire [4:0] C7_A,
    input  wire [7:0] C7_D,
    output wire [4:0] N6_A,
    input  wire [7:0] N6_D,

    // video
    output wire       CLK,                 // pixel clock (E3), 7.157 MHz
    output wire       clk_fall,            // CLK falls on this clk (the counters step)
    output wire [8:0] H, V,
    output wire       H_BL, V_BL,
    output wire       H_SYNC_n, V_SYNC_n,
    output wire [7:0] VIDEO_DRIVE,         // WNR00004 mixer drive lines (see wnr00004_control)
    output wire [7:0] VIDEO_LEVEL,         // mixer node, 0 = 0 V, 255 = VOH
    output wire       G_MAN_C,             // a gunman pixel (either player)
    output wire       G_MAN_DARK,          // ... drawn dark (black parts, or dead)

    // connectors off the board
    output wire       FOOTSTEPS_L,         // 7
    output wire       FOOTSTEPS_R,         // 8
    output wire       CACTUS_SOUND,        // 9 (the sound trace's reading of a faint number)
    output wire       ROCK_HIT_n,          // 6
    output wire       CONN37,              // 37: the shot signal
    output wire       CONN40,              // 40
    output wire       CONN4,               // 4: HIT5 (G1 pin 8)

    // game state, for the core and tests
    output wire       G_ON,
    output wire [3:0] HIT_COUNT,
    output wire [7:0] SCORE_L, SCORE_R, TIME,
    output wire       BULLET_L, BULLET_R,
    output wire       HITL7, HITR7
);

    // ---- timing chain (WNR00002) ---------------------------------------------
    wire clk_rise, H8_n, V1_n, V4_n, V8_n, V16_n, V256_n, H_BL_n, V_BL_n;
    wire V_RESET, V_RESET_n, COMP_SYNC_n, COMP_SYNC_R_n;
    wnr00002_timing timing (
        .clk(clk), .ce_osc(ce_osc), .CLK(CLK), .clk_fall(clk_fall), .clk_rise(clk_rise),
        .H(H), .V(V), .H8_n(H8_n), .H256_n(), .V1_n(V1_n), .V4_n(V4_n), .V8_n(V8_n),
        .V16_n(V16_n), .V256_n(V256_n), .H_RESET(), .H_RESET_n(), .V_RESET(V_RESET),
        .V_RESET_n(V_RESET_n), .H_BL(H_BL), .H_BL_n(H_BL_n), .V_BL(V_BL), .V_BL_n(V_BL_n),
        .H_SYNC_n(H_SYNC_n), .V_SYNC_n(V_SYNC_n), .COMP_SYNC(), .COMP_SYNC_n(COMP_SYNC_n),
        .COMP_SYNC_R_n(COMP_SYNC_R_n)
    );

    // ---- nets between the sections ----------------------------------------------
    // playfield
    wire CACTUS_n, ROCKS, SC_n, SC_OUT_n, ROCKS_OUT, G_ON_n;
    // position
    wire [8:0] HPOS_L, HPOS_R;
    wire [7:0] VPOS_L, VPOS_R;
    wire HW_L, VW_L, E_L, En_L, F_L, G_L, HW_R, VW_R, E_R, En_R, F_R, G_R;
    // gunman
    wire CW_L, CWn_L, CWn_R, BODY, FOOT, G_MAN_L, G_MAN_R, G_MAN_C_n, OUT_L, OUT_R;
    wire TIP1, TIP2, TIP3, GUN_n;
    wire [15:0] ROW_n;
    wire [3:0] HC;
    // bullets and hits
    wire BUL_L_n, BUL_R_n, HITL1, HITR1, FLASH_L, FLASH_R;
    wire HIT3, HIT5, HIT5_n, HIT6;
    assign CONN4 = HIT5;
    // control
    wire GUN_A, GUN_B, GUN_C, GUN_D;
    wire H_L, K_L, K_L_n, J_L, J_L_n, M_L, H_R, K_R, K_R_n, J_R, J_R_n, M_R;
    wire RST_n, RST1_n, DIM_BODY, DIM_FOOT;

    // ---- playfield (WNR00003) ----------------------------------------------------
    wnr00003_playfield #(.CACTUS_SOUND_A_INVERTED(CACTUS_SOUND_A_INVERTED)) playfield (
        .clk(clk), .ce_osc(ce_osc), .H(H), .V(V), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        .HIT3(HIT3), .HIT5(HIT5), .HITL1(HITL1), .HITR1(HITR1),
        .BULLET_L_n(BUL_L_n), .BULLET_R_n(BUL_R_n), .RST_n(RST_n), .G_MAN_C_n(G_MAN_C_n),
        .G_ON_PULSE_n(G_ON_PULSE_n), .PLAY_SECONDS(PLAY_SECONDS),
        .ROCK_ROM_A(ROCK_ROM_A), .C3_D(C3_D), .D4_D(D4_D), .C7_A(C7_A), .C7_D(C7_D),
        .CACTUS(), .CACTUS_n(CACTUS_n), .ROCKS(ROCKS), .SCORE(), .SCORE_CACTUS_n(SC_n),
        .SCORE_CACTUS_OUT_n(SC_OUT_n), .ROCKS_OUT(ROCKS_OUT), .ROCK_HIT_n(ROCK_HIT_n),
        .CACTUS_SOUND(CACTUS_SOUND), .G_ON(G_ON), .G_ON_n(G_ON_n), .G_ON_PULSE(),
        .TIME_UP_n(), .HIT_COUNT(HIT_COUNT), .TIME_BCD(TIME), .SCORE_L_BCD(SCORE_L),
        .SCORE_R_BCD(SCORE_R)
    );

    // ---- gunman positions (WNR00002) ---------------------------------------------
    wnr00002_position #(.LIMIT_RIGHT_CELL(LIMIT_RIGHT_CELL),
                        .START_R_16V_INVERTED(START_R_16V_INVERTED)) position (
        .clk(clk), .clk_rise(clk_rise), .H(H), .V(V), .H_BL(H_BL), .V_BL(V_BL),
        .V_BL_n(V_BL_n), .V_RESET_n(V_RESET_n), .G_MAN_L(G_MAN_L), .G_MAN_R(G_MAN_R),
        .RST_n(RST_n), .RST1_n(RST1_n), .HIT5_n(HIT5_n),
        .LEFT_L(LEFT_L), .RIGHT_L(RIGHT_L), .UP_L(UP_L), .DOWN_L(DOWN_L),
        .LEFT_R(LEFT_R), .RIGHT_R(RIGHT_R), .UP_R(UP_R), .DOWN_R(DOWN_R),
        .HPOS_L(HPOS_L), .VPOS_L(VPOS_L), .H_WINDOW_L(HW_L), .H_WINDOW_L_n(),
        .V_WINDOW_L(VW_L), .V_WINDOW_L_n(), .E_L(E_L), .E_L_n(En_L), .F_L(F_L), .G_L(G_L),
        .HPOS_R(HPOS_R), .VPOS_R(VPOS_R), .H_WINDOW_R(HW_R), .H_WINDOW_R_n(),
        .V_WINDOW_R(VW_R), .V_WINDOW_R_n(), .E_R(E_R), .E_R_n(En_R), .F_R(F_R), .G_R(G_R)
    );

    // ---- gunman generation (WNR00003) --------------------------------------------
    wnr00003_gunman #(.WALK_CAP_NF(WALK_CAP_NF)) gunman (
        .clk(clk), .ce_osc(ce_osc),
        .HPOS_L(HPOS_L[4:1]), .VPOS_L(VPOS_L[3:0]), .H_WINDOW_L(HW_L), .V_WINDOW_L(VW_L),
        .E_L(E_L), .E_L_n(En_L), .F_L(F_L), .G_L(G_L),
        .HPOS_R(HPOS_R[4:1]), .VPOS_R(VPOS_R[3:0]), .H_WINDOW_R(HW_R), .V_WINDOW_R(VW_R),
        .E_R(E_R), .E_R_n(En_R), .F_R(F_R), .G_R(G_R),
        .HITL7(HITL7), .HITR7(HITR7), .FLASH_L(FLASH_L), .FLASH_R(FLASH_R),
        .GUN_A(GUN_A), .GUN_B(GUN_B), .GUN_C(GUN_C), .GUN_D(GUN_D),
        .G_ON(G_ON), .SCORE_CACTUS_n(SC_n), .COMP_SYNC_R_n(COMP_SYNC_R_n),
        .N6_A(N6_A), .N6_D(N6_D),
        .COMP_WINDOW_L(CW_L), .COMP_WINDOW_L_n(CWn_L), .COMP_WINDOW_R_n(CWn_R),
        .G_MAN_BODY(BODY), .G_MAN_FOOT(FOOT), .G_MAN_L(G_MAN_L), .G_MAN_R(G_MAN_R),
        .G_MAN_C(G_MAN_C), .G_MAN_C_n(G_MAN_C_n), .G_MAN_L_OUT(OUT_L), .G_MAN_R_OUT(OUT_R),
        .FOOTSTEPS_L(FOOTSTEPS_L), .FOOTSTEPS_R(FOOTSTEPS_R), .ROW_n(ROW_n),
        .GUN_TIP1(TIP1), .GUN_TIP2(TIP2), .GUN_TIP3(TIP3), .GUN_n(GUN_n),
        .FRAME_L(), .FRAME_R(), .HC(HC)
    );

    // ---- bullets and hits (WNR00002) ---------------------------------------------
    wnr00002_bullets #(.BOUNCE_STROBE_V1_N(BOUNCE_STROBE_V1_N)) bullets (
        .clk(clk), .ce_osc(ce_osc), .clk_rise(clk_rise), .V(V), .V1_n(V1_n), .V4_n(V4_n),
        .H_BL(H_BL), .V_BL_n(V_BL_n), .V_RESET_n(V_RESET_n),
        .ROCKS(ROCKS), .HC(HC), .GUN_n(GUN_n), .COMP_WINDOW_L_n(CWn_L),
        .COMP_WINDOW_R_n(CWn_R), .G_MAN_L(G_MAN_L), .G_MAN_R(G_MAN_R),
        .E_L_n(En_L), .E_R_n(En_R),
        .H_L(H_L), .K_L(K_L), .K_L_n(K_L_n), .J_L(J_L), .J_L_n(J_L_n), .M_L(M_L),
        .H_R(H_R), .K_R(K_R), .K_R_n(K_R_n), .J_R(J_R), .J_R_n(J_R_n), .M_R(M_R),
        .BULLET_L(BULLET_L), .BULLET_L_n(BUL_L_n), .BULLET_R(BULLET_R), .BULLET_R_n(BUL_R_n),
        .HITL1(HITL1), .HITR1(HITR1), .HITL7(HITL7), .HITR7(HITR7),
        .FLASH_L(FLASH_L), .FLASH_R(FLASH_R), .HIT3(HIT3), .HIT4(), .HIT5(HIT5),
        .HIT5_n(HIT5_n), .HIT6(HIT6),
        .RUN_L(), .RUN_R(), .BOUNCE_L(), .BOUNCE_R(), .BSTEP()
    );

    // ---- control and mixer (WNR00004) --------------------------------------------
    wnr00004_control control (
        .clk(clk), .ce_osc(ce_osc),
        .TRIGGER_L(TRIGGER_L), .TRIGGER_R(TRIGGER_R),
        .UP_L_n(UP_L_n), .CENTER_L_n(CENTER_L_n), .DOWN_L_n(DOWN_L_n),
        .UP_R_n(UP_R_n), .CENTER_R_n(CENTER_R_n), .DOWN_R_n(DOWN_R_n),
        .H_BL_n(H_BL_n), .V256_n(V256_n), .COMP_SYNC_n(COMP_SYNC_n),
        .COMP_SYNC_R_n(COMP_SYNC_R_n), .G_ON_n(G_ON_n), .G_ON_PULSE_n(G_ON_PULSE_n),
        .ROCKS(ROCKS), .CACTUS_n(CACTUS_n), .ROCKS_OUT(ROCKS_OUT),
        .SCORE_CACTUS_OUT_n(SC_OUT_n), .COMP_WINDOW_L_n(CWn_L), .G_MAN_L(G_MAN_L),
        .G_MAN_R(G_MAN_R), .G_MAN_C(G_MAN_C), .G_MAN_BODY(BODY), .G_MAN_FOOT(FOOT),
        .ROW_n(ROW_n), .GUN_TIP1(TIP1), .GUN_TIP2(TIP2), .GUN_TIP3(TIP3), .HC(HC),
        .G_MAN_L_OUT(OUT_L), .G_MAN_R_OUT(OUT_R), .BULLET_L(BULLET_L), .BULLET_R(BULLET_R),
        .BULLET_L_n(BUL_L_n), .BULLET_R_n(BUL_R_n), .HIT3(HIT3), .HIT5_n(HIT5_n),
        .HIT6(HIT6),
        .GUN_A(GUN_A), .GUN_B(GUN_B), .GUN_C(GUN_C), .GUN_D(GUN_D),
        .H_L(H_L), .K_L(K_L), .K_L_n(K_L_n), .J_L(J_L), .J_L_n(J_L_n), .M_L(M_L),
        .H_R(H_R), .K_R(K_R), .K_R_n(K_R_n), .J_R(J_R), .J_R_n(J_R_n), .M_R(M_R),
        .RST_n(RST_n), .RST1_n(RST1_n), .CONN40(CONN40), .CONN37(CONN37),
        .VIDEO_DRIVE(VIDEO_DRIVE), .VIDEO_LEVEL(VIDEO_LEVEL),
        .SHOT_L(), .SHOT_R(), .DIM_BODY(DIM_BODY), .DIM_FOOT(DIM_FOOT)
    );

    // A gunman pixel is drawn dark where the mixer dims it (DIM_BODY, DIM_FOOT)
    // or where a dead gunman is drawn (tests/tb_wnr00004_system.v, frame dumps)
    assign G_MAN_DARK = !DIM_BODY || !DIM_FOOT || (G_MAN_L && HITL7) || (G_MAN_R && HITR7);

endmodule

`default_nettype wire

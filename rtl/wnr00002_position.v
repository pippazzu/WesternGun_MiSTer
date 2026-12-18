// Taito Western Gun (G-92), main PCB
// Sheet WNR00002 "Hit & Gunman Positions", right half: joystick latches,
// facing and walking flags, edge latches, and the H and V gunman position
// counters of both players.
// Trace: docs/trace/WNR00002_POSITION_TRACE.md
// Logic notes: docs/GUNMAN_LOGIC.md
//
// Clocking as in the playfield module: latches and signal-clocked flip-flops
// are registers updated on every `clk`, which settle within a crystal tick
// when clk runs at 4x the crystal. The H counters (74161) step on CLK rising
// (`clk_rise` from the timing module); the V counters step on H-BL rising.
// Edge detectors compare with the input's value one system clock earlier, so a
// 74161 sees its enables as they were just before its clock edge.
//
// Names: _L / _R are the left and right player; a trailing _n is an overbar.

`timescale 1ns/1ps

module wnr00002_position #(
    // Trace U1: the H cells whose gunman pixels stop a gunman. Default as
    // drawn: H2 (left picture edge) and H0 (right picture edge), both players.
    parameter [3:0] LIMIT_LEFT_CELL  = 4'd2,
    parameter [3:0] LIMIT_RIGHT_CELL = 4'd0,
    // Trace U2: the left player's H start cell (H3 as read, or H5)
    parameter [3:0] START_CELL_L = 4'd3,
    // Trace U3: 1 = the right player's V start uses /16V (as read), 0 = 16V
    parameter       START_R_16V_INVERTED = 1
) (
    input  wire       clk,
    input  wire       clk_rise,       // CLK rises on this clock (timing module)

    // timing chain
    input  wire [8:0] H,              // for the A3 H-cell decode (WNR00003)
    input  wire [8:0] V,
    input  wire       H_BL,
    input  wire       V_BL,
    input  wire       V_BL_n,
    input  wire       V_RESET_n,

    // other sections
    input  wire       G_MAN_L,        // WNR00003 L3, gunman pixels
    input  wire       G_MAN_R,
    input  wire       RST_n,          // /RST
    input  wire       RST1_n,         // /RST(1)
    input  wire       HIT5_n,         // /HIT5

    // joysticks: 1 while the lever is pushed that way
    input  wire       LEFT_L, RIGHT_L, UP_L, DOWN_L,
    input  wire       LEFT_R, RIGHT_R, UP_R, DOWN_R,

    output wire [8:0] HPOS_L,         // 1H(L) .. 256H(L); 1H is not used outside
    output wire [7:0] VPOS_L,         // 1V(L) .. 128V(L)
    output wire       H_WINDOW_L, H_WINDOW_L_n, V_WINDOW_L, V_WINDOW_L_n,
    output wire       E_L, E_L_n, F_L, G_L,

    output wire [8:0] HPOS_R,
    output wire [7:0] VPOS_R,
    output wire       H_WINDOW_R, H_WINDOW_R_n, V_WINDOW_R, V_WINDOW_R_n,
    output wire       E_R, E_R_n, F_R, G_R
);

    // ---- shared by both players ----------------------------------------------------
    reg h_bl_q = 1'b0, v_bl_n_q = 1'b1, v1_q = 1'b0;
    always @(posedge clk) begin
        h_bl_q   <= H_BL;
        v_bl_n_q <= V_BL_n;
        v1_q     <= V[0];
    end
    // the V counters' clock edge, and their count enable as it was just before
    wire v_count = H_BL & ~h_bl_q & v_bl_n_q;

    // M10 (74107, J = 1, K = 0): cleared by /V-RESET, set by the first rising
    // edge of 1V; /Q is the frame pulse. The two players' halves see the same
    // signals, so one register stands for both.
    reg m10_q = 1'b1;
    always @(posedge clk)
        if (!V_RESET_n)        m10_q <= 1'b0;
        else if (V[0] & ~v1_q) m10_q <= 1'b1;
    wire FRAME = ~m10_q;

    // L2 gate 2 and J7: V start slot (the 0.1 uF on L2's output is not modelled)
    wire V_SLOT = ~(V[7] ^ V[6]);

    // ---- the two players: same circuit, different chips -----------------------
    wnr00002_position_player #(
        .LIMIT_LEFT_CELL(LIMIT_LEFT_CELL), .LIMIT_RIGHT_CELL(LIMIT_RIGHT_CELL),
        .START_CELL(4'd9), .START_ON_16V_LOW(START_R_16V_INVERTED),
        .RST_SETS_E(1'b1)                 // J8: /RST on E's NAND, faces left
    ) right (
        .clk(clk), .clk_rise(clk_rise), .H(H), .V(V), .V_BL(V_BL),
        .FRAME(FRAME), .V_SLOT(V_SLOT), .v_count(v_count),
        .G_MAN(G_MAN_R), .RST_n(RST_n), .RST1_n(RST1_n), .HIT5_n(HIT5_n),
        .LEFT(LEFT_R), .RIGHT(RIGHT_R), .UP(UP_R), .DOWN(DOWN_R),
        .HPOS(HPOS_R), .VPOS(VPOS_R),
        .H_WINDOW(H_WINDOW_R), .H_WINDOW_n(H_WINDOW_R_n),
        .V_WINDOW(V_WINDOW_R), .V_WINDOW_n(V_WINDOW_R_n),
        .E(E_R), .E_n(E_R_n), .F(F_R), .G(G_R)
    );

    wnr00002_position_player #(
        .LIMIT_LEFT_CELL(LIMIT_LEFT_CELL), .LIMIT_RIGHT_CELL(LIMIT_RIGHT_CELL),
        .START_CELL(START_CELL_L), .START_ON_16V_LOW(1'b0),   // O7 pin 11 = 16V
        .RST_SETS_E(1'b0)                 // K9: /RST on /E's NAND, faces right
    ) left (
        .clk(clk), .clk_rise(clk_rise), .H(H), .V(V), .V_BL(V_BL),
        .FRAME(FRAME), .V_SLOT(V_SLOT), .v_count(v_count),
        .G_MAN(G_MAN_L), .RST_n(RST_n), .RST1_n(RST1_n), .HIT5_n(HIT5_n),
        .LEFT(LEFT_L), .RIGHT(RIGHT_L), .UP(UP_L), .DOWN(DOWN_L),
        .HPOS(HPOS_L), .VPOS(VPOS_L),
        .H_WINDOW(H_WINDOW_L), .H_WINDOW_n(H_WINDOW_L_n),
        .V_WINDOW(V_WINDOW_L), .V_WINDOW_n(V_WINDOW_L_n),
        .E(E_L), .E_n(E_L_n), .F(F_L), .G(G_L)
    );

endmodule


// One player's half of the section. Chips (right / left): J12/K12, J8/K9,
// J9/K10, J10, J11/K11, L11/L10, M7 L7 L9/M8 L8 L9, K7/K8, M11, L12, O13,
// L13/M12, M13, N13, N11/N12, O8 N8/O9 N9, O10, N10, M9, O7.
module wnr00002_position_player #(
    parameter [3:0] LIMIT_LEFT_CELL  = 4'd2,
    parameter [3:0] LIMIT_RIGHT_CELL = 4'd0,
    parameter [3:0] START_CELL       = 4'd9,
    parameter       START_ON_16V_LOW = 1,
    parameter       RST_SETS_E       = 1
) (
    input  wire       clk,
    input  wire       clk_rise,
    input  wire [8:0] H,
    input  wire [8:0] V,
    input  wire       V_BL,
    input  wire       FRAME,
    input  wire       V_SLOT,
    input  wire       v_count,
    input  wire       G_MAN,
    input  wire       RST_n,
    input  wire       RST1_n,
    input  wire       HIT5_n,
    input  wire       LEFT, RIGHT, UP, DOWN,
    output wire [8:0] HPOS,
    output wire [7:0] VPOS,
    output wire       H_WINDOW, H_WINDOW_n, V_WINDOW, V_WINDOW_n,
    output wire       E, E_n, F, G
);
    // H cells from WNR00003 A3 (74154): low while the beam is in cell n
    wire HLIM_LEFT_n  = H[8:5] != LIMIT_LEFT_CELL;
    wire HLIM_RIGHT_n = H[8:5] != LIMIT_RIGHT_CELL;
    wire HSTART_n     = H[8:5] != START_CELL;

    // ---- joystick latches (J12 / K12): high at rest, low while pushed --------
    // /HIT5 on the LEFT and RIGHT latches' second /S holds them released.
    wire LEFT_n  = ~(LEFT & HIT5_n);
    wire RIGHT_n = ~(RIGHT & HIT5_n);
    wire UP_n    = ~UP;
    wire DOWN_n  = ~DOWN;

    // ---- facing latch E (J8 / K9): set by LEFT, cleared by RIGHT ------------
    // /RST sets the right player's E and clears the left player's.
    reg e = RST_SETS_E;
    wire e_set   = !LEFT_n || (RST_SETS_E && !RST_n);
    wire e_clear = !RIGHT_n || (!RST_SETS_E && !RST_n);
    always @(posedge clk)
        if (e_set)        e <= 1'b1;
        else if (e_clear) e <= 1'b0;
    assign E   = e;
    assign E_n = ~(e & RIGHT_n & (RST_SETS_E || RST_n));

    // ---- F: neither LEFT nor RIGHT pushed ---------------------------------------
    wire H_MOVE = ~(LEFT_n & RIGHT_n);
    assign F = ~H_MOVE;

    // ---- H edge latches (J11 / K11) -----------------------------------------------
    // Set by a push that way or /RST(1); reset by gunman pixels in the limit
    // cell (L11 / L10). R_OK is reset at the left edge, L_OK at the right.
    reg r_ok = 1'b1, l_ok = 1'b1;
    always @(posedge clk) begin
        if (!RIGHT_n || !RST1_n)        r_ok <= 1'b1;
        else if (!HLIM_LEFT_n && G_MAN) r_ok <= 1'b0;
        if (!LEFT_n || !RST1_n)          l_ok <= 1'b1;
        else if (!HLIM_RIGHT_n && G_MAN) l_ok <= 1'b0;
    end

    // ---- step and H presets (J10; J9 / K10; J8 / K9 gate 3) -----------------
    wire STEP     = FRAME & r_ok & l_ok;
    wire PRESET_A = ~(H_MOVE & STEP);
    wire PRESET_B = H_MOVE & RIGHT_n & STEP;

    // ---- H start (M11): cleared by /RST, set as the beam leaves the start cell
    reg hstart_n_q = 1'b1, h_start = 1'b0;
    always @(posedge clk) begin
        hstart_n_q <= HSTART_n;
        if (!RST_n) h_start <= 1'b0;
        else if (HSTART_n && !hstart_n_q) h_start <= 1'b1;
    end

    // ---- H counter: M7, L7 (74161) and L9 (74107) -----------------------------
    // Reloads 56 + 2B + A after 511: period 455 still, 454 or 456 on a step.
    reg [8:0] hpos = 9'd0;
    always @(posedge clk)
        if (!h_start) hpos <= 9'd0;
        else if (clk_rise) hpos <= hpos == 9'd511 ? 9'd56 + {PRESET_B, PRESET_A} : hpos + 9'd1;
    assign HPOS       = hpos;
    assign H_WINDOW_n = ~(&hpos[8:5]);                // K7 / K8: counts 480-511
    assign H_WINDOW   = ~H_WINDOW_n;                  // J7

    // ---- V edge latches (L13 / M12) and G (M13) -------------------------------
    // D_OK is reset by gunman pixels in V-BL (top), U_OK by pixels on lines
    // 256-261 (bottom).
    reg d_ok = 1'b1, u_ok = 1'b1;
    always @(posedge clk) begin
        if (!DOWN_n || !RST1_n)  d_ok <= 1'b1;
        else if (V_BL && G_MAN)  d_ok <= 1'b0;
        if (!UP_n || !RST1_n)    u_ok <= 1'b1;
        else if (V[8] && G_MAN)  u_ok <= 1'b0;
    end
    wire V_MOVE = ~(DOWN_n & UP_n);
    assign G = ~(V_MOVE & d_ok & u_ok & HIT5_n);

    // ---- V preset: N13 OR rows, L12 /G row, five diodes on columns A, B, C ---
    wire ROW_DN    = DOWN_n | G;
    wire ROW_STILL = ~G;
    wire ROW_UP    = G | UP_n;
    // column A: diode to ROW_STILL; B: ROW_DN; C: all three; D tied high
    wire [3:0] V_PRESET = {1'b1, ROW_DN & ROW_STILL & ROW_UP, ROW_DN, ROW_STILL};

    // ---- V start (M9), clocked by O7 rising --------------------------------------
    wire O7 = ~(V_SLOT | (START_ON_16V_LOW ? ~V[4] : V[4]));
    reg o7_q = 1'b0, v_start = 1'b0;
    always @(posedge clk) begin
        o7_q <= O7;
        if (!RST_n) v_start <= 1'b0;
        else if (O7 && !o7_q) v_start <= 1'b1;
    end

    // ---- V counter: O8, N8 (74161), reloads the preset after 255 --------------
    reg [7:0] vpos = 8'd0;
    always @(posedge clk)
        if (!v_start) vpos <= 8'd0;
        else if (v_count) vpos <= vpos == 8'd255 ? {4'd0, V_PRESET} : vpos + 8'd1;
    assign VPOS       = vpos;
    assign V_WINDOW_n = ~(&vpos[7:4]);                // N10: counts 240-255
    assign V_WINDOW   = ~V_WINDOW_n;                  // O10

endmodule

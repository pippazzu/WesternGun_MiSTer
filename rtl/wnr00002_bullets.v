// Taito Western Gun (G-92), main PCB
// Sheet WNR00002 "Hit & Gunman Positions", left half and top right:
// "BULLET GENERATOR (R)", "BULLET GENERATOR (L)" and "HIT".
// Trace: docs/trace/WNR00002_BULLET_HIT_TRACE.md
// Logic notes: docs/BULLETS_LOGIC.md
//
// Each bullet is a free-running counter pair that reloads a preset, like a
// gunman, held cleared until the shot starts at the gun tip. The hit section
// is four 74121 one-shots, a flash toggle and the HIT3-HIT6 gates.
//
// Clocking, as in the other modules: every latch, every flip-flop clocked by a
// signal other than CLK, and every asynchronous clear is a register updated on
// each system clock, so it settles within one crystal tick. The 74121s and the
// HIT3 RC delay count ce_osc ticks.
//
// Names follow the sheet; a trailing _n is an overbar. Names in
// CAPS_WITH_UNDERSCORES that the sheet does not print are the trace's.

`timescale 1ns/1ps

module wnr00002_bullets #(
    // Trace U1: I8 pin 12, the rock-sample strobe: 1 = /1V, 0 = 8V
    parameter         BOUNCE_STROBE_V1_N = 1,
    // Trace U2: G7 / F7 take /V-BL on ENT and P on D (1, as read), or the reverse
    parameter         V_ENT_IS_VBL       = 1,
    // Trace U9: C6 /Q to the reload gate C5 and Q to the window decode E5 (1, as
    // read), or the reverse
    parameter         C6_LOAD_FROM_QN    = 1,
    // 74121 pulses, ln2 x R x C x 14.314 MHz, in ce_osc ticks:
    // H2 / I2 33 kOhm, 33 uF: 0.755 s; H1 / I1 33 kOhm, 47 uF: 1.075 s
    parameter integer HIT1_TICKS         = 10_804_741,
    parameter integer HIT7_TICKS         = 15_388_570,
    // Trace U8: HIT3 is the gap between PHASE2 falling and HIT6 rising through
    // 270 Ohm and 0.1 uF. Its length depends on the TTL output stage; default
    // RC = 27 us, in ce_osc ticks.
    parameter integer HIT3_TICKS         = 386
) (
    input  wire       clk,
    input  wire       ce_osc,
    input  wire       clk_rise,        // timing: CLK rises on this tick

    // timing chain
    input  wire [8:0] V,               // 1(V) .. 256(V)
    input  wire       V1_n,            // /1V
    input  wire       V4_n,            // /4V
    input  wire       H_BL,            // H-BL
    input  wire       V_BL_n,          // /V-BL
    input  wire       V_RESET_n,       // /V-RESET

    // playfield
    input  wire       ROCKS,

    // gunman generation (WNR00003)
    input  wire [3:0] HC,              // 2HC, 4HC, 8HC, 16HC
    input  wire       GUN_n,           // /GUN: gun matrix column A1, the gun tip
    input  wire       COMP_WINDOW_L_n,
    input  wire       COMP_WINDOW_R_n,
    input  wire       G_MAN_L,
    input  wire       G_MAN_R,

    // gunman position (WNR00002 right half)
    input  wire       E_L_n,
    input  wire       E_R_n,

    // bullet direction (WNR00004)
    input  wire       H_L, K_L, K_L_n, J_L, J_L_n, M_L,
    input  wire       H_R, K_R, K_R_n, J_R, J_R_n, M_R,

    output wire       BULLET_L, BULLET_L_n,
    output wire       BULLET_R, BULLET_R_n,
    output wire       HITL1, HITR1,     // first phase: score, flash
    output wire       HITL7, HITR7,     // second phase: inverted gunman
    output wire       FLASH_L, FLASH_R,
    output wire       HIT3,             // round end: hit counter, round reset
    output wire       HIT4,             // low during a first phase
    output wire       HIT5, HIT5_n,     // either phase
    output wire       HIT6,             // low during a second phase

    // for tests
    output wire       RUN_L, RUN_R,
    output wire       BOUNCE_L, BOUNCE_R,
    output wire       BSTEP
);

    // ---- shared by both generators ---------------------------------------------------
    reg h_bl_q = 1'b0, v_bl_n_q = 1'b1, v4_n_q = 1'b1, v256_q = 1'b0;
    always @(posedge clk) begin
        h_bl_q   <= H_BL;
        v_bl_n_q <= V_BL_n;
        v4_n_q   <= V4_n;
        v256_q   <= V[8];
    end
    // the V counters' clock edge; /V-BL as it was just before it
    wire h_bl_rise = H_BL & ~h_bl_q;

    // F9 (74107, J = 1, K = 0): cleared by /V-RESET, set by /4V falling (4V
    // rising). Both players' halves see the same signals: one register.
    reg f9_q = 1'b1;
    always @(posedge clk)
        if (!V_RESET_n)        f9_q <= 1'b0;
        else if (~V4_n & v4_n_q) f9_q <= 1'b1;
    assign BSTEP = f9_q;

    // I8 gates 1 and 4: /2HC and the rock sample (trace U1 for the strobe)
    wire STROBE      = BOUNCE_STROBE_V1_N ? V1_n : V[3];
    wire ROCK_SAMPLE = ~(STROBE & ROCKS);
    // I5 gate 2: low on gunman columns 28 and 29 (facing-corrected)
    wire GUN_TIP_COL_n = ~(HC[3] & HC[2] & HC[1] & ~HC[0]);

    // ---- the two bullet generators -------------------------------------------------------
    // I6 gates 2 and 3: the shooting gunman's gun tip. The capacitor drawn on
    // each output filters gate glitches on the board; there are none here.
    wire TIP_R = ~(GUN_n | GUN_TIP_COL_n | COMP_WINDOW_R_n);
    wire TIP_L = ~(GUN_n | GUN_TIP_COL_n | COMP_WINDOW_L_n);

    wnr00002_bullet_generator #(
        .V_ENT_IS_VBL(V_ENT_IS_VBL), .C6_LOAD_FROM_QN(C6_LOAD_FROM_QN)
    ) right (                                     // G9 FF, G7 G6, D6 D5, C6 FF1, F8 FF1, I7 FF1
        .clk(clk), .clk_rise(clk_rise), .h_bl_rise(h_bl_rise), .v_bl_n_q(v_bl_n_q),
        .BSTEP(f9_q), .ROCK_SAMPLE(ROCK_SAMPLE), .TIP(TIP_R),
        .H(H_R), .K(K_R), .K_n(K_R_n), .J(J_R), .J_n(J_R_n), .M(M_R), .E_n(E_R_n),
        .BULLET(BULLET_R), .RUN(RUN_R), .BOUNCE(BOUNCE_R)
    );
    wnr00002_bullet_generator #(
        .V_ENT_IS_VBL(V_ENT_IS_VBL), .C6_LOAD_FROM_QN(C6_LOAD_FROM_QN)
    ) left (                                      // H8 FF, F7 F6, E7 D7, C6 FF2, F8 FF2, I7 FF2
        .clk(clk), .clk_rise(clk_rise), .h_bl_rise(h_bl_rise), .v_bl_n_q(v_bl_n_q),
        .BSTEP(f9_q), .ROCK_SAMPLE(ROCK_SAMPLE), .TIP(TIP_L),
        .H(H_L), .K(K_L), .K_n(K_L_n), .J(J_L), .J_n(J_L_n), .M(M_L), .E_n(E_L_n),
        .BULLET(BULLET_L), .RUN(RUN_L), .BOUNCE(BOUNCE_L)
    );
    assign BULLET_R_n = ~BULLET_R;                                 // E4 gate 3
    assign BULLET_L_n = ~BULLET_L;                                 // E4 gate 2

    // ---- hit one-shots: H2 / I2 (first phase), H1 / I1 (second phase) ----------------
    // H2: A1 = A2 = /BULLET(R), B = G-MAN(L): the right bullet on the left gunman.
    // H1: A = GND, B = H2 /Q: fires as H2 ends. I2 / I1 likewise for the right.
    wire h2_q, i2_q, h1_q, i1_q;
    reg  bullet_r_n_q = 1'b1, bullet_l_n_q = 1'b1, g_man_l_q = 1'b0, g_man_r_q = 1'b0;
    reg  h2_q_q = 1'b0, i2_q_q = 1'b0;
    always @(posedge clk) begin
        bullet_r_n_q <= BULLET_R_n;
        bullet_l_n_q <= BULLET_L_n;
        g_man_l_q    <= G_MAN_L;
        g_man_r_q    <= G_MAN_R;
        h2_q_q       <= h2_q;
        i2_q_q       <= i2_q;
    end
    wire h2_fire = (G_MAN_L & ~g_man_l_q & ~BULLET_R_n) | (bullet_r_n_q & ~BULLET_R_n & G_MAN_L);
    wire i2_fire = (G_MAN_R & ~g_man_r_q & ~BULLET_L_n) | (bullet_l_n_q & ~BULLET_L_n & G_MAN_R);
    wnr00002_one_shot #(.TICKS(HIT1_TICKS)) h2 (.clk(clk), .ce_osc(ce_osc), .fire(h2_fire), .q(h2_q));
    wnr00002_one_shot #(.TICKS(HIT1_TICKS)) i2 (.clk(clk), .ce_osc(ce_osc), .fire(i2_fire), .q(i2_q));
    wnr00002_one_shot #(.TICKS(HIT7_TICKS)) h1 (.clk(clk), .ce_osc(ce_osc), .fire(~h2_q & h2_q_q), .q(h1_q));
    wnr00002_one_shot #(.TICKS(HIT7_TICKS)) i1 (.clk(clk), .ce_osc(ce_osc), .fire(~i2_q & i2_q_q), .q(i1_q));
    assign HITL1 = h2_q;
    assign HITR1 = i2_q;
    assign HITL7 = h1_q;
    assign HITR7 = i1_q;

    // ---- flash: I4 FF2 (74107) is clocked by /256V: it toggles when 256V rises,
    // once per frame (trace review pass 2)
    reg flash_t = 1'b0;
    always @(posedge clk)
        if (V[8] & ~v256_q) flash_t <= ~flash_t;
    assign FLASH_L = ~(flash_t | ~h2_q);                           // H3 gate 2
    assign FLASH_R = ~(~i2_q | flash_t);                           // H3 gate 3

    // ---- HIT3 - HIT6: H3, G1 ----------------------------------------------------------
    assign HIT4 = ~(HITL1 | HITR1);                                // H3 gate 1
    wire   PHASE2 = ~(~h1_q & ~i1_q);                              // G1 gate 1
    assign HIT6 = ~PHASE2;                                         // G1 gate 4
    // HIT6 reaches H3 pin 11 through 270 Ohm with 0.1 uF to ground: it rises
    // HIT3_TICKS after PHASE2 falls, and HIT3 = NOR(delayed HIT6, PHASE2) is
    // high in that gap.
    localparam integer HIT3_BITS = $clog2(HIT3_TICKS + 1);
    reg [HIT3_BITS-1:0] hit6_delay = HIT3_TICKS;                   // ticks HIT6 has been high
    always @(posedge clk)
        if (!HIT6)                                hit6_delay <= 0;
        else if (ce_osc && hit6_delay != HIT3_TICKS) hit6_delay <= hit6_delay + 1'b1;
    wire HIT6_DELAYED = HIT6 && hit6_delay == HIT3_TICKS;
    assign HIT3   = ~(HIT6_DELAYED | PHASE2);                      // H3 gate 4
    assign HIT5   = ~(HIT6 & HIT4);                                // G1 gate 3
    assign HIT5_n = ~HIT5;                                         // G1 gate 2

endmodule


// One bullet generator: start flip-flop, V counter with preset and bounce, H
// counter with preset and step, facing at launch, output gate.
module wnr00002_bullet_generator #(
    parameter V_ENT_IS_VBL    = 1,
    parameter C6_LOAD_FROM_QN = 1
) (
    input  wire clk,
    input  wire clk_rise,
    input  wire h_bl_rise,
    input  wire v_bl_n_q,
    input  wire BSTEP,
    input  wire ROCK_SAMPLE,
    input  wire TIP,
    input  wire H, K, K_n, J, J_n, M, E_n,
    output wire BULLET,
    output wire RUN,
    output wire BOUNCE
);
    // ---- start: I7 (D = /CLR = H, clocked by TIP rising) ------------------------------
    reg tip_q = 1'b0, run = 1'b0;
    always @(posedge clk) begin
        tip_q <= TIP;
        if (!H)               run <= 1'b0;
        else if (TIP && !tip_q) run <= 1'b1;
    end
    assign RUN = run;

    // ---- facing at launch: F8 (D = /E, clocked by RUN rising) --------------------------
    reg run_q = 1'b0, face_at_fire = 1'b0;
    always @(posedge clk) begin
        run_q <= run;
        if (run && !run_q) face_at_fire <= E_n;
    end
    wire BDIR = ~(BSTEP | face_at_fire);                          // E8

    // ---- bounce: G9 / H8 FF2 samples ROCK_SAMPLE on BULLET rising; FF1 toggles
    // on FF2 /Q rising and is cleared by M
    reg bullet_q = 1'b0, sample = 1'b0, sample_q = 1'b0, bounce = 1'b0;
    always @(posedge clk) begin
        bullet_q <= BULLET;
        sample_q <= sample;
        if (BULLET && !bullet_q) sample <= ROCK_SAMPLE;
        if (!M)                      bounce <= 1'b0;
        else if (!sample && sample_q) bounce <= ~bounce;
    end
    assign BOUNCE = bounce;

    // ---- V counter: G7 (low nibble), G6 (high nibble), cleared while RUN is low ----
    wire KJ       = ~(K & J);                                     // I8
    wire PRESET_A = K_n;
    wire PRESET_B = KJ ^ bounce;                                  // G8
    wire PRESET_C = J_n ^ bounce;                                 // G8
    reg  [3:0] v_lo = 4'd0, v_hi = 4'd0;
    wire V_LOW_ZERO  = v_lo[3:1] == 3'd0;                         // H7
    wire V_HIGH_ZERO = v_hi == 4'd0;                              // H6
    wire V_LOAD_n    = ~((v_hi == 4'd15) & V_LOW_ZERO);           // F5
    // trace U2: which of ENT and D takes /V-BL (the value just before the edge)
    wire V_ENT  = V_ENT_IS_VBL ? v_bl_n_q : 1'b1;
    wire V_LD_D = V_ENT_IS_VBL ? 1'b1     : v_bl_n_q;
    always @(posedge clk)
        if (!run) begin
            v_lo <= 4'd0;
            v_hi <= 4'd0;
        end else if (h_bl_rise) begin
            if (!V_LOAD_n) begin
                v_lo <= {V_LD_D, PRESET_C, PRESET_B, PRESET_A};
                v_hi <= 4'd15;
            end else if (V_ENT) begin
                v_lo <= v_lo + 4'd1;
                if (v_lo == 4'd15) v_hi <= v_hi + 4'd1;
            end
        end
    wire V_WIN_n = ~(V_HIGH_ZERO & V_LOW_ZERO);                   // F5

    // ---- H counter: D6 (low), D5 (high) 74161 on CLK, C6 74107 on D5 RCO falling ----
    reg  [7:0] h_lo = 8'd0;
    reg        c6 = 1'b0;
    // trace U9: which C6 output goes to the reload gate and which to the window
    wire C6_TO_LOAD = C6_LOAD_FROM_QN ? ~c6 : c6;
    wire C6_TO_WIN  = C6_LOAD_FROM_QN ?  c6 : ~c6;
    wire H_LOAD_n   = ~((h_lo == 8'd255) & C6_TO_LOAD);           // C5
    wire [7:0] h_next = !H_LOAD_n ? {4'd3, 2'b10, BDIR, BSTEP} : h_lo + 8'd1;
    always @(posedge clk)
        if (!run) begin
            h_lo <= 8'd0;
            c6   <= 1'b0;
        end else if (clk_rise) begin
            h_lo <= h_next;
            if (h_lo[7:4] == 4'd15 && h_next[7:4] != 4'd15) c6 <= ~c6;
        end
    wire H_ZERO_A = ~(h_lo[4] | h_lo[1] | h_lo[2] | h_lo[3]);      // E5 / E6
    wire H_ZERO_B = ~(h_lo[5] | h_lo[6] | h_lo[7] | C6_TO_WIN);
    wire H_WIN_n  = ~(H_ZERO_B & H_ZERO_A);                        // E4

    // ---- output: F4 ----------------------------------------------------------------------
    assign BULLET = ~(V_WIN_n | ~run | H_WIN_n | v_lo[0]);

endmodule


// 74121 monostable as a counter of ce_osc ticks, not retriggerable.
module wnr00002_one_shot #(
    parameter integer TICKS = 1
) (
    input  wire clk,
    input  wire ce_osc,
    input  wire fire,
    output reg  q = 1'b0
);
    localparam integer BITS = $clog2(TICKS + 1);
    reg [BITS-1:0] count = 0;
    always @(posedge clk)
        if (q) begin
            if (ce_osc) begin
                if (count == TICKS - 1) q <= 1'b0;
                count <= count + 1'b1;
            end
        end else if (fire) begin
            q     <= 1'b1;
            count <= 0;
        end
endmodule

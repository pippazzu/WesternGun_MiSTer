// 74xx parts for the pin-wired reference circuits in tests/ref/.
//
// Ports are the package pins (p1 = pin 1, ...), with the standard TI pinouts.
// Power pins are left out. Every output has the same propagation delay TPD,
// and flip-flops and counters clear and toggle asynchronously, as the parts do,
// so a reference behaves like the board wiring in an event-driven simulator.
//
// Flip-flops start in the state given by their INIT parameters; the board has
// no power-on reset, so a testbench picks a start state. Clock edges in the
// first SETTLE ns are ignored: at time 0 every net goes from unknown to its
// first value, which would otherwise count as an edge.

`timescale 1ns/1ps

`define SETTLE 10.0
`define LIVE ($realtime >= `SETTLE)

// Level-sensitive parts (latches, asynchronous loads) also evaluate once when
// the settle time ends, in case their inputs never change after time 0.
module settle_tick (output reg tick = 1'b0);
    initial #(`SETTLE) tick = 1'b1;
endmodule

// Hex inverter
module ttl_7404 #(parameter TPD = 1) (
    input  wire p1, p3, p5, p9, p11, p13,
    output wire p2, p4, p6, p8, p10, p12
);
    assign #TPD p2  = ~p1;
    assign #TPD p4  = ~p3;
    assign #TPD p6  = ~p5;
    assign #TPD p8  = ~p9;
    assign #TPD p10 = ~p11;
    assign #TPD p12 = ~p13;
endmodule

// Quad 2-input NAND
module ttl_7400 #(parameter TPD = 1) (
    input  wire p1, p2, p4, p5, p9, p10, p12, p13,
    output wire p3, p6, p8, p11
);
    assign #TPD p3  = ~(p1 & p2);
    assign #TPD p6  = ~(p4 & p5);
    assign #TPD p8  = ~(p9 & p10);
    assign #TPD p11 = ~(p12 & p13);
endmodule

// Triple 3-input NAND
module ttl_7410 #(parameter TPD = 1) (
    input  wire p1, p2, p13, p3, p4, p5, p9, p10, p11,
    output wire p12, p6, p8
);
    assign #TPD p12 = ~(p1 & p2 & p13);
    assign #TPD p6  = ~(p3 & p4 & p5);
    assign #TPD p8  = ~(p9 & p10 & p11);
endmodule

// Triple 3-input NOR
module ttl_7427 #(parameter TPD = 1) (
    input  wire p1, p2, p13, p3, p4, p5, p9, p10, p11,
    output wire p12, p6, p8
);
    assign #TPD p12 = ~(p1 | p2 | p13);
    assign #TPD p6  = ~(p3 | p4 | p5);
    assign #TPD p8  = ~(p9 | p10 | p11);
endmodule

// 8-input NAND
module ttl_7430 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p4, p5, p6, p11, p12,
    output wire p8
);
    assign #TPD p8 = ~(p1 & p2 & p3 & p4 & p5 & p6 & p11 & p12);
endmodule

// Quad 2-input XOR
module ttl_7486 #(parameter TPD = 1) (
    input  wire p1, p2, p4, p5, p9, p10, p12, p13,
    output wire p3, p6, p8, p11
);
    assign #TPD p3  = p1 ^ p2;
    assign #TPD p6  = p4 ^ p5;
    assign #TPD p8  = p9 ^ p10;
    assign #TPD p11 = p12 ^ p13;
endmodule

// Dual D flip-flop, rising edge, asynchronous /PRE and /CLR
//   FF1: /CLR 1, D 2, CLK 3, /PRE 4, Q 5, /Q 6
//   FF2: /Q 8, Q 9, /PRE 10, CLK 11, D 12, /CLR 13
module ttl_7474 #(parameter TPD = 1, INIT1 = 1'b0, INIT2 = 1'b0) (
    input  wire p1, p2, p3, p4, p10, p11, p12, p13,
    output wire p5, p6, p8, p9
);
    reg q1 = INIT1, q2 = INIT2;

    always @(posedge p3 or negedge p1 or negedge p4)
        if (!p1)        q1 <= 1'b0;
        else if (!p4)   q1 <= 1'b1;
        else if (`LIVE) q1 <= p2;

    always @(posedge p11 or negedge p13 or negedge p10)
        if (!p13)       q2 <= 1'b0;
        else if (!p10)  q2 <= 1'b1;
        else if (`LIVE) q2 <= p12;

    assign #TPD p5 = q1;
    assign #TPD p6 = ~q1;
    assign #TPD p9 = q2;
    assign #TPD p8 = ~q2;
endmodule

// Dual J-K flip-flop, falling edge, asynchronous /CLR
//   FF1: J 1, /Q 2, Q 3, K 4, CLK 12, /CLR 13
//   FF2: Q 5, /Q 6, J 8, CLK 9, /CLR 10, K 11
module ttl_74107 #(parameter TPD = 1, INIT1 = 1'b0, INIT2 = 1'b0) (
    input  wire p1, p4, p12, p13, p8, p9, p10, p11,
    output wire p2, p3, p5, p6
);
    reg q1 = INIT1, q2 = INIT2;

    always @(negedge p12 or negedge p13)
        if (!p13)       q1 <= 1'b0;
        else if (`LIVE) q1 <= jk(q1, p1, p4);

    always @(negedge p9 or negedge p10)
        if (!p10)       q2 <= 1'b0;
        else if (`LIVE) q2 <= jk(q2, p8, p11);

    function jk(input q, input j, input k);
        jk = (j & ~q) | (~k & q);
    endfunction

    assign #TPD p3 = q1;
    assign #TPD p2 = ~q1;
    assign #TPD p5 = q2;
    assign #TPD p6 = ~q2;
endmodule

// 4-bit ripple counter: QA toggles on CKA falling; QB, QC, QD form a
// divide-by-8 clocked by CKB falling. Cleared while R0(1) and R0(2) are high.
//   CKB 1, R0(1) 2, R0(2) 3, QC 8, QB 9, QD 11, QA 12, CKA 14
module ttl_7493 #(parameter TPD = 1, INIT = 4'd0) (
    input  wire p1, p2, p3, p14,
    output wire p8, p9, p11, p12
);
    reg qa = INIT[0], qb = INIT[1], qc = INIT[2], qd = INIT[3];
    wire clr = p2 & p3;

    always @(negedge p14 or posedge clr) if (clr) qa <= 1'b0; else if (`LIVE) qa <= ~qa;
    always @(negedge p1  or posedge clr) if (clr) qb <= 1'b0; else if (`LIVE) qb <= ~qb;
    always @(negedge qb  or posedge clr) if (clr) qc <= 1'b0; else if (`LIVE) qc <= ~qc;
    always @(negedge qc  or posedge clr) if (clr) qd <= 1'b0; else if (`LIVE) qd <= ~qd;

    assign #TPD p12 = qa;
    assign #TPD p9  = qb;
    assign #TPD p8  = qc;
    assign #TPD p11 = qd;
endmodule

// Quad 2-input NOR
module ttl_7402 #(parameter TPD = 1) (
    input  wire p2, p3, p5, p6, p8, p9, p11, p12,
    output wire p1, p4, p10, p13
);
    assign #TPD p1  = ~(p2 | p3);
    assign #TPD p4  = ~(p5 | p6);
    assign #TPD p10 = ~(p8 | p9);
    assign #TPD p13 = ~(p11 | p12);
endmodule

// Quad 2-input AND
module ttl_7408 #(parameter TPD = 1) (
    input  wire p1, p2, p4, p5, p9, p10, p12, p13,
    output wire p3, p6, p8, p11
);
    assign #TPD p3  = p1 & p2;
    assign #TPD p6  = p4 & p5;
    assign #TPD p8  = p9 & p10;
    assign #TPD p11 = p12 & p13;
endmodule

// Dual 4-input NAND
module ttl_7420 #(parameter TPD = 1) (
    input  wire p1, p2, p4, p5, p9, p10, p12, p13,
    output wire p6, p8
);
    assign #TPD p6 = ~(p1 & p2 & p4 & p5);
    assign #TPD p8 = ~(p9 & p10 & p12 & p13);
endmodule

// Dual 4-input NOR with strobe: Y = NOT((A + B + C + D) . G)
module ttl_7425 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p4, p5, p9, p10, p11, p12, p13,
    output wire p6, p8
);
    assign #TPD p6 = ~((p1 | p2 | p4 | p5) & p3);
    assign #TPD p8 = ~((p9 | p10 | p12 | p13) & p11);
endmodule

// BCD to decimal decoder, active-low outputs
//   outputs 0-6 on 1-7, 7-9 on 9-11; D 12, C 13, B 14, A 15
module ttl_7442 #(parameter TPD = 1) (
    input  wire p12, p13, p14, p15,
    output wire p1, p2, p3, p4, p5, p6, p7, p9, p10, p11
);
    wire [3:0] n = {p12, p13, p14, p15};
    assign #TPD {p11, p10, p9, p7, p6, p5, p4, p3, p2, p1} = ~(10'b1 << n);
endmodule

// 4-to-16 decoder, active-low outputs
//   outputs 0-10 on 1-11, 11-15 on 13-17; /G1 18, /G2 19; D 20, C 21, B 22, A 23
module ttl_74154 #(parameter TPD = 1) (
    input  wire p18, p19, p20, p21, p22, p23,
    output wire p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, p11,
                p13, p14, p15, p16, p17
);
    wire [3:0] n = {p20, p21, p22, p23};
    wire [15:0] y = (p18 | p19) ? 16'hFFFF : ~(16'b1 << n);
    assign #TPD {p17, p16, p15, p14, p13, p11, p10, p9, p8, p7, p6, p5, p4, p3, p2, p1} = y;
endmodule

// 16-to-1 multiplexer, inverted output
//   E7..E0 on 1..8, /G 9, W 10, D 11, C 13, B 14, A 15, E15..E8 on 16..23
module ttl_74150 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p4, p5, p6, p7, p8, p9, p11, p13, p14, p15,
                p16, p17, p18, p19, p20, p21, p22, p23,
    output wire p10
);
    wire [15:0] e = {p16, p17, p18, p19, p20, p21, p22, p23,
                     p1, p2, p3, p4, p5, p6, p7, p8};
    wire [3:0] n = {p11, p13, p14, p15};
    assign #TPD p10 = p9 ? 1'b1 : ~e[n];
endmodule

// 8-to-1 multiplexer
//   D3 1, D2 2, D1 3, D0 4, Y 5, W 6, /G 7, C 9, B 10, A 11, D7 12, D6 13, D5 14, D4 15
module ttl_74151 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p4, p7, p9, p10, p11, p12, p13, p14, p15,
    output wire p5, p6
);
    wire [7:0] d = {p12, p13, p14, p15, p1, p2, p3, p4};
    wire [2:0] n = {p9, p10, p11};
    wire y = p7 ? 1'b0 : d[n];
    assign #TPD p5 = y;
    assign #TPD p6 = ~y;
endmodule

// Quad 2-to-1 multiplexer
//   S 1, 1A 2, 1B 3, 1Y 4, 2A 5, 2B 6, 2Y 7, 3Y 9, 3B 10, 3A 11, 4Y 12, 4B 13, 4A 14, /G 15
module ttl_74157 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p5, p6, p10, p11, p13, p14, p15,
    output wire p4, p7, p9, p12
);
    assign #TPD p4  = ~p15 & (p1 ? p3  : p2);
    assign #TPD p7  = ~p15 & (p1 ? p6  : p5);
    assign #TPD p9  = ~p15 & (p1 ? p10 : p11);
    assign #TPD p12 = ~p15 & (p1 ? p13 : p14);
endmodule

// Quad S-R latch: Q is set while any /S is low, else cleared while /R is low
//   1: /R 1, /S1 2, /S2 3, Q 4 . 2: /R 5, /S 6, Q 7
//   3: Q 9, /R 10, /S1 11, /S2 12 . 4: Q 13, /R 14, /S 15
module ttl_74279 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p5, p6, p10, p11, p12, p14, p15,
    output wire p4, p7, p9, p13
);
    reg q1 = 1'b0, q2 = 1'b0, q3 = 1'b0, q4 = 1'b0;
    wire settled;
    settle_tick st (.tick(settled));
    always @(p1, p2, p3, settled)    if (!p2 || !p3)   q1 = 1'b1; else if (!p1)  q1 = 1'b0;
    always @(p5, p6, settled)        if (!p6)          q2 = 1'b1; else if (!p5)  q2 = 1'b0;
    always @(p10, p11, p12, settled) if (!p11 || !p12) q3 = 1'b1; else if (!p10) q3 = 1'b0;
    always @(p14, p15, settled)      if (!p15)         q4 = 1'b1; else if (!p14) q4 = 1'b0;
    assign #TPD p4 = q1;
    assign #TPD p7 = q2;
    assign #TPD p9 = q3;
    assign #TPD p13 = q4;
endmodule

// Decade counter: QA toggles on CKA falling; QB-QD divide by 5 on CKB falling.
// R0(1).R0(2) clears, R9(1).R9(2) sets 9.
//   CKB 1, R0 2, 3, R9 6, 7, QC 8, QB 9, QD 11, QA 12, CKA 14
module ttl_7490 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p6, p7, p14,
    output wire p8, p9, p11, p12
);
    reg qa = 1'b0;
    reg [2:0] q5 = 3'd0;   // QD QC QB
    wire r0 = p2 & p3, r9 = p6 & p7;

    always @(negedge p14 or posedge r0 or posedge r9)
        if (r9)      qa <= 1'b1;
        else if (r0) qa <= 1'b0;
        else if (`LIVE) qa <= ~qa;

    always @(negedge p1 or posedge r0 or posedge r9)
        if (r9)      q5 <= 3'b100;
        else if (r0) q5 <= 3'b000;
        else if (`LIVE) q5 <= q5 == 3'd4 ? 3'd0 : q5 + 3'd1;

    assign #TPD p12 = qa;
    assign #TPD p9  = q5[0];
    assign #TPD p8  = q5[1];
    assign #TPD p11 = q5[2];
endmodule

// Synchronous up/down BCD counter, asynchronous /LOAD and CLR
//   B 1, QB 2, QA 3, DOWN 4, UP 5, QC 6, QD 7, D 9, C 10, /LOAD 11,
//   /CO 12, /BO 13, CLR 14, A 15
module ttl_74192 #(parameter TPD = 1, INIT = 4'd0) (
    input  wire p1, p4, p5, p9, p10, p11, p14, p15,
    output wire p2, p3, p6, p7, p12, p13
);
    reg [3:0] q = INIT;

    // CLR and /LOAD act at once and hold the count while active
    wire settled;
    settle_tick st (.tick(settled));
    always @(p14 or p11 or p9 or p10 or p1 or p15 or settled)
        if (p14)       q = 4'd0;
        else if (!p11) q = {p9, p10, p1, p15};

    always @(posedge p4) if (`LIVE && !p14 && p11 && p5) q <= q == 4'd0 ? 4'd9 : q - 4'd1;
    always @(posedge p5) if (`LIVE && !p14 && p11 && p4) q <= q == 4'd9 ? 4'd0 : q + 4'd1;

    assign #TPD {p7, p6, p2, p3} = q;
    assign #TPD p13 = ~(q == 4'd0 && !p4);
    assign #TPD p12 = ~(q == 4'd9 && !p5);
endmodule

// BCD to seven-segment decoder, active-high outputs
//   B 1, C 2, /LT 3, /BI./RBO 4 (only its output side is modelled), /RBI 5,
//   D 6, A 7, e 9, d 10, c 11, b 12, a 13, g 14, f 15
module ttl_7448 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p5, p6, p7,
    output wire p4, p9, p10, p11, p12, p13, p14, p15
);
    wire [3:0] n = {p6, p2, p1, p7};
    reg [6:0] s;   // g f e d c b a
    always @* case (n)
        4'd0:  s = 7'b0111111;  4'd1:  s = 7'b0000110;
        4'd2:  s = 7'b1011011;  4'd3:  s = 7'b1001111;
        4'd4:  s = 7'b1100110;  4'd5:  s = 7'b1101101;
        4'd6:  s = 7'b1111100;  4'd7:  s = 7'b0000111;
        4'd8:  s = 7'b1111111;  4'd9:  s = 7'b1100111;
        4'd10: s = 7'b1011000;  4'd11: s = 7'b1001100;
        4'd12: s = 7'b1100010;  4'd13: s = 7'b1101001;
        4'd14: s = 7'b1111000;  default: s = 7'b0000000;
    endcase
    wire rb_blank = p3 & ~p5 & (n == 4'd0);
    wire [6:0] y = ~p3 ? 7'b1111111 : rb_blank ? 7'b0000000 : s;
    assign #TPD {p14, p15, p9, p10, p11, p12, p13} = y;
    assign #TPD p4 = ~rb_blank;
endmodule

// 32 x 8 bipolar PROM (82S123 pinout), contents from a hex file
//   O1-O7 1-7 (sheet B0-B6), O8 9 (B7), A0-A4 10-14, /CE 15
module prom_82s123 #(parameter TPD = 1, FILE = "") (
    input  wire p10, p11, p12, p13, p14, p15,
    output wire p1, p2, p3, p4, p5, p6, p7, p9
);
    reg [7:0] mem [0:31];
    initial $readmemh(FILE, mem);
    wire [7:0] d = p15 ? 8'h00 : mem[{p14, p13, p12, p11, p10}];
    assign #TPD {p9, p7, p6, p5, p4, p3, p2, p1} = d;
endmodule

// ---- behavioural stand-ins for the analogue parts --------------------------
// Not pin-level circuits: their RC times are given in ticks of the crystal
// time base TB, the clock the modules' ce_osc counts.

// 74121 monostable: fires on B rising while A1.A2 is low, or on A1.A2 falling
// while B is high; not retriggerable; Q lasts TICKS rising edges of TB.
//   /Q 1, A1 3, A2 4, B 5, Q 6
module ttl_74121 #(parameter TPD = 1, TICKS = 1) (
    input  wire p3, p4, p5, TB,
    output wire p1, p6
);
    reg q = 1'b0;
    integer n = 0;
    wire a = p3 & p4;
    always @(posedge p5) if (`LIVE && !a && !q) begin q <= 1'b1; n = 0; end
    always @(negedge a)  if (`LIVE && p5 && !q) begin q <= 1'b1; n = 0; end
    always @(posedge TB) if (q) begin
        n = n + 1;
        if (n == TICKS) q <= 1'b0;
    end
    assign #TPD p6 = q;
    assign #TPD p1 = ~q;
endmodule

// 555 astable: output low while RESET (pin 4) is low; after RESET rises, high
// for FIRST ticks, then low for LOW and high for HIGH ticks in turn.
module timer_555 #(parameter TPD = 1, FIRST = 1, HIGH = 1, LOW = 1) (
    input  wire p4, TB,
    output wire p3
);
    reg out = 1'b0, low_phase = 1'b0, first = 1'b1;
    integer n = 0;
    always @(p4) begin out <= p4; n = 0; low_phase = 1'b0; first = 1'b1; end
    always @(posedge TB) if (p4) begin
        n = n + 1;
        if (n == (low_phase ? LOW : first ? FIRST : HIGH)) begin
            n = 0;
            first = 1'b0;
            low_phase = ~low_phase;
            out <= ~low_phase;
        end
    end
    assign #TPD p3 = out;
endmodule

// Quad 2-input OR
module ttl_7432 #(parameter TPD = 1) (
    input  wire p1, p2, p4, p5, p9, p10, p12, p13,
    output wire p3, p6, p8, p11
);
    assign #TPD p3  = p1 | p2;
    assign #TPD p6  = p4 | p5;
    assign #TPD p8  = p9 | p10;
    assign #TPD p11 = p12 | p13;
endmodule

// Synchronous 4-bit binary counter, asynchronous clear, synchronous load
//   /CLR 1, CLK 2, A 3, B 4, C 5, D 6, ENP 7, /LD 9, ENT 10,
//   QD 11, QC 12, QB 13, QA 14, RCO 15
module ttl_74161 #(parameter TPD = 1) (
    input  wire p1, p2, p3, p4, p5, p6, p7, p9, p10,
    output wire p11, p12, p13, p14, p15
);
    reg [3:0] q = 4'd0;
    always @(posedge p2 or negedge p1)
        if (!p1)            q <= 4'd0;
        else if (!`LIVE)    q <= q;
        else if (!p9)       q <= {p6, p5, p4, p3};
        else if (p7 && p10) q <= q + 4'd1;
    assign #TPD {p11, p12, p13, p14} = q;
    assign #TPD p15 = (q == 4'd15) & p10;
endmodule

// A diode from a matrix column (anode) to a row (cathode): pulls the column
// low while the row is low. The column net is a tri1, standing for its pull-up.
module diode (
    inout  wire anode,
    input  wire cathode
);
    assign anode = cathode ? 1'bz : 1'b0;
endmodule

// RC delay on a gate output (a series resistor and a capacitor to ground): the
// output takes the input's level once the input has held it for TICKS rising
// edges of TB. Stands for the threshold crossing; the real time depends on the
// TTL output stage (bullet trace U8).
module rc_delay #(parameter TPD = 1, TICKS = 1) (
    input  wire in, TB,
    output wire out
);
    reg o = 1'b1;
    integer n = 0;
    always @(in) n = 0;
    always @(posedge TB)
        if (in !== o) begin
            n = n + 1;
            if (n >= TICKS) begin o <= in; n = 0; end
        end else n = 0;
    assign #TPD out = o;
endmodule

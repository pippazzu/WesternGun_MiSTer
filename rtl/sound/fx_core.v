// One core of the sound board's fixed-point engine: the machine of model/sound/fixed/isa.py,
// bit for bit isa.Core.run, running a program scheduled by model/sound/fixed/sched.py.
//
// The program (code, coefficients, tables, the register file at power-on) is in memories
// initialised from model/sound/fixed/gen.py's files. Each start runs it once from its first
// instruction to `end` (one sample of the board).
//
// Issue: in order, one instruction a cycle at most, no interlocks. Each instruction word
// carries its distance to the next issue; the schedule keeps every dependency with the
// latencies below, so the core never checks one. Cycle t is an instruction's issue.
//
//   t     the register file's read addresses (ports A, B; a moded mul reads b | MODE)
//   t+1   operands (block RAM, or a write of cycle t or t+1 forwarded) -> OA, OB; the
//         instruction's decoded controls, an input port's value
//   t+2   ALU, flags, MODE, output ports; the mul's operands prepared; a table's input
//         less x0 - base 2^F (and - (base + 1) 2^F), compared with its ends; the nibble of
//         a special function's leading one
//   t+3   ALU result written (shl: saturated; written at t+4). mul: into the multiplier. Tables: the entries' addresses
//         (bit fields of those differences). Special functions: the mantissa (a shift by
//         nibbles, then by bits), the table address
//   t+4   tables: the entries, their difference. Special functions: the entry and its slope
//         into the multiplier
//   t+5   tables: into the multiplier
//   ...   the multiplier (c: its operands in the DSP blocks' input registers): c+1 the
//         products, c+2 the rounded sum (with v0 << s), c+3 the shift >> s, saturated
//   t+7   mul written; t+9 tab / tabs written; t+8, t+9 the special function's scaling,
//         t+10 written
//   mac   groups of L terms, one a cycle: group g's coefficients read at t + g, its source
//         registers at t + 1 + g; each lane multiplies, rounds and shifts its term, the
//         lanes are added (one tree level a cycle), the groups accumulated from R[init]
//         and the sum saturated: written at t + G + 8 + log2 L (+ 1 with more than one
//         lane: the shift takes two cycles, by eights and then by the rest).
//
// A write at cycle w is seen by reads whose operands latch at w or later (read address at
// w - 1): sched.py's latencies are these minus one. Register 0 is never written (reads 0).
// Each read port compares its address with the write of the next cycle a cycle early (the
// units know their destinations a stage before they write), so the forwarding is a mux.
// OPS lists the opcodes the program uses; the others' logic is left out.
`timescale 1ns/1ps
`default_nettype none
`include "fx_gen.vh"

(* altera_attribute = "-name AUTO_SHIFT_REGISTER_RECOGNITION OFF" *)
module fx_core #(
    parameter         CODE_FILE = "",
    parameter         COEF_FILE = "",
    parameter         TAB_FILE  = "",
    parameter         SFU_FILE  = "",
    parameter         RF_FILE   = "",
    parameter integer L         = 1,         // mac lanes (a power of two)
    parameter integer CODE_AW   = 9,
    parameter integer COEF_AW   = 9,
    parameter integer TAB_AW    = 12,
    parameter integer HAS_TAB   = 1,
    parameter integer HAS_SFU   = 1,
    parameter integer NTAB      = 1,
    parameter [168*NTAB-1:0] TABS = 0,       // per table {n-2, base, F, xhi, x0}
    parameter [5:0]   SFU_MAP   = 6'b111111, // bank of exp2, log2, rcp (2 bits each)
    parameter integer NMB       = 0,         // MODE bits a moded mac's groups are laid out by
    parameter [31:0]  OPS       = 32'hffffffff, // the opcodes the program uses (the others' logic is left out)
    parameter integer NF        = 16,        // flags the program uses (a power of two, 2 to 16)
    parameter integer NIN       = 1,
    parameter integer NOUT      = 1
) (
    input  wire              clk,
    input  wire              start,          // run the program once (when not busy)
    output reg               done = 1'b0,    // a pulse: the outputs are final
    output wire              busy,
    input  wire              late_ok,        // `wait` passes
    input  wire [NIN*52-1:0] in_bus,         // input ports, held while busy
    output reg  [NOUT*52-1:0] out_bus = 0
);
    localparam integer W = 52;
    localparam integer LEV = (L <= 1) ? 0 : $clog2(L);
    localparam integer CB = `FX_COEF_BITS;
    localparam integer SW = `FX_SFU_W, SD = `FX_SFU_D;
    localparam signed [W-1:0] MAXV = {1'b0, {(W-1){1'b1}}};
    localparam signed [W-1:0] MINV = {1'b1, {(W-1){1'b0}}};

    // x, of which bits [N-1:W-1] are its sign if it fits in W bits, saturated to W bits
    function automatic signed [W-1:0] sat_top(input [W:0] x);   // W+1 bits
        sat_top = (x[W] == x[W-1]) ? x[W-1:0] : (x[W] ? MINV : MAXV);
    endfunction

    // the view of a register as a 36-bit operand: itself, or >> 16 (always fits)
    function automatic signed [35:0] view36(input signed [W-1:0] x, input v);
        if (v)
            view36 = x[W-1:16];
        else
            view36 = (&x[W-1:35] || !(|x[W-1:35])) ? x[35:0] : (x[W-1] ? 36'sh800000000 : 36'sh7ffffffff);
    endfunction

    // ---- program memories ----------------------------------------------------------------------
    reg [`FX_IW-1:0] code [0:(1<<CODE_AW)-1];
    reg [L*CB-1:0]   coef [0:(1<<COEF_AW)-1];
    initial begin
        $readmemh(CODE_FILE, code);
        $readmemh(COEF_FILE, coef);
    end

    // ---- sequencer ------------------------------------------------------------------------------
    reg running = 1'b0, waiting = 1'b0;
    reg [CODE_AW-1:0] fa = 0;                  // address of the word in iw
    reg [6:0] cnt = 0;                         // cycles before iw issues
    reg cnt0 = 1'b1;                           // cnt == 0
    reg [`FX_IW-1:0] iw = 0;
    localparam integer FB = (NF <= 2) ? 1 : $clog2(NF);
    reg [NF-1:0] F = 0;                        // flags
    reg [3:0]  MODE = 4'd0;
    reg end_d = 1'b0;

    wire [4:0]  i_op    = iw[`FX_OP_P +: `FX_OP_W];
    wire [7:0]  i_d     = iw[`FX_D_P +: `FX_D_W];
    wire [7:0]  i_a     = iw[`FX_A_P +: `FX_A_W];
    wire [7:0]  i_b     = iw[`FX_B_P +: `FX_B_W];
    wire [3:0]  i_f     = iw[`FX_F_P +: `FX_F_W];
    wire [5:0]  i_k     = iw[`FX_K_P +: `FX_K_W];
    wire [5:0]  i_k2    = iw[`FX_K2_P +: `FX_K2_W];
    wire [5:0]  i_s     = iw[`FX_S_P +: `FX_S_W];
    wire        i_va    = iw[`FX_VA_P +: `FX_VA_W];
    wire        i_moded = iw[`FX_MODED_P +: `FX_MODED_W];
    wire [11:0] i_base  = iw[`FX_BASE_P +: `FX_BASE_W];
    wire [4:0]  i_g     = iw[`FX_G_P +: `FX_G_W];
    wire [6:0]  i_next  = iw[`FX_NEXT_P +: `FX_NEXT_W];

    wire issue = running && cnt0 && !(waiting && !late_ok);
    wire f_br  = F[i_f[FB-1:0]];
    wire take  = i_op == `FX_OP_JMP || (i_op == `FX_OP_BT && f_br) || (i_op == `FX_OP_BF && !f_br);
    wire go    = start && !running && !end_d && !done;
    wire [CODE_AW-1:0] fa_next = go ? {CODE_AW{1'b0}} :
                                 issue ? (take ? i_base[CODE_AW-1:0] : fa + 1'b1) : fa;
    assign busy = running || end_d || done;

    always @(posedge clk) begin
        iw <= code[fa_next];
        fa <= fa_next;
        end_d <= issue && i_op == `FX_OP_END;
        done <= end_d;
        if (go) begin
            running <= 1'b1; cnt <= 0; cnt0 <= 1'b1; waiting <= 1'b0;
        end else if (issue) begin
            cnt <= i_next - 1'b1; cnt0 <= i_next == 7'd1;
            if (i_op == `FX_OP_WAIT) waiting <= 1'b1;
            if (i_op == `FX_OP_END) running <= 1'b0;
        end else if (!cnt0) begin
            cnt <= cnt - 1'b1; cnt0 <= cnt == 7'd1;
        end
        if (waiting && late_ok) waiting <= 1'b0;
    end

    // ---- the write port: registered, from the units' next-cycle destinations --------------------
    // nw_*: the write each unit makes next cycle (its destination is known a stage early)
    wire       nw_alu, nw_shl, nw_mul, nw_sfu, nw_mac;
    wire [7:0] nd_alu, nd_shl, nd_mul, nd_sfu, nd_mac;
    wire       nwe = nw_alu || nw_shl || nw_mul || nw_sfu || nw_mac;
    wire [7:0] nwa = ({8{nw_alu}} & nd_alu) | ({8{nw_shl}} & nd_shl) | ({8{nw_mul}} & nd_mul) |
                     ({8{nw_sfu}} & nd_sfu) | ({8{nw_mac}} & nd_mac);
    reg        wr_en = 1'b0;
    reg  [7:0] wr_a = 8'd0;
    reg  [4:0] wr_sel = 5'd0;                  // alu, mul, sfu, mac, shl
    wire signed [W-1:0] r_alu, r_shl, r_mul, r_sfu, r_mac;
    wire signed [W-1:0] wr_d = ({W{wr_sel[0]}} & r_alu) | ({W{wr_sel[1]}} & r_mul) |
                               ({W{wr_sel[2]}} & r_sfu) | ({W{wr_sel[3]}} & r_mac) |
                               ({W{wr_sel[4]}} & r_shl);
    always @(posedge clk) begin
        wr_en <= nwe;
        wr_a <= nwa;
        wr_sel <= {nw_shl, nw_mac, nw_sfu, nw_mul, nw_alu};
    end
`ifdef FX_TRACE
    always @(posedge clk)
        if (wr_en) $display("W %m %0d %0d %h", $time, wr_a, wr_d);
`endif
`ifdef FX_CHECK_WRITES
    // simulation: two writes in one cycle would be a scheduling error
    always @(posedge clk)
        if ((nw_alu + nw_shl + nw_mul + nw_sfu + nw_mac) > 1)
            $display("fx_core %m: two writes at %t", $time);
`endif

    // ---- register file read ports A, B ----------------------------------------------------------
    wire is_mac = issue && i_op == `FX_OP_MAC;
    wire [7:0] ra_a = i_a;
    wire [7:0] ra_b = i_b | ((i_moded && i_op == `FX_OP_MUL) ? {4'd0, MODE} : 8'd0);
    wire signed [W-1:0] qa, qb;
    fx_rf_port #(.FILE(RF_FILE)) port_a (.clk(clk), .ra(ra_a), .we(wr_en), .wa(wr_a), .wd(wr_d),
                                         .nwe(nwe), .nwa(nwa), .q(qa));
    fx_rf_port #(.FILE(RF_FILE)) port_b (.clk(clk), .ra(ra_b), .we(wr_en), .wa(wr_a), .wd(wr_d),
                                         .nwe(nwe), .nwa(nwa), .q(qb));

    // ---- stage 1: operands, decoded controls ----------------------------------------------------
    reg v1 = 1'b0;
    reg [4:0] op1;
    reg [7:0] d1, a1, b1;
    reg [3:0] f1;
    reg [5:0] k1, k21, s1;
    reg va1;
    always @(posedge clk) begin
        v1 <= issue && i_op != `FX_OP_MAC;
        op1 <= i_op; d1 <= i_d; a1 <= i_a; b1 <= i_b; f1 <= i_f;
        k1 <= i_k; k21 <= i_k2; s1 <= i_s; va1 <= i_va;
    end

    function automatic [3:0] i_k1(input [5:0] k);
        i_k1 = k[3:0];
    endfunction

    // the ALU's result kinds, one-hot
    localparam integer A_ADD = 0, A_SUB = 1, A_MIN = 2, A_MAX = 3, A_ABS = 4, A_SHL = 5,
                       A_SHR = 6, A_SEL = 7, A_GET = 8, A_N = 9;
    function automatic [A_N-1:0] alu_kind(input [4:0] op);
        begin
            alu_kind = 0;
            case (op)
                `FX_OP_ADD: alu_kind[A_ADD] = OPS[`FX_OP_ADD];
                `FX_OP_SUB: alu_kind[A_SUB] = OPS[`FX_OP_SUB];
                `FX_OP_MIN: alu_kind[A_MIN] = OPS[`FX_OP_MIN];
                `FX_OP_MAX: alu_kind[A_MAX] = OPS[`FX_OP_MAX];
                `FX_OP_ABS: alu_kind[A_ABS] = OPS[`FX_OP_ABS];
                `FX_OP_SHL: ;                        // its own stage (below)
                `FX_OP_SHR: alu_kind[A_SHR] = OPS[`FX_OP_SHR];
                `FX_OP_SEL: alu_kind[A_SEL] = OPS[`FX_OP_SEL];
                `FX_OP_GET: alu_kind[A_GET] = OPS[`FX_OP_GET];
                default: ;
            endcase
        end
    endfunction

    // ---- stage 2: ALU and the units' first stages ----------------------------------------------
    reg v2 = 1'b0;
    reg [4:0] op2;
    reg [7:0] d2;
    reg [5:0] k2, k22, s2;
    reg va2, fl2, fa2, fb2;
    reg [A_N-1:0] ak2 = 0;
    reg [W-1:0] shl_m2 = 0, ob_m2 = 0;         // the bits that must equal the sign (shl a, mul b)
    reg [15:0] fw2 = 0;                        // the flag an lt, le, fand, for, fnot writes (one-hot)
    reg [4:0]  fk2 = 0;                        // which of them
    reg alu_w2 = 1'b0;                         // writes a register (d != 0)
    reg signed [W-1:0] OA, OB, getv2;
    integer pi;
    always @(posedge clk) begin
        v2 <= v1; op2 <= op1; d2 <= d1; k2 <= k1; k22 <= k21; s2 <= s1; va2 <= va1;
        OA <= qa; OB <= qb;
        fl2 <= F[f1[FB-1:0]]; fa2 <= F[a1[FB-1:0]]; fb2 <= F[b1[FB-1:0]];
        ak2 <= v1 ? alu_kind(op1) : {A_N{1'b0}};
        alu_w2 <= v1 && |alu_kind(op1) && d1 != 8'd0;
        fk2 <= {op1 == `FX_OP_FNOT && OPS[`FX_OP_FNOT], op1 == `FX_OP_FOR && OPS[`FX_OP_FOR],
                op1 == `FX_OP_FAND && OPS[`FX_OP_FAND], op1 == `FX_OP_LE && OPS[`FX_OP_LE],
                op1 == `FX_OP_LT && OPS[`FX_OP_LT]};
        shl_m2 <= ~({W{1'b1}} >> (i_k1(k1) + 1)) & ~({W{1'b1}} << (W - 1));
        ob_m2 <= ({W{1'b1}} << (26 + i_k1(k21))) & ~({W{1'b1}} << (W - 1));
        fw2 <= 16'd0;
        if (v1 && (op1 == `FX_OP_LT || op1 == `FX_OP_LE || op1 == `FX_OP_FAND || op1 == `FX_OP_FOR ||
                   op1 == `FX_OP_FNOT))
            fw2[d1[3:0]] <= 1'b1;
        getv2 <= 0;
        for (pi = 0; pi < NIN; pi = pi + 1)
            if (k1 == pi) getv2 <= in_bus[pi*W +: W];
    end

    // ALU
    wire signed [W:0] sum_ab = {OA[W-1], OA} + {OB[W-1], OB};
    wire signed [W:0] dif_ab = {OA[W-1], OA} - {OB[W-1], OB};
    wire signed [W:0] dif_ba = {OB[W-1], OB} - {OA[W-1], OA};
    wire signed [W:0] neg_a  = {(W+1){1'b0}} - {OA[W-1], OA};
    wire a_lt = dif_ab[W];                     // a < b
    wire b_lt = dif_ba[W];                     // b < a
    // a << k fits in W bits iff a's top k + 1 bits are equal
    wire signed [W-1:0] shl_a = OA <<< k2[3:0];
    wire shl_fits = !(|(shl_m2 & (OA ^ {W{OA[W-1]}})));
    wire signed [W-1:0] alu_r =
        ({W{ak2[A_ADD]}} & sat_top(sum_ab)) |
        ({W{ak2[A_SUB]}} & sat_top(dif_ab)) |
        ({W{ak2[A_MIN]}} & (a_lt ? OA : OB)) |
        ({W{ak2[A_MAX]}} & (a_lt ? OB : OA)) |
        ({W{ak2[A_ABS]}} & (OA[W-1] ? sat_top(neg_a) : OA)) |
        ({W{ak2[A_SHR]}} & (OA >>> k2[3:0])) |
        ({W{ak2[A_SEL]}} & (fl2 ? OA : OB)) |
        ({W{ak2[A_GET]}} & getv2);
    reg signed [W-1:0] alu_r3 = 0;
    always @(posedge clk) begin
        alu_r3 <= alu_r;
        for (pi = 0; pi < NF; pi = pi + 1)
            if (fw2[pi])
                F[pi] <= (fk2[0] && a_lt) || (fk2[1] && !b_lt) || (fk2[2] && fa2 && fb2) ||
                         (fk2[3] && (fa2 || fb2)) || (fk2[4] && !fa2);
        if (v2 && op2 == `FX_OP_MODE && OPS[`FX_OP_MODE]) MODE <= OA[3:0];
        if (v2 && op2 == `FX_OP_PUT)
            for (pi = 0; pi < NOUT; pi = pi + 1)
                if (k2 == pi) out_bus[pi*W +: W] <= OA;
    end
    assign nw_alu = alu_w2;
    assign nd_alu = d2;
    assign r_alu = alu_r3;

    // shl: the shift and its fit at t+2, saturated at t+3, written at t+4
    reg sh_v3 = 1'b0, sh_ok3, sh_neg3;
    reg [7:0] sh_d3;
    reg signed [W-1:0] sh_a3, sh_r4 = 0;
    always @(posedge clk) begin
        sh_v3 <= v2 && op2 == `FX_OP_SHL && OPS[`FX_OP_SHL] && d2 != 8'd0;
        sh_d3 <= d2; sh_a3 <= shl_a; sh_ok3 <= shl_fits; sh_neg3 <= OA[W-1];
        sh_r4 <= sh_ok3 ? sh_a3 : (sh_neg3 ? MINV : MAXV);
    end
    assign nw_shl = sh_v3;
    assign nd_shl = sh_d3;
    assign r_shl = sh_r4;

    // ---- mul: the operands (t+2), into the multiplier at t+3 ------------------------------------
    // sat27(OB >> sb): fits iff OB's bits from 26 + sb up are all its sign
    wire signed [W-1:0] ob_sh = OB >>> k22[3:0];
    wire ob_fits = !(|(ob_m2 & (OB ^ {W{OB[W-1]}})));   // OB's bits from 26 + k2 up are equal
    reg mv3 = 1'b0;
    reg [7:0] md3m;
    reg [5:0] ms3m;
    reg signed [35:0] ma3;
    reg signed [26:0] mb3;
    always @(posedge clk) begin
        mv3 <= v2 && op2 == `FX_OP_MUL && OPS[`FX_OP_MUL];
        md3m <= d2; ms3m <= s2;
        ma3 <= view36(OA, va2);
        mb3 <= ob_fits ? ob_sh[26:0] : (OB[W-1] ? 27'sh4000000 : 27'sh3ffffff);
    end

    // ---- tables: input less x0 and its ends (t+2), addresses (t+3), entries (t+4) ----------------
    localparam integer TA = (TAB_AW < 1) ? 1 : TAB_AW;
    reg signed [35:0] tab_rom [0:(1<<TA)-1];
    initial if (HAS_TAB) $readmemh(TAB_FILE, tab_rom);

    function automatic [167:0] tdesc(input [5:0] k);
        integer j;
        begin
            tdesc = TABS[167:0];
            for (j = 0; j < NTAB; j = j + 1)
                if (k == j) tdesc = TABS[168*j +: 168];
        end
    endfunction
    // x0 less base 2^F and (base + 1) 2^F: (x - those) >> F are the entries' addresses
    function automatic [127:0] tdesc_ab(input [5:0] k);
        integer j;
        reg [167:0] t;
        begin
            tdesc_ab = 0;
            for (j = 0; j < NTAB; j = j + 1)
                if (k == j) begin
                    t = TABS[168*j +: 168];
                    tdesc_ab[63:0]   = t[63:0] - ({48'd0, t[151:136]} << t[132:128]);
                    tdesc_ab[127:64] = t[63:0] - (({48'd0, t[151:136]} + 64'd1) << t[132:128]);
                end
        end
    endfunction
    reg [167:0] td2;                           // the table's descriptor at t+2
    reg [127:0] tab2;
    always @(posedge clk) begin
        td2 <= tdesc(k1);
        tab2 <= tdesc_ab(k1);
    end
    wire signed [63:0] t_x0  = td2[63:0];
    wire signed [63:0] t_xhi = td2[127:64];
    wire signed [63:0] OA64  = {{12{OA[W-1]}}, OA};

    reg tv3 = 1'b0, tslope3, tneg3, thi3;
    reg [7:0] td3;
    reg [47:0] tra3, trb3;
    reg [4:0] tF3;
    reg [5:0] tk3;
    always @(posedge clk) begin
        tv3 <= v2 && ((op2 == `FX_OP_TAB && OPS[`FX_OP_TAB]) || (op2 == `FX_OP_TABS && OPS[`FX_OP_TABS]));
        tk3 <= k2;
        tslope3 <= op2 == `FX_OP_TABS;
        td3 <= d2;
        tra3 <= OA64[47:0] - tab2[47:0];
        trb3 <= OA64[47:0] - tab2[111:64];
        tneg3 <= OA64 < t_x0;
        thi3 <= OA64 >= t_xhi;
        tF3 <= td2[132:128];
    end
    // each table's entries' addresses and fraction (its F and base are constants), then the one
    reg [15:0] t_adr0, t_adr1;
    reg [25:0] t_f;
    integer tj;
    always @* begin
        t_adr0 = 0; t_adr1 = 0; t_f = 0;
        for (tj = 0; tj < NTAB; tj = tj + 1)
            if (tk3 == tj) begin : one
                reg [4:0] tf_;
                reg [15:0] tb_, tn_;
                tf_ = TABS[168*tj + 128 +: 5];
                tb_ = TABS[168*tj + 136 +: 16];
                tn_ = TABS[168*tj + 152 +: 16];
                t_adr0 = tneg3 ? tb_ : thi3 ? tb_ + tn_ : tra3 >> tf_;
                t_adr1 = tneg3 ? tb_ + 16'd1 : thi3 ? tb_ + tn_ + 16'd1 : trb3 >> tf_;
                t_f = tneg3 ? 26'd0 : thi3 ? (26'd1 << tf_) : {1'b0, tra3[24:0] & ((25'd1 << tf_) - 1'b1)};
            end
    end

    reg tv4 = 1'b0, tslope4;
    reg [7:0] td4;
    reg [25:0] tf4;
    reg [4:0] tF4;
    reg signed [35:0] tq0, tq1;
    always @(posedge clk) begin
        tv4 <= tv3; tslope4 <= tslope3; td4 <= td3; tf4 <= t_f; tF4 <= tF3;
        tq0 <= tab_rom[t_adr0[TA-1:0]];
        tq1 <= tab_rom[t_adr1[TA-1:0]];
    end
    reg tv5 = 1'b0, tslope5;
    reg [7:0] td5;
    reg [25:0] tf5;
    reg [4:0] tF5;
    reg signed [35:0] tdif5, tv05;
    always @(posedge clk) begin
        tv5 <= tv4; tslope5 <= tslope4; td5 <= td4; tf5 <= tf4; tF5 <= tF4;
        tdif5 <= tq1 - tq0; tv05 <= tq0;
    end

    // ---- special functions: leading one (t+2), mantissa and address (t+3), entry (t+4) -----------
    // a table entry: {slope to the next entry (SD bits, signed), value (SW bits)}
    reg [SW+SD-1:0] sfu_rom [0:2047];
    initial if (HAS_SFU) $readmemh(SFU_FILE, sfu_rom);

    wire f_exp2 = op2 == `FX_OP_EXP2 && OPS[`FX_OP_EXP2];
    wire f_log2 = op2 == `FX_OP_LOG2 && OPS[`FX_OP_LOG2];
    wire f_rcp  = op2 == `FX_OP_RCP && OPS[`FX_OP_RCP];
    // the nibble of x's leading one (0 if none), and the leading one's place in that
    // nibble: each nibble's own place, picked by the nibble (found here rather than from
    // the coarse shift's output a stage later, which put the two shifts in series)
    reg [3:0] s_hi;
    reg [1:0] s_lo;
    integer sg;
    always @* begin
        s_hi = 0;
        s_lo = 0;
        for (sg = 0; sg < 13; sg = sg + 1)
            if (|OA[4*sg +: 4]) begin
                s_hi = sg;
                s_lo = OA[4*sg + 3] ? 2'd3 : OA[4*sg + 2] ? 2'd2 : OA[4*sg + 1] ? 2'd1 : 2'd0;
            end
    end
    reg sv3 = 1'b0, snp3;
    reg [1:0] sfn3;                            // 0 exp2, 1 log2, 2 rcp
    reg [7:0] sd3;
    reg [5:0] sfi3, sfo3;
    reg [3:0] szh3;                            // the mantissa's shift, in nibbles
    reg [1:0] szl3;                            // ... and the bits after them
    reg signed [W-1:0] sx3;
    always @(posedge clk) begin
        sv3 <= v2 && (f_exp2 || f_log2 || f_rcp);
        sfn3 <= f_exp2 ? 2'd0 : f_log2 ? 2'd1 : 2'd2;
        sd3 <= d2;
        sx3 <= OA;
        snp3 <= OA[W-1] || OA == 0;
        szh3 <= f_exp2 ? k2[5:2] : s_hi;
        szl3 <= f_exp2 ? k2[1:0] : s_lo;
        sfi3 <= k2; sfo3 <= k22;
    end
    // the mantissa: {x, 40 zeros} >> z, z = 4 zh + zl (exp2: z = fi; log2, rcp: z = the
    // leading one's position e), one shift whose amount is ready at the clock edge
    wire [91:0] s_al = {sx3, 40'd0} >> {szh3, szl3};
    wire [9:0]  s_i = s_al[39:30];
    wire [1:0]  s_bank = SFU_MAP[2*sfn3 +: 2];
    // exp2: n = x >> fi, clamped to +-127 a stage later
    wire signed [W-1:0] s_n = sx3 >>> sfi3;
    reg sv4 = 1'b0, snp4;
    reg [1:0] sfn4;
    reg [7:0] sd4;
    reg [5:0] se4, sfi4, sfo4;
    reg [25:0] sf4;
    reg signed [W-1:0] sn4;
    reg [SW+SD-1:0] sq4;
    always @(posedge clk) begin
        sv4 <= sv3; sfn4 <= sfn3; sd4 <= sd3; snp4 <= snp3; sfi4 <= sfi3; sfo4 <= sfo3;
        se4 <= {szh3, szl3};
        sf4 <= s_al[29:4];
        sn4 <= s_n;
        sq4 <= sfu_rom[{s_bank[0], s_i}];
    end
    wire signed [SD-1:0] s_d4 = sq4[SW +: SD];
    wire [SW-1:0]        s_v4 = sq4[SW-1:0];

    // ---- the multiplier (mul at t+3, special functions at t+4, tables at t+5) ---------------------
    // c: the operands (A 36, B 27) into the DSP blocks' input registers, C and s alongside;
    // c+1: the products, and C 2^s + 2^(s-1); c+2: the sum; c+3: >> s, saturated.
    localparam K_MUL = 2'd0, K_TAB = 2'd1, K_SFU = 2'd2;
    reg signed [35:0] m_a, m_c;
    reg signed [26:0] m_b;
    reg [5:0] m_s;
    reg [1:0] m_k;
    reg [7:0] m_d;
    always @* begin
        if (mv3) begin
            m_a = ma3; m_b = mb3; m_c = 0; m_s = ms3m; m_k = K_MUL; m_d = md3m;
        end else if (tv5) begin
            m_a = tdif5;
            m_b = tslope5 ? 27'sd1 : $signed({1'b0, tf5});
            m_c = tslope5 ? 36'sd0 : tv05;
            m_s = tslope5 ? 6'd0 : {1'b0, tF5};
            m_k = K_TAB; m_d = td5;
        end else begin
            m_a = {{(36-SD){s_d4[SD-1]}}, s_d4};
            m_b = $signed({1'b0, sf4});
            m_c = $signed({{(36-SW){1'b0}}, s_v4});
            m_s = 6'd26; m_k = K_SFU; m_d = sd4;
        end
    end
    wire signed [44:0] m_ph;
    wire signed [45:0] m_pl;
    fx_mul36x27 mult (.clk(clk), .a(m_a), .b(m_b), .ph(m_ph), .pl(m_pl));
    reg mv1 = 1'b0, mv2 = 1'b0, mvv3 = 1'b0, mv4 = 1'b0;     // valid during c+1 .. c+4
    reg [1:0] mk1, mk2, mk3, mk4;
    reg [7:0] md1, md2, md3, md4;
    reg [5:0] mS1, mS2, mS3;
    reg signed [35:0] mC1;
    reg signed [65:0] mK2, msum3;
    reg signed [W-1:0] mr4;
    // msum3 >> s fits in W bits iff msum3's bits from W-1+s up are all its sign
    reg [15:0] m_same;
    integer mj;
    always @* begin
        for (mj = 0; mj < 16; mj = mj + 1)
            m_same[mj] = (mj + W - 1 > 65) ? 1'b1 :
                         (&(msum3 >>> (mj + W - 1)) || !(|(msum3 >>> (mj + W - 1))));
    end
    wire signed [65:0] m_shifted = msum3 >>> mS3;
    wire m_fits = (mS3 >= 6'd16) ? 1'b1 : m_same[mS3[3:0]];
    always @(posedge clk) begin
        mv1 <= mv3 || tv5 || sv4; mk1 <= m_k; md1 <= m_d; mS1 <= m_s; mC1 <= m_c;
        mv2 <= mv1; mk2 <= mk1; md2 <= md1; mS2 <= mS1;
        // C 2^s has no bits below s: the rounding bit is ORed in
        mK2 <= ($signed({{30{mC1[35]}}, mC1}) <<< mS1) | ((mS1 == 0) ? 66'sd0 : (66'sd1 <<< (mS1 - 1)));
        mvv3 <= mv2; mk3 <= mk2; md3 <= md2; mS3 <= mS2;
        msum3 <= ($signed({{21{m_ph[44]}}, m_ph}) <<< 18) + $signed({{20{m_pl[45]}}, m_pl}) + mK2;
        mv4 <= mvv3; mk4 <= mk3; md4 <= md3;
        mr4 <= m_fits ? m_shifted[W-1:0] : (msum3[65] ? MINV : MAXV);
    end
    assign nw_mul = mvv3 && mk3 != K_SFU && md3 != 8'd0;
    assign nd_mul = md3;
    assign r_mul = mr4;

    // special functions' tail: the entry m (t+8) scaled. Precomputed from the fields:
    //   exp2: m << sh, sh = n + fo - 30 (right if negative); rcp: sh = fo - 30 - e + fi;
    //   log2: (e - fi) 2^fo + m >> (30 - fo). A right shift rounds half up; a left one
    //   saturates; sh >= 52 gives MAXV, sh < -62 gives 0; rcp and log2 of x <= 0 give
    //   MAXV and MINV.
    reg sp_v [5:8];
    reg [7:0] sp_d [5:8];
    reg [1:0] sp_fn [5:8];
    reg sp_np [5:8];
    reg [5:0] sp_e5, sp_fi5, sp_fo5;           // valid t+5
    reg signed [7:0] sp_n5;
    reg signed [9:0] sp_sh6, sp_sh7, sp_sh8;   // valid t+6, t+7, t+8
    reg [5:0] sp_rkl6, sp_rk7, sp_rk8;
    reg sp_right7, sp_right8, sp_big8, sp_zero8;
    reg [31:0] sp_mask8;
    reg signed [W-1:0] sp_log6, sp_log7, sp_log8;
    integer si;
    always @(posedge clk) begin
        sp_v[5] <= sv4; sp_d[5] <= sd4; sp_fn[5] <= sfn4; sp_np[5] <= snp4;
        sp_e5 <= se4; sp_fi5 <= sfi4; sp_fo5 <= sfo4;
        sp_n5 <= (sn4 > 127) ? 8'sd127 : (sn4 < -127) ? -8'sd127 : sn4[7:0];
        for (si = 6; si <= 8; si = si + 1) begin
            sp_v[si] <= sp_v[si-1]; sp_d[si] <= sp_d[si-1]; sp_fn[si] <= sp_fn[si-1];
            sp_np[si] <= sp_np[si-1];
        end
        // t+5: the shift, log2's integer part and right shift
        sp_sh6 <= (sp_fn[5] == 2'd0) ? sp_n5 + $signed({4'd0, sp_fo5}) - 10'sd30
                                     : $signed({4'd0, sp_fo5}) - 10'sd30 - $signed({4'd0, sp_e5})
                                       + $signed({4'd0, sp_fi5});
        sp_log6 <= ($signed({{46{1'b0}}, sp_e5}) - $signed({{46{1'b0}}, sp_fi5})) <<< sp_fo5;
        sp_rkl6 <= 6'd30 - sp_fo5;
        // t+6: right or left, and by how much
        sp_sh7 <= sp_sh6; sp_log7 <= sp_log6;
        sp_rk7 <= (sp_fn[6] == 2'd1) ? sp_rkl6 : -sp_sh6[5:0];
        sp_right7 <= (sp_fn[6] == 2'd1) || (sp_sh6 < 0);
        // t+7: the ends, and the bits of m a left shift overflows from (m >= 2^(51 - sh))
        sp_sh8 <= sp_sh7; sp_log8 <= sp_log7; sp_rk8 <= sp_rk7; sp_right8 <= sp_right7;
        sp_big8 <= sp_sh7 >= 52;
        sp_zero8 <= sp_sh7 < -62;
        sp_mask8 <= (sp_sh7 < 20) ? 32'd0 : ~((32'd1 << (6'd51 - sp_sh7[5:0])) - 1'b1);
    end
    // t+8: both shifts of m, and whether the left one overflows
    wire [31:0] s_m = mr4[31:0];
    reg sv9 = 1'b0, snp9, sinc9, sright9, sbig9, szero9, sovf9;
    reg [1:0] sfn9;
    reg [7:0] sd9;
    reg [33:0] sr9;                            // {m, 0} >> rk
    reg [W-1:0] sl9;                           // m << sh
    reg signed [W-1:0] slog9;
    always @(posedge clk) begin
        sv9 <= mv4 && mk4 == K_SFU && sp_d[8] != 8'd0;
        sd9 <= sp_d[8]; sfn9 <= sp_fn[8]; snp9 <= sp_np[8];
        sright9 <= sp_right8; sbig9 <= sp_big8; szero9 <= sp_zero8;
        sinc9 <= sp_rk8 != 6'd0;
        sr9 <= {1'b0, s_m, 1'b0} >> sp_rk8;
        sl9 <= {{(W-32){1'b0}}, s_m} << sp_sh8[5:0];
        sovf9 <= |(s_m & sp_mask8);
        slog9 <= (sp_fn[8] == 2'd1) ? sp_log8 : {W{1'b0}};
    end
    // t+9: the right shift's rounding (and log2's sum), the choice
    wire signed [W+1:0] s_sum = $signed({slog9, 1'b0}) + $signed({{(W-33){1'b0}}, sr9})
                                + $signed({1'b0, sinc9});
    wire signed [W:0]   s_rsh = s_sum[W+1:1];
    reg signed [W-1:0] sr10 = 0;
    always @(posedge clk) begin
        if (sfn9 == 2'd1)
            sr10 <= snp9 ? MINV : sat_top(s_rsh);
        else if (sfn9 == 2'd2 && snp9)
            sr10 <= MAXV;
        else if (sbig9)
            sr10 <= MAXV;
        else if (szero9)
            sr10 <= 0;
        else if (sright9)
            sr10 <= s_rsh[W-1:0];
        else
            sr10 <= sovf9 ? MAXV : sl9;
    end
    assign nw_sfu = sv9;
    assign nd_sfu = sd9;
    assign r_sfu = sr10;

    // ---- mac: L lanes ----------------------------------------------------------------------------
    // the group sequencer: coefficient word base + g (moded: base + g 2^NMB + MODE) at t + g
    localparam integer NM = 1 << NMB;
    reg [4:0] mac_left = 0;
    reg [COEF_AW-1:0] mac_adr = 0, mac_step = 1;
    reg [7:0] mac_d;
    wire [COEF_AW-1:0] mode_w = {{(COEF_AW-4){1'b0}}, MODE} & (NM - 1);
    wire [COEF_AW-1:0] mac_first = i_base[COEF_AW-1:0] | (i_moded ? mode_w : {COEF_AW{1'b0}});
    wire [COEF_AW-1:0] mac_stride = i_moded ? NM : 1;
    wire grp_v = is_mac || mac_left != 0;
    wire [COEF_AW-1:0] grp_adr = is_mac ? mac_first : mac_adr;
    wire grp_first = is_mac;
    wire grp_last = is_mac ? (i_g == 1) : (mac_left == 1);
    wire [7:0] grp_d = is_mac ? i_d : mac_d;
    always @(posedge clk) begin
        if (is_mac) begin
            mac_left <= i_g - 1'b1; mac_adr <= mac_first + mac_stride; mac_step <= mac_stride; mac_d <= i_d;
        end else if (mac_left != 0) begin
            mac_left <= mac_left - 1'b1; mac_adr <= mac_adr + mac_step;
        end
    end
    // a group's tag through the lanes' stages, gX[k] valid during c + k (c: the group's
    // coefficient address)
    localparam integer XL = (L > 1) ? 1 : 0;  // the lanes' shift in two cycles
    localparam integer GA = 7 + XL + LEV;      // the accumulator adds at c + GA
    reg [GA:1] gv = 0, gfirst = 0, glast = 0;
    reg [7:0] gd [1:GA];
    reg signed [W-1:0] ginit [3:GA];           // OA holds the mac's R[init] at c + 2 (first group)
    reg [L*CB-1:0] cw;
    integer gi;
    always @(posedge clk) begin
        cw <= coef[grp_adr];
        gv[1] <= grp_v; gfirst[1] <= grp_first; glast[1] <= grp_last; gd[1] <= grp_d;
        for (gi = 2; gi <= GA; gi = gi + 1) begin
            gv[gi] <= gv[gi-1]; gfirst[gi] <= gfirst[gi-1]; glast[gi] <= glast[gi-1]; gd[gi] <= gd[gi-1];
        end
        ginit[3] <= OA;
        for (gi = 4; gi <= GA; gi = gi + 1) ginit[gi] <= ginit[gi-1];
    end

    // lanes: c+1 the coefficients (source, view, m, s), the source's address; c+2 its value;
    // c+3 the view into the DSP blocks; c+4 the products; c+5 the rounded sum; c+6 >> s
    // (with more than one lane: c+6 >> 8 (s / 8), c+7 >> s % 8)
    wire signed [65:0] term [0:L-1];
    genvar l;
    generate
        for (l = 0; l < L; l = l + 1) begin : lane
            wire [CB-1:0] c = cw[l*CB +: CB];
            wire signed [W-1:0] q;
            fx_rf_port #(.FILE(RF_FILE)) port (.clk(clk), .ra(c[7:0]), .we(wr_en), .wa(wr_a), .wd(wr_d),
                                               .nwe(nwe), .nwa(nwa), .q(q));
            reg cv2, cv3;
            reg signed [26:0] cm2, cm3;
            reg [5:0] cs2, cs3, cs4, cs5, cs6;
            reg signed [W-1:0] op3;
            reg signed [65:0] K5, sum6, t7, t8;
            reg [2:0] cs7;
            wire signed [44:0] ph;
            wire signed [45:0] pl;
            always @(posedge clk) begin
                cv2 <= c[8]; cm2 <= c[35:9]; cs2 <= c[41:36];               // valid c+2
                op3 <= q; cv3 <= cv2; cm3 <= cm2; cs3 <= cs2;               // valid c+3
                cs4 <= cs3;                                                 // valid c+4
                cs5 <= cs4;
                K5 <= (cs4 == 0) ? 66'sd0 : (66'sd1 <<< (cs4 - 1));         // valid c+5
                cs6 <= cs5;
                sum6 <= ($signed({{21{ph[44]}}, ph}) <<< 18) + $signed({{20{pl[45]}}, pl}) + K5;
                t7 <= XL ? sum6 >>> {cs6[5:3], 3'b000} : sum6 >>> cs6;    // valid c+7
                cs7 <= cs6[2:0];
                t8 <= t7 >>> cs7;                                           // valid c+8
            end
            fx_mul36x27 mult (.clk(clk), .a(view36(op3, cv3)), .b(cm3), .ph(ph), .pl(pl));
            assign term[l] = XL ? t8 : t7;
        end
    endgenerate
    // the lanes' sum: one tree level a cycle, valid during c + 7 + LEV
    wire signed [71:0] lanes_sum;
    generate
        if (L == 1) begin : tree1
            assign lanes_sum = {{6{term[0][65]}}, term[0]};
        end else begin : treeN
            reg signed [71:0] t [1:LEV][0:L/2-1];
            integer lv, j;
            always @(posedge clk) begin
                for (j = 0; j < L / 2; j = j + 1)
                    t[1][j] <= {{6{term[2*j][65]}}, term[2*j]} + {{6{term[2*j+1][65]}}, term[2*j+1]};
                for (lv = 2; lv <= LEV; lv = lv + 1)
                    for (j = 0; j < (L >> lv); j = j + 1)
                        t[lv][j] <= t[lv-1][2*j] + t[lv-1][2*j+1];
            end
            assign lanes_sum = t[LEV][0];
        end
    endgenerate
    // accumulate at c + GA (valid c + GA + 1), saturate (valid c + GA + 2: the write)
    reg signed [71:0] acc = 0;
    reg acc_v = 1'b0;
    reg [7:0] acc_d;
    reg signed [W-1:0] mac_r = 0;
    wire acc_fits = &acc[71:W-1] || !(|acc[71:W-1]);
    always @(posedge clk) begin
        if (gv[GA])
            acc <= (gfirst[GA] ? {{20{ginit[GA][W-1]}}, ginit[GA]} : acc) + lanes_sum;
        acc_v <= gv[GA] && glast[GA];
        acc_d <= gd[GA];
        mac_r <= acc_fits ? acc[W-1:0] : (acc[71] ? MINV : MAXV);
    end
    assign nw_mac = acc_v && acc_d != 8'd0;
    assign nd_mac = acc_d;
    assign r_mac = mac_r;
endmodule


// A read port of the register file: a block RAM replica written by the core's one write
// port; the operand of a read at cycle r (the address) is ready at r + 1, with the writes of
// cycles r and r + 1 forwarded. The write of cycle r + 1 is known at r (nwe, nwa), so both
// comparisons are made a cycle early.
module fx_rf_port #(
    parameter FILE = ""
) (
    input  wire        clk,
    input  wire [7:0]  ra,
    input  wire        we,                 // this cycle's write
    input  wire [7:0]  wa,
    input  wire [51:0] wd,
    input  wire        nwe,                // next cycle's write
    input  wire [7:0]  nwa,
    output wire [51:0] q
);
    reg [51:0] mem [0:255];
    initial $readmemh(FILE, mem);
    reg [51:0] mq;
    reg        hit_next = 1'b0, hit_now = 1'b0;
    reg [51:0] wd_d = 0;
    always @(posedge clk) begin
        if (we) mem[wa] <= wd;
        mq <= mem[ra];
        hit_next <= nwe && nwa == ra;      // written as the operand latches: forward wd
        hit_now <= we && wa == ra;         // written as it is read: forward that data
        wd_d <= wd;
    end
    assign q = hit_next ? wd : hit_now ? wd_d : mq;
endmodule


// 36 x 27 signed product as two 27 x 27 multipliers (one DSP block each): the inputs
// registered, the partial products registered one cycle later.
module fx_mul36x27 (
    input  wire               clk,
    input  wire signed [35:0] a,
    input  wire signed [26:0] b,
    output reg  signed [44:0] ph,      // a[35:18] b
    output reg  signed [45:0] pl       // a[17:0] b (a[17:0] unsigned)
);
    reg signed [17:0] ah;
    reg signed [18:0] al;
    reg signed [26:0] br;
    always @(posedge clk) begin
        ah <= a[35:18]; al <= {1'b0, a[17:0]}; br <= b;
        ph <= ah * br;
        pl <= al * br;
    end
endmodule

`default_nettype wire

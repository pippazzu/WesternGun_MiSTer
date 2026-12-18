// The sound engine's arithmetic, bit for bit as model/sound/twin/pwl_hw.py defines it.
//
// fp48: sign, 8-bit exponent (bias 127), 39 fraction bits with a hidden bit: a 40-bit
// significand. Zero is all zeros (never -0). Every operation is the exact result rounded
// once to nearest, ties to even; results below 2^-126 become 0, and 2^128 or more is an
// error, returned with exponent 255 (fp_bad).
// fixed: signed integers in units of 2^-40 (48 bits suffice; 64-bit registers here).
//
// These are single-cycle functions: the reference engine (pwl_engine.v) calls them in
// one clock each. A pipelined engine replaces them with units that give the same results.
// The adder is the textbook one with guard, round and sticky bits, which rounds as the
// exact sum would; the divider takes its quotient in two native 64-bit divisions and
// keeps the remainder as a sticky bit.

localparam [47:0] FP_ZERO = 48'h0;
localparam [47:0] FP_ONE  = {1'b0, 8'd127, 39'd0};
localparam [47:0] FP_INF  = {1'b0, 8'hff, 39'd0};    // also the error value

function automatic fp_bad(input [47:0] a);
    fp_bad = (a[46:39] == 8'hff);
endfunction

function automatic [47:0] fp_neg(input [47:0] a);
    fp_neg = (a == FP_ZERO) ? FP_ZERO : {~a[47], a[46:0]};
endfunction

// position of the highest set bit of a nonzero 64-bit word
function automatic integer msb64(input [63:0] x);
    integer p;
    reg [63:0] v;
    begin
        p = 0; v = x;
        if (v[63:32] != 0) begin p = p + 32; v = v >> 32; end
        if (v[31:16] != 0) begin p = p + 16; v = v >> 16; end
        if (v[15:8]  != 0) begin p = p + 8;  v = v >> 8;  end
        if (v[7:4]   != 0) begin p = p + 4;  v = v >> 4;  end
        if (v[3:2]   != 0) begin p = p + 2;  v = v >> 2;  end
        if (v[1]) p = p + 1;
        msb64 = p;
    end
endfunction

// Pack: q is the 40-bit significand (top bit set), eu the exponent of its leading bit.
function automatic [47:0] fp_pack(input sign, input integer eu, input [39:0] q);
    begin
        if (eu < -126) fp_pack = FP_ZERO;
        else if (eu >= 128) fp_pack = {sign, 8'hff, 39'd0};
        else fp_pack = {sign, eu[7:0] + 8'd127, q[38:0]};
    end
endfunction

// Round a 64-bit magnitude m (value m * 2^e2, m nonzero) to 40 bits; sticky: more
// nonzero bits below m.
function automatic [47:0] fp_round64(input sign, input integer e2, input [63:0] m, input sticky);
    integer p, sh;
    reg [63:0] q, rem, half;
    reg up;
    begin
        p = msb64(m);
        if (p >= 39) begin
            sh = p - 39;
            q = m >> sh;
            if (sh > 0) begin
                rem = m & ((64'd1 << sh) - 1);
                half = 64'd1 << (sh - 1);
                up = (rem > half) || (rem == half && (sticky || q[0]));
            end else
                up = 0;                        // exact, a sticky below never rounds up alone
            q = q + up;
            if (q[40]) begin q = q >> 1; sh = sh + 1; end
        end else begin
            sh = p - 39;
            q = m << (39 - p);
        end
        fp_round64 = fp_pack(sign, e2 + sh + 39, q[39:0]);
    end
endfunction

function automatic integer fp_eu(input [47:0] a);       // exponent of the leading bit
    fp_eu = a[46:39] - 127;
endfunction

function automatic [47:0] fp_add(input [47:0] a, input [47:0] b);
    reg [47:0] x, y;
    integer d, p, eu;
    reg [63:0] mx, my, n, lost;
    reg st, up;
    begin
        if (a == FP_ZERO) fp_add = b;
        else if (b == FP_ZERO) fp_add = a;
        else begin
            if (a[46:0] >= b[46:0]) begin x = a; y = b; end else begin x = b; y = a; end
            d = fp_eu(x) - fp_eu(y);
            mx = {21'd0, 1'b1, x[38:0], 3'b000};          // 40 bits + guard, round, sticky
            my = {21'd0, 1'b1, y[38:0], 3'b000};
            if (d >= 46) my = 64'd1;                       // only the sticky remains
            else if (d > 0) begin
                lost = my & ((64'd1 << d) - 1);
                my = (my >> d) | (lost != 0);
            end
            n = (x[47] == y[47]) ? mx + my : mx - my;
            if (n == 0) fp_add = FP_ZERO;
            else begin
                p = msb64(n);                              // 43 normally; 44 on a carry
                eu = fp_eu(x) + (p - 42);
                if (p == 43) n = (n >> 1) | n[0];
                else if (p < 42) n = n << (42 - p);
                up = n[2] && (n[1] || n[0] || n[3]);
                n = (n >> 3) + up;
                if (n[40]) begin n = n >> 1; eu = eu + 1; end
                fp_add = fp_pack(x[47], eu, n[39:0]);
            end
        end
    end
endfunction

function automatic [47:0] fp_mul(input [47:0] a, input [47:0] b);
    reg [79:0] pr;
    reg [39:0] q;
    reg st, g, up;
    integer eu;
    begin
        if (a == FP_ZERO || b == FP_ZERO) fp_mul = FP_ZERO;
        else begin
            pr = {40'd0, 1'b1, a[38:0]} * {40'd0, 1'b1, b[38:0]};
            eu = fp_eu(a) + fp_eu(b);
            if (pr[79]) begin
                eu = eu + 1;
                q = pr[79:40]; g = pr[39]; st = pr[38:0] != 0;
            end else begin
                q = pr[78:39]; g = pr[38]; st = pr[37:0] != 0;
            end
            up = g && (st || q[0]);
            if (up && q == 40'hff_ffff_ffff) begin q = 40'h80_0000_0000; eu = eu + 1; end
            else q = q + up;
            fp_mul = fp_pack(a[47] ^ b[47], eu, q);
        end
    end
endfunction

function automatic [47:0] fp_div(input [47:0] a, input [47:0] b);
    reg [63:0] ma, mb, q1, r1, q2, r2, q;
    begin
        if (b == FP_ZERO) fp_div = FP_INF;
        else if (a == FP_ZERO) fp_div = FP_ZERO;
        else begin
            ma = {24'd0, 1'b1, a[38:0]};
            mb = {24'd0, 1'b1, b[38:0]};
            q1 = (ma << 23) / mb;  r1 = (ma << 23) % mb;
            q2 = (r1 << 23) / mb;  r2 = (r1 << 23) % mb;
            q = (q1 << 23) | q2;                           // ma 2^46 / mb, at most 47 bits
            fp_div = fp_round64(a[47] ^ b[47], fp_eu(a) - fp_eu(b) - 46, q, r2 != 0);
        end
    end
endfunction

// fixed (units of 2^-40) to fp48
function automatic [47:0] fp_from_fix(input signed [63:0] v);
    begin
        if (v == 0) fp_from_fix = FP_ZERO;
        else fp_from_fix = fp_round64(v < 0, -40, (v < 0) ? -v : v, 1'b0);
    end
endfunction

// fp48 to fixed: floor(x * 2^40 + 1/2)
function automatic signed [63:0] fp_to_fix(input [47:0] a);
    integer e, k;
    reg signed [63:0] v;
    begin
        if (a == FP_ZERO) fp_to_fix = 64'sd0;
        else begin
            e = fp_eu(a) - 39 + 40;                        // x 2^40 = sig 2^e
            v = a[47] ? -$signed({24'd0, 1'b1, a[38:0]}) : $signed({24'd0, 1'b1, a[38:0]});
            if (e >= 0) fp_to_fix = v <<< e;
            else begin
                k = -e;
                if (k > 60) fp_to_fix = 64'sd0;
                else fp_to_fix = (v + (64'sd1 <<< (k - 1))) >>> k;
            end
        end
    end
endfunction

// a < b, as real numbers
function automatic fp_lt(input [47:0] a, input [47:0] b);
    reg signed [48:0] ka, kb;
    begin
        ka = a[47] ? -$signed({2'b0, a[46:0]}) : $signed({2'b0, a[46:0]});
        kb = b[47] ? -$signed({2'b0, b[46:0]}) : $signed({2'b0, b[46:0]});
        fp_lt = ka < kb;
    end
endfunction

function automatic fp_pos(input [47:0] a);            // a > 0
    fp_pos = !a[47] && a != FP_ZERO;
endfunction

// mat_fixed's rounding: acc * 2^-sh, half up (sh may be negative: a left shift)
function automatic signed [63:0] fix_round_shift(input signed [127:0] acc, input signed [7:0] sh);
    begin
        if (sh > 0) fix_round_shift = (acc + (128'sd1 <<< (sh - 1))) >>> sh;
        else fix_round_shift = acc <<< (-sh);
    end
endfunction

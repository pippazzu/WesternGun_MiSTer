// One analogue block of WNR00001 stepped as model/sound/twin/pwl_hw.py's PwlHwBlock,
// bit for bit: the reference engine.
//
// A step (go): e = [inputs, capacitor states, 1] in fixed point; then up to MODE_PASSES
// solves, each in the mode given by the switches and the amplifiers' output modes:
//   p = P e, y_fix = Y e (exact sums, rounded once); v0 = the ports of the last solution
//   the segments and M of the last solve, or (every REFRESH solves, or in a new mode)
//   the segments located from v0 and M rebuilt from the mode's M_ref
//   i = the PWL currents at v0;  res = (p - v0) - F i
//   the walk: d = M res; each part's exit; the step; the carried currents; at a
//   boundary the Sherman-Morrison update (and a turn where 1 + t'Mu < 0)
//   y = y_fix - Y_I i;  the amplifiers' new modes from y
// then the capacitor states (trapezoidal: 2 v - s; else v) and the observed values.
//
// Structure: one lane per row; a matrix-vector product takes one column per clock into
// four interleaved accumulators (as pwl_hw.Fp.matvec), the rank-one update one column
// per clock, the parts one per clock. Every floating-point operation is a single-cycle
// function from fp48.vh. This engine defines the results; it is not the 150 MHz engine.
//
// Memories (written by model/sound/twin/constants.py, read from PREFIX.<name>.hex), per
// mode md, padded to MMAX ports and NY = NC + NOBS read-back rows:
//   P [md][MMAX][NE], Y [md][NY][NE]: 27-bit coefficients; P_shift, Y_shift: per row
//   F, M_ref [md][MMAX][MMAX], Y_I [md][NY][MMAX]: fp48
//   N_V [md][MMAX][NOBS]: ports from observed values, 0, 1 or 3 (-1)
//   minfo [md]: ports m, parts; part [md][PMAX]: table, rows, columns, signs
//   table_x [NT][SEGMAX+1]: breakpoints (fixed); table_f, table_slope [NT][SEGMAX][2]: fp48
//   tinfo [NT]: segments, rest segment
//   amp [NAMP]: indices in y of output, gain node, output current; drop (fixed);
//   pd_x [NAMP][NPD], pd_f, pd_slope [NAMP][NPD-1]: the pull-down table
//   trap [NC]: trapezoidal capacitors
// START (in the working directory): capacitor states, observed values, sinking amplifiers.
`timescale 1ns/1ps
module pwl_engine #(
    parameter NMODES = 2, MMAX = 5, NIN = 2, NC = 4, NOBS = 5, NSW = 0, NAMP = 1,
    parameter PMAX = 6, NT = 6, SEGMAX = 50, NPD = 27,
    parameter REFRESH = 64, MAX_PASSES = 500, MODE_PASSES = 6,
    parameter PREFIX = "pon", START = "pon.start.hex"
) (
    input  wire clk,
    input  wire rst,                       // load the start state
    input  wire go,                        // one step with u and sw
    input  wire [NIN*64-1:0] u,            // inputs, fixed point (already scaled)
    input  wire [(NSW > 0 ? NSW : 1)-1:0] sw,
    output reg  ready,                     // idle; y is the last step's
    output reg  [NOBS*64-1:0] y_out,
    output reg  err                        // a range overflow or a walk without end
);
`include "fp48.vh"
    localparam NE = NIN + NC + 1;
    localparam NY = NC + NOBS;
    localparam NL = (MMAX > NY) ? MMAX : NY;
    localparam NAMPA = (NAMP > 0) ? NAMP : 1;
    localparam signed [63:0] FIX_ONE = 64'sd1 <<< 40;
    localparam signed [63:0] FIX_LIM = 64'sd1 <<< 47;

    // ---- constants -------------------------------------------------------------------------
    reg [26:0] mP [0:NMODES*MMAX*NE-1];
    reg [26:0] mY [0:NMODES*NY*NE-1];
    reg [7:0]  mPsh [0:NMODES*MMAX-1];
    reg [7:0]  mYsh [0:NMODES*NY-1];
    reg [47:0] mF [0:NMODES*MMAX*MMAX-1];
    reg [47:0] mMR [0:NMODES*MMAX*MMAX-1];
    reg [47:0] mYI [0:NMODES*NY*MMAX-1];
    reg [3:0]  mNV [0:NMODES*MMAX*NOBS-1];
    reg [15:0] mMinfo [0:NMODES-1];
    reg [55:0] mPart [0:NMODES*PMAX-1];
    reg [47:0] mTX [0:NT*(SEGMAX+1)-1];
    reg [47:0] mTF [0:NT*SEGMAX*2-1];
    reg [47:0] mTS [0:NT*SEGMAX*2-1];
    reg [15:0] mTinfo [0:NT-1];
    reg [23:0] mAmp [0:NAMPA-1];
    reg [47:0] mDrop [0:NAMPA-1];
    reg [47:0] mPDX [0:NAMPA*NPD-1];
    reg [47:0] mPDF [0:NAMPA*(NPD-1)-1];
    reg [47:0] mPDS [0:NAMPA*(NPD-1)-1];
    reg [3:0]  mTrap [0:NC-1];
    reg [47:0] mStart [0:NC+NOBS];

    initial begin
        $readmemh({PREFIX, ".P.hex"}, mP);
        $readmemh({PREFIX, ".Y.hex"}, mY);
        $readmemh({PREFIX, ".P_shift.hex"}, mPsh);
        $readmemh({PREFIX, ".Y_shift.hex"}, mYsh);
        $readmemh({PREFIX, ".F.hex"}, mF);
        $readmemh({PREFIX, ".M_ref.hex"}, mMR);
        $readmemh({PREFIX, ".Y_I.hex"}, mYI);
        $readmemh({PREFIX, ".N_V.hex"}, mNV);
        $readmemh({PREFIX, ".minfo.hex"}, mMinfo);
        $readmemh({PREFIX, ".part.hex"}, mPart);
        $readmemh({PREFIX, ".table_x.hex"}, mTX);
        $readmemh({PREFIX, ".table_f.hex"}, mTF);
        $readmemh({PREFIX, ".table_slope.hex"}, mTS);
        $readmemh({PREFIX, ".tinfo.hex"}, mTinfo);
        $readmemh({PREFIX, ".amp.hex"}, mAmp);
        $readmemh({PREFIX, ".drop.hex"}, mDrop);
        $readmemh({PREFIX, ".pd_x.hex"}, mPDX);
        $readmemh({PREFIX, ".pd_f.hex"}, mPDF);
        $readmemh({PREFIX, ".pd_slope.hex"}, mPDS);
        $readmemh({PREFIX, ".trap.hex"}, mTrap);
    end

    function automatic signed [63:0] fx48(input [47:0] w);   // 48-bit fixed, sign-extended
        fx48 = {{16{w[47]}}, w};
    endfunction

    // ---- state -----------------------------------------------------------------------------
    reg signed [63:0] s [0:NC-1];          // capacitor states
    reg signed [63:0] y [0:NOBS-1];        // observed values of the last step
    reg [NAMPA-1:0] sink;                  // amplifiers sinking
    reg hold_valid;                        // the solver's state: mode, segments, M, age
    integer hold_mode, since;
    integer segs [0:PMAX-1];
    reg [47:0] M [0:MMAX*MMAX-1];

    // ---- work ------------------------------------------------------------------------------
    reg signed [63:0] e [0:NE-1];
    reg signed [63:0] st [0:NOBS-1];       // the observed values a solve starts from
    reg signed [63:0] p [0:MMAX-1], v0 [0:MMAX-1], w0 [0:PMAX-1];
    reg signed [63:0] yfix [0:NY-1], yy [0:NY-1];
    reg signed [127:0] pacc [0:MMAX-1], yacc [0:NY-1];
    reg [47:0] cur [0:MMAX-1], res [0:MMAX-1], d [0:MMAX-1], D [0:MMAX-1], stp [0:MMAX-1];
    reg [47:0] uu [0:MMAX-1], g [0:MMAX-1], tM [0:MMAX-1], mvx [0:MMAX-1];
    reg [47:0] acc [0:4*NL-1], mvout [0:NL-1];
    reg [47:0] t, lam, den;
    reg lam_inf, sigma_neg;
    reg [NAMPA-1:0] newsink;
    integer mi, m, np, mpass, npass, kbest, nxt, col, j;
    integer mv_src, mv_rows, mv_ret;       // matrix-vector product: 0 F, 1 M, 2 Y_I
    integer up_part, up_old, up_new, up_ret;
    integer state;

    localparam S_IDLE = 0, S_SOLVE = 1, S_PE = 2, S_PE_END = 3, S_HOLD = 4, S_REB = 5,
               S_REB_NEXT = 6, S_CUR = 7, S_RES = 8, S_WD = 9, S_WD2 = 10, S_WX = 11,
               S_WSTEP = 12, S_WCU = 13, S_WEND = 14, S_WTURN = 15, S_FIN1 = 16,
               S_FIN2 = 17, S_MODES = 18, S_FINAL = 19,
               S_MV = 20, S_MV_SUM = 21, S_UP1 = 22, S_UP2 = 23, S_UP3 = 24, S_MV_COL = 25;

    // part fields: table, rows, columns, signs
    function automatic integer pt_table(input [55:0] w); pt_table = w[55:48]; endfunction
    function automatic integer pt_nrow(input [55:0] w);  pt_nrow = w[47:44]; endfunction
    function automatic integer pt_row(input [55:0] w, input integer o); pt_row = o ? w[35:28] : w[43:36]; endfunction
    function automatic integer pt_ncol(input [55:0] w);  pt_ncol = w[27:24]; endfunction
    function automatic integer pt_col(input [55:0] w, input integer o); pt_col = o ? w[15:8] : w[23:16]; endfunction
    function automatic pt_neg(input [55:0] w, input integer o); pt_neg = o ? w[0] : w[4]; endfunction

    reg [55:0] pw;
    integer r, c, o, k, tb, cnt, nseg, a;
    reg [47:0] dw, dwD, lj, num, dx, dsx [0:1];
    reg signed [63:0] bnd, outv, gainv, curv, ipd_fix;
    reg [47:0] ipd;
    reg valid;

    // t . vec for part word pw (fp)
    function automatic [47:0] tdot(input [55:0] w, input [47:0] v0_, input [47:0] v1_);
        reg [47:0] x0, x1;
        begin
            x0 = pt_neg(w, 0) ? fp_neg(v0_) : v0_;
            if (pt_ncol(w) == 1) tdot = x0;
            else begin
                x1 = pt_neg(w, 1) ? fp_neg(v1_) : v1_;
                tdot = fp_add(x0, x1);
            end
        end
    endfunction

    function automatic [47:0] mv_a(input integer row, input integer column);
        case (mv_src)
            0: mv_a = mF[(mi * MMAX + row) * MMAX + column];
            1: mv_a = M[row * MMAX + column];
            default: mv_a = mYI[(mi * NY + row) * MMAX + column];
        endcase
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            for (c = 0; c < NC; c = c + 1) s[c] = fx48(mStart[c]);
            for (j = 0; j < NOBS; j = j + 1) y[j] = fx48(mStart[NC + j]);
            sink = mStart[NC + NOBS][NAMPA-1:0];
            hold_valid = 0;
            state = S_IDLE;
            ready <= 1'b1;
            err <= 1'b0;
            for (j = 0; j < NOBS; j = j + 1) y_out[j*64 +: 64] <= fx48(mStart[NC + j]);
        end else case (state)
        S_IDLE: if (go) begin
            for (j = 0; j < NIN; j = j + 1) e[j] = $signed(u[j*64 +: 64]);
            for (c = 0; c < NC; c = c + 1) e[NIN + c] = s[c];
            e[NE - 1] = FIX_ONE;
            for (j = 0; j < NOBS; j = j + 1) st[j] = y[j];
            mpass = 1;
            ready <= 1'b0;
            state = S_SOLVE;
        end
        // ---- a solve -------------------------------------------------------------------------
        S_SOLVE: begin
            mi = 0;
            for (j = 0; j < NSW; j = j + 1) mi = mi + (sw[j] << j);
            for (j = 0; j < NAMP; j = j + 1) mi = mi + (sink[j] << (NSW + j));
            m = mMinfo[mi][15:8];
            np = mMinfo[mi][7:0];
            for (r = 0; r < MMAX; r = r + 1) pacc[r] = 0;
            for (r = 0; r < NY; r = r + 1) yacc[r] = 0;
            col = 0;
            state = S_PE;
        end
        S_PE: begin                         // one column of P e and Y e per clock
            if (e[col] != 0) begin
                for (r = 0; r < MMAX; r = r + 1)
                    if (mP[(mi * MMAX + r) * NE + col] != 0)
                        pacc[r] = pacc[r] + $signed(mP[(mi * MMAX + r) * NE + col]) * e[col];
                for (r = 0; r < NY; r = r + 1)
                    if (mY[(mi * NY + r) * NE + col] != 0)
                        yacc[r] = yacc[r] + $signed(mY[(mi * NY + r) * NE + col]) * e[col];
            end
            col = col + 1;
            if (col == NE) state = S_PE_END;
        end
        S_PE_END: begin
            for (r = 0; r < MMAX; r = r + 1) begin
                p[r] = fix_round_shift(pacc[r], mPsh[mi * MMAX + r]);
                v0[r] = 0;
                for (j = 0; j < NOBS; j = j + 1)
                    case (mNV[(mi * MMAX + r) * NOBS + j])
                        1: v0[r] = v0[r] + st[j];
                        3: v0[r] = v0[r] - st[j];
                        default: ;
                    endcase
            end
            for (r = 0; r < NY; r = r + 1) yfix[r] = fix_round_shift(yacc[r], mYsh[mi * NY + r]);
            for (j = 0; j < np; j = j + 1) begin
                pw = mPart[mi * PMAX + j];
                w0[j] = pt_neg(pw, 0) ? -v0[pt_col(pw, 0)] : v0[pt_col(pw, 0)];
                if (pt_ncol(pw) == 2)
                    w0[j] = w0[j] + (pt_neg(pw, 1) ? -v0[pt_col(pw, 1)] : v0[pt_col(pw, 1)]);
            end
            state = S_HOLD;
        end
        S_HOLD: begin
            if (hold_valid && hold_mode == mi && since < REFRESH) begin
                for (r = 0; r < MMAX; r = r + 1) cur[r] = FP_ZERO;
                j = 0;
                state = S_CUR;
            end else begin
                for (j = 0; j < np; j = j + 1) begin      // searchsorted(x, w0, right) - 1
                    tb = pt_table(mPart[mi * PMAX + j]);
                    nseg = mTinfo[tb][15:8];
                    cnt = 0;
                    for (k = 0; k <= nseg; k = k + 1)
                        if (fx48(mTX[tb * (SEGMAX + 1) + k]) <= w0[j]) cnt = cnt + 1;
                    segs[j] = (cnt - 1 < 0) ? 0 : ((cnt - 1 > nseg - 1) ? nseg - 1 : cnt - 1);
                end
                for (r = 0; r < MMAX * MMAX; r = r + 1) M[r] = mMR[mi * MMAX * MMAX + r];
                since = 0;
                j = 0;
                state = S_REB;
            end
        end
        S_REB: begin                          // one update per part off its rest segment
            if (j == np) begin
                for (r = 0; r < MMAX; r = r + 1) cur[r] = FP_ZERO;
                j = 0;
                state = S_CUR;
            end else begin
                tb = pt_table(mPart[mi * PMAX + j]);
                if (segs[j] != mTinfo[tb][7:0]) begin
                    up_part = j; up_old = mTinfo[tb][7:0]; up_new = segs[j]; up_ret = S_REB_NEXT;
                    state = S_UP1;
                end else j = j + 1;
            end
        end
        S_REB_NEXT: begin j = j + 1; state = S_REB; end
        S_CUR: begin                          // the PWL currents at v0, one part per clock
            if (j == np) begin
                for (r = 0; r < MMAX; r = r + 1) mvx[r] = cur[r];
                mv_src = 0; mv_rows = MMAX; mv_ret = S_RES;
                state = S_MV;
            end else begin
                pw = mPart[mi * PMAX + j];
                tb = pt_table(pw);
                k = segs[j];
                dx = fp_from_fix(w0[j] - fx48(mTX[tb * (SEGMAX + 1) + k]));
                for (o = 0; o < pt_nrow(pw); o = o + 1)
                    cur[pt_row(pw, o)] = fp_add(cur[pt_row(pw, o)],
                        fp_add(mTF[(tb * SEGMAX + k) * 2 + o], fp_mul(mTS[(tb * SEGMAX + k) * 2 + o], dx)));
                j = j + 1;
            end
        end
        S_RES: begin
            for (r = 0; r < MMAX; r = r + 1) begin
                res[r] = fp_add(fp_from_fix(p[r] - v0[r]), fp_neg(mvout[r]));
                D[r] = FP_ZERO;
            end
            t = FP_ZERO; sigma_neg = 0; npass = 0;
            state = S_WD;
        end
        // ---- the walk ------------------------------------------------------------------------
        S_WD: begin
            npass = npass + 1;
            if (npass > MAX_PASSES) begin err <= 1'b1; npass = 1; end
            for (r = 0; r < MMAX; r = r + 1) mvx[r] = res[r];
            mv_src = 1; mv_rows = MMAX; mv_ret = S_WD2;
            state = S_MV;
        end
        S_WD2: begin
            for (r = 0; r < MMAX; r = r + 1) d[r] = sigma_neg ? fp_neg(mvout[r]) : mvout[r];
            if (!sigma_neg) begin lam = fp_add(FP_ONE, fp_neg(t)); lam_inf = 0; end
            else begin lam = FP_INF; lam_inf = 1; end
            kbest = -1;
            j = 0;
            state = S_WX;
        end
        S_WX: begin                           // each part's exit, one per clock
            if (j == np) state = S_WSTEP;
            else begin
                pw = mPart[mi * PMAX + j];
                tb = pt_table(pw);
                nseg = mTinfo[tb][15:8];
                dw = tdot(pw, d[pt_col(pw, 0)], d[pt_col(pw, 1)]);
                valid = 0;
                if (fp_pos(dw) && segs[j] < nseg - 1) begin
                    bnd = fx48(mTX[tb * (SEGMAX + 1) + segs[j] + 1]); a = segs[j] + 1; valid = 1;
                end else if (dw[47] && segs[j] > 0) begin
                    bnd = fx48(mTX[tb * (SEGMAX + 1) + segs[j]]); a = segs[j] - 1; valid = 1;
                end
                if (valid) begin
                    dwD = tdot(pw, D[pt_col(pw, 0)], D[pt_col(pw, 1)]);
                    num = fp_add(fp_from_fix(bnd - w0[j]), fp_neg(dwD));
                    lj = fp_div(num, dw);
                    if (lj[47]) lj = FP_ZERO;                     // max(lj, 0)
                    if (lam_inf || fp_lt(lj, lam)) begin
                        lam = lj; lam_inf = 0; kbest = j; nxt = a;
                    end
                end
                j = j + 1;
            end
        end
        S_WSTEP: begin
            if (lam_inf) err <= 1'b1;                            // runs backwards without end
            for (r = 0; r < MMAX; r = r + 1) stp[r] = fp_mul(d[r], lam);
            j = 0;
            state = S_WCU;
        end
        S_WCU: begin                          // the currents carried by the step
            if (j == np) begin
                for (r = 0; r < MMAX; r = r + 1) D[r] = fp_add(D[r], stp[r]);
                state = S_WEND;
            end else begin
                pw = mPart[mi * PMAX + j];
                tb = pt_table(pw);
                dw = tdot(pw, stp[pt_col(pw, 0)], stp[pt_col(pw, 1)]);
                if (dw != FP_ZERO)
                    for (o = 0; o < pt_nrow(pw); o = o + 1)
                        cur[pt_row(pw, o)] = fp_add(cur[pt_row(pw, o)],
                                                    fp_mul(mTS[(tb * SEGMAX + segs[j]) * 2 + o], dw));
                j = j + 1;
            end
        end
        S_WEND: begin
            if (kbest < 0) begin
                for (r = 0; r < MMAX; r = r + 1) mvx[r] = cur[r];
                mv_src = 2; mv_rows = NY; mv_ret = S_FIN2;
                state = S_MV;
            end else begin
                t = fp_add(t, sigma_neg ? fp_neg(lam) : lam);
                up_part = kbest; up_old = segs[kbest]; up_new = nxt; up_ret = S_WTURN;
                state = S_UP1;
            end
        end
        S_WTURN: begin
            segs[kbest] = nxt;
            if (den[47]) sigma_neg = !sigma_neg;                 // det(I + F G) changed sign
            state = S_WD;
        end
        // ---- end of a solve --------------------------------------------------------------------
        S_FIN2: begin
            for (r = 0; r < NY; r = r + 1) begin
                yy[r] = yfix[r] - fp_to_fix(mvout[r]);
                if (yy[r] >= FIX_LIM || yy[r] <= -FIX_LIM) err <= 1'b1;
            end
            hold_valid = 1; hold_mode = mi; since = since + 1;
            for (j = 0; j < NOBS; j = j + 1) st[j] = yy[NC + j];
            newsink = sink;
            for (a = 0; a < NAMP; a = a + 1) begin
                outv = st[mAmp[a][23:16]];
                gainv = st[mAmp[a][15:8]];
                curv = st[mAmp[a][7:0]];
                if (!sink[a]) begin
                    cnt = 0;
                    for (k = 0; k < NPD; k = k + 1)
                        if (fx48(mPDX[a * NPD + k]) <= outv) cnt = cnt + 1;
                    k = (cnt - 1 < 0) ? 0 : ((cnt - 1 > NPD - 2) ? NPD - 2 : cnt - 1);
                    ipd = fp_add(mPDF[a * (NPD - 1) + k],
                                 fp_mul(mPDS[a * (NPD - 1) + k], fp_from_fix(outv - fx48(mPDX[a * NPD + k]))));
                    if (curv > fp_to_fix(ipd)) newsink[a] = 1'b1;
                end else if (outv < gainv - fx48(mDrop[a])) newsink[a] = 1'b0;
            end
            if (newsink == sink || mpass == MODE_PASSES) state = S_FINAL;
            else begin
                sink = newsink;
                mpass = mpass + 1;
                state = S_SOLVE;
            end
        end
        S_FINAL: begin
            for (c = 0; c < NC; c = c + 1) s[c] = mTrap[c][0] ? 2 * yy[c] - s[c] : yy[c];
            for (j = 0; j < NOBS; j = j + 1) begin
                y[j] = st[j];
                y_out[j*64 +: 64] <= st[j];
            end
            ready <= 1'b1;
            state = S_IDLE;
        end
        // ---- matrix-vector product, one column per clock ---------------------------------------
        S_MV: begin
            for (r = 0; r < 4 * NL; r = r + 1) acc[r] = FP_ZERO;
            col = 0;
            state = S_MV_COL;
        end
        S_MV_COL: begin                       // a zero x[col] changes no sum: skipped
            if (col == m) state = S_MV_SUM;
            else begin
                if (mvx[col] != FP_ZERO)
                    for (r = 0; r < mv_rows; r = r + 1)
                        acc[(col % 4) * NL + r] = fp_add(acc[(col % 4) * NL + r], fp_mul(mv_a(r, col), mvx[col]));
                col = col + 1;
            end
        end
        S_MV_SUM: begin
            for (r = 0; r < mv_rows; r = r + 1)
                mvout[r] = fp_add(fp_add(acc[r], acc[NL + r]), fp_add(acc[2 * NL + r], acc[3 * NL + r]));
            state = mv_ret;
        end
        // ---- Sherman-Morrison: part up_part from segment up_old to up_new ------------------------
        S_UP1: begin
            pw = mPart[mi * PMAX + up_part];
            tb = pt_table(pw);
            for (o = 0; o < pt_nrow(pw); o = o + 1)
                dsx[o] = fp_add(mTS[(tb * SEGMAX + up_new) * 2 + o], fp_neg(mTS[(tb * SEGMAX + up_old) * 2 + o]));
            for (r = 0; r < MMAX; r = r + 1) begin
                uu[r] = FP_ZERO;
                for (o = 0; o < pt_nrow(pw); o = o + 1)
                    uu[r] = fp_add(uu[r], fp_mul(mF[(mi * MMAX + r) * MMAX + pt_row(pw, o)], dsx[o]));
                mvx[r] = uu[r];
            end
            mv_src = 1; mv_rows = MMAX; mv_ret = S_UP2;
            state = S_MV;
        end
        S_UP2: begin
            pw = mPart[mi * PMAX + up_part];
            for (c = 0; c < MMAX; c = c + 1)
                tM[c] = tdot(pw, M[pt_col(pw, 0) * MMAX + c], M[pt_col(pw, 1) * MMAX + c]);
            den = fp_add(FP_ONE, tdot(pw, mvout[pt_col(pw, 0)], mvout[pt_col(pw, 1)]));
            for (r = 0; r < MMAX; r = r + 1) g[r] = fp_div(mvout[r], den);
            col = 0;
            state = S_UP3;
        end
        S_UP3: begin                          // M -= g tM', one column per clock
            for (r = 0; r < MMAX; r = r + 1)
                M[r * MMAX + col] = fp_add(M[r * MMAX + col], fp_neg(fp_mul(g[r], tM[col])));
            col = col + 1;
            if (col == MMAX) state = up_ret;
        end
        default: state = S_IDLE;
        endcase
    end

    initial begin
        $readmemh(START, mStart);
    end
endmodule

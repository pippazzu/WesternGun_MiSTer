// fp48.vh's functions on vectors from tests/sound/run_rtl.py (fp): one operation per
// line of fp_in.hex, "op a b"; the results go to fp_out.hex, one per line.
//   op 0 add, 1 mul, 2 div, 3 fixed -> fp (a), 4 fp -> fixed (a), 5 a < b
`timescale 1ns/1ps
module tb_fp48;
`include "fp48.vh"
    integer fin, fout, n, op;
    reg [63:0] a, b;
    reg [63:0] r;
    initial begin
        fin = $fopen("fp_in.hex", "r");
        fout = $fopen("fp_out.hex", "w");
        while (!$feof(fin)) begin
            n = $fscanf(fin, "%h %h %h\n", op, a, b);
            if (n == 3) begin
                case (op)
                    0: r = {16'd0, fp_add(a[47:0], b[47:0])};
                    1: r = {16'd0, fp_mul(a[47:0], b[47:0])};
                    2: r = {16'd0, fp_div(a[47:0], b[47:0])};
                    3: r = {16'd0, fp_from_fix(a)};
                    4: r = fp_to_fix(a[47:0]);
                    default: r = {63'd0, fp_lt(a[47:0], b[47:0])};
                endcase
                $fwrite(fout, "%h\n", r);
            end
        end
        $fclose(fout);
        $display("DONE");
        $finish;
    end
endmodule

// One block (blk.vh, written by run_rtl.py, names its macros in sound_blocks.vh) stepped from the
// inputs in u.hex, one line per step: "sw u_0 u_1 ... u_{NIN-1}" (hex, fixed point). After
// the last line the last inputs are held until +steps=N. Each step's observed values go
// to y.hex, one line per step. The start state is <block>.start.hex in the working
// directory.
`timescale 1ns/1ps
`include "sound_blocks.vh"
`include "blk.vh"
module tb_pwl_block;
    localparam NIN = `BLK_NIN, NOBS = `BLK_NOBS, NSW = `BLK_NSW;
    localparam NSWA = (NSW > 0) ? NSW : 1;
    reg clk = 0, rst = 1, go = 0;
    reg [NIN*64-1:0] u;
    reg [NSWA-1:0] sw;
    wire ready, err;
    wire [NOBS*64-1:0] y;
    integer fin, fout, steps, n, j, k, got, cycles;
    reg [63:0] word;
    reg more;

    pwl_engine `BLK_PARAMS dut (.clk(clk), .rst(rst), .go(go), .u(u), .sw(sw),
                                .ready(ready), .y_out(y), .err(err));

    always #5 clk = ~clk;

    task read_line;
        begin
            got = $fscanf(fin, "%h", word);
            if (got == 1) begin
                sw = word[NSWA-1:0];
                for (j = 0; j < NIN; j = j + 1) begin
                    got = $fscanf(fin, "%h", word);
                    u[j*64 +: 64] = word;
                end
            end else more = 0;
        end
    endtask

    initial begin
        if (!$value$plusargs("steps=%d", steps)) steps = -1;
        fin = $fopen("u.hex", "r");
        fout = $fopen("y.hex", "w");
        more = 1; u = 0; sw = 0; cycles = 0;
        read_line;
        repeat (2) @(posedge clk);
        rst <= 0;
        @(posedge clk);
        n = 0;
        while (more || (steps >= 0 && n < steps)) begin
            if (steps >= 0 && n >= steps) more = 0;
            else begin
                go <= 1;
                @(posedge clk);
                go <= 0;
                @(posedge clk);
                while (!ready) begin @(posedge clk); cycles = cycles + 1; end
                for (k = 0; k < NOBS; k = k + 1) $fwrite(fout, "%h%s", y[k*64 +: 64], k == NOBS - 1 ? "\n" : " ");
                if (err) begin $display("FAIL: engine error at step %0d", n); $finish; end
                n = n + 1;
                if (more) read_line;
            end
        end
        $fclose(fout);
        $display("steps %0d cycles %0d", n, cycles);
        $display("DONE");
        $finish;
    end
endmodule

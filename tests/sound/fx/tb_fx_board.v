// The board (rtl/sound/fx_board.v) on a scenario: the pins of each sample from +PINS (one hex
// byte a line), the test currents from +PROBES (optional: three hex words a line: the
// mixer's, the filter's index, the filter's), every core's output ports after each sample to
// +OUT (one line a sample: the ports in hex, fx_gen.vh's order), and the clocks each sample
// took.
`timescale 1ns/1ps
`default_nettype none
`include "fx_gen.vh"

module tb_fx_board;
    reg clk = 1'b0;
    always #4 clk = !clk;

    reg rst = 1'b1, step = 1'b0, noise_en = 1'b0;
    reg [7:0] pins = 8'd0;
    reg signed [51:0] probe_m = 0;
    reg [6*52-1:0] probe_f = 0;
    wire ready;
    wire signed [51:0] p5;
    wire [`FX_NOUT_ALL*52-1:0] outs;
    wire [15:0] cycles;
    fx_board dut (.clk(clk), .rst(rst), .step(step), .pins(pins), .noise_en(noise_en),
                  .probe_m(probe_m), .probe_f(probe_f), .ready(ready), .p5(p5), .outs(outs),
                  .cycles(cycles));

    reg [7:0] pin_mem [0:2000000];
    reg [103:0] probe_mem [0:2000000];
    integer n, i, j, fo, has_probe;
    reg [1023:0] pin_file, out_file, probe_file;
    reg [103:0] pr;
    initial begin
        if (!$value$plusargs("N=%d", n)) n = 10;
        if (!$value$plusargs("PINS=%s", pin_file)) $fatal(1, "+PINS");
        if (!$value$plusargs("OUT=%s", out_file)) $fatal(1, "+OUT");
        has_probe = $value$plusargs("PROBES=%s", probe_file);
        noise_en = $test$plusargs("NOISE");
        $readmemh(pin_file, pin_mem);
        if (has_probe) $readmemh(probe_file, probe_mem);
        fo = $fopen(out_file, "w");
        pins = pin_mem[0];
        @(posedge clk); @(posedge clk);
        rst <= 1'b0;
        @(posedge clk);
        for (i = 0; i < n; i = i + 1) begin
            pins <= pin_mem[i];
            if (has_probe) begin
                pr = probe_mem[i];
                probe_m <= pr[103:52];
                probe_f <= {6{52'd0}};
                for (j = 0; j < 6; j = j + 1)
                    if (pr[51:48] == j + 1) probe_f[j*52 +: 52] <= {{4{pr[47]}}, pr[47:0]};
            end
            while (!ready) @(posedge clk);         // the noise's first value, at power-on
            step <= 1'b1;
            @(posedge clk);
            step <= 1'b0;
            @(posedge clk);
            while (!ready) @(posedge clk);
            for (j = 0; j < `FX_NOUT_ALL; j = j + 1)
                $fwrite(fo, "%013h ", outs[j*52 +: 52]);
            $fwrite(fo, "%0d\n", cycles);
        end
        $fclose(fo);
        $finish;
    end
endmodule

`default_nettype wire

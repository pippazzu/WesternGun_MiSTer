// The sound board on one scenario: pins.hex has the connector's pins per sample (one hex
// byte per line, bit i = pin 6 + i), the first line also at power-on. +noise=0 turns the
// noise off (the scenarios without noise). Each sample's probes go to probes.hex, one line
// each, in run_rtl.PROBES's order. Each block starts from <block>.start.hex here.
`timescale 1ns/1ps
module tb_wnr00001_sound;
    localparam NPROBE = 22;
    reg clk = 0, rst = 1, step = 0;
    reg [7:0] pins;
    reg noise_en;
    wire ready, err;
    wire [NPROBE*64-1:0] probes;
    integer fin, fout, n, k, got, noise, cycles, t0;
    reg [7:0] b;

    wnr00001_sound dut (.clk(clk), .rst(rst), .step(step), .pins(pins), .noise_en(noise_en),
                        .ready(ready), .probes(probes), .err(err));

    always #5 clk = ~clk;

    initial begin
        if (!$value$plusargs("noise=%d", noise)) noise = 1;
        noise_en = noise != 0;
        fin = $fopen("pins.hex", "r");
        fout = $fopen("probes.hex", "w");
        got = $fscanf(fin, "%h\n", b);
        pins = b;
        repeat (2) @(posedge clk);
        rst <= 0;
        @(posedge clk);
        n = 0; cycles = 0;
        while (got == 1) begin
            pins <= b;
            step <= 1;
            @(posedge clk);
            step <= 0;
            @(posedge clk);
            while (!ready) begin @(posedge clk); cycles = cycles + 1; end
            for (k = 0; k < NPROBE; k = k + 1)
                $fwrite(fout, "%h%s", probes[k*64 +: 64], k == NPROBE - 1 ? "\n" : " ");
            if (err) begin $display("FAIL: engine error at sample %0d", n); $finish; end
            n = n + 1;
            got = $fscanf(fin, "%h\n", b);
        end
        $fclose(fout);
        $display("samples %0d cycles %0d", n, cycles);
        $display("DONE");
        $finish;
    end
endmodule

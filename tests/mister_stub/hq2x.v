// SPDX-License-Identifier: GPL-3.0-or-later
// Simulation stand-in for the framework's Hq2x (mister/sys/hq2x.sv), which
// Icarus cannot elaborate, for tests/tb_westerngun_emu.v only. The
// scandoubler's timing does not depend on it; its pixels come out black, so
// the testbench measures only the timing of the scandoubled output.
`timescale 1ns/1ps

module Hq2x #(parameter LENGTH = 768, parameter HALF_DEPTH = 0) (
    input  wire             clk,
    input  wire             ce_in,
    input  wire [DWIDTH:0]  inputpixel,
    input  wire             mono,
    input  wire             disable_hq2x,
    input  wire             reset_frame,
    input  wire             reset_line,
    input  wire             ce_out,
    input  wire [1:0]       read_y,
    input  wire             hblank,
    output wire [DWIDTH:0]  outpixel
);
    localparam DWIDTH = HALF_DEPTH ? 11 : 23;
    assign outpixel = {(DWIDTH + 1){1'b0}};
endmodule

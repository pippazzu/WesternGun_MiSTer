// SPDX-License-Identifier: GPL-3.0-or-later
// Simulation stand-in for mister/rtl/pll.v, for tests/tb_westerngun_emu.v
// only: outclk_0 at the PLL's 57.25 MHz (period 17.467 ns), outclk_1 at its
// 119.27 MHz (8.384 ns).
`timescale 1ns/1ps

module pll (
    input  wire refclk,
    input  wire rst,
    output reg  outclk_0 = 1'b0,
    output reg  outclk_1 = 1'b0
);
    always #8.7336 outclk_0 = ~outclk_0;
    always #4.1921 outclk_1 = ~outclk_1;
endmodule

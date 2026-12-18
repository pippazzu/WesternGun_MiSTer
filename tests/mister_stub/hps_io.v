// SPDX-License-Identifier: GPL-3.0-or-later
// Simulation stand-in for Template_MiSTer's hps_io (mister/sys/hps_io.sv), for
// tests/tb_westerngun_emu.v only. It has the ports mister/WesternGun.sv uses;
// the testbench sets the outputs through the registers below, as the HPS
// would through the real module.
`timescale 1ns/1ps

module hps_io #(
    parameter CONF_STR = ""
) (
    input  wire         clk_sys,
    inout  wire [45:0]  HPS_BUS,
    inout  wire [35:0]  EXT_BUS,
    inout  wire [21:0]  gamma_bus,

    output wire         forced_scandoubler,
    output wire [1:0]   buttons,
    output wire [127:0] status,
    input  wire [15:0]  status_menumask,

    output wire         ioctl_download,
    output wire [15:0]  ioctl_index,
    output wire         ioctl_wr,
    output wire [26:0]  ioctl_addr,
    output wire [7:0]   ioctl_dout,
    input  wire         ioctl_wait,

    output wire [31:0]  joystick_0,
    output wire [31:0]  joystick_1
);
    reg         forced_scandoubler_r = 1'b0;
    reg [127:0] status_r = 128'd0;
    reg         ioctl_download_r = 1'b0, ioctl_wr_r = 1'b0;
    reg [26:0]  ioctl_addr_r = 27'd0;
    reg [7:0]   ioctl_dout_r = 8'd0;
    reg [31:0]  joystick_0_r = 32'd0, joystick_1_r = 32'd0;

    assign forced_scandoubler = forced_scandoubler_r;
    assign buttons        = 2'b00;
    assign status         = status_r;
    assign ioctl_download = ioctl_download_r;
    assign ioctl_index    = 16'd0;
    assign ioctl_wr       = ioctl_wr_r;
    assign ioctl_addr     = ioctl_addr_r;
    assign ioctl_dout     = ioctl_dout_r;
    assign joystick_0     = joystick_0_r;
    assign joystick_1     = joystick_1_r;

    // gamma table off, as hps_io leaves it until the HPS loads one
    assign gamma_bus[20:0] = {clk_sys, 20'd0};
endmodule

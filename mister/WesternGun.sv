//============================================================================
//  Western Gun (Taito, 1975) for MiSTer, on MiSTer-devel's Template_MiSTer
//  framework (sys/ is the template's, unchanged, at the commit in
//  TEMPLATE_REVISION).
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 3 of the License, or (at your option)
//  any later version.
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//============================================================================
//
// Only the framework parts are here: hps_io (OSD, controls, ROM download),
// the PLL and arcade_video. The core, with the P-ROM download, inputs, video
// and sound, is rtl/mister/westerngun_core.v (docs/MISTER_CORE.md).
//
// Clock. clk_sys is 57.25 MHz (rtl/pll), four times the board's 14.314 MHz
// crystal as closely as an integer PLL can (50 MHz x 229 / 200, 105 ppm low).
// clk_snd, the sound board's engine clock, is 119.27 MHz from the same VCO
// (50 MHz x 229 / 8 / 12).
// The board's raster runs at its own rates: 455 pixels a line (15.73 kHz),
// 262 lines (60.03 Hz).

module emu
(
	`include "sys/emu_ports.vh"
);

///////// Ports this core does not use /////////

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = '0;

assign VGA_F1 = 0;
assign VGA_SCALER  = 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

assign LED_DISK = 0;
assign LED_POWER = 0;
assign BUTTONS = 0;

///////// Aspect ratio /////////

// The cabinet's monitor stands landscape: a 4:3 picture, no
// rotation
wire [1:0] ar = status[122:121];

assign VIDEO_ARX = (!ar) ? 12'd4 : (ar - 1'd1);
assign VIDEO_ARY = (!ar) ? 12'd3 : 12'd0;

///////// OSD /////////

// The board has no DIP switches and no reset line. The playing time is the
// pot on the board (manual page 6). Picture, Levels, Brightness and H sync are
// the core's display choices, not original circuitry (rtl/mister/westerngun_core.v):
// the screen's green tint, the grey curve, its scale, and where H sync sits in
// the blanking. There are no scandoubler effects; forced_scandoubler (MiSTer.ini,
// for VGA monitors) still doubles the line rate.
`include "build_id.v"
localparam CONF_STR = {
	"WesternGun;;",
	"-;",
	"O[122:121],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
	"O[15],Picture,Green,Grey;",
	"O[11],Levels,Lifted,Linear;",
	"O[14:13],Brightness,100%,90%,75%,60%;",
	"O[12],H sync,Standard,Board;",
	"-;",
	"O[10:8],Playing time,180 s (factory),130 s,150 s,200 s,230 s;",
	"-;",
	"J1,Fire,Gun up,Gun down,Start,Coin;",
	"jn,A,X,B,Start,Select;",
	"V,v",`BUILD_DATE
};

wire         forced_scandoubler;
wire   [1:0] buttons;
wire [127:0] status;
wire  [21:0] gamma_bus;

wire         ioctl_download;
wire  [15:0] ioctl_index;
wire         ioctl_wr;
wire  [26:0] ioctl_addr;
wire   [7:0] ioctl_dout;

wire  [31:0] joystick_0, joystick_1;

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),
	.gamma_bus(gamma_bus),

	.forced_scandoubler(forced_scandoubler),

	.buttons(buttons),
	.status(status),
	.status_menumask(16'd0),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_wait(1'b0),

	.joystick_0(joystick_0),
	.joystick_1(joystick_1)
);

///////// Clock /////////

wire clk_sys, clk_snd;
pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_sys),
	.outclk_1(clk_snd)
);

///////// Core /////////

wire        ce_pix, hs, vs, hb, vb;
wire  [7:0] grey, red, blue;
wire signed [15:0] audio;

// the P-ROM drafts, written here by scripts/make_roms.py before the compile
// the sound board on its fixed-point cores (SOUND_ENGINE = 1), in clk_snd
westerngun_core #(.CLK_HZ(57_250_000), .PROM_INIT("westerngun_proms.hex"),
                  .SOUND_ENGINE(1), .SND_HZ(119_270_833)) westerngun_core
(
	.clk(clk_sys),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index[7:0]),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),

	.joystick_0(joystick_0),
	.joystick_1(joystick_1),
	.status(status),

	.ce_out(ce_pix),
	.grey(grey),
	.red(red),
	.blue(blue),
	.hs(hs),
	.vs(vs),
	.hb(hb),
	.vb(vb),
	.audio(audio),
	.clk_snd(clk_snd)
);

///////// Audio /////////

// The sound board's pin 5, 16-bit signed, mono to both (rtl/mister/westerngun_sound.v)
assign AUDIO_S = 1;
assign AUDIO_L = audio;
assign AUDIO_R = audio;
assign AUDIO_MIX = 0;

///////// Video /////////

// 374 active pixels a line, 246 lines
arcade_video #(.WIDTH(380), .DW(24)) arcade_video
(
	.clk_video(clk_sys),
	.ce_pix(ce_pix),

	.RGB_in({red, grey, blue}),
	.HBlank(hb),
	.VBlank(vb),
	.HSync(hs),
	.VSync(vs),

	.CLK_VIDEO(CLK_VIDEO),
	.CE_PIXEL(CE_PIXEL),
	.VGA_R(VGA_R),
	.VGA_G(VGA_G),
	.VGA_B(VGA_B),
	.VGA_HS(VGA_HS),
	.VGA_VS(VGA_VS),
	.VGA_DE(VGA_DE),
	.VGA_SL(VGA_SL),

	.fx(3'd0),                     // no scandoubler effects
	.forced_scandoubler(forced_scandoubler),
	.gamma_bus(gamma_bus)
);

// The user LED shows the ROM download
assign LED_USER = ioctl_download;

endmodule

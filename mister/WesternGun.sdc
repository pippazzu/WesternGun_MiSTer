derive_pll_clocks
derive_clock_uncertainty

# core specific constraints. Every path of the board runs on clk_sys
# (57.25 MHz) in one clock; the sound board's engine on clk_snd (119.27 MHz,
# the same PLL). The two clocks meet only in rtl/mister/westerngun_sound.v's
# synchronisers (registers named cdc_*), whose sources hold still for many
# clocks of both: the pins and the reset into clk_snd, a 192 kHz sample (and
# its toggle) into clk_sys.
set_false_path -to [get_registers {*westerngun_sound:sound|*cdc_*}]

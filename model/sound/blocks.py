"""The analogue blocks of WNR00001 as small circuits.

Each builder mirrors one section of docs/trace/WNR00001_TRACE.md (and of
tests/spice/wnr00001.cir); node names are the trace's net names without the block
prefix (the ringing filters keep their own name as a prefix, '<filter>.<net>'). Where
the model is coarser than the SPICE reference, the comment says how.

Blocks connect through ideal voltage sources: an LM3900 output is stiff while it
sources or sinks less than its pull-down takes, so a block driven by one sees it as a
source. The footstep filters' couplings ask more than that, so those filters and their
bus are one block (footstep_filters). Everything after the amplifiers (couplings,
mixer, shot VCA, switches, output) is one circuit, because those parts load each other.
"""
from .circuit import GROUND, Circuit, NortonAmp
from . import parts as P


def _amp(inm, out, v_supply):
    return NortonAmp(inm=inm, out=out, **P.norton_amp_constants(v_supply))


# ---- sections 1, 2 and 6: ringing filters --------------------------------------------

# Bridged-T values per filter: (outer caps, centre cap); all have 100 k + 100 k.
FILTERS = {
    "fsl_a": (2200e-12, 2200e-12),   # footsteps left,  IC3 amp 2, VR4 fixed 10 k
    "fsl_b": (1000e-12, 2200e-12),   # footsteps left,  IC3 amp 1, VR3 fixed 10 k
    "fsr_a": (2200e-12, 2200e-12),   # footsteps right, IC3 amp 3, VR2
    "fsr_b": (1000e-12, 2200e-12),   # footsteps right, IC3 amp 4, VR1
    "pon": (0.033e-6, 2200e-12),     # IC4 amp 3, VR5
    "rock": (470e-12, 0.01e-6),      # IC4 amp 4, VR6
}


FOOTSTEPS = ("fsl_a", "fsl_b", "fsr_a", "fsr_b")


def _add_ringing_filter(c, name, r_ground, v_amp):
    """LM3900 with a bridged-T in its feedback, added to circuit c. Nodes are
    '<name>.<net>': inverting input '<name>.sum', output '<name>.out'.

    Input set each step: '<name>.ttl' = level of the TTL output driving the clamp diode
    (74107 Q or /Q, or a 7414 output). While it is low the 1S2075 conducts, holds 'sum'
    and pushes the amplifier output up; while it is high the diode is reverse-biased.
    The + input (560 k from Vcc) only biases the amplifier: a constant mirrored current,
    '<name>.mirror'. Returns the start values of both inputs.
    """
    c_outer, c_mid = FILTERS[name]
    n = lambda net: f"{name}.{net}"
    c.resistor(n("sum"), n("rm"), 100e3)
    c.resistor(n("rm"), n("out"), 100e3)
    c.capacitor(n("sum"), n("cm"), c_outer)
    c.capacitor(n("cm"), n("out"), c_outer)
    c.capacitor(n("rm"), n("cm"), c_mid)
    c.resistor(n("cm"), GROUND, r_ground)
    c.isource(n("mirror"), n("sum"))
    c.norton(n("amp"), _amp(n("sum"), n("out"), v_amp))
    c.vsource(n("ttl"), n("ttl_drv"))
    c.resistor(n("ttl_drv"), n("ttl"), P.TTL_R_OUT)
    c.diode(n("sum"), n("ttl"), vt=P.VT, **P.D1S2075)
    mirror = P.NORTON_MIRROR_GAIN * P.mirror_input(P.VCC, 560e3)
    return {n("mirror"): mirror, n("ttl"): P.TTL_HIGH}


def ringing_filter(dt, name, r_ground, v_amp):
    """One ringing filter on its own (pon, rock; and every filter for small-signal
    checks). Its output load is left to the output network: the load (0.1 uF + 47 k)
    never draws more than the amplifier's 1.3 mA pull-down sinks, so the output stays
    stiff."""
    c = Circuit(dt)
    return c.start(_add_ringing_filter(c, name, r_ground, v_amp))


def footstep_filters(dt, r_ground: dict, v_amp):
    """The four footstep filters with their output couplings (3.3 k + 0.1 uF each) into
    the footstep bus 'fs_bus', and the bus's 220 k into the mixer base 'mix_b'.

    They are one circuit because the coupling loads the outputs beyond what the stiff-
    output shortcut allows: when a step releases a filter, its output falls about 6 V in
    0.2 ms, the coupling capacitor holds its charge, and the 3.3 k then returns about
    1.4 mA into the output. That is more than the 1.3 mA pull-down sinks, so the output
    PNP takes over and the output stops near 0.7 V (as in SPICE) instead of falling to
    0 V. How much more depends on the other filters, because the same step clamps the
    side's other filter, whose output rises at the same time.

    Input set each step: 'mix_b', the mixer base voltage from the output network's
    previous step. The bus meets the rest of the board only through 220 k, and both
    sides of it are low-impedance (the bus about 1 k through the other couplings, the
    base a few k), so one step of delay there changes nothing measurable.
    """
    c = Circuit(dt)
    start = {"mix_b": 0.0}
    for name in FOOTSTEPS:
        start.update(_add_ringing_filter(c, name, r_ground[name], v_amp))
        c.resistor(f"{name}.out", f"{name}.o1", 3.3e3)
        c.capacitor(f"{name}.o1", "fs_bus", 0.1e-6)
    c.resistor("fs_bus", "mix_b", 220e3)
    c.vsource("mix_b", "mix_b")
    return c.start(start)


# ---- section 4: shot noise amplifier (IC4 amp 1) ----------------------------------------

def noise_amplifier(dt, vr8, v_amp, noise_c_dc):
    """Inverting amplifier for the noise: noise_c -> 0.1 uF -> VR8 -> 'sum', 1 M feedback.
    Input 'noise_c' (voltage source) is the noise transistor's collector."""
    c = Circuit(dt)
    c.vsource("noise_c", "noise_c")
    c.capacitor("noise_c", "c1", 0.1e-6)
    c.resistor("c1", "sum", vr8)
    c.resistor("sum", "out", 1e6)
    c.isource("mirror", "sum")
    c.norton("amp", _amp("sum", "out", v_amp))
    mirror = P.NORTON_MIRROR_GAIN * P.mirror_input(P.VCC, 2.2e6)
    return c.start({"noise_c": noise_c_dc, "mirror": mirror})


# ---- section 5: scream oscillator (IC4 amp 2) -------------------------------------------

def scream_oscillator(dt, vr7, v_amp, v_switch, noise_c_dc):
    """Relaxation oscillator: positive feedback through 1 M into the + input ('p'),
    delayed negative feedback through 100 k / 1000 pF / 560 k into the - input ('m').
    Also holds the output's coupling into IC5 switch B ('sw_b_in'), whose protection
    diodes clamp it on every edge: the current they pass returns through the amplifier's
    output, which shapes the edges (the output network takes 'sw_b_in' as its source).

    The + input is the LM3900's current mirror: a diode-connected transistor ('p' to
    ground) whose current the mirror copies out of the - input. Everything that flows
    into 'p' (2.2 M from Vcc, 1 M from the output, the noise through 0.1 uF and VR7)
    reaches that diode, so the mirrored current is the sum of those resistor currents:
    one VCCS per resistor. The mirror's output transistor saturates when 'm' falls below
    'p' by a junction drop (its collector-base diode).
    """
    g = P.NORTON_MIRROR_GAIN
    c = Circuit(dt)
    c.vsource("vcc", "vcc")
    c.vsource("vsw", "vsw")
    c.vsource("noise_c", "noise_c")
    c.capacitor("noise_c", "c1", 0.1e-6)
    feeds = {"vcc": 2.2e6, "out": 1e6, "c1": vr7}        # resistors into the + input
    for node, r in feeds.items():
        c.resistor(node, "p", r)
        c.vccs("m", GROUND, node, "p", g / r)           # mirrored, out of the - input
    c.diode("p", GROUND, P.NORTON_IS / g, 1.0, P.VT)      # mirror input: Ic (1 + 2/BF)
    c.diode("p", "m", P.NORTON_IS, 1.0, P.VT)             # mirror output's B-C junction
    c.resistor("out", "rc", 100e3)
    c.capacitor("rc", GROUND, 1000e-12)
    c.resistor("rc", "m", 560e3)
    c.norton("amp", _amp("m", "out", v_amp))
    # coupling into IC5 B; the diodes clamp this capacitor far faster than one step,
    # so it uses backward Euler (circuit.py)
    c.capacitor("out", "sw_b_in", 0.1e-6, rule="be")
    c.diode("sw_b_in", "vsw", vt=P.VT, **P.SW_DIODE)
    c.diode(GROUND, "sw_b_in", vt=P.VT, **P.SW_DIODE)
    return c.start({"vcc": P.VCC, "vsw": v_switch, "noise_c": noise_c_dc})


# ---- sections 4, 5, 7: couplings, shot VCA, switches, mixer, output ----------------------

def output_network(dt, rload, v_switch, c_mixc_on_base=False):
    """Everything after the amplifiers.

    Voltage sources (set each step): the footstep bus 'fs_bus' (footstep block), the pon
    and rock filter outputs 'pon', 'rock', the shot amplifier output 'gun_amp', the scream
    coupling 'sw_b_in' (oscillator block), the main board's cactus output 'pin9_drv' (TTL
    level, behind 50 ohm), and the supplies.
    Switches: 'sw_a' (IC5 A, shot envelope), 'sw_b' (IC5 B, scream), 'sw_d' (IC5 D, mute).
    """
    c = Circuit(dt)
    for s in ("v5", "v15", "vsw", "fs_bus", "pon", "rock", "gun_amp", "sw_b_in", "pin9_drv"):
        c.vsource(s, s)

    # 7: footstep bus into the mixer base (the couplings onto the bus are in the
    # footstep block)
    c.resistor("fs_bus", "mix_b", 220e3)
    # 6: pon and rock, 0.1 uF + 47 k each
    for f in ("pon", "rock"):
        c.capacitor(f, f + "_o1", 0.1e-6)
        c.resistor(f + "_o1", "mix_b", 47e3)

    # 4: shot envelope and VCA
    c.resistor("v5", "sw_a_in", 2.2e3)
    c.switch("sw_a", "sw_a_in", "env", P.SW_RON)
    c.capacitor("env", GROUND, 4.7e-6)
    c.resistor("env", GROUND, 47e3)
    c.resistor("env", "tr4_b", 220e3)
    c.resistor("tr4_b", GROUND, 82e3)
    c.capacitor("tr4_b", GROUND, 2200e-12)
    c.capacitor("gun_amp", "gun_c2", 0.1e-6)
    c.resistor("gun_c2", "tr4_b", 47e3)
    c.resistor("env", "tr4_c", 4.7e3)
    c.npn("tr4_c", "tr4_b", GROUND, vt=P.VT, **P.Q2SC458)
    c.capacitor("tr4_c", "gun_o1", 1e-6)
    c.resistor("gun_o1", "mix_b", 47e3)

    # 5: scream path through IC5 B (the coupling capacitor and the input-side diodes
    # are in the oscillator block, which drives 'sw_b_in')
    c.switch("sw_b", "sw_b_in", "sw_b_out", P.SW_RON)
    c.resistor("sw_b_out", "mix_b", 220e3)
    c.diode("sw_b_out", "vsw", vt=P.VT, **P.SW_DIODE)
    c.diode(GROUND, "sw_b_out", vt=P.VT, **P.SW_DIODE)

    # 7: mixer TR3 and output
    c.resistor("v15", "mix_b", 390e3)
    c.resistor("mix_b", GROUND, 150e3)
    mix_b_int = c.npn("mix_c", "mix_b", "mix_e", vt=P.VT, **P.Q2SC458)
    # TR3's collector-base junction at its operating point (Vcb = 7.94 - 3.43 V): through
    # the stage's gain it sets part of the output's upper corner. The model's other
    # transistor capacitances change no feature measurably and are left out.
    c_bc = P.junction_cap(P.Q2SC458_CJC, P.Q2SC458_VJC, P.Q2SC458_MJC, 7.94 - 3.43)
    c.capacitor(mix_b_int, "mix_c", c_bc)
    c.resistor("v15", "mix_c", 5.6e3)
    c.capacitor("mix_b" if c_mixc_on_base else "mix_c", GROUND, 0.022e-6)
    c.capacitor("mix_e", GROUND, 22e-6)
    c.resistor("mix_e", GROUND, 2.2e3)
    c.capacitor("mix_c", "out_c1", 10e-6)
    c.resistor("out_c1", "p5", 22e3)
    c.resistor("p5", GROUND, rload)
    c.resistor("pin9_drv", "pin9", P.TTL_R_OUT)
    c.capacitor("pin9", "cac_c1", 10e-6)
    c.resistor("cac_c1", "p5", 15e3)
    c.resistor("p5", "sw_d_in", 2.2e3)
    c.switch("sw_d", "sw_d_in", GROUND, P.SW_RON)
    c.diode("sw_d_in", "vsw", vt=P.VT, **P.SW_DIODE)
    c.diode(GROUND, "sw_d_in", vt=P.VT, **P.SW_DIODE)

    # test input (not on the board): current into the mixer base, for small-signal checks
    c.isource("probe", GROUND, "mix_b")
    return c

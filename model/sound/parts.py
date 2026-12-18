"""Part constants of the stepped model.

Every value mirrors the SPICE stand-in in tests/spice/models.lib, so the model and the
reference describe the same parts. Where the model reduces a part (the LM3900 above all)
the reduced constants are derived here from those stand-in parameters, with the
derivation next to them.
"""
import math

VT = 0.025865          # thermal voltage at 27 C (SPICE default temperature)

# ---- supplies and TTL ----------------------------------------------------------------
VCC = 5.0              # the sheet's "Vcc" and pin 3
V15 = 15.0             # pin 4
TTL_LOW, TTL_HIGH, TTL_R_OUT = 0.2, 3.4, 50.0

# ---- discrete semiconductors (models.lib) -----------------------------------------------
D1S2075 = dict(IS=2.52e-9, N=1.752)
Q2SC458 = dict(IS=2e-14, BF=180.0, BR=4.0, VAF=100.0, IKF=0.1, RB=50.0)   # RC (1 ohm) left out
Q2SC458_CJC, Q2SC458_VJC, Q2SC458_MJC = 4e-12, 0.7, 0.33   # collector-base junction

# ---- MM5616 ---------------------------------------------------------------------------
SW_RON = 500.0         # sw_ron in models.lib
SW_DIODE = D1S2075     # its protection diodes use the same diode model


# ---- LM3900 ---------------------------------------------------------------------------
# Stand-in transistors: QNORN IS=1e-14 BF=150 VAF=75 (BR at SPICE's default, 1); gain
# stage loaded by 200 uA; Darlington follower with a 1.3 mA pull-down.
NORTON_IS = 1e-14
NORTON_BF = 150.0
NORTON_BR = 1.0
NORTON_VAF = 75.0
NORTON_IC0 = 200e-6
NORTON_PULLDOWN = 1.3e-3
NORTON_CC_FIXED = 3e-12          # compensation capacitor, gain node to inverting input
NORTON_CJC, NORTON_VJC, NORTON_MJC = 0.3e-12, 0.75, 0.33   # gain transistor's B-C junction (SPICE defaults for VJC, MJC)


def vbe(current, IS=NORTON_IS):
    """Base-emitter voltage of a stand-in transistor carrying `current`."""
    return VT * math.log(current / IS)


# Inverting input: base of the gain transistor at its 200 uA operating point (about
# 0.613 V); used where a block needs the input voltage.
NORTON_VBE0 = vbe(NORTON_IC0)
# The gain transistor's collector-base junction sits in parallel with the compensation
# capacitor. Its capacitance is taken at the filters' operating point: collector at
# output (2.44 V) + one Darlington drop, base at NORTON_VBE0.
def junction_cap(c0, vj, m, v_reverse):
    """Depletion capacitance of a reverse-biased junction (SPICE's formula)."""
    return c0 / (1 + v_reverse / vj) ** m


# Output limits: two Vbe below the supply (Darlington at the 1.3 mA pull-down; the
# first transistor carries 1.3 mA / BF); the sink brings it practically to ground.
NORTON_DROP = vbe(NORTON_PULLDOWN) + vbe(NORTON_PULLDOWN / NORTON_BF)   # ~1.19 V
# Sinking: below the Darlington's range the output PNP (stand-in QNORP, IS=1e-14 BF=50)
# holds the output one Veb above the gain node. The 1.3 mA pull-down and the 200 uA load
# are soft-limited as tanh(v / 0.1 V) in models.lib.
NORTON_PNP_IS = 1e-14
NORTON_PNP_BF = 50.0
NORTON_V_SOFT = 0.1
NORTON_CC = NORTON_CC_FIXED + junction_cap(NORTON_CJC, NORTON_VJC, NORTON_MJC,
                                            2.44 + NORTON_DROP - NORTON_VBE0)   # ~3.18 pF
# Mirror on the non-inverting input: diode-connected transistor + output transistor;
# both bases are fed from the input current, so the output gets 1 / (1 + 2/BF) of it.
NORTON_MIRROR_GAIN = 1.0 / (1.0 + 2.0 / NORTON_BF)


def mirror_input(v_source, r_source, iterations=8):
    """Current into a non-inverting input fed from v_source through r_source.
    The input is a diode, so its voltage depends (weakly) on the current."""
    i = (v_source - 0.6) / r_source
    for _ in range(iterations):
        i = (v_source - vbe(i)) / r_source
    return i


def norton_amp_constants(v_supply):
    """Keyword arguments for circuit.NortonAmp (inm/out nodes added by the caller)."""
    return dict(IS=NORTON_IS, BF=NORTON_BF, BR=NORTON_BR, VAF=NORTON_VAF, i_load=NORTON_IC0,
                v_supply=v_supply, drop=NORTON_DROP, vt=VT,
                pnp_is=NORTON_PNP_IS, pnp_bf=NORTON_PNP_BF,
                i_pulldown=NORTON_PULLDOWN, v_soft=NORTON_V_SOFT, cc=NORTON_CC)


# ---- 74121 ----------------------------------------------------------------------------
R_INT_74121 = 2e3      # internal timing resistor between pins 9 and 11


def one_shot_width(r_ext, c_ext):
    """Datasheet timing equation with the drawn resistor on pin 9, in series with Rint."""
    return math.log(2) * (r_ext + R_INT_74121) * c_ext


# ---- noise source (TR1/TR2) -------------------------------------------------------------
# See noise.py. Both numbers come from `python -m model.sound.calibrate_noise`.
NOISE_C_DC = 7.85            # TR2 collector DC (SPICE operating point); only sets the coupling caps' charge
NOISE_DENSITY = 1.1378e-4    # V/sqrt(Hz) above the corner
NOISE_HP_HZ = 789.0          # high-pass corner
NOISE_NT = 5e-6              # time between the reference's noise points (noise_nt in wnr00001.cir)

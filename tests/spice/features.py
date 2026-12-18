"""Feature extraction for the sound reference: levels, frequencies, envelopes, RMS.

Phase is deliberately not compared (by design).
"""
import numpy as np
from scipy.signal import butter, find_peaks, sosfiltfilt, welch


def window(t, v, t0, t1):
    m = (t >= t0) & (t < t1)
    return t[m], v[m]


def peak_freq(tt, x):
    """Frequency of the strongest spectral peak (Hann window, zero-padded to <1 Hz bins,
    parabolic interpolation). Uniform sampling assumed."""
    dt = tt[1] - tt[0]
    n = len(x)
    nfft = 1 << int(np.ceil(np.log2(max(n, 1 / dt))))
    spec = np.abs(np.fft.rfft((x - x.mean()) * np.hanning(n), nfft))
    spec[0] = 0
    k = int(np.argmax(spec))
    if 0 < k < len(spec) - 1:
        a, b, c = np.log(spec[k - 1:k + 2] + 1e-30)
        k = k + 0.5 * (a - c) / (a - 2 * b + c)
    return float(k / (nfft * dt))


def peak_envelope(x):
    """Envelope from the local maxima of |x|, linearly interpolated. Unlike a Hilbert
    envelope it has no artefacts at the ends of the window."""
    a = np.abs(x)
    pk, _ = find_peaks(a)
    if len(pk) < 2:
        return a
    idx = np.concatenate(([0], pk, [len(a) - 1]))
    return np.interp(np.arange(len(a)), idx, a[idx])


def ring(t, v, t0, dur=0.08, hp_hz=150.0):
    """Features of a decaying (or growing) ring that starts at t0.

    Returns the frequency of the strongest spectral peak, peak deviation from
    the settled level, and the envelope decay time constant tau (negative = growing,
    i.e. oscillating) fitted where the envelope is between 70 % and 5 % of its peak.
    """
    tt, vv = window(t, v, t0, t0 + dur)
    settle = np.median(vv[-len(vv) // 5:])
    # The output also returns slowly from its clamped level. A high-pass (default
    # 150 Hz; every resonance on this board is at 249 Hz or above) keeps that step out
    # of the ring; scenarios pass a higher corner for the kHz filters.
    sos = butter(2, hp_hz, "highpass", fs=1 / (tt[1] - tt[0]), output="sos")
    x = sosfiltfilt(sos, vv - settle)
    env = peak_envelope(x)
    ipk = int(np.argmax(env[: len(env) // 2]))
    pk = env[ipk]
    # frequency only over the part of the ring that is above 5 % of its peak
    above = np.nonzero(env > 0.05 * pk)[0]
    i1 = max(above[-1] if len(above) else len(env), ipk + int(0.003 / (tt[1] - tt[0])))
    freq = peak_freq(tt[ipk:i1], x[ipk:i1])
    sel = np.arange(ipk, len(env))
    sel = sel[(env[sel] < 0.7 * pk) & (env[sel] > 0.05 * pk)]
    tau = float("nan")
    if len(sel) > 10:
        slope = np.polyfit(tt[sel], np.log(env[sel]), 1)[0]
        tau = -1 / slope if slope != 0 else float("inf")
    n = len(env)
    late = env[int(0.85 * n):int(0.95 * n)].mean()
    mid = env[int(0.50 * n):int(0.60 * n)].mean()
    return {"freq_hz": float(freq), "peak_v": float(np.max(np.abs(x))),
            "tau_s": float(tau), "late_over_peak": float(late / pk) if pk else 0.0,
            "mid_over_late": float(mid / late) if late else float("inf"),
            "settle_v": float(settle)}


def rms_envelope(t, v, t0, t1, win=0.005):
    """RMS in consecutive windows of the AC part. A 20 Hz high-pass (zero-phase) removes
    DC and slow shifts first; subtracting one mean for the whole span would turn a DC
    step (e.g. a switch closing) into fake RMS."""
    tt, vv = window(t, v, t0, t1)
    sos = butter(2, 20, "highpass", fs=1 / (tt[1] - tt[0]), output="sos")
    vv = sosfiltfilt(sos, vv - vv[0])
    n = int(round(win / (tt[1] - tt[0])))
    m = len(vv) // n
    r = np.sqrt((vv[: m * n].reshape(m, n) ** 2).mean(axis=1))
    return (tt[: m * n : n] - t0 + win / 2), r


def envelope_shape(tc, r):
    """Attack/decay times of an RMS envelope: time to peak, and when it falls to
    -6/-20/-40 dB of the peak after it."""
    ip = int(np.argmax(r))
    pk = r[ip]
    out = {"peak_rms_v": float(pk), "t_peak_s": float(tc[ip])}
    for db in (6, 20, 40):
        lvl = pk * 10 ** (-db / 20)
        after = np.nonzero(r[ip:] < lvl)[0]
        out[f"t_minus{db}db_s"] = float(tc[ip + after[0]]) if len(after) else None
    return out


def spectrum_bands(t, v, t0, t1, edges=(0, 250, 500, 1000, 2000, 4000, 8000, 16000)):
    """Share of signal power per octave band, plus the spectral centroid, both within
    the analysed band (edges[0] to edges[-1]). Content above it (the edges of TTL
    squares, up to the Nyquist frequency) is not audio and depends on how the waveform
    was sampled, so it is left out."""
    tt, vv = window(t, v, t0, t1)
    fs = 1 / (tt[1] - tt[0])
    f, p = welch(vv - vv.mean(), fs=fs, nperseg=min(len(vv), 4096))
    m = (f >= edges[0]) & (f < edges[-1])
    f, p = f[m], p[m]
    tot = p.sum()
    bands = {f"{a}-{b}": float(p[(f >= a) & (f < b)].sum() / tot) for a, b in zip(edges[:-1], edges[1:])}
    return {"band_power_share": bands, "centroid_hz": float((f * p).sum() / tot)}


def square_features(t, v, t0, t1):
    """Frequency, duty cycle and levels of a (roughly) square wave."""
    tt, vv = window(t, v, t0, t1)
    lo, hi = np.percentile(vv, 5), np.percentile(vv, 95)
    th = (lo + hi) / 2
    b = vv > th
    r = np.nonzero(~b[:-1] & b[1:])[0]
    if len(r) < 3:
        return {"freq_hz": 0.0, "duty": float(b.mean()), "low_v": float(lo), "high_v": float(hi)}
    per = np.diff(tt[r])
    return {"freq_hz": float(1 / per.mean()), "freq_spread": float(per.std() / per.mean()),
            "duty": float(b[r[0]:r[-1]].mean()), "low_v": float(lo), "high_v": float(hi)}


def pulse_width(t, v, thr=1.8):
    """Width of the first high pulse of a logic-level waveform."""
    b = v > thr
    r = np.nonzero(~b[:-1] & b[1:])[0]
    f = np.nonzero(b[:-1] & ~b[1:])[0]
    if not len(r):
        return None
    f = f[f > r[0]]
    return float(t[f[0]] - t[r[0]]) if len(f) else None


def resonance(f, h):
    """Peak of a magnitude response |h(f)| and its -3 dB band, with the band edges
    interpolated between frequency points (bin-quantised edges distort a narrow band).
    Returns (f_peak, h_peak, f_low, f_high)."""
    f = np.asarray(f, float)
    h = np.asarray(h, float)
    k = int(np.argmax(h))
    t = h[k] / np.sqrt(2)
    lo = k
    while lo > 0 and h[lo - 1] >= t:
        lo -= 1
    hi = k
    while hi < len(h) - 1 and h[hi + 1] >= t:
        hi += 1
    f_lo = np.interp(t, [h[lo - 1], h[lo]], [f[lo - 1], f[lo]]) if lo > 0 else f[0]
    f_hi = np.interp(t, [h[hi + 1], h[hi]], [f[hi + 1], f[hi]]) if hi < len(h) - 1 else f[-1]
    return float(f[k]), float(h[k]), float(f_lo), float(f_hi)

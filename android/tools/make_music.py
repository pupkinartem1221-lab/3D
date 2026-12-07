"""Синтез «эпичной» музыки для заставки (без сторонних сэмплов):
 intro_load.wav — бесшовная петля для экрана загрузки (тёмный дрон + пульс «сердца» + тиканье);
 intro_cine.wav — 12 с: нарастание струнных, ускоряющиеся барабаны, «BRAAM» на 7.0 с, хвост.
python3 make_music.py <out_dir>
"""
import sys, os
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
rng = np.random.default_rng(7)
out_dir = sys.argv[1] if len(sys.argv) > 1 else "."


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def saw(freq, sec, detune=0.0, harmonics=40, phase=0.0):
    t = t_axis(sec)
    f = freq * (1 + detune)
    y = np.zeros_like(t)
    for k in range(1, harmonics + 1):
        if f * k > SR / 2.2:
            break
        y += np.sin(2 * np.pi * f * k * t + phase * k) / k
    return y * 0.6


def lowpass(x, fc, order=2):
    b, a = signal.butter(order, min(fc, SR / 2.1) / (SR / 2), "low")
    return signal.lfilter(b, a, x)


def highpass(x, fc, order=2):
    b, a = signal.butter(order, fc / (SR / 2), "high")
    return signal.lfilter(b, a, x)


def sweep_lp(x, f0, f1):
    """Фильтр с «открывающейся» частотой среза (блоками)."""
    n = len(x)
    out = np.zeros(n)
    blk = 1024
    zi = None
    for i in range(0, n, blk):
        fc = f0 * (f1 / f0) ** (i / n)
        b, a = signal.butter(2, min(fc, SR / 2.1) / (SR / 2), "low")
        if zi is None:
            zi = signal.lfilter_zi(b, a) * 0
        out[i:i + blk], zi = signal.lfilter(b, a, x[i:i + blk], zi=zi)
    return out


def env_adsr(n, a, d, s, r):
    e = np.ones(n) * s
    na, nd, nr = int(a * SR), int(d * SR), int(r * SR)
    e[:na] = np.linspace(0, 1, na)
    e[na:na + nd] = np.linspace(1, s, nd)
    if nr:
        e[-nr:] *= np.linspace(1, 0, nr)
    return e


def taiko(sec=1.2, f0=95, f1=42, gain=1.0):
    t = t_axis(sec)
    f = f1 + (f0 - f1) * np.exp(-t * 18)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t * 5.5)
    skin = lowpass(rng.standard_normal(len(t)), 900) * np.exp(-t * 40) * 0.6
    return (body + skin) * gain


def boom(sec=4.0):
    t = t_axis(sec)
    f = 28 + 40 * np.exp(-t * 6)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-t * 1.1) * 1.2


def crash(sec=4.0):
    t = t_axis(sec)
    n = highpass(rng.standard_normal(len(t)), 3500)
    return n * np.exp(-t * 1.5) * 0.35


def reverb_ir(sec=2.8, decay=2.3):
    t = t_axis(sec)
    ir_l = rng.standard_normal(len(t)) * np.exp(-t * decay)
    ir_r = rng.standard_normal(len(t)) * np.exp(-t * decay)
    ir_l = lowpass(ir_l, 6000)
    ir_r = lowpass(ir_r, 6000)
    ir_l[0] = ir_r[0] = 0
    return ir_l / np.sqrt(np.sum(ir_l ** 2)), ir_r / np.sqrt(np.sum(ir_r ** 2))


def add(buf, x, at):
    i = int(at * SR)
    j = min(len(buf), i + len(x))
    if j > i:
        buf[i:j] += x[:j - i]


def stereo_reverb(mono_dry, wet=0.35, circular=False):
    irl, irr = reverb_ir()
    if circular:
        n = len(mono_dry)
        L = np.real(np.fft.ifft(np.fft.fft(mono_dry) * np.fft.fft(irl, n)))
        R = np.real(np.fft.ifft(np.fft.fft(mono_dry) * np.fft.fft(irr, n)))
    else:
        L = signal.fftconvolve(mono_dry, irl)[:len(mono_dry)]
        R = signal.fftconvolve(mono_dry, irr)[:len(mono_dry)]
    return np.stack([mono_dry * (1 - wet) + L * wet, mono_dry * (1 - wet) + R * wet], axis=1)


def master(st, target=0.89):
    st = st - st.mean(axis=0)
    st = np.tanh(st / np.max(np.abs(st)) * 1.6) / np.tanh(1.6)
    return st * target


def write(name, st):
    wavfile.write(os.path.join(out_dir, name), SR, (st * 32767).astype(np.int16))
    print("written", name, f"{len(st) / SR:.1f}s")


D1, A1, D2, F2, A2, D3 = 36.71, 55.0, 73.42, 87.31, 110.0, 146.83

# ---------------- петля загрузки: 8 с, 90 BPM (+1 с на кроссфейд шва)
LOOP = 8.0
XF = 1.0
LEN = LOOP + XF
n = int(LEN * SR)
dry = np.zeros(n)
drone = (saw(D1, LEN, 0.0) + saw(D1, LEN, 0.004, phase=1.0) + 0.6 * saw(A1, LEN, -0.003) + 0.5 * saw(D2, LEN, 0.002))
lfo = 0.5 + 0.5 * np.sin(2 * np.pi * t_axis(LEN) / LEN)   # период = длине петли → бесшовно
drone_f = np.zeros(n)
for i in range(0, n, 2048):
    drone_f[i:i + 2048] = lowpass(drone[max(0, i - 4096):i + 2048], 160 + 380 * lfo[i])[-len(drone[i:i + 2048]):]
dry += drone_f * 0.5
beat = 60 / 90
for b in range(int(LEN / beat)):
    tb = b * beat
    add(dry, taiko(1.0, 80, 38, 0.9), tb)                   # «сердце»: удар-удар
    add(dry, taiko(0.8, 70, 36, 0.45), tb + 0.22)
    tick = highpass(rng.standard_normal(int(0.05 * SR)), 5000) * np.exp(-t_axis(0.05) * 90) * 0.18
    add(dry, tick, tb + beat / 2)
# зацикливание хвостов (то, что вылезло за конец — в начало)
st = stereo_reverb(dry, wet=0.4, circular=True)
L, X = int(LOOP * SR), int(XF * SR)
loop = st[:L].copy()
w = np.linspace(0, 1, X)[:, None]
loop[:X] = loop[:X] * w + st[L:L + X] * (1 - w)
write("intro_load.wav", master(loop, 0.8))

# ---------------- кинематографический трек: 12 с, BRAAM на 7.0 с
LEN = 12.0
n = int(LEN * SR)
dry = np.zeros(n)
HIT = 7.0
# струнный пэд: Dm → B♭ → C → (на ударе) Dm
chords = [(0.0, [D2, F2, A2, D3]), (2.4, [58.27, 73.42, 87.31, 116.54]), (4.6, [65.41, 82.41, 98.0, 130.81])]
for k, (start, notes) in enumerate(chords):
    end = chords[k + 1][0] if k + 1 < len(chords) else HIT
    sec = end - start + 0.6
    pad = np.zeros(int(sec * SR))
    for f in notes:
        for dt in (-0.006, 0.0, 0.006):
            pad += saw(f * 2, sec, dt, harmonics=24, phase=rng.uniform(0, 6))
    pad = lowpass(pad, 900 + 900 * k) * env_adsr(len(pad), 0.5, 0.2, 1.0, 0.6)
    cres = np.linspace(0.25 + 0.25 * k, 0.5 + 0.25 * k, len(pad))
    add(dry, pad * cres * 0.12, start)
# барабаны: ускоряются к удару
times = []
tb = 0.4
gap = 0.9
while tb < HIT - 0.15:
    times.append(tb)
    tb += gap
    gap = max(0.14, gap * 0.86)
for i, tb in enumerate(times):
    add(dry, taiko(1.2, 100, 40, 0.3 + 0.4 * i / len(times)), tb)
# райзер (шумовой подъём) 4.2 → 7.0
rs = rng.standard_normal(int((HIT - 4.2) * SR))
rs = sweep_lp(rs, 300, 9000) * np.linspace(0, 1, len(rs)) ** 2 * 0.22
add(dry, rs, 4.2)
# тишина-вдох перед ударом
i0, i1 = int((HIT - 0.12) * SR), int(HIT * SR)
dry[i0:i1] *= np.linspace(1, 0.1, i1 - i0)
# BRAAM
sec = LEN - HIT
braam = np.zeros(int(sec * SR))
for f, g in [(D1, 1.0), (D2, 0.9), (A2, 0.6), (D3, 0.5), (F2 * 2, 0.25)]:
    for dt in (-0.005, 0.0, 0.005):
        braam += g * saw(f, sec, dt, harmonics=60, phase=rng.uniform(0, 6))
tt = t_axis(sec)
braam_f = np.zeros_like(braam)
blk = 1024
zi = None
for i in range(0, len(braam), blk):
    fc = 180 + 2600 * np.exp(-tt[i] * 2.2)
    b, a = signal.butter(2, fc / (SR / 2), "low")
    if zi is None:
        zi = signal.lfilter_zi(b, a) * 0
    braam_f[i:i + blk], zi = signal.lfilter(b, a, braam[i:i + blk], zi=zi)
braam_f *= np.exp(-tt * 0.32) * 0.42
add(dry, braam_f, HIT)
add(dry, boom(4.5) * 1.4, HIT)
add(dry, crash(4.5), HIT)
add(dry, taiko(1.5, 110, 38, 1.2), HIT)
# финальный удар-эхо
add(dry, taiko(1.5, 90, 36, 0.6), HIT + 2.4)
st = stereo_reverb(dry, wet=0.33)
fade = np.ones(n)
fade[-int(1.5 * SR):] = np.linspace(1, 0, int(1.5 * SR))
st *= fade[:, None]
write("intro_cine.wav", master(st, 0.92))

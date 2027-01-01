# SPDX-License-Identifier: GPL-3.0-or-later
"""Prepare the original unscored effects as editable 48 kHz mono PCM.
The edited WAVs under data/audio are distribution masters and are the runtime
source. No network, audio generator or private continuation is needed to build.
Run with --verify to inspect those masters without the local recording session.
"""
import argparse
from functools import cache
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy import signal

ROOT = Path(__file__).resolve().parents[1]
IN = ROOT / "local"
OUT = ROOT / "data/audio"
RATE = 48000
BED = ("cold", "dry", "hot", "turbine", "starter", "radial", "fan", "wind", "buffet",
       "ram", "rolling", "actuator", "rattle", "air", "rocket")
HITS = ("switch", "relay", "lock", "tyre", "metal", "crush", "ignite", "blast", "shock", "burst",
        "cannon", "cannon-heavy")

@cache
def source(name):
    hz, x = wavfile.read(IN / f"{name}.wav")
    if hz != RATE or x.dtype != np.int16:
        raise ValueError(name)
    y = x.astype(np.float64) / 32768.
    return np.mean(y, axis=1) if y.ndim > 1 else y

def cut(name, a, b):
    return source(name)[round(RATE*a):round(RATE*b)].copy()

def band(x, lo=22, hi=17500, order=3):
    return signal.sosfiltfilt(signal.butter(order, (lo, hi), 'bandpass', fs=RATE, output='sos'), x)

def rms(x):
    return max(1.e-9, np.mean(x*x)**.5)

def level(x, r=0.16):
    return x*(r/rms(x))

def speed(x, pitch):
    return signal.resample(x, round(len(x)/pitch))

def fade(x, a=.004, b=.04):
    x = x.copy()
    for y, length in ((x, a), (x[::-1], b)):
        n = min(len(x)//2, round(RATE*length))
        if n:
            y[:n] *= .5-.5*np.cos(np.pi*np.arange(n)/n)
    return x

def seam(x, f):
    # Equal-power overlap, followed by a circular shift. This also preserves
    # the sample difference at the wrap instead of a periodic dip to silence.
    n = int(RATE*f)
    assert 10 < n < len(x)/2
    t = np.linspace(0, np.pi/2, n)
    y = x[n:].copy()
    y[-n:] = x[-n:]*np.cos(t) + x[:n]*np.sin(t)
    return np.roll(y, n*2)

def save(key, x, *, overlap=0, onset=.002, tail=.046):
    assert key in BED+HITS
    x = x - np.mean(x)
    if overlap:
        x = seam(x, overlap)
        x = .91*np.tanh(level(x, .231))
    else:
        x = fade(x, onset, tail)
        x = x*min(.89/max(1.e-7, np.max(np.abs(x))), .184/rms(x))
    wavfile.write(OUT/f"{key}.wav", RATE, np.rint(x*32767).astype('<i2'))

def weapon_sources():
    # Private Sound originals. Keep the attack of the short burst only.
    # The feed clock supplies every subsequent shot and all gun cadence.
    save("rocket", band(cut("weapon-audio/rocket", .25, 4.86), 39, 15500), overlap=.64)
    save("cannon", band(cut("weapon-audio/cannon", .123, .191), 94, 16600), onset=.00025, tail=.046)
    save("cannon-heavy", band(cut("weapon-audio/heavy", .095, .277), 34, 14600), onset=.00025, tail=.10)

def render():
    OUT.mkdir(exist_ok=True, parents=True)
    weapon_sources()
    idle = cut("jetSound", .10, 5.42)
    jet = cut("jetSound", 6.62, 11.93)
    air = cut("wind", .12, 5.87)
    stator = cut("starter", 2.31, 4.65)
    vent = cut("cabin", 4.78, 7.47)
    ram = cut("mechanical", 2.78, 5.37)
    mech = cut("mechanical", 10.57, 12.15)
    # The rotating high spool and the exhaust can vary independently.
    save("cold", band(idle, 39, 13800), overlap=.63)
    save("hot", band(jet, 32, 15200), overlap=.73)
    save("dry", band(cut("jetSound", 28.9, 35.47), 68, 7600), overlap=.75)
    save("turbine", band(idle, 1230, 15600), overlap=.616)
    save("starter", band(stator, 115, 13200), overlap=.52)
    save("radial", band(cut("radial", 2.66, 7.25), 33, 11900), overlap=.63)
    save("fan", band(vent, 88, 12000), overlap=.64)
    save("wind", band(air, 43, 14250), overlap=.738)
    save("buffet", band(speed(air, .582), 17, 236), overlap=.71)
    save("ram", band(cut("starter", 5.73, 7.14), 560, 12500), overlap=.325)
    save("rolling", band(speed(mech, .815), 31, 340), overlap=.288)
    save("actuator", band(ram, 55, 6940), overlap=.435)
    save("rattle", band(mech, 474, 7300), overlap=.317)
    save("air", band(air, 1830, 11500), overlap=.64)
    save("switch", band(cut("mechanical", .028, .59), 261, 15950), onset=.0003)
    save("relay", band(cut("mechanical", 1.024, 1.58), 111, 11420), onset=.0003)
    save("lock", band(cut("mechanical", 5.38, 6.46), 28, 9760), onset=.027, tail=.133)
    save("tyre", band(cut("mechanical", 6.717, 7.96), 28, 11470), onset=.0006)
    save("metal", band(cut("mechanical", 10.31, 14.4), 70, 14200), onset=.0008, tail=.272)
    save("crush", band(speed(cut("mechanical", 11.18, 12.25), .735), 41, 7360), onset=.019, tail=.385)
    save("ignite", band(cut("jetSound", 6.215, 7.38), 49, 6900), tail=.737)
    save("blast", band(cut("report", .394, 4.74), 21, 15200), onset=.0003, tail=.67)
    save("burst", band(speed(cut("report", .398, .68), 1.52), 92, 11300), onset=.0002, tail=.119)
    # Double shock: an original short impulse, a pressure ramp and a decorrelated
    # diffuse trail. The real-time scene decides whether/when the wavefront arrives.
    crack = level(fade(band(cut("boom", 4.945, 5.2), 65, 14800), .0003, .062))
    crack = crack[np.argmax(abs(crack)>.05):]
    crack = fade(crack[:int(RATE*.088)], .00025,.056)
    impulse = band(cut("report",.409,.498),140,14600)
    impulse = level(fade(impulse[:len(crack)],.0003,.071))
    crack = level(crack*.65+impulse, .211)
    trail = np.zeros(round(RATE*2.78))
    n = round(RATE*.134)
    trail[:n] = np.linspace(1.18,-1.18,n)
    trail[:len(crack)] += crack*1.51
    trail[n:n+len(crack)] += crack*1.29
    tail = level(band(cut("report", .53, 3.21), 32, 680))
    trail[-len(tail):] += fade(tail, .101, .53)*.39
    save("shock", band(np.pad(trail, (480,0)), 21, 17200, 2), onset=.0003, tail=.41)

def verify():
    for key in BED+HITS:
        hz, pcm = wavfile.read(OUT/f"{key}.wav")
        assert pcm.ndim == 1 and hz == RATE and pcm.dtype == np.int16, key
        x = pcm.astype(np.float64)/32768
        peak = np.max(np.abs(x))
        assert .26 < peak < .95 and .001 < rms(x) < .26 and abs(np.mean(x)) < .008, key
        edge = abs(x[-1]-x[0])
        if key in BED:
            assert edge < np.percentile(abs(np.diff(x)), 99.99), key
            assert .181 < rms(x) < .216, key
        else:
            assert edge < .0005, key
        print(f"{key:10} {len(x)/hz:5.2f} s   peak {20*np.log10(peak):5.1f}   rms {20*np.log10(rms(x)):5.1f} dBFS   seam {edge:.6f}")

if __name__ == "__main__":
    args = argparse.ArgumentParser()
    args.add_argument("--verify", action="store_true")
    if not args.parse_args().verify:
        render()
    verify()

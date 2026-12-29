"""Rebuild the original gun reports with Python's standard library."""
from array import array
from math import exp, sin, tanh, tau
from pathlib import Path
from random import Random
import sys
import wave

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / "art" / "effects"


def report(name, seed, length, pitch, tail, peak, reflections, action, feed=False):
    noise = Random(seed)
    frames = round(RATE * length)
    dry = [0.0] * frames
    room = [0.0] * frames
    piston = 0.0
    low = mid = hiss = 0.0
    for i in range(frames):
        t = i / RATE
        n = noise.uniform(-1, 1)
        low += (n - low) * 0.025
        mid += (n - mid) * 0.18
        hiss += (n - hiss) * 0.63
        piston += tau * pitch * (1 + 1.94 * exp(-t / 0.012)) / RATE
        # Short crack, chamber pressure and air displaced after the shot.
        crack = (n - mid) * 1.15 * exp(-t / 0.005)
        body = (sin(piston) * 0.43 + 4.2 * low) * exp(-t / (0.62 * tail))
        blast = 1.24 * (mid - low) * exp(-t / (0.39 * tail))
        dry[i] = min(1.0, i / 9) * (crack + body + blast)
        # The mechanical action sits in the foreground, outside the echoes.
        dt = t - action
        if dt > 0:
            room[i] += (hiss - mid) * 0.4 * exp(-dt / 0.007)
        if feed:
            # A steel link dropping and the feed pawl snapping back. Let the
            # second click die out before the shortest 71 ms shot interval.
            for delay, freq, gain in ((0.024, 1143, 0.20), (0.054, 684, 0.15)):
                dt = t - delay
                if 0 < dt < 0.017:
                    metal = sin(tau * freq * dt) + 0.35 * sin(tau * freq * 2.74 * dt)
                    room[i] += gain * (metal + 1.65 * (hiss - mid)) * exp(-dt / 0.0038)
    for delay, gain in reflections:
        offset = round(delay * RATE)
        band = 0.0
        for i in range(offset, frames):
            band += (dry[i - offset] - band) * 0.25
            room[i] += gain * band
    result = [tanh(1.65 * (a + b)) * min(1.0, (frames - i) / 800)
              for i, (a, b) in enumerate(zip(dry, room))]
    scale = peak * 32767 / max(map(abs, result))
    pcm = array("h", (round(x * scale) for x in result))
    if sys.byteorder == "big":
        pcm.byteswap()
    with wave.open(str(OUT / (name + ".wav")), "wb") as file:
        file.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        file.writeframes(pcm.tobytes())


if __name__ == "__main__":
    report("dart", 431, 0.304, 156, 0.035, 0.46,
           [(0.019, 0.21), (0.046, -0.15), (0.078, 0.08)], 0.068)
    report("viper", 251, 0.41, 126, 0.055, 0.52,
           [(0.017, 0.31), (0.043, -0.21), (0.073, 0.09)], 0.041)
    report("pike", 391, 0.91, 73, 0.124, 0.70,
           [(0.022, 0.39), (0.055, -0.26), (0.091, 0.20), (0.144, -0.14), (0.211, 0.08)], 0.182)
    report("rivet", 991, 0.36, 90, 0.059, 0.58,
           [(0.014, 0.29), (0.039, -0.19), (0.081, 0.11), (0.127, -0.06)], 0.038, feed=True)

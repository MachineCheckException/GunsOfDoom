"""Rebuild the nine new weapon reports and five combat cues, without dependencies.

python3 models/extra_weapon_audio.py          # regenerate
python3 models/extra_weapon_audio.py --check  # compare the original PCM
"""
from array import array
import argparse
from io import BytesIO
from math import exp, sin, sqrt, tanh, tau
from pathlib import Path
from random import Random
import sys
import wave

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / "art" / "effects" / "arsenal"


class Sound:
    def __init__(self, seed, length):
        self.rng = Random(seed)
        self.dry = [0.0] * round(RATE * length)
        self.action = [0.0] * len(self.dry)

    def tone(self, start, hz, end_hz, decay, level, sweep=.018, rise=.0003, action=False):
        """A single transient resonance. Frequency approaches end_hz exponentially."""
        out = self.action if action else self.dry
        first = round(start * RATE)
        phase = 0.0
        for i in range(first, min(len(out), first + round(decay * 9 * RATE))):
            t = (i - first) / RATE
            phase += tau / RATE * (end_hz + (hz - end_hz) * exp(-t / sweep))
            out[i] += level * sin(phase) * exp(-t / decay) * min(1.0, t / rise)

    def air(self, start, low, high, decay, level, rise=.0002, action=False):
        """Turbulence in a selected band, with separate attack and decay."""
        out = self.action if action else self.dry
        first = round(start * RATE)
        a = 1 - exp(-tau * low / RATE)
        b = 1 - exp(-tau * high / RATE)
        lower = upper = 0.0
        for i in range(first, min(len(out), first + round(decay * 9 * RATE))):
            t = (i - first) / RATE
            white = self.rng.uniform(-1, 1)
            lower += a * (white - lower)
            upper += b * (white - upper)
            out[i] += level * (upper - lower) / sqrt(b) * exp(-t / decay) * min(1, t / rise)

    def click(self, start, hz, strength):
        self.air(start, 950, 13500, .004, strength, action=True)
        self.tone(start, hz, hz * .92, .005, strength * .44, action=True)
        self.tone(start, hz * 2.71, hz * 2.68, .009, strength * .18, action=True)

    def wav(self, peak, room, remote=False):
        """Mix dry report, mechanical detail and damped courtyard reflections."""
        mix = self.dry.copy()
        for delay, gain in ((.013, .26), (.032, -.22), (.071, .14), (.118, -.10), (.197, .06)):
            level = gain * room * (1.45 if remote else 1)
            offset = round(delay * RATE)
            band = 0.0
            for i in range(offset, len(mix)):
                band += .22 * (self.dry[i - offset] - band)
                mix[i] += level * band
        dc = propagation = 0.0
        for i, sample in enumerate(mix):
            sample += self.action[i] * (.13 if remote else 1.0)
            dc += .0028 * (sample - dc)
            propagation += (.48 if remote else 1.0) * (sample - dc - propagation)
            fade = min(1.0, i / 7, (len(mix) - i - 1) / 800)
            mix[i] = tanh(1.6 * propagation) * fade
        scale = peak * 32767 / max(map(abs, mix))
        pcm = array("h", (round(x * scale) for x in mix))
        if sys.byteorder == "big":
            pcm.byteswap()
        data = BytesIO()
        with wave.open(data, "wb") as file:
            file.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            file.writeframes(pcm.tobytes())
        return data.getvalue()


def reports():
    # Decay and second click are deliberately short for burst and paired fire.
    # Name, seed, length, pitch, body decay, crack, slide, peak and reflections.
    for name, seed, length, hz, tail, crack, slide, peak, room in [
        ("judge", 71, .53, 101, .053, 1.16, .117, .61, 1.10),
        ("trident", 83, .25, 167, .021, .89, .044, .48, .63),
        ("double", 97, .61, 72, .070, 1.03, .088, .65, 1.18),
        ("fang", 101, .54, 91, .044, 1.29, .094, .59, .93),
        ("whisper", 113, .19, 151, .023, .10, .036, .34, .12),
        ("twin", 127, .30, 186, .025, 1.04, .065, .51, .64),
    ]:
        s = Sound(seed, length)
        s.air(0, 1300, 17000, .004, crack)
        s.tone(0, hz * 3.6, hz, tail, .46, .009)
        s.air(.0006, 48, 475, tail, .76)
        s.air(.001, 310, 3800, tail * .59, .65 * crack)
        if name == "judge":
            s.tone(.002, 415, 273, .033, .31)
            s.click(.023, 1460, .32)
            s.click(.096, 830, .22)
        elif name == "trident":
            s.tone(.002, 753, 347, .012, .36)
            s.air(.007, 860, 8500, .005, .55)
        elif name == "double":
            s.air(.005, 121, 1900, .063, .90, .004)
            s.tone(.012, 235, 84, .054, .39)
            s.air(.018, 1500, 11300, .019, .40)
        elif name == "fang":
            s.tone(.003, 945, 674, .012, .31)
            s.air(.010, 415, 9400, .013, .68)
            s.click(.029, 2175, .47)
        elif name == "whisper":
            s.tone(.004, 438, 171, .013, .39, .012)
            s.click(.005, 765, .56)
        else:
            s.tone(.001, 1450, 780, .011, .25)
            s.click(.016, 1870, .39)
        s.click(slide, 4 * hz + 440, .33)
        yield name, s, peak, room

    # Cloth before the fast cut and a narrow high-frequency edge at its apex.
    s = Sound(131, .315)
    s.air(0, 240, 2600, .094, .54, .061, action=True)
    s.air(.022, 400, 4400, .058, 1.2, .067)
    s.air(.052, 2600, 14500, .031, 1.29, .039)
    s.tone(.045, 1800, 310, .040, .30, .055, .045)
    yield "blade", s, .42, .11

    s = Sound(137, .40)
    s.click(0, 930, .63)
    s.air(.001, 190, 6200, .014, .94)
    # String recoil excites the limbs at slightly different frequencies.
    for frequency in [213, 227, 657, 1127]:
        s.tone(.004, frequency * 1.26, frequency, .045, .18, .012)
    s.air(.018, 320, 6300, .024, .62)
    s.click(.071, 1320, .25)
    yield "bolt", s, .45, .35

    s = Sound(139, .53)
    s.click(0, 260, .52)
    s.air(.001, 41, 1430, .047, .95)
    s.tone(.001, 395, 65, .063, .78, .023)
    s.tone(.006, 790, 131, .032, .29, .023)
    s.air(.009, 970, 6150, .031, .45, .014)
    s.click(.124, 495, .35)
    yield "hammer", s, .62, .68


def events():
    s = Sound(149, .204)
    s.air(0, 180, 6450, .017, .89)
    s.tone(0, 387, 109, .032, .76, .009)
    s.air(.013, 1200, 10600, .027, .40)
    yield "blade_impact", s, .48, .16

    s = Sound(151, .238)
    s.air(0, 930, 9100, .059, 1.29, .067)
    s.tone(.009, 2700, 870, .055, .31, .092, .058)
    yield "bolt_flight", s, .31, .07

    s = Sound(157, .310)
    s.air(0, 795, 15700, .006, 1.32)
    s.tone(.001, 291, 150, .036, .65, .015)
    s.tone(.006, 1820, 1330, .024, .22)
    s.air(.007, 160, 2190, .027, .63)
    yield "bolt_impact", s, .56, .48

    # Clearly distinguishable warning before the grenade lands.
    s = Sound(163, .506)
    s.air(0, 308, 2360, .135, .76, .062)
    s.tone(.002, 1520, 338, .148, .46, .18, .033)
    s.tone(.006, 1670, 376, .120, .25, .16, .044)
    s.air(.115, 640, 4190, .087, .58, .048)
    yield "hammer_flight", s, .45, .21

    s = Sound(167, 1.03)
    s.air(0, 600, 16500, .013, 1.33)
    s.air(.002, 30, 270, .128, 1.14, .006)
    s.tone(0, 302, 55, .108, .86, .024)
    s.air(.009, 210, 2530, .102, .83)
    for i in range(14):
        s.air(.050 + i * .032 + s.rng.uniform(0, .02), 620, 8600, .013, .36 / (1 + i * .19))
    yield "hammer_impact", s, .73, 1.25


def build(check):
    if not check:
        OUT.mkdir(parents=True, exist_ok=True)
    names = set()
    for pair, sounds in [(True, reports()), (False, events())]:
        for name, sound, peak, room in sounds:
            for spatial in range(2 if pair else 1):
                file = OUT / (name + ("_world.wav" if spatial else ".wav"))
                data = sound.wav(peak, room, spatial)
                if check:
                    if not file.exists() or file.read_bytes() != data:
                        raise SystemExit(f"stale recording: {file}")
                else:
                    file.write_bytes(data)
                names.add(file.name)
    print(f"{'Checked' if check else 'Generated'} {len(names)} weapon effects")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    build(parser.parse_args().check)

"""Generate the range and equipment transients without samples or dependencies.

    python3 models/ordnance_audio.py
    python3 models/ordnance_audio.py --check
"""
import argparse
from pathlib import Path
from extra_weapon_audio import Sound

OUT = Path(__file__).resolve().parents[1] / "art" / "effects" / "ordnance"


def cues():
    # Short release, a fabric scrape and the lever springing away.
    s = Sound(1701, .32)
    s.air(0, 420, 3450, .068, .33, .021)
    s.click(.012, 890, .54)
    s.click(.024, 1520, .38)
    s.air(.062, 200, 1900, .047, .74, .034)
    s.tone(.076, 431, 109, .032, .095, .028)
    yield "throw", s, .42, .30

    # A couple of short, inharmonic aluminium shell resonances.
    s = Sound(1703, .25)
    s.click(0, 1750, .34)
    s.tone(.001, 484, 452, .019, .40)
    s.tone(.002, 1081, 983, .026, .23)
    s.air(.002, 350, 10170, .008, .67)
    s.air(.018, 150, 860, .012, .36)
    yield "bounce", s, .51, .65

    # A dull pressure wave. The five sharper transients spread out in time.
    s = Sound(1709, 1.12)
    s.air(0, 580, 11200, .008, 1.17)
    s.tone(.001, 210, 54, .109, .82, .010)
    s.air(.002, 40, 350, .21, 1.21)
    s.air(.004, 235, 1900, .092, 1.13)
    for i, t in enumerate([.033, .059, .084, .175, .236]):
        s.air(t, 1250, 11900, .008, .48 / (1 + i * .29))
        s.tone(t, 1376 + 375 * i, 920, .008, .095)
    yield "frag", s, .72, 1.26

    # Sudden vent, then quieter, band-limited air flushing a canister.
    s = Sound(1721, 1.25)
    s.click(.002, 628, .62)
    s.tone(0, 427, 135, .025, .24, .013)
    s.air(.008, 1240, 11800, .032, .74)
    s.air(.027, 660, 5750, .36, .51, .057)
    s.air(.11, 140, 2500, .28, .36, .09)
    yield "smoke", s, .49, .56

    # Short double crack without a loud whine or sustained high tone.
    s = Sound(1733, .49)
    s.air(0, 610, 8960, .008, 1.17)
    s.air(.009, 410, 6900, .012, .87)
    s.tone(.001, 430, 180, .024, .67)
    s.air(.012, 260, 1450, .061, .65)
    s.air(.043, 1600, 5200, .085, .11)
    yield "flash", s, .60, 1.08

    # Glass followed by a low rushing flare and independent sparks.
    s = Sound(1741, 1.08)
    for _ in range(11):
        t = s.rng.uniform(.001, .096)
        hz = s.rng.uniform(990, 4550)
        s.tone(t, hz, hz * .97, .024, .128)
        s.air(t, 1900, 13200, .005, .25)
    s.air(.008, 240, 4500, .032, .78)
    s.air(.042, 60, 640, .21, 1.17, .086)
    s.air(.073, 180, 1180, .23, .56, .055)
    for _ in range(18):
        t = s.rng.uniform(.086, .91)
        s.air(t, 500, 10150, .004, .18 * (1 - t))
    yield "fire", s, .56, .61

    # A quick sweep of air, with a second pass of the rotating blade.
    s = Sound(1753, .29)
    s.air(0, 240, 2500, .061, .66, .037)
    s.air(.021, 1500, 6950, .033, .53, .02)
    s.air(.098, 470, 3700, .029, .34, .018)
    s.tone(.034, 905, 205, .026, .062, .026)
    yield "knife", s, .36, .22


def build(check):
    if not check:
        OUT.mkdir(parents=True, exist_ok=True)
    total = 0
    for name, cue, peak, reflections in cues():
        file = OUT / (name + ".wav")
        data = cue.wav(peak, reflections)
        if check:
            if not file.exists() or file.read_bytes() != data:
                raise SystemExit(f"stale sound {file.name}")
        else:
            file.write_bytes(data)
        total += 1
    print(f"{'Checked' if check else 'Generated'} {total} equipment effects")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check", action="store_true")
    build(p.parse_args().check)

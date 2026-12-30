"""Generate mechanical sounds for a portable barrier.

    python3 models/device_audio.py
    python3 models/device_audio.py --check
"""
import argparse
from pathlib import Path
from extra_weapon_audio import Sound

OUT = Path(__file__).resolve().parents[1] / "art" / "effects" / "devices"


def cues():
    # A metal foot hitting the deck, then a short ratchet and two latches.
    s = Sound(9419, .51)
    s.tone(.002, 235, 84, .047, .73, .01)
    s.air(.002, 115, 1450, .051, .84)
    s.air(.014, 1540, 6650, .047, .39)
    for t in (.019, .044, .065, .083, .098):
        s.click(t, s.rng.uniform(1400, 2400), .26)
    for t in (.135, .166):
        s.air(t, 730, 8100, .008, .62)
        s.tone(t, 993, 812, .013, .46)
        s.tone(t, 421, 304, .022, .43)
    yield "lock", s.wav(.59, .68)

    # Deforming metal, a pressure release and loose fittings hitting the floor.
    s = Sound(9421, .72)
    s.air(0, 125, 1300, .091, .98)
    s.air(.002, 1110, 10140, .037, .81)
    s.tone(.009, 481, 192, .061, .52, .026)
    s.tone(.01, 169, 69, .082, .41)
    s.air(.016, 1830, 6800, .098, .46, .023)
    for t in (.018, .046, .089, .102, .178, .257, .363):
        hz = s.rng.uniform(540, 2640)
        gain = .51 / (1 + t * 5)
        s.tone(t, hz, hz * .96, .025, gain)
        s.air(t, hz, 11900, .006, gain * 1.7)
    yield "collapse", s.wav(.61, .86)


def build(check):
    if not check:
        OUT.mkdir(parents=True, exist_ok=True)
    for name, cue in cues():
        file = OUT / (name + ".wav")
        if check:
            if not file.exists() or file.read_bytes() != cue:
                raise SystemExit(f"stale sound {file.name}")
        else:
            file.write_bytes(cue)
    print(f"{'Checked' if check else 'Generated'} both portable barrier sounds")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check", action="store_true")
    build(p.parse_args().check)

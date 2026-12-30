"""Generate two original dry, unpitched wood impacts for marked panels.

    python3 models/wood_audio.py
    python3 models/wood_audio.py --check
"""
import argparse
from pathlib import Path
from extra_weapon_audio import Sound

OUT = Path(__file__).resolve().parents[1] / "art" / "effects" / "wood"


def cues():
    for index, name in enumerate(("dent", "splinter")):
        s = Sound(8171 + index, .38)
        # One board thuds as a whole. Sharper, separated fibres tear away
        # on the exit side only when the bullet crosses both surfaces.
        s.air(.000, 460, 10300, .007, .96)
        s.air(.002, 162, 900, .029, .78)
        s.tone(.002, 251, 182, .034, .33, .004)
        s.tone(.001, 632, 553, .014, .18)
        s.tone(.003, 1133, 1040, .011, .12)
        for t in ((.015, .034) if not index else (.008, .015, .031, .054, .096, .126)):
            gain = .58 / (1.0 + 26 * t)
            hz = s.rng.uniform(840, 2480)
            s.air(t, hz, 11900, .006, gain)
            s.tone(t, hz, hz * .87, .011, gain * .35)
        yield name, s.wav(.55 + index * .06, .48)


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
    print(f"{'Checked' if check else 'Generated'} both wood impact effects")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check", action="store_true")
    build(p.parse_args().check)

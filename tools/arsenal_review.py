"""Audit the full pairs from range_balance.gd and print a short Russian table."""
from __future__ import annotations

import argparse
import csv
import itertools
from collections import Counter
from pathlib import Path

DISTANCES = (1, 3, 5, 10, 20, 40)
ZONES = ("head", "body", "legs")
BASE = "PULSE SCATTER VIPER PIKE DART RIVET BLADE JUDGE TRIDENT DOUBLE FANG WHISPER TWIN".split()


def verify(path: Path) -> dict:
    with path.open(encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
    catalog = list(dict.fromkeys(r["weapon"] for r in rows))
    if catalog not in (BASE, BASE + ["BOLT"], BASE + ["BOLT", "HAMMER"]):
        raise ValueError(f"incomplete weapon list {catalog}")
    matrix = {}
    for trial in rows:
        key = (trial["weapon"], int(trial["metres"]), int(trial["shield"]),
               int(trial["rail"]), trial["aim_at"])
        if key in matrix:
            raise ValueError(f"duplicate trial {key}")
        for state, ticks, shots in [("result", "trigger_to_kill_ticks", "shots"),
                                    ("miss_result", "miss_to_kill_ticks", "miss_shots")]:
            kind = trial[state]
            if kind not in {"out_of_range", "kill", "timeout"}:
                raise ValueError(f"unknown result {kind}")
            if (int(trial[ticks]) >= 0) != (kind == "kill"):
                raise ValueError(f"inconsistent clock {key}")
            if (int(trial[shots]) > 0) != (kind != "out_of_range"):
                raise ValueError(f"inconsistent shots {key}")
        if trial["result"] == "kill" and int(trial["damage"]) != 100 + key[2]:
            raise ValueError(f"wrong damage {key}")
        matrix[key] = trial
    expected = set(itertools.product(catalog, DISTANCES, (0, 25, 50), (0, 1), ZONES))
    if set(matrix) != expected:
        raise ValueError(f"missing or extra tests {list(expected ^ set(matrix))[:5]}")
    return matrix


def render(matrix: dict) -> str:
    counts = Counter(r["result"] for r in matrix.values())
    lines = [
        f"Из {len(matrix)} пар в первом заходе цель устранена в {counts['kill']} случаях. "
        f"За пределами дальности было {counts['out_of_range']} целей. "
        f"В {counts['timeout']} случаях за восемь секунд устранить цель не удалось.",
        "",
        "| Оружие | 1 м | 3 м | 5 м | 10 м | 20 м | 40 м |",
        "|---|---:|---:|---:|---:|---:|---:|",
    ]
    for gun in dict.fromkeys(k[0] for k in matrix):
        cells = [gun]
        for distance in DISTANCES:
            r = matrix[gun, distance, 0, 0, "body"]
            if r["result"] == "out_of_range":
                cells.append("—")
                continue
            stamps = [r["trigger_to_kill_ticks"], r["miss_to_kill_ticks"]]
            cells.append(" / ".join(x if int(x) >= 0 else ">8 с" for x in stamps))
        lines.append("| " + " | ".join(cells) + " |")
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    parser.add_argument("--check", type=Path, help="Require a matching table in the given Markdown file")
    args = parser.parse_args()
    report = render(verify(args.csv))
    if args.check and report not in args.check.read_text(encoding="utf-8"):
        parser.error(f"range results changed, update the table in {args.check}")
    print(report)


if __name__ == "__main__":
    main()

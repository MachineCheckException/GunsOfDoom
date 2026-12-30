#!/usr/bin/env python3
"""Compare two local, offline Godot matches. Needs Python 3 and POSIX ps."""
import argparse
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
MODES = {"layer": ("layer",), "world": ("world",), "process": ("full", "long")}
PREFIX = "ISOLATION_RESULT "


def measure(binary, mode, rounds, scratch):
    """Keep both matches alive until a single RSS sample has seen all PIDs."""
    samples = {}
    children = {}
    with tempfile.TemporaryDirectory(prefix="arena-profile-", dir=scratch) as temp:
        base = Path(temp)
        gate = base / "measured"
        try:
            for role in MODES[mode]:
                log = base / (role + ".txt")
                args = [binary, "--headless", "--path", str(ROOT),
                        "--log-file", str(base / (role + ".log")),
                        "--script", "res://tests/arena_isolation.gd", "--",
                        "--topology", role, "--rounds", str(rounds), "--release", str(gate)]
                with log.open("wb") as stream:
                    proc = subprocess.Popen(args, stdout=stream, stderr=subprocess.STDOUT)
                children[role] = (proc, log)
            deadline = time.monotonic() + 45
            while len(samples) < len(children):
                for role, (proc, log) in children.items():
                    data = log.read_text(errors="replace")
                    if proc.poll() is not None or time.monotonic() > deadline:
                        raise RuntimeError(f"Sampler failed before memory read for {role}\n{data}")
                    if role in samples:
                        continue
                    for line in data.splitlines(keepends=True):
                        if line.startswith(PREFIX) and line.endswith("\n"):
                            samples[role] = json.loads(line[len(PREFIX):])
                if len(samples) < len(children):
                    time.sleep(.025)
            pids = ",".join(str(proc.pid) for proc, log in children.values())
            rss = subprocess.check_output(["ps", "-o", "rss=", "-p", pids], text=True)
            sizes = list(map(int, rss.split()))
            if len(sizes) != len(children):
                raise RuntimeError("RSS sample missed a process")
            gate.touch()
            for role, (proc, log) in children.items():
                status = proc.wait(timeout=10)
                data = log.read_text(errors="replace")
                if status or "ERROR:" in data or "FAIL " in data or f"PASS isolation {role} " not in data:
                    raise RuntimeError(f"Check failed for {role}\n{data}")
        finally:
            for proc, log in children.values():
                if proc.poll() is None:
                    proc.terminate()
                    proc.wait(timeout=10)

    totals = {key: sum(value[key] for value in samples.values()) for key in
              ("moves", "shots", "movement_us", "firing_us", "static_bytes", "errors")}
    if totals["errors"] or totals["moves"] != rounds * 320 or totals["shots"] != rounds * 16:
        raise RuntimeError(f"Unequal workloads: {totals}")
    return {"rss_mib": sum(sizes) / 1024, "static_mib": totals["static_bytes"] / 2**20,
            "move_us": totals["movement_us"] / totals["moves"],
            "shot_us": totals["firing_us"] / totals["shots"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--samples", type=int, default=5)
    parser.add_argument("--rounds", type=int, default=32)
    parser.add_argument("--json", type=Path, help="write raw and median readings")
    args = parser.parse_args()
    if not 1 <= args.samples <= 100 or not 1 <= args.rounds <= 200:
        parser.error("Expected 1..100 samples with 1..200 rounds")
    scratch = ROOT / ".work"
    scratch.mkdir(exist_ok=True)
    records = {mode: [] for mode in MODES}
    for index in range(args.samples):
        # Vary execution order to avoid giving one mode a consistent head start.
        order = list(MODES)
        offset = index % len(order)
        for mode in order[offset:] + order[:offset]:
            row = measure(args.godot, mode, args.rounds, scratch)
            records[mode].append(row)
            print(f"{mode:7} {index+1:2}  {row['rss_mib']:.2f} MiB RSS "
                  f"{row['static_mib']:.2f} MiB static  {row['move_us']:.2f} us/tick "
                  f"{row['shot_us']:.2f} us/shot", flush=True)
    medians = {mode: {k: statistics.median(row[k] for row in rows) for k in rows[0]}
               for mode, rows in records.items()}
    for mode, row in medians.items():
        print(f"MEDIAN {mode}", {key: round(value, 3) for key, value in row.items()})
    if args.json:
        args.json.write_text(json.dumps({"rounds": args.rounds, "raw": records, "median": medians},
                                        indent=2) + "\n")
    print("PASS arena isolation across layers, worlds and processes")


if __name__ == "__main__":
    main()

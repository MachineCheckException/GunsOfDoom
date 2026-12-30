#!/usr/bin/env python3
"""Measure Godot application traffic on loopback. Run after the project import."""
import argparse
import json
from pathlib import Path
import platform
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".work/road/rates"
CASES = {
    "limits": ("packet_limits", []),
    "pulse": ("full_rooms", ["--port", "32973", "--friends", "--rates"]),
    "rivet": ("full_rooms", ["--port", "32974", "--friends", "--rivet", "--rates"]),
    "objects": ("object_rates", []),
}


def read_case(name, text):
    """Discard diagnostic output, retaining only structured measurements."""
    if "\nPASS" not in text or any(marker in text for marker in ("FAIL", "ERROR:", "WARNING:")):
        raise RuntimeError(f"{name} failed\n{text[-1800:]}")

    def record(prefix):
        rows = [line[len(prefix):] for line in text.splitlines() if line.startswith(prefix)]
        if len(rows) != 1:
            raise RuntimeError(f"Expected one {prefix} result")
        return json.loads(rows[0])

    if name == "limits":
        return record("LIMIT_RESULT ")
    if name == "objects":
        return record("OBJECT_RESULT ")
    detail = record("RATE_RESULT ")
    detail["load"] = record("LOAD_RESULT ")
    return detail


def check(report):
    limits = report["limits"]
    if limits["limit"] != 1180:
        raise RuntimeError("Packet ceiling changed")
    objects = report["objects"]
    required = {"burst", "rejoined", "flashed", "ballot", "escort", "support", "medkit"}
    if not required <= objects.keys():
        raise RuntimeError("Missing object measurements")
    samples = list(objects.values())
    for key in ("pulse", "rivet"):
        result = report[key]
        rooms = result["rooms"]
        if (result["protocol"], result["friends"]) != (limits["protocol"], limits["friends"]):
            raise RuntimeError("Mixed protocol revisions")
        if result["weapon"].lower() != key or [rooms[r]["clients"] for r in ("quick", "duel", "friends")] != [60, 2, 60]:
            raise RuntimeError("Unexpected load profile")
        if sum(r["total_bytes"] for r in rooms.values()) != result["load"]["payload"]:
            raise RuntimeError("Load and room totals disagree")
        for room in rooms.values():
            if not room["min_bytes"] <= room["slot0"]["total"]["bytes"] <= room["max_bytes"]:
                raise RuntimeError("Sample fell outside measured range")
        samples.extend(r["slot0"] for r in rooms.values())
    for item in samples:
        rx = list(item["rx"].values())
        if any(sum(r[k] for r in rx) != item["total"][k] for k in ("bytes", "n")):
            raise RuntimeError("Per-client packet totals disagree")
        if any(r["max"] > limits["limit"] for r in rx + list(item["tx"].values())):
            raise RuntimeError("Oversized application message")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--report", type=Path, default=WORK / "latest.json")
    args = parser.parse_args()
    version = subprocess.check_output([args.godot, "--version"], text=True, cwd=ROOT).strip()
    report = dict(godot=version, platform=sys.platform, machine=platform.machine())
    WORK.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        for name, (script, flags) in CASES.items():
            print(f"Running {name}", flush=True)
            run = subprocess.run([
                args.godot, "--headless", "--path", str(ROOT), "--log-file", str(Path(tmp) / f"{name}.log"),
                "--script", f"res://tests/{script}.gd", "--", *flags,
            ], text=True, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
            if run.returncode:
                raise RuntimeError(f"{name} exited with {run.returncode}\n{run.stdout[-1800:]}")
            report[name] = read_case(name, run.stdout)
    check(report)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print("PASS packet limits, PULSE, RIVET, device and room rates", args.report)


if __name__ == "__main__":
    main()

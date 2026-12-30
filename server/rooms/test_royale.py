#!/usr/bin/env python3
"""Play the six-person battle royale and a second round with bots on a temporary loopback room."""
import argparse
import os
import subprocess
import time

from test_broker import ROOT, broker, request


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    with broker(args.godot, 30) as (port, tmp):
        run = subprocess.run(
            [args.godot, "--headless", "--path", str(ROOT), "--log-file", str(tmp / "godot.log"),
             "--audio-driver", "Dummy", "--script", "res://server/rooms/royale_play.gd"],
            cwd=ROOT, env=dict(os.environ, DUSK_TEST_HTTP_PORT=str(port)),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=330)
        print(run.stdout, end="", flush=True)
        if run.returncode or "ROYALE PASS" not in run.stdout or any(
                bad in run.stdout for bad in ["ERROR:", "WARNING:", "MEETING FAIL"]):
            for worker in tmp.glob("dusk-room-*/worker.log"):
                print(worker.read_text()[-1200:])
            raise RuntimeError("Battle royale client check failed")
        deadline = time.monotonic() + 5.0
        data = request(port)
        while data["rooms"] and time.monotonic() < deadline:
            time.sleep(0.1)
            data = request(port)
        events = {"leave": 6, "lost": 1, "rejoin": 1, "timeout": 0}
        if (any(data[k] for k in ("rooms", "players", "matches", "expired", "failed")) or
                data["created"] != 1 or data["empty"] != 1 or data["events"] != events):
            raise RuntimeError(f"Unexpected directory totals {data}")
        print("CLOSED royale", events)


if __name__ == "__main__":
    main()

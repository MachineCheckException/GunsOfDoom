#!/usr/bin/env python3
"""Play three real matches per group through the local room directory."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
import json
import os
from pathlib import Path
import subprocess
import time

from meeting_network import separate_networks, require_local
from test_broker import broker, request, ROOT

GROUPS = {"duel": 2, "odd": 3, "teams": 4}


def meeting(godot, group, virtual):
    with broker(godot, 30) as (port, tmp):
        setup = separate_networks(tmp) if virtual else nullcontext()
        with setup as routes:
            env = dict(os.environ, TMPDIR=str(tmp), DUSK_TEST_HTTP_PORT=str(port),
                       DUSK_TEST_GROUP=group, DUSK_TEST_ROUTES="", DUSK_TEST_SELECTED="")
            if routes:
                env.update(DUSK_TEST_ROUTES=",".join(map(str, routes.ports)),
                           DUSK_TEST_SELECTED=str(routes.selected))
            route = "docker" if routes else "loopback"
            print(f"START {group} {route}", flush=True)
            out = tmp / "client.log"
            with out.open("w") as log:
                run = subprocess.run(
                    [godot, "--headless", "--path", str(ROOT), "--log-file", str(tmp / "godot.log"),
                     "--audio-driver", "Dummy", "--script", "res://server/rooms/meetings.gd"],
                    cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=1170)
            text = out.read_text()
            print(text, end="", flush=True)
            lines = text.splitlines()
            matches = [json.loads(row.split(" ", 2)[2]) for row in lines if row.startswith("MATCH " + group + " ")]
            if run.returncode or f"MEETING PASS {group}" not in text or any(
                    bad in text for bad in ["ERROR:", "WARNING:", "MEETING FAIL"]):
                for worker in tmp.glob("dusk-room-*/worker.log"):
                    print(worker.read_text()[-1200:])
                raise RuntimeError(f"{group} client check failed")
            if [m["round"] for m in matches] != [1, 2, 3] or not (
                    matches[0]["mode"] == matches[1]["mode"] != matches[2]["mode"]):
                raise RuntimeError(f"{group} missing match, rematch or changed mode")
            network = None
            if routes:
                if not all(min(pair) > 100 for pair in routes.counts) or not any(min(p) > 0 for p in routes.drops):
                    raise RuntimeError("Both subnets need two-way traffic and the host needs an outage")
                network = dict(segments=list(map(str, routes.segments)), datagrams=routes.counts, drops=routes.drops)
                print(f"NETWORK {network}", flush=True)
        deadline = time.monotonic() + 5.0
        data = request(port)
        while data["rooms"] and time.monotonic() < deadline:
            time.sleep(0.1)
            data = request(port)
        expected = {"leave": GROUPS[group], "lost": 3, "rejoin": 3, "timeout": 0}
        if (any(data[k] for k in ("rooms", "players", "matches", "expired", "failed")) or
                data["created"] != 1 or data["empty"] != 1 or data["events"] != expected):
            raise RuntimeError(f"{group} unexpected directory totals {data}")
        print(f"CLOSED {group} {expected}", flush=True)
        return dict(group=group, seats=GROUPS[group], matches=matches, events=data["events"], network=network)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--only", choices=GROUPS, help="Run a single meeting")
    parser.add_argument("--docker", action="store_true", help="Route duel traffic through two internal Docker networks")
    parser.add_argument("--report", type=Path, help="Write aggregate JSON; no room codes or player names")
    args = parser.parse_args()
    if args.docker and args.only not in (None, "duel"):
        parser.error("--docker needs the duel")
    if args.docker:
        require_local()  # Fail before launching other groups if offline Docker isn't available.
    groups = [args.only] if args.only else list(GROUPS)
    start = time.monotonic()
    with ThreadPoolExecutor(max_workers=len(groups)) as pool:
        tasks = [pool.submit(meeting, args.godot, group, args.docker and group == "duel") for group in groups]
        results = [task.result() for task in tasks]
    report = dict(seconds=round(time.monotonic() - start, 2), groups=results)
    if args.report:
        args.report.write_text(json.dumps(report, indent=2) + "\n")
    print("MEETINGS PASS", len(groups), "groups", 3 * len(groups), "matches", 3 * len(groups), "resumes",
          "virtual duel" if args.docker else "loopback", report["seconds"], "seconds")


if __name__ == "__main__":
    main()

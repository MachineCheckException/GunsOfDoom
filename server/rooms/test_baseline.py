#!/usr/bin/env python3
"""Reuse one isolated broker across simultaneous live duels, then check it drains."""
import argparse
from contextlib import contextmanager, ExitStack
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time

from test_broker import ROOT, WORK, local_ports, request

ROOMS = 2
WARMUP = 2


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def receive(probe):
    require(select.select([probe.stdout], [], [], 15)[0], "Broker probe timed out")
    line = probe.stdout.readline()
    require(line, "Broker probe stopped unexpectedly")
    return json.loads(line)


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=8)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


@contextmanager
def measured_broker(godot, tmp):
    probe = subprocess.Popen(
        [sys.executable, "server/rooms/baseline_probe.py", "--godot", godot,
         "--http-port", "0", "--first-port", str(local_ports()), "--max-rooms", str(ROOMS)],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
        cwd=ROOT, env=dict(os.environ, TMPDIR=str(tmp)))
    try:
        yield receive(probe), probe
    finally:
        probe.stdin.close()
        try:
            require(probe.wait(timeout=12) == 0, "Probe failed")
        finally:
            stop(probe)
            probe.stdout.close()


def sample(probe, cycle, state="idle"):
    active = state == "live"
    probe.stdin.write(state + "\n")
    probe.stdin.flush()
    data = receive(probe)
    health = data.pop("health")
    count = ROOMS if active else 0
    created = cycle * ROOMS
    closed = created - count
    expected = dict(created=created, failed=0, expired=0, empty=closed, capacity=ROOMS,
                    players=count * 2, matches=count, rooms=count,
                    events=dict(leave=closed * 2, lost=0, rejoin=0, timeout=0))
    require(health == expected, f"Unexpected broker health {health}")
    require(data["workers"] == data["rooms"] == data["processes"] == count,
            f"Worker, Room or Popen leak {data}")
    require((data["workers_kib"] > 0) == active, "Worker RSS unavailable")
    require(data["broker_bytes"] > 0 and data["rss_kib"] > 0, "Broker memory measurements unavailable")
    data.update(cycle=cycle, state=state, health=health)
    print(f'{cycle:2} {data["state"]} broker={data["rss_kib"]}KiB '
          f'workers={data["workers_kib"]}KiB fds={data["fds"]} threads={data["threads"]} '
          f'tracked={data["tracked"]} traced={data["traced_bytes"]}B '
          f'broker_lines={data["broker_bytes"]}B cpu={data["cpu_ms_s"]}ms/s', flush=True)
    return data


def play(godot, port, tmp, probe, cycle):
    gate = tmp / "hold"
    gate.touch()
    with ExitStack() as stack:
        clients = []
        for i in range(ROOMS):
            path = tmp / f"duel-{i}.log"
            stream = stack.enter_context(path.open("w"))
            env = dict(os.environ, DUSK_TEST_HTTP_PORT=str(port), DUSK_TEST_GROUP="duel",
                       DUSK_TEST_ROUTES="", DUSK_TEST_GATE=str(gate), TMPDIR=str(tmp))
            client = subprocess.Popen(
                [godot, "--headless", "--path", str(ROOT), "--log-file", str(tmp / f"game-{i}.log"),
                 "--audio-driver", "Dummy", "--script", "res://server/rooms/baseline_play.gd"],
                cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT)
            stack.callback(stop, client)
            clients.append((client, path))
        deadline = time.monotonic() + 85
        while not all("BASELINE READY" in path.read_text() for _, path in clients):
            for client, path in clients:
                require(client.poll() is None, path.read_text()[-1200:])
            require(time.monotonic() < deadline, "Concurrent live match timeout")
            time.sleep(0.1)
        require(request(port)["matches"] == ROOMS, "Missing simultaneous matches")
        live = sample(probe, cycle, "live")
        gate.unlink()
        for client, path in clients:
            code = client.wait(timeout=10)
            log = path.read_text()
            require(code == 0 and "BASELINE PASS" in log and not any(
                msg in log for msg in ("MEETING FAIL", "ERROR:", "WARNING:")), log[-1200:])
    deadline = time.monotonic() + 8
    while request(port)["rooms"]:
        require(time.monotonic() < deadline, "Rooms never drained")
        time.sleep(0.1)
    require(not list(tmp.glob("dusk-room-*")), "Worker directories left behind")
    return live, sample(probe, cycle)


def stable(samples):
    cold = samples[0]
    warmup = samples[2:WARMUP * 2 + 1:2]
    for idle in samples[2::2]:
        for key in ("fds", "threads"):
            require(idle[key] == cold[key], f"Idle {key} changed: {cold[key]} -> {idle[key]}")
        if idle["cycle"] <= WARMUP:
            continue
        for key, limit in (("tracked", 64), ("broker_bytes", 8192),
                           ("traced_bytes", 128 * 1024), ("rss_kib", 2048)):
            ceiling = max(ref[key] for ref in warmup) + limit
            require(idle[key] <= ceiling, f"Idle {key} {idle[key]} exceeded {ceiling}")
        require(idle["cpu_ms_s"] < 50, "Idle CPU exceeded 5% of a core")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--cycles", type=int, default=6, help="Measured pairs after two warm-up pairs")
    parser.add_argument("--report", type=Path, help="Write aggregate samples without player or connection details")
    args = parser.parse_args()
    if args.cycles < 3:
        parser.error("use at least three measured cycles")
    if not sys.platform.startswith(("linux", "darwin")):
        parser.error("current RSS collection requires Linux or macOS")
    WORK.mkdir(parents=True, exist_ok=True)
    cycles = WARMUP + args.cycles
    with tempfile.TemporaryDirectory(dir=WORK) as tmp, measured_broker(args.godot, tmp) as (port, probe):
        samples = [sample(probe, 0)]
        for cycle in range(1, cycles + 1):
            samples.extend(play(args.godot, port, Path(tmp), probe, cycle))
        after_gc = sample(probe, cycles, "collect")
    if args.report:
        report = dict(warmup=WARMUP, platform=sys.platform, python=sys.version.split()[0],
                      allocator=os.getenv("PYTHONMALLOC") or "default", samples=samples, after_gc=after_gc)
        args.report.write_text(json.dumps(report, indent=2) + "\n")
    stable(samples)
    print("BASELINE PASS", ROOMS * cycles, "rooms,", ROOMS, "concurrent,", args.cycles, "measured pairs")


if __name__ == "__main__":
    main()

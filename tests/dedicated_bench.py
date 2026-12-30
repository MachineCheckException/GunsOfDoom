#!/usr/bin/env python3
"""Loopback-only, separate-process arena server benchmark for macOS and Linux."""

import argparse
import json
import math
import os
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".work/road/dedicated"
HZ = 70
BUDGET_US = 1_000_000 / HZ
# Each tuple defines a real ENet client process (room, number of connections).
CASES = {
    "duel": (32980, 1, [("duel", 1), ("duel", 1)]),
    "squad": (32981, 5, [("friends", 1), ("friends", 1)]),
    "bots": (32982, 30, [("quick", 2), ("quick", 2)]),
    "full": (32983, 30, [("quick", 30), ("quick", 30)]),
    "pair": (32985, 15, [("quick", 30), ("quick", 30), ("friends", 15), ("friends", 15)]),
    "combined": (32984, 30, [("quick", 30), ("quick", 30), ("friends", 30),
                           ("friends", 30), ("duel", 2)]),
}


def profile(name, seconds):
    port, size, groups = CASES[name]
    workers, next_slot = [], {}
    for room, count in groups:
        offset = next_slot.get(room, 0)
        workers.append(dict(room=room, count=count, offset=offset))
        next_slot[room] = offset + count
    return dict(port=port, ticks=seconds * HZ, size=size,
                friends=next_slot.get("friends", 0), workers=workers)


def quantiles(values):
    """Nearest rank in the unfiltered sample. Preserve every scheduling stall."""
    rows = sorted(values)
    if not rows:
        raise RuntimeError("No observations")
    q = {f"p{k}": rows[math.ceil(len(rows) * k / 100) - 1] for k in (50, 95, 99)}
    return dict(q, min=rows[0], max=rows[-1], mean=round(sum(rows) / len(rows), 3))


def cpu_time(value):
    days, _, clock = value.rpartition("-")
    total = 0.0
    for field in clock.split(":"):
        total = total * 60 + float(field)
    return total + int(days or "0") * 86400


def sample(children):
    """User + kernel CPU seconds and resident KiB of only the spawned PIDs."""
    ids = {child.pid: label for label, child in children.items()}
    begin = time.monotonic()
    if sys.platform.startswith("linux"):
        hz = os.sysconf("SC_CLK_TCK")
        page = os.sysconf("SC_PAGE_SIZE") // 1024
        rows = {}
        for pid, label in ids.items():
            fields = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()
            rows[label] = ((int(fields[11]) + int(fields[12])) / hz, int(fields[21]) * page)
    else:
        query = ["ps", "-p", ",".join(map(str, ids)), "-o", "pid=,time=,rss="]
        result = subprocess.check_output(query, text=True)
        rows = {}
        for line in result.splitlines():
            pid, used, rss = line.split()
            rows[ids[int(pid)]] = (cpu_time(used), int(rss))
    if rows.keys() != children.keys():
        raise RuntimeError("A benchmark child exited during resource sampling")
    return (begin + time.monotonic()) / 2, rows


def resources(start, end):
    elapsed = end[0] - start[0]
    out = {"sample_s": round(elapsed, 4)}
    for key in ("host", "workers"):
        names = [n for n in start[1] if (n == "host") == (key == "host")]
        if not names:
            continue
        cpu = sum(end[1][n][0] - start[1][n][0] for n in names)
        out[key] = dict(cpu_seconds=round(cpu, 3), pct_one_core=round(100 * cpu / elapsed, 2),
                        rss_kib_begin=sum(start[1][n][1] for n in names),
                        rss_kib_end=sum(end[1][n][1] for n in names))
    return out


def read(folder, marker):
    return json.loads((folder / (marker + ".json")).read_text())


def timing(span, cpu):
    secs = span["elapsed_us"] / 1_000_000
    series = span["series"]
    steps, clocks = series["step_us"], series["clock_us"]
    gaps = [b-a for a, b in zip(clocks, clocks[1:])]
    if any(len(line) != len(steps) for line in series.values()):
        raise RuntimeError("Unpaired step observations")
    for i, step in enumerate(steps):
        if series["advance_us"][i] < 0 or sum(series[k][i] for k in ("advance_us", "snapshot_us", "poll_us")) > step:
            raise RuntimeError("Server timing boundaries changed")
    sent = [v for v in series["snapshot_us"] if v]
    traffic = dict(span["transport"])
    for direction in ("tx", "rx"):
        traffic[direction + "_Bps"] = round(traffic[direction + "_bytes"] / secs, 1)
    return dict(ticks=len(steps), elapsed_s=secs, hz=round(len(steps) / secs, 3),
                step_us=quantiles(steps), advance_us=quantiles(series["advance_us"]), poll_us=quantiles(series["poll_us"]),
                snapshot_ticks=len(sent), snapshot_us=quantiles(sent) if sent else {},
                over_budget=sum(v > BUDGET_US for v in steps), gap_us=quantiles(gaps),
                gaps_over_two_periods=sum(g > 2 * BUDGET_US for g in gaps),
                transport=traffic, resources=cpu)


def room_report(name, events, actors, peers, ticks):
    count = len(peers)
    expected = events["frames"]
    if expected != ticks // 2 or not count or not events["shots"] or not events["batches"]:
        raise RuntimeError(f"{name}: incomplete server workload")
    if any(p["largest"] > 1180 or not p["sent"] or not p["ack_steps"] or not p["purchases"]
           or not 0 < p["frames"] <= expected or not p["exact_batches"] for p in peers):
        raise RuntimeError(f"{name}: message limit, purchase, ACK, movement or reliable delivery failed")
    pilots = [p for p in peers if p["pilot"]]
    if not pilots or any(p["frames"] != p["full_decodes"] for p in pilots):
        raise RuntimeError(f"{name}: control connection bypassed the production decoder")
    if len({p["slot"] for p in peers}) != count:
        raise RuntimeError(f"{name}: duplicate seat")
    traces = [actors[name + str(p["slot"])] for p in peers]
    if any(not t["ack_steps"] or not t["shots"] or t["metres"] <= .1 for t in traces):
        raise RuntimeError(f"{name}: server did not apply movement, fire and input")
    missed = sum(expected - p["frames"] for p in peers)
    result = dict(clients=count, pilots=len(pilots), expected_frames_per_client=expected,
                  missing_frames=missed, missing_pct=round(100 * missed / (expected * count), 4),
                  longest_gap=max(p["gap"] for p in peers), repairs=sum(p["repair_parts"] for p in peers),
                  shared_batch_ids=len(events["batches"]), exact_batch_lists=count,
                  app_tx_bytes=sum(p["tx_bytes"] for p in peers), app_rx_bytes=sum(p["rx_bytes"] for p in peers),
                  largest=max(p["largest"] for p in peers),
                  rtt_ms=quantiles([v for p in peers for v in p["rtt_ms"]]))
    for key in ("shots", "hits", "frags"):
        result[key] = events[key]
        result[key + "_decoded"] = quantiles([p[key] for p in peers])
    result["score_before"] = events["score_before"]
    result["score_after"] = events["score_after"]
    gained = sum(result["score_after"]) - sum(result["score_before"])
    if gained < 0 or gained > events["frags"]:
        raise RuntimeError(f"{name}: score did not match eliminations")
    for key in ("frames", "full_decodes", "sent", "ack_steps", "max_lag", "rx_bytes", "tx_bytes"):
        result[key] = quantiles([p[key] for p in peers])
    for key in ("metres", "lives", "shots", "ack_steps", "input_steps"):
        result["actor_" + key] = quantiles([t[key] for t in traces])
    return result


def summarize(folder, spec, samples):
    server = read(folder, "host")
    pre, active, post = ("before", "active", "after")
    result = {k: timing(server["spans"][k], resources(*samples[k])) for k in (pre, active, post)}
    if result[active]["ticks"] != spec["ticks"] or not result[active]["snapshot_ticks"]:
        raise RuntimeError("Wrong measurement interval or no real snapshots")
    population = read(folder, "active_begin")["population"]
    final = read(folder, "active_end")["population"]
    if any(population[key] != final[key] for key in population if key != "repairs"):
        raise RuntimeError("Membership changed during the measured window")
    for key in ("before_begin", "before_end", "after_begin", "after_end"):
        if any(read(folder, key)["population"].values()):
            raise RuntimeError(f"Not empty at {key}")
    if any(server["cleanup"].values()):
        raise RuntimeError("Room or transport cleanup failed")
    groups = {}
    for index, job in enumerate(spec["workers"]):
        group = read(folder, f"worker{index}")["players"]
        if len(group) != job["count"]:
            raise RuntimeError("Connection count changed")
        groups.setdefault(job["room"], []).extend(group)
    seats = sum(map(len, groups.values()))
    if len(server["actors"]) != seats or population["peers"] != seats:
        raise RuntimeError("Wrong number of independent peers")
    rooms = {}
    for room, peers in groups.items():
        if population[room] != {"duel": 2, "quick": 60, "friends": spec["size"] * 2}[room]:
            raise RuntimeError("Unexpected bot population")
        summary = room_report(room, server["events"][room], server["actors"], peers, spec["ticks"])
        summary["bots"] = population[room] - len(peers)
        # Physical processes share one host. A saturated generator can
        # still receive snapshots while failing to supply 70 commands/s.
        seconds = result[active]["elapsed_s"]
        summary["input_hz"] = quantiles([round(p["sent"] / seconds, 3) for p in peers])
        rooms[room] = summary
    return dict(result, rooms=rooms, cleanup_ticks=server["cleanup_ticks"], population=population,
                protocol=server["protocol"], friends=server["friends"], workers=len(spec["workers"]))


def execute(exe, folder, spec):
    children = {}
    (folder / "profile.json").write_text(json.dumps(spec))

    def start(name, script, *args):
        command = [exe, "--headless", "--path", str(ROOT), "--audio-driver", "Dummy",
                   "--log-file", str(folder / (name + ".log")), "--script", "res://tests/" + script + ".gd",
                   "--", str(folder), *args]
        with (folder / (name + ".out")).open("wb") as stream:
            children[name] = subprocess.Popen(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT)

    def wait_for(name, limit):
        deadline = time.monotonic() + limit
        marker = folder / (name + ".json")
        while not marker.is_file():
            for key, child in children.items():
                if child.poll() not in (None, 0) or (key == "host" and child.poll() == 0 and not marker.exists()):
                    raise RuntimeError(f"{key} exited early waiting for {name}")
            if time.monotonic() > deadline:
                raise RuntimeError(f"Timeout waiting for {name}")
            time.sleep(.012)

    def span(name, limit):
        wait_for(name + "_begin", limit)
        tracked = children if name == "active" else {"host": children["host"]}
        begin = sample(tracked)
        wait_for(name + "_end", 20 + spec["ticks"] / HZ)
        return begin, sample(tracked)

    try:
        start("host", "dedicated_host")
        measurements = {"before": span("before", 20)}
        for i in range(len(spec["workers"])):
            start(f"w{i}", "dedicated_clients", str(i))
        measurements["active"] = span("active", 55)
        measurements["after"] = span("after", 34)
        for key, child in children.items():
            status = child.wait(timeout=8)
            text = (folder / f"{key}.out").read_text(errors="replace")
            if status or "PASS dedicated" not in text or any(m in text for m in ("ERROR:", "WARNING:", "FAIL ")):
                raise RuntimeError(f"{key} exit {status} or diagnostics")
        return summarize(folder, spec, measurements)
    except Exception:
        for path in sorted(folder.glob("*.out")):
            log = path.read_text(errors="replace")
            print(path.name, log[-550:], file=sys.stderr)
        raise
    finally:
        for child in children.values():
            if child.poll() is None:
                child.terminate()
        for child in children.values():
            try:
                child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--report", type=Path, default=WORK / "latest.json")
    parser.add_argument("--seconds", type=int, default=15)
    parser.add_argument("--cases", choices=tuple(CASES), nargs="+", default=list(CASES))
    args = parser.parse_args()
    if not 6 <= args.seconds <= 30 or len(set(args.cases)) != len(args.cases):
        parser.error("use 6 to 30 seconds and list each workload once")
    if sys.platform != "darwin" and not sys.platform.startswith("linux"):
        parser.error("resource accounting requires macOS or Linux")
    WORK.mkdir(parents=True, exist_ok=True)
    version = subprocess.check_output([args.godot, "--version"], cwd=ROOT, text=True).strip()
    data = dict(godot=version, platform=sys.platform, machine=platform.machine(),
                logical_cpus=os.cpu_count(), hz=HZ, step_budget_us=round(BUDGET_US, 3), cases={})
    for name in args.cases:
        spec = profile(name, args.seconds)
        print(f"Starting {name} on loopback:{spec['port']} ({args.seconds} simulation seconds)", flush=True)
        with tempfile.TemporaryDirectory(dir=WORK) as tmp:
            result = execute(args.godot, Path(tmp), spec)
        active = result["active"]
        print(f"  {active['hz']} Hz, p99 {active['step_us']['p99']} us, "
              f"{active['over_budget']} late steps, {result['cleanup_ticks']} ticks to empty", flush=True)
        print("  Lowest submitted commands/s:",
              {key: room["input_hz"]["min"] for key, room in result["rooms"].items()}, flush=True)
        data["cases"][name] = result
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")
    print("PASS dedicated server measurements", args.report)


if __name__ == "__main__":
    main()

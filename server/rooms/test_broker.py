#!/usr/bin/env python3
"""Run the real broker and game on temporary loopback ports only."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager, ExitStack
from http.client import HTTPConnection
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".work/road/rooms"


def local_ports():
    for _ in range(10):
        with ExitStack() as stack:
            first, second = [stack.enter_context(socket.socket(socket.AF_INET, socket.SOCK_DGRAM))
                             for _ in range(2)]
            first.bind(("127.0.0.1", 0))
            port = first.getsockname()[1]
            if port >= 65535 or port in (31819, 31820, 31821):
                continue
            try:
                second.bind(("127.0.0.1", port + 1))
            except OSError:
                continue
            return port
    raise RuntimeError("No consecutive local UDP ports")


@contextmanager
def broker(godot, ttl):
    WORK.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        env = dict(os.environ, TMPDIR=tmp)
        server = subprocess.Popen(
            [sys.executable, "server/rooms/broker.py", "--godot", godot,
             "--http-port", "0", "--first-port", str(local_ports()), "--max-rooms", "2",
             "--ticket-seconds", str(ttl)],
            cwd=ROOT, env=env, stdout=subprocess.PIPE, text=True,
        )
        try:
            line = server.stdout.readline()
            assert line.startswith("Rooms API http://127.0.0.1:")
            yield int(line.strip().rsplit(":", 1)[1]), Path(tmp)
        finally:
            server.terminate()
            server.wait(timeout=8)
            server.stdout.close()
            assert server.returncode == 0
            assert not list(Path(tmp).glob("dusk-room-*")), "Worker directory left behind"


def request(port, path="/healthz", payload="", status=200):
    conn = HTTPConnection("127.0.0.1", port, timeout=15)
    try:
        conn.request("GET" if path == "/healthz" else "POST", path, payload,
                     headers={"Content-Type": "application/json"})
        response = conn.getresponse()
        assert response.status == status, (path, response.status, status)
        assert response.getheader("Cache-Control") == "no-store"
        return json.loads(response.read())
    finally:
        conn.close()


def lifecycle(godot):
    with broker(str(WORK / "missing-godot"), 2) as (port, _):
        assert request(port, "/v1/rooms", "{}", 503) == {"error": "unavailable"}
        assert request(port)["rooms"] == 0 and request(port)["failed"] == 1
    with broker(godot, 2) as (port, tmp):
        for body in ["{", "[]", '{"name":"test"}', " " * 257]:
            assert request(port, "/v1/rooms", body, 400) == {"error": "invalid_request"}
        for code in ["0I2345", "abc", 123456, "АБВГДЕ"]:
            body = json.dumps({"code": code})
            assert request(port, "/v1/join", body, 400) == {"error": "invalid_code"}
        with ThreadPoolExecutor(max_workers=2) as pool:
            a, b = list(pool.map(lambda _: request(port, "/v1/rooms", "", 201), range(2)))
        assert a["port"] != b["port"] and a["code"] != b["code"]
        assert request(port, "/v1/rooms", "{}", 429) == {"error": "limit"}
        for invite in (a, b):
            assert invite["ttl"] == 2 and len(bytes.fromhex(invite["ticket"])) == 16
            assert invite["host"] == "127.0.0.1" and len(invite["code"]) == 6
        deadline = time.monotonic() + 6
        while request(port)["rooms"] and time.monotonic() < deadline:
            time.sleep(0.1)
        assert request(port)["expired"] == 2 and not list(tmp.glob("dusk-room-*"))
        assert request(port, "/v1/join", json.dumps({"code": a["code"]}), 404) == {"error": "closed"}
        # Also test SIGTERM cleanup with a room still allocated.
        request(port, "/v1/rooms", "{}", 201)
    print("ROOMS PASS parallel allocation + expiry + shutdown")


def gameplay(godot):
    with broker(godot, 7) as (port, tmp):
        run = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--log-file", str(tmp / "probe.log"),
             "--script", "res://server/rooms/loopback.gd"],
            cwd=ROOT, env=dict(os.environ, DUSK_TEST_HTTP_PORT=str(port), TMPDIR=str(tmp)),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=45,
        )
        print(run.stdout, end="")
        if run.returncode or "ROOMS PASS" not in run.stdout or "ERROR:" in run.stdout:
            for log in tmp.glob("dusk-room-*/worker.log"):
                print(log.read_text()[-2000:])
            raise RuntimeError("Loopback integration failed")
        assert request(port)["failed"] == 0


def client_game(godot):
    with broker(godot, 30) as (port, tmp):
        run = subprocess.run(
            [godot, "--headless", "--path", str(ROOT), "--log-file", str(tmp / "game.log"),
             "--script", "res://tests/online_room.gd", "--", "--touch", "--mute"],
            cwd=ROOT, env=dict(os.environ, DUSK_TEST_HTTP_PORT=str(port), TMPDIR=str(tmp)),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=70,
        )
        print(run.stdout, end="")
        if run.returncode or "PASS: game UI" not in run.stdout or "ERROR:" in run.stdout or "ObjectDB instances were leaked" in run.stdout:
            raise RuntimeError("Directory client integration failed")
        assert request(port)["failed"] == 0


if __name__ == "__main__":
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--godot", default="godot")
    options.add_argument("--game", action="store_true", help="Only run the interactive client integration")
    args = options.parse_args()
    if not args.game:
        gameplay(args.godot)
        lifecycle(args.godot)
    client_game(args.godot)

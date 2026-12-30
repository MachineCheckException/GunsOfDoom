#!/usr/bin/env python3
"""Loopback HTTP control plane for one isolated Godot process per invitation."""
import argparse
import ipaddress
import json
import os
from pathlib import Path
import secrets
import signal
import socket
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[2]
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
START_TIMEOUT = 10
MAX_TICKETS = 96
EVENTS = ("leave", "timeout", "lost", "rejoin")


class Room:
    def __init__(self, broker, port):
        config = broker.config
        self.broker = broker
        self.port = port
        self.players = self.capacity = self.phase = 0
        self.claimed = self.ended = False
        self.pulse = time.monotonic()
        self.deadline = self.pulse + START_TIMEOUT
        self.ready = threading.Event()
        self.temp = tempfile.TemporaryDirectory(prefix="dusk-room-")
        self.directory = Path(self.temp.name)
        self.lease = self.directory / "lease"
        self.tickets = {}
        try:
            self.lease.touch()
            env = dict(os.environ, DUSK_ROOM_DIR=str(self.directory),
                       DUSK_ROOM_BIND=config.bind, DUSK_ROOM_PORT=str(port))
            self.process = subprocess.Popen(
                [config.godot, "--headless", "--path", str(ROOT),
                 "--log-file", str(self.directory / "worker.log"),
                 "--script", "res://server/rooms/worker.gd"],
                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, env=env, cwd=ROOT,
            )
        except OSError:
            self.temp.cleanup()
            raise
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        # Discard game logs. Only aggregate events and occupancy cross this boundary.
        try:
            with self.process.stdout as output:
                for line in output:
                    fields = line.decode("utf-8", "replace").split()
                    if fields == ["PULSE"]:
                        self.pulse = time.monotonic()
                    elif len(fields) == 2 and fields[0] == "EVENT" and fields[1] in EVENTS:
                        with self.broker.lock:
                            self.broker.events[fields[1]] += 1
                    elif len(fields) == 4 and fields[0] == "ROOM":
                        with self.broker.lock:
                            self.players, self.capacity, self.phase = map(int, fields[1:])
                            self.claimed |= self.players > 0
                            self.ended |= self.claimed and self.players == 0
                            self.ready.set()
        finally:
            self.ended = True
            self.ready.set()

    def issue(self, code, config):
        if len(self.tickets) >= MAX_TICKETS:
            return 429, {"error": "limit"}
        ticket = secrets.token_hex(16)
        deadline = int((time.time() + config.ticket_seconds) * 1000)
        path = self.directory / ticket
        path.write_text(str(deadline), encoding="ascii")
        self.tickets[path] = deadline
        return 200, {"code": code, "host": config.advertise, "port": self.port,
                     "ticket": ticket, "ttl": config.ticket_seconds}

    def maintain(self, now):
        if self.process.poll() is not None or now - self.pulse > START_TIMEOUT:
            return "failed"
        if self.ended:
            return "empty"
        if not self.claimed and now >= self.deadline:
            return "expired"
        self.lease.touch()
        for path, deadline in list(self.tickets.items()):
            if time.time() * 1000 >= deadline:
                path.unlink(missing_ok=True)
            if not path.exists():
                del self.tickets[path]
        return None

    def stop(self):
        if self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
        self.temp.cleanup()


class Broker(ThreadingHTTPServer):
    # The reverse proxy handles TLS, external rate limits and connection queues.
    daemon_threads = True
    request_queue_size = 32

    def __init__(self, config):
        self.config = config
        self.rooms = {}
        self.lock = threading.Lock()
        self.handlers = threading.BoundedSemaphore(16)
        self.stats = dict(created=0, failed=0, empty=0, expired=0)
        self.events = dict.fromkeys(EVENTS, 0)
        self.stopping = False
        self.next_sweep = 0
        super().__init__(("127.0.0.1", config.http_port), Handler)

    def verify_request(self, request, client_address):
        request.settimeout(4)
        return self.handlers.acquire(blocking=False)

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.handlers.release()

    def health(self):
        with self.lock:
            return dict(self.stats, rooms=len(self.rooms), capacity=self.config.max_rooms,
                        players=sum(room.players for room in self.rooms.values()),
                        matches=sum(room.phase == 2 for room in self.rooms.values()),
                        events=dict(self.events))

    def _free_port(self):
        taken = {room.port for room in self.rooms.values()}
        first = self.config.first_port
        for port in range(first, first + self.config.max_rooms):
            if port in taken:
                continue
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
                try:
                    probe.bind((self.config.bind, port))
                except OSError:
                    continue
            return port
        return None

    def create(self):
        with self.lock:
            if self.stopping or len(self.rooms) >= self.config.max_rooms:
                return 429, {"error": "limit"}
            port = self._free_port()
            if port is None:
                return 503, {"error": "unavailable"}
            code = "".join(secrets.choice(ALPHABET) for _ in range(6))
            while code in self.rooms:
                code = "".join(secrets.choice(ALPHABET) for _ in range(6))
            try:
                room = Room(self, port)
            except OSError:
                self.stats["failed"] += 1
                raise
            self.rooms[code] = room
        # A cold Godot launch must not stall existing matches or the HTTP listener.
        started = room.ready.wait(START_TIMEOUT)
        with self.lock:
            if self.rooms.get(code) is not room:
                return 503, {"error": "unavailable"}
            if not started or room.ended or not room.capacity:
                self._remove(code, "failed")
                return 503, {"error": "unavailable"}
            room.deadline = time.monotonic() + self.config.ticket_seconds
            self.stats["created"] += 1
            _, issued = room.issue(code, self.config)
            return 201, issued

    def join(self, raw):
        if not isinstance(raw, str) or not raw.isascii():
            return 400, {"error": "invalid_code"}
        code = raw.upper().replace(" ", "").replace("-", "")
        if len(code) != 6 or any(char not in ALPHABET for char in code):
            return 400, {"error": "invalid_code"}
        with self.lock:
            room = self.rooms.get(code)
            if not room or room.ended or room.process.poll() is not None:
                return 404, {"error": "closed"}
            if not room.claimed:
                return 409, {"error": "starting"}
            if room.phase != 0:
                return 409, {"error": "busy"}
            if room.players >= room.capacity:
                return 409, {"error": "full"}
            return room.issue(code, self.config)

    def _remove(self, code, reason):
        self.rooms.pop(code).stop()
        self.stats[reason] += 1

    def service_actions(self):
        now = time.monotonic()
        if now < self.next_sweep:
            return
        self.next_sweep = now + 1
        with self.lock:
            for code, room in list(self.rooms.items()):
                try:
                    reason = room.maintain(now)
                except OSError:
                    reason = "failed"
                if reason:
                    self._remove(code, reason)

    def server_close(self):
        super().server_close()
        with self.lock:
            self.stopping = True
            for room in self.rooms.values():
                room.stop()
            self.rooms.clear()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass  # Neither request lines nor bodies belong in diagnostics.

    def reply(self, status, data):
        body = json.dumps(data, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/healthz":
            self.reply(200, self.server.health())
        else:
            self.reply(404, {"error": "invalid_request"})

    def do_POST(self):
        try:
            if self.headers.get("Transfer-Encoding") or len(self.headers.get_all("Content-Length", [])) > 1:
                raise ValueError
            size = int(self.headers.get("Content-Length", "0"))
            if size < 0 or size > 256:
                raise ValueError
            body = self.rfile.read(size)
            if len(body) != size:
                raise ValueError
            data = json.loads(body.decode("utf-8")) if body else {}
            if self.path == "/v1/rooms" and data == {}:
                result = self.server.create()
            elif self.path == "/v1/join" and isinstance(data, dict) and set(data) == {"code"}:
                result = self.server.join(data["code"])
            else:
                raise ValueError
        except ValueError:
            result = 400, {"error": "invalid_request"}
        except OSError:
            result = 503, {"error": "unavailable"}
        self.reply(*result)


def options():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot", help="Godot executable matching this project")
    parser.add_argument("--http-port", type=int, default=32190)
    parser.add_argument("--bind", default="127.0.0.1", help="ENet bind IPv4, defaults to loopback")
    parser.add_argument("--advertise", help="IPv4 returned to clients, defaults to --bind")
    parser.add_argument("--first-port", type=int, default=32191)
    parser.add_argument("--max-rooms", type=int, default=4)
    parser.add_argument("--ticket-seconds", type=int, default=30)
    config = parser.parse_args()
    config.advertise = config.advertise or config.bind
    try:
        ipaddress.IPv4Address(config.bind)
        host = ipaddress.IPv4Address(config.advertise)
        if host.is_unspecified or host.is_multicast:
            parser.error("--advertise must be a reachable IPv4 address")
    except ValueError:
        parser.error("--bind and --advertise must be IPv4 addresses")
    if not 1 <= config.max_rooms <= 64 or not 1 <= config.ticket_seconds <= 300:
        parser.error("use 1..64 rooms and a 1..300 second ticket lifetime")
    ports = range(config.first_port, config.first_port + config.max_rooms)
    if ports[0] < 1024 or ports[-1] > 65535 or 31820 in ports or 31821 in ports:
        parser.error("UDP range must be within 1024..65535 and avoid LAN ports 31820/31821")
    if not 0 <= config.http_port <= 65535:
        parser.error("invalid HTTP port")
    return config


def main():
    with Broker(options()) as server:
        def finish(*_):
            threading.Thread(target=server.shutdown, daemon=True).start()
        signal.signal(signal.SIGTERM, finish)
        signal.signal(signal.SIGINT, finish)
        print(f"Rooms API http://127.0.0.1:{server.server_port}", flush=True)
        server.serve_forever(poll_interval=0.25)


if __name__ == "__main__":
    main()

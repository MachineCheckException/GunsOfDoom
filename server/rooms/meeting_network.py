"""Two internal Docker bridges for test_meetings.py, no host port publishing."""
from contextlib import contextmanager, ExitStack
from ipaddress import ip_address, ip_network
import json
import os
from pathlib import Path
import secrets
import select
import socket
import struct
import subprocess
import threading

LOCAL = "127.0.0.1"
IMAGE = "ubuntu:22.04"


def docker(*args):
    return subprocess.check_output(["docker", *args], text=True, timeout=30).strip()


def require_local():
    host = docker("context", "inspect", "--format", "{{ .Endpoints.docker.Host }}")
    if not host.startswith("unix://") or not os.environ.get("DOCKER_HOST", host).startswith("unix://"):
        raise RuntimeError("The virtual test needs a local Docker socket")
    # Inspect before creating anything. No network access or image download.
    return docker("image", "inspect", "--format", "{{ .Id }}", IMAGE)


def attach(stack, image, networks, seat, *args):
    script = Path(__file__).with_name("meeting_network.pl").read_text()
    container = docker("create", "--pull=never", "-i", "--network", networks[0],
                       "--read-only", "--cap-drop=ALL", "--security-opt=no-new-privileges",
                       "--user=65534:65534", "--pids-limit=16", "--log-driver=none",
                       image, "perl", "-e", script, seat, *args)
    stack.callback(docker, "rm", "-f", container)
    for name in networks[1:]:
        docker("network", "connect", name, container)
    process = subprocess.Popen(["docker", "start", "-ai", container], stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, bufsize=0)

    def finish():
        process.stdin.close()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=3)
        process.stdout.close()

    stack.callback(finish)
    if not select.select([process.stdout], [], [], 12)[0] or process.stdout.read(2) != b"\0\0":
        raise RuntimeError("Missing container readiness signal")
    endpoints = json.loads(docker("inspect", "--format", "{{json .NetworkSettings.Networks}}", container))
    if sorted(endpoints) != sorted(networks):
        raise RuntimeError("Unintended network attachment")
    return process, [endpoints[n]["IPAddress"] for n in networks]


class Routes:
    """Loopback sockets transport the native Godot endpoints into the VM.

    Outbound: client -> local socket -> edge container -> UDP on A or B
              -> room container -> room socket -> real Godot worker.
    Replies take the reverse path. There is no direct UDP forwarding.
    """
    def __init__(self, stack, selected):
        self.selected = selected
        image = require_local()
        tag = "dusk-meeting-" + secrets.token_hex(5)
        names = [tag + "-a", tag + "-b"]
        self.segments = []
        for name in names:
            net = docker("network", "create", "--internal", name)
            stack.callback(docker, "network", "rm", net)
            info = json.loads(docker("network", "inspect", net))[0]
            if not info["Internal"] or info["Driver"] != "bridge":
                raise RuntimeError("Expected an internal network")
            self.segments.append(ip_network(info["IPAM"]["Config"][0]["Subnet"]))
        if self.segments[0].overlaps(self.segments[1]):
            raise RuntimeError("Expected disjoint IP networks")
        self.room, gateways = attach(stack, image, names, "room")
        self.edges = []
        self.endpoints = []
        self.uplinks = []
        for i, name in enumerate(names):
            edge, addresses = attach(stack, image, [name], str(i), gateways[i])
            if not all(ip_address(a) in self.segments[i] for a in [gateways[i], *addresses]):
                raise RuntimeError("Test addresses do not belong to their segment")
            self.edges.append(edge)
            for target in [self.endpoints, self.uplinks]:
                sock = stack.enter_context(socket.socket(socket.AF_INET, socket.SOCK_DGRAM))
                sock.bind((LOCAL, 0))
                target.append(sock)
        self.ports = [sock.getsockname()[1] for sock in self.endpoints]
        self.counts = [[0, 0], [0, 0]]
        self.drops = [[0, 0], [0, 0]]
        self.offline = [selected.with_suffix(".stop-" + str(i)) for i in range(2)]
        self.clients = [None, None]
        self.stop = threading.Event()
        self.error = None
        self.worker = None
        self.buffers = {p.stdout: bytearray() for p in [self.room, *self.edges]}
        self.thread = threading.Thread(target=self.pump, daemon=True)

    def send(self, process, index, data):
        if not data or len(data) >= 4096:
            raise RuntimeError("Unexpected game packet size")
        frame = struct.pack(">HB", len(data) + 1, index) + data
        if process.stdin.write(frame) != len(frame):
            raise RuntimeError("UDP bridge stopped")

    def read(self, source):
        data = source.read(65536)
        if not data:
            raise RuntimeError("Container stopped")
        buf = self.buffers[source]
        buf.extend(data)
        while len(buf) >= 2:
            length = struct.unpack_from(">H", buf)[0]
            if not 2 <= length <= 4096:
                raise RuntimeError("Lost message framing")
            if len(buf) < 2 + length:
                break
            i, packet = buf[2], buf[3:2 + length]
            del buf[:2 + length]
            if self.offline[i].exists():
                self.drops[i][int(source != self.room.stdout)] += 1
                continue
            if source == self.room.stdout:
                if self.worker is None:
                    port = int(self.selected.read_text())
                    if not 1024 <= port <= 65535 or port in (31820, 31821):
                        raise RuntimeError("Unexpected allocated port")
                    self.worker = (LOCAL, port)
                self.uplinks[i].sendto(packet, self.worker)
                self.counts[i][0] += 1
            elif source == self.edges[i].stdout:
                self.endpoints[i].sendto(packet, self.clients[i])
                self.counts[i][1] += 1
            else:
                raise RuntimeError("Wrong network received a reply")

    def pump(self):
        try:
            while not self.stop.is_set():
                readers = self.endpoints + self.uplinks + list(self.buffers)
                for source in select.select(readers, [], [], 0.2)[0]:
                    if source in self.endpoints:
                        i = self.endpoints.index(source)
                        packet, address = source.recvfrom(65536)
                        if address[0] == LOCAL:
                            if self.clients[i] and self.clients[i] != address:
                                # A new ENet peer means a new source port.
                                # Late disconnects for the expired endpoint
                                # must not reach the freshly resumed socket.
                                fresh = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                                fresh.bind((LOCAL, 0))
                                self.uplinks[i].close()
                                self.uplinks[i] = fresh
                            self.clients[i] = address
                            self.send(self.edges[i], i, packet)
                    elif source in self.uplinks:
                        packet, address = source.recvfrom(65536)
                        if address == self.worker:
                            self.send(self.room, self.uplinks.index(source), packet)
                    elif source in self.buffers:
                        self.read(source)
        except Exception as error:
            self.error = error

    def close(self):
        self.stop.set()
        self.thread.join(timeout=3)
        for sock in self.uplinks:
            sock.close()
        if self.error:
            raise self.error
        if self.thread.is_alive():
            raise RuntimeError("UDP thread did not finish")


@contextmanager
def separate_networks(directory):
    with ExitStack() as stack:
        routes = Routes(stack, directory / "selected-port")
        routes.thread.start()
        stack.callback(routes.close)
        yield routes

"""Private subprocess for test_baseline. No debug endpoints or driver objects in the broker."""
import gc
import json
import os
from pathlib import Path
import subprocess
import sys
import threading
import time
import tracemalloc

from broker import Broker, Room, options


def rss(pid):
    """Current resident KiB, not the process high water mark."""
    if sys.platform == "darwin":
        return int(subprocess.check_output(["/bin/ps", "-o", "rss=", "-p", str(pid)]))
    for line in Path(f"/proc/{pid}/status").read_text().splitlines():
        if line.startswith("VmRSS:"):
            return int(line.split()[1])
    raise RuntimeError("Process has no current RSS")


def descriptors():
    count = 0
    for name in os.listdir("/dev/fd" if sys.platform == "darwin" else "/proc/self/fd"):
        try:
            os.fstat(int(name))  # Ignore listdir's own temporary descriptor.
        except OSError:
            continue
        count += 1
    return count


def check_reaped():
    # This process runs only the broker. A zero result means a child is
    # still running, a positive result means the broker left a zombie.
    try:
        os.waitpid(-1, os.WNOHANG)
    except ChildProcessError:
        return
    raise RuntimeError("Broker still has children after the rooms drained")


def measure(server, command):
    wall, cpu = time.monotonic(), time.process_time()
    time.sleep(0.55)  # At least two serve_forever polls, without HTTP sampling.
    cpu_ms_s = 1000 * (time.process_time() - cpu) / (time.monotonic() - wall)
    with server.lock:
        pids = tuple(r.process.pid for r in server.rooms.values() if r.process.poll() is None)
    if command != "live":
        check_reaped()
    workers_kib = sum(rss(pid) for pid in pids)
    # The entire pass/fail series runs under normal GC. Only the extra
    # diagnostic after the last idle sample is allowed to clear caches.
    if command == "collect":
        gc.collect()
    traced, _ = tracemalloc.get_traced_memory()
    objects = gc.get_objects()
    tracked = len(objects)
    rooms = sum(isinstance(o, Room) for o in objects)
    processes = sum(isinstance(o, subprocess.Popen) for o in objects)
    del objects
    # Separate retained allocations from the broker's own source lines
    # from allocator pages, Python libraries and probe overhead.
    traces = tracemalloc.take_snapshot().traces
    broker_bytes = sum(t.size for t in traces if t.traceback[0].filename.endswith("/server/rooms/broker.py"))
    del traces
    return dict(health=server.health(), workers=len(pids), workers_kib=workers_kib,
                rooms=rooms, processes=processes, fds=descriptors(), threads=threading.active_count(),
                tracked=tracked, traced_bytes=traced, broker_bytes=broker_bytes, rss_kib=rss(os.getpid()),
                cpu_ms_s=round(cpu_ms_s, 3))


def main():
    config = options()
    if config.bind != "127.0.0.1" or config.advertise != config.bind or config.http_port != 0:
        raise RuntimeError("Use the local test_baseline.py driver")
    tracemalloc.start()
    with Broker(config) as server:
        service = threading.Thread(target=server.serve_forever, args=(0.25,))
        service.start()
        try:
            print(server.server_port, flush=True)
            for command in sys.stdin:
                print(json.dumps(measure(server, command.strip())), flush=True)
        finally:
            server.shutdown()
            service.join()


if __name__ == "__main__":
    main()

"""Local Docker only. All volumes and containers are owned by this run."""

import json
import math
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import requests

MB = 1 << 20
GROUPS = {
    "free": (0, 0, 0),
    "128": (0.25, 128, 80),
    "256": (0.25, 256, 160),
    "512": (0.5, 512, 350),
}
API = "/api/renovation/v1"
IMAGE = "alpine:3.23"


def docker(*args):
    return subprocess.check_output(["docker", *args], text=True).strip()


def now():
    return time.time_ns() // 1000000


class Server:
    def __init__(self, root, version, group, mode, data=None):
        self.root, self.version, self.group = root, version, group
        self.label = f"{version}-{group}-{mode}"
        self.rows = []
        cpu, mem, soft = GROUPS[group]
        # Never run the original archive implementation unbounded.
        if version == "before" and group == "free" and mode == "archives":
            mem = 4096
        self.cap = mem
        options = []
        if cpu:
            options += ["--cpus", str(cpu), "-e", f"GOMEMLIMIT={soft}MiB"]
        if mem:
            options += ["--memory", f"{mem}m", "--memory-swap", f"{mem}m"]
        self.id = docker(
            "create",
            "--label",
            "renojot.m6=isolated",
            "-p",
            "127.0.0.1::8090",
            *options,
            "-v",
            f"{root / version}:/server:ro",
            "-v",
            f"{data}:/data" if data else "/data",
            "-v",
            "/work",
            "-e",
            "TMPDIR=/work",
            "-e",
            "RENOJOT_DATA_DIR=/data",
            "-e",
            f"M6_IDLE={int(mode == 'idle')}",
            "-e",
            "RENOJOT_MAX_PROJECT_STORAGE_MB=3072",
            IMAGE,
            "/server",
            "serve",
            "--http=0.0.0.0:8090",
        )
        self.started = 0

    def start(self):
        self.started = now()
        docker("start", self.id)
        self.url = "http://" + docker("port", self.id, "8090/tcp")
        while now() - self.started < 30000:
            try:
                r = requests.get(self.url + API + "/health", timeout=1)
                r.raise_for_status()
                return now() - self.started
            except requests.ConnectionError:
                time.sleep(0.01)
        raise RuntimeError("health check timed out")

    def samples(self):
        lines = docker(
            "logs", "--since", f"{self.started / 1000:.3f}", self.id
        ).splitlines()
        return [
            list(map(int, line.split()[1:])) for line in lines if line.startswith("M6 ")
        ]

    def record(self, name, start, end, latencies, status="ok", **extra):
        # Sample before cleanup verification. Do not include docker CLI or
        # client-side ZIP validation time in request latency.
        time.sleep(0.1)
        trace = self.samples()
        if not trace:
            raise RuntimeError("missing cgroup trace")
        begin = max((i for i, s in enumerate(trace) if s[0] <= start), default=0)
        last = next((i for i, s in enumerate(trace) if s[0] >= end), len(trace) - 1)
        part = trace[begin : last + 1]
        a, b = part[0], part[-1]
        killed = docker("inspect", "-f", "{{.State.OOMKilled}}", self.id) == "true"
        high = lambda i: max(s[i] for s in part)
        mib = lambda n: round(n / MB, 2)
        lat = sorted(latencies)
        row = dict(
            version=self.version,
            group=self.group,
            cap=self.cap,
            scenario=name,
            status="oom" if killed else status,
            ms=end - start,
            n=len(lat),
            mean=round(sum(lat) / len(lat), 2) if lat else None,
            p95=round(lat[math.ceil(len(lat) * 0.95) - 1], 2) if lat else None,
            rss=mib(b[1]),
            rssMax=mib(high(1)),
            hwm=mib(b[2]),
            heap=mib(high(3)),
            heapSys=mib(high(4)),
            gc=b[5] - a[5],
            mem=mib(high(6)),
            peak=mib(b[7]),
            cache=mib(high(8)),
            oom=max(b[9] - a[9], int(killed)),
            kills=max(b[10] - a[10], int(killed)),
            cpu=round((b[11] - a[11]) / max(1, b[0] - a[0]) / 10, 2),
            tmp=mib(high(12)),
            left=None if killed else trace[-1][12],
            throttled=b[13] - a[13],
            samples=len(part),
            **extra,
        )
        self.rows.append(row)
        print(
            self.label,
            name,
            row["status"],
            row["ms"],
            "ms",
            row["rssMax"],
            "MiB",
            flush=True,
        )
        (self.root / (self.label + ".json")).write_text(json.dumps(self.rows, indent=2))
        return row

    def close(self):
        docker("rm", "-fv", self.id)


def idle(root, version, group):
    server = Server(root, version, group, "idle")
    try:
        ms = server.start()
        end = now()
        server.record("cold", server.started, end, [ms])
        start = now()
        time.sleep(600)
        server.record("idle", start, now(), [])
    finally:
        server.close()


if __name__ == "__main__":
    root = Path(sys.argv[1]).resolve()
    with ThreadPoolExecutor(4) as pool:
        futures = [pool.submit(idle, root, sys.argv[2], g) for g in GROUPS]
        for f in futures:
            f.result()

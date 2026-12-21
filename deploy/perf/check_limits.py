"""Boundary and ENOSPC checks using disposable isolated volumes."""

import secrets
import sys
import time
from pathlib import Path
from types import SimpleNamespace

import requests
from load import User
from measure import API, IMAGE, MB, docker


def check(root, full):
    # Only fault injection uses tmpfs. All timed tests use disk.
    work = ["--tmpfs", "/work:size=1m"] if full else ["-v", "/work"]
    cid = docker(
        "run",
        "-d",
        "--cpus=.25",
        "--memory=128m",
        "--memory-swap=128m",
        "--label",
        "renojot.m6=isolated",
        "-p",
        "127.0.0.1::8090",
        *work,
        "-e",
        "GOMEMLIMIT=80MiB",
        "-e",
        "TMPDIR=/work",
        "-v",
        "/data",
        "-e",
        "RENOJOT_DATA_DIR=/data",
        "-v",
        f"{root}/after:/server:ro",
        IMAGE,
        "/server",
        "serve",
        "--http=0.0.0.0:8090",
    )
    try:
        url = "http://" + docker("port", cid, "8090/tcp")
        for _ in range(100):
            try:
                if requests.get(url + API + "/health", timeout=2).ok:
                    break
            except requests.ConnectionError:
                pass
            time.sleep(0.1)
        a = User(SimpleNamespace(url=url), 0, secrets.token_urlsafe(18), True)
        p = a.project("Boundary")
        if full:
            a.upload(p, [(root / "2.jpg").read_bytes()])
            r = a.http.get(url + API + p + "/export/archive.zip", timeout=20)
            assert (
                r.status_code == 507 and r.json()["code"] == "archive_storage_full"
            ), r.status_code
        else:
            data = (root / "20.jpg").read_bytes()
            atts = a.upload(p, [data] * 9)
            a.verify(atts, [data] * 9)
            for files, expected in [
                ([data + b"!"], 413),
                ([data[:1024]] * 10, 400),
                ([data] * 10, 413),
            ]:
                resp = a.http.post(
                    url + API + p + "/records",
                    timeout=60,
                    files=[("files", ("pic.jpg", v)) for v in files],
                )
                assert resp.status_code == expected, resp.status_code
            assert a.call(p + "/quota")["usedBytes"] == 180 * MB
        assert not docker("exec", cid, "ls", "-A", "/work")
        print("ENOSPC" if full else "9x20 MiB + rejection", "passed")
    finally:
        docker("rm", "-fv", cid)


if __name__ == "__main__":
    for fault in [True, False]:
        check(Path(sys.argv[1]).resolve(), fault)

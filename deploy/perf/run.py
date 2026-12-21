import json
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path

import requests
from load import User
from measure import GROUPS, IMAGE, Server, docker, now


def users(server, password, register=False):
    a, b = [User(server, i, password, register) for i in range(2)]
    a.subscribe()
    b.subscribe()
    return a, b


def book(user, p):
    user.call(p + "/transactions", dict(amountCents=2500, note="M6"))


def measure(server, name, action):
    start = now()
    try:
        lat, end, details = action()
    except (requests.RequestException, ConnectionError):
        end = now()
        time.sleep(0.5)
        if docker("inspect", "-f", "{{.State.OOMKilled}}", server.id) != "true":
            raise
        left = docker(
            "run",
            "--rm",
            "--volumes-from",
            server.id + ":ro",
            IMAGE,
            "sh",
            "-c",
            "find /work -type f -exec stat -c %s {} \\;",
        )
        return server.record(
            name, start, end, [], orphanBytes=sum(map(int, left.splitlines()))
        )
    return server.record(name, start, end, lat, **details)


def interactive(server, password, photos):
    server.start()
    a, b = users(server, password, True)
    p = a.project("Daily", b)
    item = a.call(p + "/items", dict(name="test item"))

    def online():
        a.lat.clear()
        b.lat.clear()
        time.sleep(15)
        assert a.reader.is_alive() and b.reader.is_alive()
        return [], now(), {}

    measure(server, "sse", online)

    def daily():
        a.lat.clear()
        b.lat.clear()
        rev = item["revision"]
        for i in range(30):
            a.call(p + "/budget")
            b.call(p + "/items")
            book(b, p)
            result = a.call(
                p + "/items/" + item["id"],
                dict(expectedRevision=rev, name=f"item {i}"),
                "PATCH",
            )
            rev = result["revision"]
        assert a.events and b.events, "missing SSE delivery"
        return a.lat + b.lat, now(), dict(events=[a.events, b.events])

    measure(server, "daily", daily)

    for name, sizes in [
        ("5M", [5]),
        ("10M", [10]),
        ("20M", [20]),
        ("batch", [2] * 9),
        ("pair", [20]),
    ]:
        images = [photos[n] for n in sizes]
        clients = [a, b] if name == "pair" else [a]
        uploaded = []

        def upload():
            for client in clients:
                client.lat.clear()
            with ThreadPoolExecutor(len(clients)) as pool:
                uploaded.extend(pool.map(lambda c: c.upload(p, images), clients))
            return (
                [c.lat[0] for c in clients],
                now(),
                dict(files=len(images) * len(clients)),
            )

        row = measure(server, name, upload)
        if row["status"] == "oom":
            server.start()
            a, b = users(server, password)
        else:
            for attachments in uploaded:
                a.verify(attachments, images)

    def cycles():
        a.lat.clear()
        for i in range(12):
            name = f"cycle{i}"
            project = a.project(name)
            a.upload(project, [photos[5]])
            elapsed, _ = a.archive(project, [sha256(photos[5]).hexdigest()])
            a.lat.append(elapsed)
            a.call(project, dict(confirmName=name), method="DELETE")
        return a.lat, now(), dict(files=12)

    if measure(server, "cycles", cycles)["status"] == "ok":
        measure(server, "rest", lambda: (time.sleep(30) or [], now(), {}))


def archives(server, info, photos, only_large=False):
    server.start()
    a, b = users(server, info["password"])
    for name in ["2048"] if only_large else ["100", "500", "2048", "mixed"]:
        project, sizes = info["projects"]["500" if name == "mixed" else name]
        expected = [sha256(photos[n]).hexdigest() for n in sizes]

        def export():
            if name != "mixed":
                elapsed, end = a.archive(project, expected)
                return [elapsed], end, dict(files=len(expected))
            b.lat.clear()
            with ThreadPoolExecutor(1) as pool:
                future = pool.submit(a.archive, project, expected)
                while not future.done():
                    b.call(project + "/budget")
                    book(b, project)
                    time.sleep(0.1)
                elapsed, end = future.result()
            return b.lat, now(), dict(files=len(expected), zipMs=round(elapsed, 1))

        if measure(server, name, export)["status"] == "oom" and name != "mixed":
            server.start()
            a, b = users(server, info["password"])


def run(root, version, group, mode):
    info = json.loads((root / "fixture.json").read_text())
    photos = {int(f.stem): f.read_bytes() for f in root.glob("*.jpg")}
    volume = docker("volume", "create", "--label", "renojot.m6=isolated")
    try:
        if mode in ("archives", "repeat"):
            docker(
                "run",
                "--rm",
                "-v",
                info["volume"] + ":/seed:ro",
                "-v",
                volume + ":/data",
                IMAGE,
                "cp",
                "-a",
                "/seed/.",
                "/data/",
            )
        server = Server(root, version, group, mode, volume)
        try:
            if mode in ("archives", "repeat"):
                archives(server, info, photos, mode == "repeat")
            else:
                interactive(server, info["password"], photos)
        finally:
            server.close()
    finally:
        docker("volume", "rm", volume)


if __name__ == "__main__":
    root = Path(sys.argv[1]).resolve()
    if sys.argv[2] == "repeat":
        for group in ("128", "256"):
            run(root, "after", group, "repeat")
        sys.exit()
    for group in sys.argv[3:] or GROUPS:
        for mode in ["interactive", "archives"]:
            run(root, sys.argv[2], group, mode)

"""Exercise actual HTTP APIs; no database edits, synthetic accounts and JPEGs only."""

import io
import json
import secrets
import sys
import threading
import time
import uuid
import zipfile
import zlib
from collections import Counter
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryFile

import numpy as np
import requests
from measure import API, MB, Server, docker, now
from PIL import Image


def jpeg(size):
    # Seeded gradient + texture, encoded at quality 92. Fill <1% with JPEG
    # comment segments to exercise exact byte limits without trailing garbage.
    target = size * MB
    rng = np.random.default_rng(size)
    width = 4096
    height = (target // width) // 8 * 8
    for _ in range(12):
        y, x = np.ogrid[:height, :width]
        base = 128 + 45 * np.sin(x / 180) + 38 * np.cos(y / 340)
        frame = rng.normal(0, 33, (height, width, 3)).astype(np.float32)
        frame += base[:, :, None]
        out = io.BytesIO()
        Image.fromarray(frame.clip(0, 255).astype("uint8")).save(
            out, "JPEG", quality=92
        )
        b = out.getvalue()
        gap = target - len(b)
        if 4 <= gap < target * 0.01:
            break
        height = max(8, round(height * target * 0.995 / len(b) / 8) * 8)
    else:
        raise RuntimeError("cannot size JPEG")
    pad = bytearray()
    while gap:
        n = min(gap, 64000)
        if 0 < gap - n < 4:
            n -= 4
        pad.extend(b"\xff\xfe" + (n - 2).to_bytes(2, "big") + rng.bytes(n - 4))
        gap -= n
    b = b[:-2] + pad + b[-2:]
    Image.open(io.BytesIO(b)).load()
    assert len(b) == target
    return b


class User:
    def __init__(self, server, index, password, register=False):
        self.url = server.url
        self.http = requests.Session()
        self.http.trust_env = False
        self.http.headers["Accept-Encoding"] = "identity"
        self.events = 0
        self.lat = []
        email = f"m6-{index}@example.test"
        if register:
            self.call(
                "/api/collections/users/records",
                dict(
                    email=email,
                    name=f"Test{index}",
                    password=password,
                    passwordConfirm=password,
                ),
            )
        auth = self.call(
            "/api/collections/users/auth-with-password",
            dict(identity=email, password=password),
        )
        self.http.headers["Authorization"] = auth["token"]

    def call(self, path, data=None, method=None, **kw):
        if not path.startswith("/api/"):
            path = API + path
        start = time.perf_counter()
        r = self.http.request(
            method or ("GET" if data is None else "POST"),
            self.url + path,
            json=data,
            timeout=180,
            **kw,
        )
        self.lat.append((time.perf_counter() - start) * 1000)
        if not r.ok:
            raise RuntimeError((path, r.status_code, r.text[:250]))
        return r.json() if r.content else None

    def subscribe(self):
        r = self.http.get(self.url + "/api/realtime", stream=True, timeout=360)
        r.raise_for_status()
        lines = r.iter_lines(chunk_size=1)
        cid = json.loads(next(l[5:] for l in lines if l.startswith(b"data:")))[
            "clientId"
        ]
        self.call(
            "/api/realtime",
            dict(
                clientId=cid,
                subscriptions=["records", "items", "transactions", "attachments"],
            ),
        )

        def drain():
            try:
                for line in lines:
                    if line.startswith(b"data:"):
                        self.events += 1
            except (requests.RequestException, OSError):
                pass  # server stopped between test cases

        self.reader = threading.Thread(target=drain, daemon=True)
        self.reader.start()

    def project(self, name, second=None):
        path = "/projects/" + self.call("/projects", dict(name=name))["id"]
        if second:
            code = self.call(path + "/invitations", dict(role="family_admin"))["code"]
            second.call("/invitations/accept", dict(code=code))
        return path

    def upload(self, path, images):
        files = [
            ("files", (f"photo-{i}.jpg", data, "image/jpeg"))
            for i, data in enumerate(images)
        ]
        result = self.call(
            path + "/records",
            method="POST",
            files=files,
            params={"clientOpId": uuid.uuid4().hex},
        )
        assert len(result["attachments"]) == len(images)
        return result["attachments"]

    def verify(self, attachments, images):
        token = self.call("/api/files/token", {})["token"]
        for a, data in zip(attachments, images):
            path = "/api/files/{collectionId}/{id}/{fileName}".format(**a)
            r = self.http.get(self.url + path, params={"token": token}, timeout=60)
            assert r.ok and sha256(r.content).digest() == sha256(data).digest()

    def archive(self, path, expected):
        t = time.perf_counter()
        with TemporaryFile() as f:
            with self.http.get(
                self.url + API + path + "/export/archive.zip", stream=True, timeout=420
            ) as r:
                r.raise_for_status()
                for chunk in r.iter_content(256 * 1024):
                    f.write(chunk)
            elapsed = (time.perf_counter() - t) * 1000
            end = now()
            with zipfile.ZipFile(f) as z:
                manifest = json.loads(z.read("manifest.json"))
                assert manifest["projectId"] == path.split("/")[-1]
                assert len(z.infolist()) == len(expected) + 3
                assert manifest["attachmentCount"] == len(expected)
                got = []
                assert {"data/snapshot.json", "project.xlsx"} <= set(z.namelist())
                for ent in manifest["files"]:
                    digest = sha256()
                    with z.open(ent["path"]) as src:
                        for chunk in iter(lambda: src.read(MB), b""):
                            digest.update(chunk)
                    assert ent["sha256"] == digest.hexdigest()
                    assert ent["sizeBytes"] == z.getinfo(ent["path"]).file_size
                    if ent["path"].startswith("attachments/"):
                        got.append(digest.hexdigest())
                assert Counter(got) == Counter(expected)
        return elapsed, end


def seed(root):
    photos = {}
    ratios = {}
    for n in [2, 5, 8, 10, 20]:
        photos[n] = jpeg(n)
        (root / f"{n}.jpg").write_bytes(photos[n])
        ratios[n] = round(len(zlib.compress(photos[n])) / len(photos[n]), 4)
    volume = docker("volume", "create", "--label", "renojot.m6=isolated")
    server = Server(root, "after", "free", "seed", volume)
    info = dict(
        volume=volume, password=secrets.token_urlsafe(18), ratios=ratios, projects={}
    )
    try:
        server.start()
        a, b = [User(server, i, info["password"], True) for i in range(2)]
        for size in [100, 500, 2048]:
            path = a.project("Archive" + str(size), b)
            sizes = [20] * (size // 20) + ([size % 20] if size % 20 else [])
            for n in sizes:
                a.upload(path, [photos[n]])
            info["projects"][size] = [path, sizes]
            print("seeded", size, "MiB", flush=True)
        docker("stop", "-t", "10", server.id)
        with (root / "fixture.json").open("x") as f:
            f.write(json.dumps(info))
        (root / "fixture.json").chmod(0o600)
    except BaseException:
        server.close()
        docker("volume", "rm", volume)
        raise
    server.close()


if __name__ == "__main__":
    seed(Path(sys.argv[1]).resolve())

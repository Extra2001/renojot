"""Reproduce both builds and the complete matrix on a local Docker engine."""

import csv
import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory

from check_limits import check
from load import seed
from measure import GROUPS, IMAGE, docker, idle
from run import run


def report(root, dest):
    rows = []
    for version in ("before", "after"):
        for group in GROUPS:
            for mode, count in [
                ("idle", 2),
                ("interactive", 9),
                ("archives", 4),
                ("repeat", 1),
            ]:
                if mode == "repeat" and (
                    version != "after" or group not in ("128", "256")
                ):
                    continue
                data = json.loads((root / f"{version}-{group}-{mode}.json").read_text())
                if len(data) != count:
                    raise RuntimeError(f"incomplete results: {version} {group} {mode}")
                rows.extend(dict(mode=mode, **r) for r in data)
    with dest.open("x", newline="") as output:
        writer = csv.DictWriter(
            output,
            fieldnames=list(dict.fromkeys(k for r in rows for k in r)),
            lineterminator="\n",
        )
        writer.writeheader()
        writer.writerows(rows)
    print("Results", dest)
    if any(
        r["version"] == "after" and (r["status"] != "ok" or r["left"] or r["oom"])
        for r in rows
    ):
        raise RuntimeError("M6 failure, OOM or temporary files left behind")


def suite(root, dest):
    if docker("info", "--format", "{{.CgroupVersion}}") != "2":
        raise RuntimeError("cgroup v2 required")
    docker("pull", IMAGE)
    subprocess.run([Path(__file__).with_name("build.sh").resolve(), root], check=True)
    with ThreadPoolExecutor(8) as executor:
        cold = [
            executor.submit(idle, root, v, g)
            for v in ["before", "after"]
            for g in GROUPS
        ]
        seed(root)
        try:
            for group in GROUPS:
                for version in ("before", "after"):
                    for mode in ("interactive", "archives"):
                        run(root, version, group, mode)
            for g in ("128", "256"):
                run(root, "after", g, "repeat")
            for fault in (True, False):
                check(root, fault)
        finally:
            docker(
                "volume",
                "rm",
                json.loads((root / "fixture.json").read_text())["volume"],
            )
        for f in cold:
            f.result()
    report(root, dest)


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("run without -O: integrity assertions are mandatory")
    dest = Path(sys.argv[1]).resolve()
    if dest.exists():
        raise FileExistsError(dest)
    with TemporaryDirectory(prefix="renojot-m6-") as temp:
        suite(Path(temp), dest)

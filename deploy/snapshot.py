"""RenoJot SQLite online backup and isolated restore drill. Python >= 3.9."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import sqlite3
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
from contextlib import closing
from datetime import datetime, timezone

TABLES = """users projects project_members invitations records attachments items
candidates quotes handoffs record_links transactions contracts changes stages
tasks inspections issues audit_logs""".split()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def existing(path):
    require(path.is_file() and path.stat().st_size > 0, f"缺少有效数据库 {path.name}")
    return sqlite3.connect(path.resolve().as_uri() + "?mode=rw", uri=True)


def inspect(root, baseline=None):
    dbs = ["data.db"]
    if (root / "auxiliary.db").exists():
        dbs.append("auxiliary.db")
    tables, files = {}, {}
    for name in dbs:
        with closing(existing(root / name)) as db:
            require(db.execute("PRAGMA integrity_check").fetchall() == [("ok",)],
                    f"{name} 完整性检查失败")
            require(not db.execute("PRAGMA foreign_key_check").fetchone(),
                    f"{name} 外键检查失败")
            if name != "data.db":
                continue
            for table in TABLES:
                h = hashlib.sha256()
                count = 0
                # New migrations may add columns. Compare every original column
                # in its original order, including when SQLite rebuilt a table.
                actual = [r[1] for r in db.execute(f'PRAGMA table_info("{table}")')]
                columns = actual if baseline is None else baseline["tables"][table]["columns"]
                require("id" in columns and set(columns) <= set(actual), f"业务表或字段缺失 {table}")
                fields = ", ".join('"' + col.replace('"', '""') + '"' for col in columns)
                for row in db.execute(f'SELECT {fields} FROM "{table}" ORDER BY id'):
                    count += 1
                    h.update(json.dumps(row, default=bytes.hex).encode() + b"\n")
                tables[table] = {"columns": columns, "count": count, "sha256": h.hexdigest()}
            collection, = db.execute("SELECT id FROM _collections WHERE name='attachments'").fetchone()
            for uid, filename, size in db.execute('SELECT id,file,sizeBytes FROM attachments'):
                parts = (collection, uid, filename)
                require(all(p and Path(p).name == p and p != ".." for p in parts),
                        "附件路径无效")
                rel = Path("storage", *parts)
                path = root / rel
                require(path.is_file() and path.stat().st_size == size and size > 0,
                        f"缺少附件或长度不符 {uid}")
                files[str(rel)] = digest(path)
    return {"version": 1, "databases": dbs, "tables": tables, "files": files}


def backup(source, output):
    require((source / "data.db").is_file(), "缺少 data.db，已中止备份")
    require(not output.resolve().is_relative_to((source / "storage").resolve()),
            "备份目录不能位于附件目录内")
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as temp:
        root = Path(temp) / "snapshot"
        root.mkdir()
        for name in ("data.db", "auxiliary.db"):
            if name == "auxiliary.db" and not (source / name).exists():
                continue
            with closing(existing(source / name)) as src, closing(sqlite3.connect(root / name)) as dest:
                src.backup(dest)
        if (source / "storage").exists():
            shutil.copytree(source / "storage", root / "storage", symlinks=True)
        require(not any(p.is_symlink() for p in root.rglob("*")), "备份目录包含符号链接")
        manifest = inspect(root)
        for rel, expected in manifest["files"].items():
            require(digest(source / rel) == expected, "附件复制过程中内容发生变化")
        (root / "manifest.json").write_text(json.dumps(manifest, sort_keys=True))
        name = datetime.now(timezone.utc).strftime("renojot-backup-%Y%m%dT%H%M%S%fZ.tar.gz")
        archive = Path(temp) / name
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(root, arcname=".")
        checksum = Path(temp) / (name + ".sha256")
        checksum.write_text(f"{digest(archive)}  {name}\n")
        checksum.rename(output / checksum.name)
        archive.rename(output / name)
        print(f"备份完成 {output / name}，已校验 {len(manifest['files'])} 个原始附件")


def drill(archive, server):
    expected = Path(str(archive) + ".sha256").read_text().split()[0]
    require(digest(archive) == expected, "备份包 SHA-256 不匹配")
    with tempfile.TemporaryDirectory(prefix="renojot-restore-drill-") as temp:
        root = Path(temp)
        with tarfile.open(archive, "r:gz") as tar:
            for entry in tar:
                path = root / entry.name
                require(not Path(entry.name).is_absolute() and ".." not in Path(entry.name).parts
                        and (entry.isdir() or entry.isfile()), "非法归档条目")
                if entry.isfile():
                    path.parent.mkdir(parents=True, exist_ok=True)
                    with tar.extractfile(entry) as src, path.open("xb") as dest:
                        shutil.copyfileobj(src, dest)
        manifest = json.loads((root / "manifest.json").read_text())
        require(inspect(root) == manifest, "恢复内容与备份清单不一致")
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", int(os.getenv("RENOJOT_DRILL_PORT", "0"))))
            address = "127.0.0.1:%d" % sock.getsockname()[1]
        with (root / "server.log").open("w") as log, subprocess.Popen(
            [str(server.resolve()), "serve", "--dir", temp, "--http", address],
            stdout=log, stderr=log,
        ) as proc:
            try:
                for _ in range(60):
                    require(proc.poll() is None, "恢复实例启动失败")
                    try:
                        with urllib.request.urlopen(
                            f"http://{address}/api/renovation/v1/health", timeout=2
                        ) as res:
                            health = json.load(res)
                        require(health.get("status") == "ok" and health.get("service") == "renojot-server" and proc.poll() is None,
                                "恢复实例健康检查失败")
                        break
                    except urllib.error.URLError:
                        time.sleep(0.25)
                else:
                    raise TimeoutError("恢复实例健康检查超时")
            finally:
                proc.terminate()
                proc.wait(timeout=10)
        require(inspect(root, manifest) == manifest, "迁移后业务数据或附件发生变化，请人工核对")
        print(f"恢复演练成功 {health['version']}，数据库完整，"
              f"{len(TABLES)} 张业务表与 {len(manifest['files'])} 个原始附件逐项核对通过")


if __name__ == "__main__":
    try:
        {"backup": backup, "drill": drill}[sys.argv[1]](*map(Path, sys.argv[2:]))
    except Exception as exc:
        sys.exit(f"操作失败：{exc}")

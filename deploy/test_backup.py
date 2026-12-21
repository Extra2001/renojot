"""Smoke-test the same backup and drill entry points used in production."""
import hashlib
from pathlib import Path
import sqlite3
import subprocess
import sys
import tarfile
import tempfile

DEPLOY = Path(__file__).resolve().parent


def run(script, *args, success=True):
    result = subprocess.run([DEPLOY / script, *args], text=True, capture_output=True)
    if (result.returncode == 0) != success or (not success and result.stdout):
        raise AssertionError(result.stdout + result.stderr)


def check(root, server):
    source, dest = root / "source", root / "backup"
    source.mkdir()
    run("backup.sh", source, dest, success=False)
    assert not dest.exists()
    subprocess.run([server, "migrate", "up", "--dir", source], check=True,
                   stdout=subprocess.DEVNULL)
    with sqlite3.connect(source / "data.db") as db:
        cid, = db.execute("SELECT id FROM _collections WHERE name='attachments'").fetchone()
        db.execute("INSERT INTO projects (id,name) VALUES ('p','演练')")
        db.execute("INSERT INTO records (id,project,content) VALUES ('r','p','水电')")
        db.execute("""INSERT INTO attachments (id,project,record,file,sizeBytes)
                      VALUES ('a','p','r','fixture.pdf',5)""")
    db.close()
    run("backup.sh", source, dest, success=False)
    photo = Path("storage", cid, "a", "fixture.pdf")
    (source / photo).parent.mkdir(parents=True)
    (source / photo).write_bytes(b"%PDF-")
    run("backup.sh", source, dest)
    archive, = dest.glob("*.tar.gz")
    run("restore-drill.sh", archive, server)
    # Republish a matching outer checksum to exercise the inner manifest checks.
    edited = root / "edited"
    with tarfile.open(archive) as tar:
        tar.extractall(edited)  # generated locally from the synthetic fixture above
    for target in ("file", "record"):
        (edited / photo).write_bytes(b"other" if target == "file" else b"%PDF-")
        if target == "record":
            with sqlite3.connect(edited / "data.db") as db:
                db.execute("UPDATE records SET content='changed'")
            db.close()
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(edited, arcname=".")
        Path(str(archive) + ".sha256").write_text(hashlib.sha256(archive.read_bytes()).hexdigest())
        run("restore-drill.sh", archive, server, success=False)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder), Path(sys.argv[1]).resolve())
    print("Backup and restore checks passed.")

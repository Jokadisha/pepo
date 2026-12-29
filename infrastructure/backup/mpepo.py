"""Small Linux preproduction databases. Run as the Mpepo file owner."""
import argparse
import fcntl
import os
import sqlite3
import stat
import tempfile
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path

from cryptography.fernet import Fernet

BASE = Path("/opt/mpepo-mobile-pp")
ROOT = Path.home() / ".mpepo-backup"
LIMIT = 32 * 1024 * 1024


def private(path, directory=False):
    meta = path.lstat()
    kind = stat.S_ISDIR if directory else stat.S_ISREG
    if (not kind(meta.st_mode) or meta.st_uid != os.getuid()
            or meta.st_mode & 0o077 or (not directory and meta.st_nlink != 1)):
        raise PermissionError(f"Type, propriétaire ou permissions à vérifier pour {path}")


def audit():
    for folder in [BASE, BASE / "config", BASE / "data", Path("/opt/mpepo-search-pp")]:
        private(folder, True)
    for name in ["operator", "smtp.json", "server.key"]:
        private(BASE / "config" / name)
    private(Path("/opt/mpepo-search-pp/travelport.json"))
    private(BASE / "data/holds.db")


def publish(path, data):
    private(path.parent, True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        try:
            tmp.write(data)
            tmp.flush()
            os.fsync(tmp.fileno())
            os.link(tmp.name, path)  # atomic and exclusive
        finally:
            os.unlink(tmp.name)
    fd = os.open(path.parent, os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def check(db):
    if db.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
        raise ValueError("Base incohérente")
    db.execute("SELECT owner,id,data FROM docs LIMIT 0")


def snapshot(source, root):
    private(root, True)
    private(source)
    private(root / "key")
    cipher = Fernet((root / "key").read_bytes())
    with (root / "key").open("rb") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as db:
            def progress(status, remaining, total):
                if total * page_size > LIMIT:
                    raise ValueError("Capacité dépassée")
            page_size = db.execute("PRAGMA page_size").fetchone()[0]
            with closing(sqlite3.connect(":memory:")) as copy:
                db.backup(copy, pages=128, progress=progress)
                check(copy)
                raw = copy.serialize()
        if len(raw) > LIMIT:
            raise ValueError("Capacité dépassée")
        target = root / datetime.now(timezone.utc).strftime("holds-%Y%m%dT%H%M%S%fZ.fernet")
        publish(target, cipher.encrypt(raw))
        return target


def restore(archive, key, target):
    private(archive)
    private(key)
    private(target.parent, True)
    if archive.stat().st_size > LIMIT * 2:
        raise ValueError("Archive trop grande")
    data = Fernet(key.read_bytes()).decrypt(archive.read_bytes())
    with tempfile.TemporaryDirectory(dir=target.parent) as folder:
        staged = Path(folder) / "test.db"
        staged.write_bytes(data)
        with closing(sqlite3.connect(staged.as_uri() + "?immutable=1", uri=True)) as db:
            check(db)
        publish(target, data)


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["audit", "init", "backup", "restore"])
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--target", type=Path)
    args = parser.parse_args()
    if args.action == "audit":
        audit()
    elif args.action == "init":
        ROOT.mkdir(mode=0o700, exist_ok=True)
        publish(ROOT / "key", Fernet.generate_key())
    elif args.action == "backup":
        print(snapshot(BASE / "data/holds.db", ROOT))
    else:
        if not args.archive or not args.target or not args.target.is_absolute():
            parser.error("--archive et --target absolu requis")
        if args.target.resolve().is_relative_to(BASE):
            parser.error("Restauration dans le service interdite")
        restore(args.archive, ROOT / "key", args.target)
    print("OK", args.action)

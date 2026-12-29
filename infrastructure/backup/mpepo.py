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


def verify_copy(archive, root):
    with tempfile.TemporaryDirectory(dir=root) as folder:
        restore(archive, root / "key", Path(folder) / "verify.db")


def prune(root, now):
    import re
    from datetime import timedelta
    private(root, True)
    files = []
    for path in root.glob("holds-*.fernet"):
        if not re.fullmatch(r"holds-[0-9]{8}T[0-9]{12}Z\.fernet", path.name):
            continue
        private(path)
        stamp = datetime.strptime(path.name, "holds-%Y%m%dT%H%M%S%fZ.fernet").replace(tzinfo=timezone.utc)
        if stamp <= now:
            files.append((stamp, path))
    candidates = [p for stamp, p in sorted(files)[:-7]
                  if stamp < now - timedelta(days=30)
                  and p.stat().st_mtime < (now - timedelta(days=30)).timestamp()]
    enabled = root / "retention-enabled"
    if enabled.exists():
        private(enabled)
        if enabled.read_text().strip() != "30":
            raise ValueError("Retention invalide")
        for path in candidates:
            path.unlink()
        print("Purge", len(candidates))
    else:
        print("Simulation de purge", len(candidates))


def notify(root, test=False):
    import json
    import re
    import ssl
    import smtplib
    from email.message import EmailMessage
    address = root / "alert-email"
    settings = BASE / "config/smtp.json"
    private(root, True)
    private(address)
    private(settings)
    dest = address.read_text().strip()
    if not re.fullmatch(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", dest):
        raise ValueError("Adresse invalide")
    cfg = json.loads(settings.read_text())
    port = cfg["port"]
    if port not in (465, 587):
        raise ValueError("Port invalide")
    msg = EmailMessage()
    msg["From"], msg["To"] = cfg["sender"], dest
    msg["Subject"] = "Mpepo PP - " + ("test alerte" if test else "incident sauvegarde")
    msg.set_content("Test SMTP Mpepo." if test else
                    "Échec du traitement quotidien Mpepo. Vérifier le journal de sauvegarde.")
    context = ssl.create_default_context()
    client = smtplib.SMTP_SSL if port == 465 else smtplib.SMTP
    with client(cfg["host"], port, timeout=12,
                **({"context": context} if port == 465 else {})) as smtp:
        if port == 587:
            smtp.starttls(context=context)
        smtp.login(cfg["user"], cfg["password"])
        smtp.send_message(msg)


def daily(source, root):
    print(datetime.now(timezone.utc).isoformat(), flush=True)
    try:
        archive = snapshot(source, root)
        verify_copy(archive, root)
        print(archive, "OK restore")
        prune(root, datetime.now(timezone.utc))
    except Exception as error:
        print("ERREUR sauvegarde", type(error).__name__)
        if (root / "alert-email").exists():
            try:
                notify(root)
            except Exception as failure:
                print("ERREUR alerte", type(failure).__name__)
        raise SystemExit(1) from None


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["audit", "init", "backup", "restore", "test-alert"])
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--target", type=Path)
    args = parser.parse_args()
    if args.action == "audit":
        audit()
    elif args.action == "init":
        ROOT.mkdir(mode=0o700, exist_ok=True)
        publish(ROOT / "key", Fernet.generate_key())
    elif args.action == "backup":
        daily(BASE / "data/holds.db", ROOT)
    elif args.action == "test-alert":
        notify(ROOT, True)
    else:
        if not args.archive or not args.target or not args.target.is_absolute():
            parser.error("--archive et --target absolu requis")
        if args.target.resolve().is_relative_to(BASE):
            parser.error("Restauration dans le service interdite")
        restore(args.archive, ROOT / "key", args.target)
    print("OK", args.action)

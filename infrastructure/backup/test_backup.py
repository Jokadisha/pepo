import sqlite3
import tempfile
import unittest
from pathlib import Path

from cryptography.fernet import Fernet, InvalidToken
from mpepo import publish, restore, snapshot


class Backup(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.key = self.root / "key"
        publish(self.key, Fernet.generate_key())
        self.source = self.root / "holds.db"
        self.db = sqlite3.connect(self.source)
        self.addCleanup(self.db.close)
        self.source.chmod(0o600)
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.execute("CREATE TABLE docs(owner TEXT,id TEXT,data TEXT)")
        self.db.execute("INSERT INTO docs VALUES('a','1','private-test-record')")
        self.db.commit()
        self.out = self.root / "recovered.db"

    def test_live_wal(self):
        self.db.execute("DELETE FROM docs")
        archive = snapshot(self.source, self.root)
        self.assertNotIn(b"private-test-record", archive.read_bytes())
        restore(archive, self.key, self.out)
        copy = sqlite3.connect(self.out)
        self.addCleanup(copy.close)
        self.assertEqual(copy.execute("SELECT * FROM docs").fetchall(),
                         [("a", "1", "private-test-record")])
        self.assertEqual(self.out.stat().st_mode & 0o777, 0o600)

    def test_no_overwrite(self):
        archive = snapshot(self.source, self.root)
        with self.assertRaises(FileExistsError):
            restore(archive, self.key, self.source)
        with self.assertRaises(FileExistsError):
            publish(self.key, Fernet.generate_key())

    def test_corrupted(self):
        archive = snapshot(self.source, self.root)
        archive.write_bytes(archive.read_bytes()[:-10])
        with self.assertRaises(InvalidToken):
            restore(archive, self.key, self.out)
        self.assertFalse(self.out.exists())

    def test_wrong_key(self):
        archive = snapshot(self.source, self.root)
        self.key.write_bytes(Fernet.generate_key())
        with self.assertRaises(InvalidToken):
            restore(archive, self.key, self.out)

    def test_permissions(self):
        self.key.chmod(0o644)
        with self.assertRaises(PermissionError):
            snapshot(self.source, self.root)

    def test_missing_source(self):
        with self.assertRaises(FileNotFoundError):
            snapshot(self.out, self.root)
        self.assertFalse(self.out.exists())

    def test_daily(self):
        from mpepo import daily
        daily(self.source, self.root)
        self.assertEqual(len(list(self.root.glob("*.fernet"))), 1)
        self.assertFalse(list(self.root.rglob("verify.db")))

    def test_retention(self):
        import os
        from datetime import datetime, timezone
        from mpepo import prune
        now = datetime.now(timezone.utc)
        for day in range(1, 10):
            path = self.root / f"holds-2020010{day}T000000000000Z.fernet"
            publish(path, b"test")
            os.utime(path, (1, 1))
        prune(self.root, now)
        self.assertEqual(len(list(self.root.glob("*.fernet"))), 9)
        publish(self.root / "retention-enabled", b"30")
        prune(self.root, now)
        self.assertEqual(len(list(self.root.glob("*.fernet"))), 7)
        self.assertTrue(self.key.exists())

    def test_fail_closed(self):
        from unittest.mock import patch
        from mpepo import daily
        publish(self.root / "alert-email", b"test@example.invalid")
        with patch("builtins.print"), patch("mpepo.verify_copy", side_effect=ValueError), patch("mpepo.prune") as purge, patch("mpepo.notify") as alert:
            with self.assertRaises(SystemExit):
                daily(self.source, self.root)
            purge.assert_not_called()
            alert.assert_called_once_with(self.root)

    def test_alert(self):
        from unittest.mock import patch
        from mpepo import notify
        publish(self.root / "alert-email", b"test@example.invalid")
        (self.root / "config").mkdir(mode=0o700)
        publish(self.root / "config/smtp.json", b'{"host":"example.invalid","sender":"sender@example.invalid","port":465,"user":"test","password":"test"}')
        with patch("mpepo.BASE", self.root), patch("smtplib.SMTP_SSL") as smtp:
            notify(self.root, True)
            smtp.return_value.__enter__.return_value.send_message.assert_called_once()

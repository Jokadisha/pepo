"""Atomic document operations scoped to the authenticated user."""

import json
import os
import sqlite3
from contextlib import closing
from functools import lru_cache
from hashlib import sha256
from pathlib import Path

from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer


class Local:
    def __init__(self, path):
        self.path = path
        with closing(sqlite3.connect(path)) as db:
            db.execute(
                "CREATE TABLE IF NOT EXISTS docs (owner TEXT, id TEXT, data TEXT, PRIMARY KEY(owner,id))"
            )

    def change(self, owner, key, fn):
        with closing(sqlite3.connect(self.path, timeout=10)) as db, db:
            db.execute("BEGIN IMMEDIATE")
            row = db.execute(
                "SELECT data FROM docs WHERE owner=? AND id=?", (owner, key)
            ).fetchone()
            value = fn(json.loads(row[0]) if row else None)
            db.execute(
                "INSERT OR REPLACE INTO docs VALUES(?,?,?)",
                (owner, key, json.dumps(value)),
            )
            return value

    def get(self, owner, key):
        with closing(sqlite3.connect(self.path)) as db:
            row = db.execute(
                "SELECT data FROM docs WHERE owner=? AND id=?", (owner, key)
            ).fetchone()
            return json.loads(row[0]) if row else None

    def page(self, owner, after, limit):
        with closing(sqlite3.connect(self.path)) as db:
            rows = db.execute(
                "SELECT data FROM docs WHERE owner=? AND id>? AND id!='profile' ORDER BY id LIMIT ?",
                (owner, after, limit),
            )
            return [json.loads(row[0]) for row in rows]

    def points(self, owner):
        with closing(sqlite3.connect(self.path)) as db:
            return db.execute(
                """SELECT coalesce(sum(json_extract(data,'$.total')),0)
                FROM docs WHERE owner=? AND json_extract(data,'$.status')='confirmed_demo'""",
                (owner,),
            ).fetchone()[0]


class Firebase:
    def __init__(self):
        import firebase_admin
        from firebase_admin import firestore

        if not os.getenv("GOOGLE_CLOUD_PROJECT"):
            raise RuntimeError("GOOGLE_CLOUD_PROJECT required")
        if os.getenv("FIREBASE_AUTH_EMULATOR_HOST") and not os.getenv(
            "FIRESTORE_EMULATOR_HOST"
        ):
            raise RuntimeError("Emulated tokens require emulated Firestore")
        self.app = firebase_admin.initialize_app(
            options={"projectId": os.environ["GOOGLE_CLOUD_PROJECT"]}
        )
        if os.getenv("FIRESTORE_EMULATOR_HOST"):
            from google.auth.credentials import AnonymousCredentials
            from google.cloud.firestore_v1 import Client

            self.db = Client(
                project=os.environ["GOOGLE_CLOUD_PROJECT"],
                credentials=AnonymousCredentials(),
            )
        else:
            self.db = firestore.client(self.app)

    def root(self, owner):
        return self.db.collection("mpepo_v1").document(
            sha256(owner.encode()).hexdigest()
        )

    def ref(self, owner, key):
        root = self.root(owner)
        return root if key == "profile" else root.collection("bookings").document(key)

    def change(self, owner, key, fn):
        from firebase_admin import firestore

        ref = self.ref(owner, key)

        @firestore.transactional
        def write(transaction):
            value = fn(ref.get(transaction=transaction).to_dict())
            transaction.set(ref, value)
            return value

        return write(self.db.transaction())

    def get(self, owner, key):
        return self.ref(owner, key).get().to_dict()

    def page(self, owner, after, limit):
        q = self.root(owner).collection("bookings").order_by("id")
        if after:
            q = q.start_after({"id": after})
        return [doc.to_dict() for doc in q.limit(limit).stream()]

    def points(self, owner):
        from google.cloud.firestore_v1.base_query import FieldFilter

        q = (
            self.root(owner)
            .collection("bookings")
            .where(filter=FieldFilter("status", "==", "confirmed_demo"))
        )
        return q.sum("total").get()[0][0].value


@lru_cache
def store():
    mode = os.getenv("MPEPO_STORE", "local")
    if mode == "firebase":
        return Firebase()
    if mode != "local":
        raise RuntimeError("MPEPO_STORE must be local or firebase")
    return Local(os.getenv("MPEPO_DB", str(Path.home() / ".mpepo-demo.sqlite3")))


def identity(
    token: HTTPAuthorizationCredentials | None = Depends(HTTPBearer(auto_error=False)),
):
    if isinstance(store(), Local):
        if token:
            raise HTTPException(401, "Local sandbox does not accept credentials")
        return "local-demo"
    if not token:
        raise HTTPException(401, "Firebase ID token required")
    from firebase_admin import auth
    from firebase_admin.exceptions import FirebaseError

    try:
        return auth.verify_id_token(token.credentials, check_revoked=True)["uid"]
    except (
        ValueError,
        auth.InvalidIdTokenError,
        auth.UserDisabledError,
        auth.UserNotFoundError,
    ):
        raise HTTPException(401, "Invalid session") from None
    except FirebaseError:
        raise HTTPException(503, "Authentication unavailable") from None

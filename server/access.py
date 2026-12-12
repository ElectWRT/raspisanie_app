"""SQLite state shared by the Mini App API and the single Telegram worker."""

import hashlib
import os
import re
import secrets
import sqlite3
import time
from contextlib import contextmanager

DAY = 86400
ROLES = {"student": "Студент", "leader": "Староста"}


class AccessError(Exception):
    def __init__(self, status):
        self.status = status


class AccessStore:
    @classmethod
    def from_env(cls):
        groups = [s.strip() for s in os.environ["GROUPS_ALLOWLIST"].split(",")]
        return cls(os.environ["DB_PATH"], groups)

    def __init__(self, path, groups):
        if not groups or not all(re.fullmatch(r"[\w][\w .-]{0,39}", g) for g in groups):
            raise ValueError("Проверьте GROUPS_ALLOWLIST")
        self.path = path
        self.groups = list(dict.fromkeys(groups))
        with self.transaction() as db:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS requests (
                    id TEXT PRIMARY KEY, digest TEXT NOT NULL, cohort TEXT NOT NULL,
                    role TEXT NOT NULL, state TEXT NOT NULL, created INTEGER NOT NULL,
                    expires INTEGER NOT NULL, notified INTEGER NOT NULL DEFAULT 0
                );
                CREATE UNIQUE INDEX IF NOT EXISTS one_pending
                    ON requests(digest) WHERE state='pending';
                CREATE UNIQUE INDEX IF NOT EXISTS one_active
                    ON requests(digest) WHERE state='approved';
                CREATE INDEX IF NOT EXISTS history ON requests(digest,created);
                CREATE TABLE IF NOT EXISTS daily (
                    day INTEGER PRIMARY KEY, opens INTEGER DEFAULT 0,
                    submitted INTEGER DEFAULT 0, approved INTEGER DEFAULT 0,
                    rejected INTEGER DEFAULT 0, downloads INTEGER DEFAULT 0
                );
            """)

    @contextmanager
    def transaction(self):
        db = sqlite3.connect(self.path, timeout=5)
        db.row_factory = sqlite3.Row
        try:
            with db:
                db.execute("BEGIN IMMEDIATE")
                yield db
        finally:
            db.close()

    @staticmethod
    def _count(db, event):
        # Column names come exclusively from the internal event list.
        assert event in ("opens", "submitted", "approved", "rejected", "downloads")
        db.execute(f"""INSERT INTO daily(day,{event}) VALUES (?,1)
                    ON CONFLICT(day) DO UPDATE SET {event}={event}+1""",
                   (int(time.time()) // DAY,))

    def count_open(self):
        with self.transaction() as db:
            self._count(db, "opens")

    def _expire(self, db, now):
        placeholders = ",".join("?" for _ in self.groups)
        db.execute(f"""UPDATE requests SET state='revoked', expires=?
                       WHERE state IN ('approved','pending')
                       AND cohort NOT IN ({placeholders})""", (now, *self.groups))
        db.execute("""UPDATE requests SET state='expired', expires=?
                      WHERE state IN ('approved','pending') AND expires<=?""", (now, now))
        db.execute("""UPDATE requests SET state='revoked', expires=?
                      WHERE state='pending' AND role='leader' AND NOT EXISTS
                      (SELECT 1 FROM requests a WHERE a.digest=requests.digest
                       AND a.cohort=requests.cohort AND a.state='approved')""", (now,))
        db.execute("DELETE FROM requests WHERE expires<?", (now - 7 * DAY,))
        db.execute("DELETE FROM daily WHERE day<?", (now // DAY - 29,))

    @staticmethod
    def _public(row):
        if row is None:
            return None
        return {"id": row["id"], "group": row["cohort"],
                "role": row["role"], "state": row["state"]}

    def status(self, token, submission=None):
        if not token and submission is None:
            return {"groups": self.groups, "active": None, "latest": None}
        if not re.fullmatch("[0-9a-f]{64}", token):
            raise AccessError(401)
        digest = hashlib.sha256(token.encode()).hexdigest()
        now = int(time.time())
        with self.transaction() as db:
            self._expire(db, now)
            active = db.execute("""SELECT * FROM requests
                WHERE digest=? AND state='approved'""", (digest,)).fetchone()
            if submission is not None:
                self._submit(db, digest, active, submission, now)
            latest = db.execute("""SELECT * FROM requests WHERE digest=?
                ORDER BY created DESC, rowid DESC LIMIT 1""", (digest,)).fetchone()
            if latest and latest["cohort"] not in self.groups:
                latest = None
            return {"groups": self.groups, "active": self._public(active),
                    "latest": self._public(latest)}

    def _submit(self, db, digest, active, submission, now):
        group, role = submission.get("group"), submission.get("role")
        if group not in self.groups or not isinstance(role, str) or role not in ROLES:
            raise AccessError(400)
        pending = db.execute("""SELECT * FROM requests
            WHERE digest=? AND state='pending'""", (digest,)).fetchone()
        if pending:
            if pending["cohort"] == group and pending["role"] == role:
                return
            raise AccessError(409)
        if role == "leader":
            if not active or active["role"] != "student" or active["cohort"] != group:
                raise AccessError(403)
        elif active:
            raise AccessError(409)
        recent = db.execute("""SELECT count(*) FROM requests
            WHERE created>? AND cohort=?""", (now - 600, group)).fetchone()[0]
        if recent >= 30 or db.execute(
            "SELECT count(*) FROM requests WHERE digest=? AND created>?",
            (digest, now - 3600),
        ).fetchone()[0] >= 4:
            raise AccessError(429)
        number = secrets.token_hex(5).upper()
        db.execute("""INSERT INTO requests(id,digest,cohort,role,state,created,expires)
                      VALUES (?,?,?,?,'pending',?,?)""",
                   (number, digest, group, role, now, now + DAY))
        self._count(db, "submitted")

    def decide(self, number, action):
        now = int(time.time())
        with self.transaction() as db:
            self._expire(db, now)
            row = db.execute("SELECT * FROM requests WHERE id=?", (number,)).fetchone()
            if not row:
                return False
            if action == "revoke" and row["state"] in ("approved", "pending"):
                db.execute("UPDATE requests SET state='revoked', expires=? WHERE id=?",
                           (now, number))
                self._expire(db, now)
                return True
            if row["state"] != "pending" or row["cohort"] not in self.groups:
                return False
            if action == "approve":
                db.execute("""UPDATE requests SET state='replaced', expires=?
                    WHERE digest=? AND state='approved'""", (now, row["digest"]))
                state, expires = "approved", now + 180 * DAY
            elif action == "reject":
                state, expires = "rejected", now
            else:
                return False
            db.execute("UPDATE requests SET state=?, expires=? WHERE id=?",
                       (state, expires, number))
            self._count(db, state)
            return True

    def entries(self, state, unsent=False, page=0, limit=10):
        with self.transaction() as db:
            self._expire(db, int(time.time()))
            return [self._public(row) for row in db.execute("""
                SELECT * FROM requests WHERE state=? AND (?=0 OR notified=0)
                ORDER BY created,rowid LIMIT ? OFFSET ?""",
                (state, int(unsent), limit, page * limit))]

    def notified(self, number):
        with self.transaction() as db:
            db.execute("UPDATE requests SET notified=1 WHERE id=?", (number,))

    def read_schedule(self, token, folder):
        active = self.status(token)["active"]
        if not active:
            raise AccessError(403)
        if not folder:
            raise AccessError(404)
        path = folder / (active["group"] + ".md")
        if path.is_symlink() or not path.is_file():
            raise AccessError(404)
        with path.open("rb") as source:
            data = source.read(1024 * 1024 + 1)
        if len(data) > 1024 * 1024:
            raise AccessError(413)
        markdown = data.decode("utf-8-sig")
        with self.transaction() as db:
            self._count(db, "downloads")
        return {"markdown": markdown}

    def stats(self):
        now = int(time.time())
        today = now // DAY
        with self.transaction() as db:
            self._expire(db, now)
            days = db.execute("SELECT * FROM daily WHERE day<=?", (today,)).fetchall()
            counts = dict(db.execute("""SELECT CASE WHEN state='approved' THEN role ELSE state END,
                count(*) FROM requests GROUP BY 1"""))

        def total(event, period=30):
            return sum(d[event] for d in days if d["day"] > today - period)

        return (
            "📊 Открытия Mini App · UTC\n"
            f"Сегодня: {total('opens', 1)}\nЗа 7 дней: {total('opens', 7)}\n"
            f"За 30 дней: {total('opens')}\n\n"
            f"Доступы сейчас\nОжидают: {counts.get('pending', 0)}\n"
            f"Студенты: {counts.get('student', 0)}\nСтаросты: {counts.get('leader', 0)}\n\n"
            f"За 30 дней\nЗаявок: {total('submitted')}\nОдобрено: {total('approved')}\n"
            f"Отклонено: {total('rejected')}\nЗагрузок расписания: {total('downloads')}"
        )

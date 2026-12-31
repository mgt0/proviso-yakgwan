"""계정, 로그인 표, 기록, 하루 사용 횟수. 웹 주소를 모른다. 비밀번호와 로그인 표는 해시로만 남긴다."""

import datetime
import hashlib
import json
import re
import secrets
import sqlite3
import time
from collections.abc import Iterator
from contextlib import contextmanager
from functools import cache
from typing import Any

from config import DB

DAYS = 30  # 로그인이 이어지는 날
MAX_RECORDS = 200  # 한 사람의 기록 수
MAX_FAILS, FAIL_SECONDS = 10, 900  # 한 이메일로 15분에 틀릴 수 있는 횟수
EMAIL = re.compile(r"[^@\s]{1,64}@[^@\s]{1,180}\.[^@\s.]{2,}")
TABLES = """
CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY, email TEXT UNIQUE NOT NULL, salt BLOB NOT NULL,
    hash BLOB NOT NULL, made REAL NOT NULL);
CREATE TABLE IF NOT EXISTS sessions (token TEXT PRIMARY KEY, until REAL NOT NULL,
    user INTEGER NOT NULL REFERENCES users ON DELETE CASCADE);
CREATE TABLE IF NOT EXISTS records (id INTEGER PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL,
    body TEXT NOT NULL, saved REAL NOT NULL, user INTEGER NOT NULL REFERENCES users ON DELETE CASCADE);
CREATE TABLE IF NOT EXISTS fails (email TEXT NOT NULL, at REAL NOT NULL);
CREATE TABLE IF NOT EXISTS spent (day TEXT PRIMARY KEY, times INTEGER NOT NULL);
"""


class AccountError(Exception):
    def __init__(self, code: str, field: str | None = None):
        super().__init__(code)
        self.code, self.field = code, field


@contextmanager
def _db() -> Iterator[sqlite3.Connection]:
    con = sqlite3.connect(DB, timeout=10)
    try:
        con.execute("PRAGMA foreign_keys = ON")
        con.executescript(TABLES)
        with con:  # 끝까지 가면 저장, 오류면 되돌림
            yield con
    finally:
        con.close()


def _hash(password: str, salt: bytes) -> bytes:
    return hashlib.scrypt(password.encode(), salt=salt, n=2**14, r=8, p=5, maxmem=64 * 1024 * 1024)


@cache
def _nobody() -> tuple[bytes, bytes]:
    """없는 이메일도 같은 시간이 걸리게 비교할 값."""
    return b"0" * 16, _hash(secrets.token_hex(), b"0" * 16)


def _digest(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def _open_session(con: sqlite3.Connection, user: int) -> str:
    token = secrets.token_urlsafe(32)
    con.execute("DELETE FROM sessions WHERE until < ?", (time.time(),))
    con.execute(
        "INSERT INTO sessions (token, until, user) VALUES (?, ?, ?)", (_digest(token), time.time() + DAYS * 86400, user)
    )
    return token


def spend(day: datetime.date, limit: int) -> bool:
    """AI를 부른 횟수를 하나 올린다. 그날 몫을 다 썼으면 올리지 않고 False."""
    with _db() as con:
        con.execute("DELETE FROM spent WHERE day < ?", (day.isoformat(),))
        con.execute("INSERT OR IGNORE INTO spent VALUES (?, 0)", (day.isoformat(),))
        done = con.execute("UPDATE spent SET times = times + 1 WHERE day = ? AND times < ?", (day.isoformat(), limit))
        return bool(done.rowcount)


def signup(email: str, password: str) -> str:
    email = email.strip().lower()
    if not EMAIL.fullmatch(email):
        raise AccountError("EMAIL_BAD", "email")
    salt = secrets.token_bytes(16)
    hashed = _hash(password, salt)
    try:
        with _db() as con:
            user = con.execute(
                "INSERT INTO users (email, salt, hash, made) VALUES (?, ?, ?, ?)", (email, salt, hashed, time.time())
            ).lastrowid
            return _open_session(con, int(user or 0))
    except sqlite3.IntegrityError as e:
        raise AccountError("EMAIL_TAKEN", "email") from e


def _verify(email: str, password: str) -> int:
    """맞으면 사용자 번호. 틀린 횟수가 많으면 맞는 비밀번호도 잠시 받지 않는다."""
    with _db() as con:
        con.execute("DELETE FROM fails WHERE at < ?", (time.time() - FAIL_SECONDS,))
        if con.execute("SELECT count(*) FROM fails WHERE email = ?", (email,)).fetchone()[0] >= MAX_FAILS:
            raise AccountError("LOGIN_LOCKED")
        row = con.execute("SELECT id, salt, hash FROM users WHERE email = ?", (email,)).fetchone()
    salt, hashed = row[1:] if row else _nobody()
    if secrets.compare_digest(_hash(password, salt), hashed) and row:
        return int(row[0])
    with _db() as con:
        con.execute("INSERT INTO fails (email, at) VALUES (?, ?)", (email, time.time()))
    raise AccountError("LOGIN_WRONG", "password")


def login(email: str, password: str) -> str:
    email = email.strip().lower()
    user = _verify(email, password)
    with _db() as con:
        con.execute("DELETE FROM fails WHERE email = ?", (email,))
        return _open_session(con, user)


def logout(token: str) -> None:
    with _db() as con:
        con.execute("DELETE FROM sessions WHERE token = ?", (_digest(token),))


def who(token: str) -> tuple[int, str]:
    """로그인한 사람의 번호와 이메일."""
    with _db() as con:
        row = con.execute(
            "SELECT users.id, email FROM sessions JOIN users ON users.id = user WHERE token = ? AND until > ?",
            (_digest(token), time.time()),
        ).fetchone()
    if not row:
        raise AccountError("LOGIN_REQUIRED")
    return int(row[0]), str(row[1])


def change_password(token: str, old: str, new: str) -> str:
    """지금 비밀번호를 확인하고 바꾼다. 다른 기기의 로그인은 모두 끊고 이 기기에 새 토큰을 준다."""
    user = _verify(who(token)[1], old)
    salt = secrets.token_bytes(16)
    hashed = _hash(new, salt)
    with _db() as con:
        con.execute("UPDATE users SET salt = ?, hash = ? WHERE id = ?", (salt, hashed, user))
        con.execute("DELETE FROM sessions WHERE user = ?", (user,))
        return _open_session(con, user)


def delete_account(token: str, password: str) -> None:
    """비밀번호를 한 번 더 확인하고 계정, 로그인, 기록을 모두 지운다."""
    user = _verify(who(token)[1], password)
    with _db() as con:
        con.execute("DELETE FROM users WHERE id = ?", (user,))


def records(user: int) -> list[dict[str, Any]]:
    with _db() as con:
        rows = con.execute(
            "SELECT id, kind, title, body, saved FROM records WHERE user = ? ORDER BY saved DESC", (user,)
        ).fetchall()
    return [{"id": r[0], "kind": r[1], "title": r[2], "body": json.loads(r[3]), "saved": r[4]} for r in rows]


def save(user: int, kind: str, title: str, body: dict[str, Any], record: int | None = None) -> int:
    """새 기록을 남긴다. record를 주면 그 기록을 고친다."""
    text = json.dumps(body, ensure_ascii=False)
    with _db() as con:
        if record is not None:
            done = con.execute(
                "UPDATE records SET title = ?, body = ?, saved = ? WHERE id = ? AND user = ? AND kind = ?",
                (title, text, time.time(), record, user, kind),
            )
            if not done.rowcount:
                raise AccountError("RECORD_GONE")
            return record
        if con.execute("SELECT count(*) FROM records WHERE user = ?", (user,)).fetchone()[0] >= MAX_RECORDS:
            raise AccountError("RECORDS_FULL")
        made = con.execute(
            "INSERT INTO records (kind, title, body, saved, user) VALUES (?, ?, ?, ?, ?)",
            (kind, title, text, time.time(), user),
        )
        return int(made.lastrowid or 0)


def forget(user: int, record: int) -> None:
    with _db() as con:
        con.execute("DELETE FROM records WHERE id = ? AND user = ?", (record, user))

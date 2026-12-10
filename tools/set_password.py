#!/usr/bin/env python3
"""Set kata sandi akun dari terminal (tanpa buka web).

Contoh:
  python3 tools/set_password.py --email penasarungan9@gmail.com --password 'Rahasia#2026'
  python3 tools/set_password.py --email x@y.z --password '...' --role admin --name Aliv

Dipakai kalau pemilik akun lupa kata sandi. Pengguna sendiri bisa ganti
kata sandi lewat halaman /password setelah berhasil masuk.
"""
import argparse
import os
import sqlite3
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, BASE)
os.chdir(BASE)

from ukita import core, db  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--email", required=True)
    ap.add_argument("--password", required=True)
    ap.add_argument("--name", default=None)
    ap.add_argument("--role", default=None, choices=["admin", "user", "reseller"])
    ap.add_argument("--db", default=os.path.join("data", "undangan.db"))
    args = ap.parse_args()

    if len(args.password) < 8:
        sys.exit("Kata sandi minimal 8 karakter.")

    conn = sqlite3.connect(args.db)
    conn.row_factory = sqlite3.Row
    email = args.email.strip().lower()
    row = conn.execute("SELECT * FROM users WHERE lower(email)=?", (email,)).fetchone()
    pwd_hash = core.hash_password(args.password)
    if row:
        conn.execute(
            "UPDATE users SET password_hash=?, is_active=1,"
            " role=COALESCE(?, role), name=COALESCE(?, name) WHERE id=?",
            (pwd_hash, args.role, args.name, row["id"]))
        uid, action = row["id"], "updated"
    else:
        cur = conn.execute(
            "INSERT INTO users(email,password_hash,name,role,is_active,created_at)"
            " VALUES(?,?,?,?,1,?)",
            (email, pwd_hash, args.name or email.split("@")[0],
             args.role or "user", db.now()))
        uid, action = cur.lastrowid, "created"
    # semua sesi lama akun ini diputus supaya kata sandi lama tidak bisa dipakai
    conn.execute("DELETE FROM sessions WHERE user_id=?", (uid,))
    conn.commit()
    db.audit(uid, "password_set_cli", email)
    final = conn.execute("SELECT id,email,name,role,is_active FROM users WHERE id=?",
                         (uid,)).fetchone()
    conn.close()
    print(f"{action}: {dict(final)}")


if __name__ == "__main__":
    main()
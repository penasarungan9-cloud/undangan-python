#!/usr/bin/env python3
"""Buat satu undangan CONTOH di DB kerja untuk pratinjau ke Pak Aliv.

Tujuannya supaya halaman tamu (/u/<slug>) bisa langsung dibuka dari HP tanpa
harus mendaftar dulu. Semua isi ditandai "(contoh)" — ini bukan data pelanggan.

Jalankan: python3 tools/buat_demo.py [--hapus]
"""
import json
import os
import sqlite3
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, BASE)
from ukita import core, db  # noqa: E402

SLUG = "contoh-pratinjau"
EMAIL = "pratinjau@contoh.test"
PASSWORD = "Pratinjau2026!"

DEMO_DATA = {
    "name_a": "Raka (contoh)",
    "name_a_full": "Raka Pratama (contoh)",
    "name_a_parents": "Bapak/Ibu Contoh Keluarga Pria",
    "name_b": "Nadia (contoh)",
    "name_b_full": "Nadia Kusuma (contoh)",
    "name_b_parents": "Bapak/Ibu Contoh Keluarga Wanita",
    "cover_kicker": "Contoh Undangan · Pratinjau internal",
    "intro": ("Halaman ini CONTOH untuk pratinjau internal, bukan data pelanggan. "
              "Nama, tanggal, dan rekening di bawah hanya ilustrasi tampilan."),
    "quote_text": "Contoh kutipan pembuka. Nanti diisi pemilik undangan sendiri.",
    "quote_source": "Contoh sumber",
    "akad_dt": "2027-02-14T08:00",
    "akad_place": "Contoh Gedung Akad",
    "event_dt": "2027-02-14T11:00",
    "event_label": "Resepsi (contoh)",
    "event_place": "Contoh Gedung Resepsi, Jakarta",
    "maps_query": "Monumen Nasional Jakarta",
    "banks": [{"bank": "Contoh Bank", "number": "0000000000", "holder": "Contoh Pemilik"}],
    "closing": "Terima kasih sudah mencoba pratinjau UndanganKita.",
}


def main():
    conn = db.connect()
    conn.row_factory = sqlite3.Row
    if "--hapus" in sys.argv:
        row = conn.execute("SELECT id FROM invitations WHERE slug=?", (SLUG,)).fetchone()
        if row:
            conn.execute("DELETE FROM invitations WHERE id=?", (row["id"],))
        u = conn.execute("SELECT id FROM users WHERE email=?", (EMAIL,)).fetchone()
        if u:
            conn.execute("DELETE FROM users WHERE id=?", (u["id"],))
        conn.commit()
        print(f"OK demo dihapus (undangan {SLUG}, akun {EMAIL})")
        return

    u = conn.execute("SELECT * FROM users WHERE email=?", (EMAIL,)).fetchone()
    if not u:
        cur = conn.execute(
            "INSERT INTO users(email,password_hash,name,role,created_at) VALUES(?,?,?,'user',?)",
            (EMAIL, core.hash_password(PASSWORD), "Akun Pratinjau", db.now()))
        uid = cur.lastrowid
    else:
        uid = u["id"]

    row = conn.execute("SELECT id FROM invitations WHERE slug=?", (SLUG,)).fetchone()
    if row:
        conn.execute(
            "UPDATE invitations SET data=?, template_code=?, title=?, status='active', updated_at=? WHERE id=?",
            (json.dumps(DEMO_DATA, ensure_ascii=False), "g01-bersih-sage",
             "Contoh undangan pratinjau", db.now(), row["id"]))
        inv_id = row["id"]
    else:
        cur = conn.execute(
            "INSERT INTO invitations(user_id,slug,template_code,title,data,status,created_at,updated_at)"
            " VALUES(?,?,?,?,?,'active',?,?)",
            (uid, SLUG, "g01-bersih-sage", "Contoh undangan pratinjau",
             json.dumps(DEMO_DATA, ensure_ascii=False), db.now(), db.now()))
        inv_id = cur.lastrowid
    conn.commit()
    print(f"OK demo siap: undangan id={inv_id} slug={SLUG} | akun {EMAIL} / {PASSWORD}")


if __name__ == "__main__":
    main()